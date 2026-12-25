
use std::sync::Mutex;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::Duration;

use tokio::sync::Notify;
use tokio::time::Instant;

#[derive(Debug)]
pub struct Limiter {
    rate: AtomicU64,
    bucket: Mutex<Bucket>,
    taken: AtomicU64,
    changed: Notify,
}

#[derive(Debug)]
struct Bucket {
    tokens: f64,
    last: Instant,
    earned: f64,
    era: u64,
}

impl Bucket {
    fn refill(&mut self, rate: u64, now: Instant) {
        let earned = now.saturating_duration_since(self.last).as_secs_f64() * rate as f64;
        self.last = now;
        if rate > 0 {
            self.earned += earned;
            self.tokens = (self.tokens + earned).min(rate as f64 * BURST_SECS);
        }
    }
}

#[derive(Debug)]
struct Mark {
    at: f64,
    era: u64,
}

const BURST_SECS: f64 = 1.0;

impl Limiter {
    pub fn new(rate: Option<u64>) -> Self {
        Limiter {
            rate: AtomicU64::new(rate.unwrap_or(0)),
            bucket: Mutex::new(Bucket {
                tokens: 0.0,
                last: Instant::now(),
                earned: 0.0,
                era: 0,
            }),
            taken: AtomicU64::new(0),
            changed: Notify::new(),
        }
    }

    pub fn taken(&self) -> u64 {
        self.taken.load(Ordering::Relaxed)
    }

    pub fn set(&self, rate: Option<u64>) {
        let rate = rate.unwrap_or(0);
        {
            let mut b = self.bucket.lock().unwrap();
            let old = self.rate.load(Ordering::Relaxed);
            if old == rate {
                return;
            }
            b.refill(old, Instant::now());
            if rate == 0 {
                b.tokens = 0.0;
                b.era += 1;
            }
            self.rate.store(rate, Ordering::Relaxed);
        }
        self.changed.notify_waiters();
    }

    pub fn get(&self) -> Option<u64> {
        Some(self.rate.load(Ordering::Relaxed)).filter(|r| *r > 0)
    }

    fn take(&self, n: u64) -> Option<Mark> {
        self.taken.fetch_add(n, Ordering::Relaxed);
        if self.rate.load(Ordering::Relaxed) == 0 {
            return None;
        }
        let mut b = self.bucket.lock().unwrap();
        let rate = self.rate.load(Ordering::Relaxed);
        if rate == 0 {
            return None;
        }
        b.refill(rate, Instant::now());
        b.tokens -= n as f64;
        (b.tokens < 0.0).then(|| Mark {
            at: b.earned - b.tokens,
            era: b.era,
        })
    }

    fn left(&self, mark: &Mark) -> Option<Duration> {
        let mut b = self.bucket.lock().unwrap();
        let rate = self.rate.load(Ordering::Relaxed);
        if rate == 0 || b.era != mark.era {
            return None;
        }
        b.refill(rate, Instant::now());
        let owed = mark.at - b.earned;
        (owed >= 1.0).then(|| Duration::from_secs_f64(owed / rate as f64))
    }

    pub fn refund(&self, n: u64) {
        let mut t = self.taken.load(Ordering::Relaxed);
        while let Err(now) = self.taken.compare_exchange_weak(
            t,
            t.saturating_sub(n),
            Ordering::Relaxed,
            Ordering::Relaxed,
        ) {
            t = now;
        }
        if self.rate.load(Ordering::Relaxed) > 0 {
            self.bucket.lock().unwrap().tokens += n as f64;
        }
    }

