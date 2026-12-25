
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, RwLock};
use std::time::{Duration, Instant};

#[derive(Clone, Debug)]
pub struct SlowDisk {
    pub rate: u64,
    pub cache: u64,
    pub flush_takes: Duration,
    pub every_flush: bool,
    pub gate: Arc<RwLock<()>>,
    writing: Arc<AtomicUsize>,
    backlog: Arc<Mutex<Backlog>>,
    stats: Arc<Mutex<DiskStats>>,
    clock: Clock,
}

#[derive(Clone, Debug)]
pub(crate) enum Clock {
    Real,
    #[cfg(test)]
    Manual(Arc<Mutex<Instant>>),
}

impl Clock {
    pub(crate) fn now(&self) -> Instant {
        match self {
            Clock::Real => Instant::now(),
            #[cfg(test)]
            Clock::Manual(t) => *t.lock().unwrap(),
        }
    }

    pub(crate) fn sleep(&self, d: Duration) {
        match self {
            Clock::Real => std::thread::sleep(d),
            #[cfg(test)]
            Clock::Manual(t) => *t.lock().unwrap() += d,
        }
    }
}

#[derive(Debug)]
struct Backlog {
    bytes: f64,
    at: Instant,
}

#[derive(Clone, Debug, Default)]
pub struct DiskStats {
    pub flushes: Vec<Duration>,
    pub holds: Vec<Duration>,
    pub writes_waited: u64,
    pub write_wait: Duration,
}

impl SlowDisk {
    pub fn new(rate: u64, cache: u64, flush_takes: Duration) -> Self {
        Self::with_clock(rate, cache, flush_takes, Clock::Real)
    }

    pub(crate) fn with_clock(rate: u64, cache: u64, flush_takes: Duration, clock: Clock) -> Self {
        SlowDisk {
            rate,
            cache,
            flush_takes,
            every_flush: false,
            gate: Default::default(),
            writing: Default::default(),
            backlog: Arc::new(Mutex::new(Backlog {
                bytes: 0.0,
                at: clock.now(),
            })),
            stats: Default::default(),
            clock,
        }
    }

    pub fn slow_flush(takes: Duration) -> Self {
        Self::new(0, u64::MAX, takes)
    }

    pub fn slow_every_flush(takes: Duration) -> Self {
        SlowDisk {
            every_flush: true,
            ..Self::slow_flush(takes)
        }
    }

    pub fn stats(&self) -> DiskStats {
        self.stats.lock().unwrap().clone()
    }

    pub fn write<T>(&self, n: u64, write: impl FnOnce() -> T) -> T {
        let began = self.clock.now();
        let _flush_over = self.gate.read().unwrap();
        while let Some(wait) = (self.rate > 0).then(|| self.room_in(n)).flatten() {
            self.clock.sleep(wait.min(Duration::from_millis(20)));
        }
        let waited = self.clock.now() - began;
        if waited >= Duration::from_millis(1) {
            let mut s = self.stats.lock().unwrap();
            s.writes_waited += 1;
            s.write_wait += waited;
        }
        self.writing.fetch_add(1, Ordering::SeqCst);
        let done = write();
        self.writing.fetch_sub(1, Ordering::SeqCst);
        done
    }

    pub fn writing(&self) -> usize {
        self.writing.load(Ordering::SeqCst)
    }

    pub fn flush<T>(&self, extra: bool, flush: impl FnOnce() -> T) -> T {
        let extra = extra || self.every_flush;
        let began = self.clock.now();
        {
            let _writes_wait = (extra || self.rate > 0).then(|| self.gate.write().unwrap());
            let left = if self.rate > 0 {
                Duration::from_secs_f64(self.backlog().bytes / self.rate as f64)
            } else {
                Duration::ZERO
            };
            self.clock.sleep(
                left + if extra {
                    self.flush_takes
                } else {
                    Duration::ZERO
                },
            );
            self.backlog().bytes = 0.0;
        }
        let held = self.clock.now() - began;
        let done = flush();
        let took = self.clock.now() - began;
        let mut s = self.stats.lock().unwrap();
        s.flushes.push(took);
        s.holds.push(held);
        done
    }

    pub fn sync<T>(&self, sync: impl FnOnce() -> T) -> T {
        let left = if self.rate > 0 {
            Duration::from_secs_f64(self.backlog().bytes / self.rate as f64)
        } else {
            Duration::ZERO
        };
        let extra = if self.every_flush {
            self.flush_takes
        } else {
            Duration::ZERO
        };
        self.clock.sleep(left + extra);
        sync()
    }

    fn room_in(&self, n: u64) -> Option<Duration> {
        let mut b = self.backlog();
        let after = b.bytes + n as f64;
        if b.bytes == 0.0 || after <= self.cache as f64 {
            b.bytes = after;
            return None;
        }
        Some(Duration::from_secs_f64(
            (after - self.cache as f64) / self.rate as f64,
        ))
    }

    fn backlog(&self) -> MutexGuard<'_, Backlog> {
        let mut b = self.backlog.lock().unwrap();
        let now = self.clock.now();
        let gone = (now - b.at).as_secs_f64() * self.rate as f64;
        b.bytes = (b.bytes - gone).max(0.0);
        b.at = now;
        b
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn about(took: Duration, want: Duration) -> bool {
        took.abs_diff(want) < Duration::from_micros(1)
    }

    #[test]
    fn writes_wait_once_the_cache_is_full() {
        let clock = Clock::Manual(Arc::new(Mutex::new(Instant::now())));
        let ms = Duration::from_millis;
        let d = SlowDisk::with_clock(100 << 20, 10 << 20, ms(30), clock.clone());
        let writes = |mib: usize| {
            let t = clock.now();
            for _ in 0..mib {
                d.write(1 << 20, || ());
            }
            clock.now() - t
        };
        assert_eq!(writes(10), Duration::ZERO, "10 MiB fit in the cache");
        assert_eq!(d.stats().writes_waited, 0);
        let took = writes(10);
        assert!(about(took, ms(100)), "{took:?}");
        let s = d.stats();
        assert_eq!(s.writes_waited, 10);
        assert!(about(s.write_wait, ms(100)), "{:?}", s.write_wait);
        clock.sleep(ms(50));
        assert_eq!(writes(5), Duration::ZERO);
        let took = writes(1);
        assert!(about(took, ms(10)), "{took:?}");
        d.flush(true, || ());
        d.flush(true, || ());
        d.flush(false, || ());
        let f = d.stats().flushes;
        assert!(about(f[0], ms(130)), "{f:?}");
        assert!(about(f[1], ms(30)) && f[2] == Duration::ZERO, "{f:?}");
    }

    #[test]
    fn the_real_flush_does_not_hold_the_writes() {
        let clock = Clock::Manual(Arc::new(Mutex::new(Instant::now())));
        let ms = Duration::from_millis;
        let d = SlowDisk::with_clock(100 << 20, 256 << 20, Duration::ZERO, clock.clone());
        d.write(50 << 20, || ());
        let writes_go = d.flush(true, || {
            clock.sleep(ms(2000));
            d.gate.try_read().is_ok()
        });
        assert!(writes_go, "the writes waited for the real flush");
        let s = d.stats();
        assert!(about(s.flushes[0], ms(2500)), "{:?}", s.flushes);
        assert!(about(s.holds[0], ms(500)), "{:?}", s.holds);
    }

    #[test]
    fn syncing_another_file_waits_for_the_disk_without_holding_writes() {
        let clock = Clock::Manual(Arc::new(Mutex::new(Instant::now())));
        let ms = Duration::from_millis;
        let d = SlowDisk::with_clock(100 << 20, 256 << 20, ms(30), clock.clone());
        d.write(50 << 20, || ());
        let t = clock.now();
        let writes_go = d.sync(|| {
            d.write(20 << 20, || ());
            d.gate.try_read().is_ok()
        });
        assert!(writes_go, "another file's sync held the part file's writes");
        assert!(about(clock.now() - t, ms(500)));
        assert!(d.stats().flushes.is_empty());
        d.flush(true, || ());
        assert!(about(d.stats().holds[0], ms(230)), "{:?}", d.stats().holds);
    }
}