    pub async fn acquire(&self, n: u64) {
        let Some(mark) = self.take(n) else { return };
        loop {
            let mut changed = std::pin::pin!(self.changed.notified());
            changed.as_mut().enable();
            let Some(wait) = self.left(&mark) else { return };
            tokio::select! {
                () = tokio::time::sleep(wait) => {}
                () = changed => {}
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test(start_paused = true)]
    async fn limits_average_rate() {
        let l = Limiter::new(Some(400 * 1024));
        let t = Instant::now();
        for _ in 0..20 {
            l.acquire(10 * 1024).await;
        }
        let secs = t.elapsed().as_secs_f64();
        assert!((0.4..0.75).contains(&secs), "{secs:.2}s");
    }

    #[tokio::test(start_paused = true)]
    async fn unlimited_and_changeable() {
        let l = Limiter::new(None);
        let t = Instant::now();
        l.acquire(100 << 20).await;
        assert!(t.elapsed() < Duration::from_millis(20));
        l.set(Some(1024));
        assert_eq!(l.get(), Some(1024));
        l.set(None);
        assert_eq!(l.get(), None);
    }

    #[tokio::test]
    async fn counts_what_went_through() {
        let l = Limiter::new(None);
        l.acquire(1000).await;
        l.set(Some(1 << 30));
        l.acquire(500).await;
        l.refund(200);
        assert_eq!(l.taken(), 1300, "limited or not, less what was given back");
    }

    #[tokio::test(start_paused = true)]
    async fn a_new_limit_applies_to_a_wait_already_started() {
        use std::future::Future;
        use std::task::{Context, Poll, Waker};
        for new_rate in [None, Some(1024 * 1024)] {
            let limiter = Limiter::new(Some(1024));
            let mut pending = Box::pin(limiter.acquire(64 * 1024));
            let mut cx = Context::from_waker(Waker::noop());
            assert!(pending.as_mut().poll(&mut cx).is_pending());
            limiter.set(new_rate);
            assert_eq!(limiter.get(), new_rate);
            tokio::time::advance(Duration::from_secs(1)).await;
            assert!(
                matches!(pending.as_mut().poll(&mut cx), Poll::Ready(())),
                "still waiting after the limit went to {new_rate:?}"
            );
        }
    }

    fn ms_since(t: Instant) -> u128 {
        t.elapsed().as_millis()
    }

    #[tokio::test(start_paused = true)]
    async fn waits_count_what_is_left_at_the_new_rate() {
        let l = Limiter::new(Some(1024));
        let t = Instant::now();
        let l = &l;
        let wait = |n| async move {
            l.acquire(n).await;
            ms_since(t)
        };
        let (a, b, ()) = tokio::join!(wait(1024), wait(1024), async {
            tokio::time::sleep(Duration::from_millis(500)).await;
            l.set(Some(2048));
        });
        assert!((750..760).contains(&a), "{a} ms");
        assert!((1250..1260).contains(&b), "{b} ms");
        let t = Instant::now();
        let (a, ()) = tokio::join!(
            async {
                l.acquire(2048).await;
                ms_since(t)
            },
            async {
                tokio::time::sleep(Duration::from_millis(500)).await;
                l.set(Some(1024));
            }
        );
        assert!((1500..1510).contains(&a), "{a} ms");
    }

    #[tokio::test(start_paused = true)]
    async fn removing_the_limit_forgives_the_debt() {
        use std::future::Future;
        use std::task::{Context, Waker};
        let l = Limiter::new(Some(1024));
        let mut owed = Box::pin(l.acquire(64 * 1024));
        let mut cx = Context::from_waker(Waker::noop());
        assert!(owed.as_mut().poll(&mut cx).is_pending());
        l.set(None);
        l.set(Some(1024));
        assert!(owed.as_mut().poll(&mut cx).is_ready());
        let t = Instant::now();
        l.acquire(1024).await;
        assert!((1000..1010).contains(&ms_since(t)), "{} ms", ms_since(t));
    }

    #[tokio::test(start_paused = true)]
    async fn the_same_limit_again_changes_nothing() {
        let l = Limiter::new(Some(1024));
        let t = Instant::now();
        tokio::join!(l.acquire(2048), async {
            for _ in 0..10 {
                tokio::time::sleep(Duration::from_millis(100)).await;
                l.set(Some(1024));
            }
        });
        assert!((2000..2010).contains(&ms_since(t)), "{} ms", ms_since(t));
    }
}
