
use std::collections::HashMap;
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::{Arc, LazyLock, Mutex};
use std::time::{Duration, Instant};
use tokio::sync::Notify;

pub const DECAY: Duration = Duration::from_secs(10 * 60);
const NEEDED: u32 = 2;

#[derive(Debug, Default)]
pub struct HostLimits {
    hosts: Mutex<HashMap<String, Learned>>,
}

#[derive(Debug, Clone, Copy)]
struct Learned {
    cap: u32,
    seen: u32,
    at: Instant,
    most: u32,
}

impl Learned {
    fn fresh() -> Self {
        Learned {
            cap: 0,
            seen: 0,
            at: Instant::now(),
            most: 0,
        }
    }
}

impl HostLimits {
    pub fn cap(&self, host: &str) -> Option<u32> {
        let mut hosts = self.hosts.lock().unwrap();
        match hosts.get(host) {
            Some(l) if l.at.elapsed() >= DECAY => {
                hosts.remove(host);
                None
            }
            Some(l) if l.seen >= NEEDED => Some(l.cap),
            _ => None,
        }
    }

    pub fn refused(&self, host: &str, working: u32) -> Option<u32> {
        let mut hosts = self.hosts.lock().unwrap();
        let l = hosts.entry(host.to_owned()).or_insert_with(Learned::fresh);
        if l.at.elapsed() >= DECAY {
            *l = Learned::fresh();
        }
        l.cap = l.cap.max(working.max(1)).max(l.most);
        l.seen += 1;
        l.at = Instant::now();
        (l.seen >= NEEDED).then_some(l.cap)
    }

    pub fn working(&self, host: &str, working: u32) {
        let mut hosts = self.hosts.lock().unwrap();
        let l = hosts.entry(host.to_owned()).or_insert_with(Learned::fresh);
        if l.at.elapsed() >= DECAY {
            *l = Learned::fresh();
        }
        if working > l.most {
            l.most = working;
            l.at = Instant::now();
        }
        l.cap = l.cap.max(working);
    }

    pub fn learned(&self) -> Vec<(String, u32)> {
        let hosts = self.hosts.lock().unwrap();
        let mut v: Vec<(String, u32)> = hosts
            .iter()
            .filter(|(_, l)| l.seen >= NEEDED && l.at.elapsed() < DECAY)
            .map(|(h, l)| (h.clone(), l.cap))
            .collect();
        v.sort();
        v
    }
}

static OWN: LazyLock<Mutex<HashMap<String, Arc<Own>>>> = LazyLock::new(Default::default);

#[derive(Debug, Default)]
struct Own {
    open: AtomicU32,
    ended: Notify,
}

fn own(server: &str) -> Arc<Own> {
    OWN.lock()
        .unwrap()
        .entry(server.to_owned())
        .or_default()
        .clone()
}

pub(crate) fn server_of(url: &url::Url) -> String {
    format!(
        "{}:{}",
        url.host_str().unwrap_or(""),
        url.port_or_known_default().unwrap_or(0)
    )
}

#[derive(Debug)]
pub(crate) struct OwnConnection(Arc<Own>);

impl OwnConnection {
    pub(crate) fn open(server: &str) -> Self {
        let o = own(server);
        o.open.fetch_add(1, Ordering::SeqCst);
        OwnConnection(o)
    }
}

impl Drop for OwnConnection {
    fn drop(&mut self) {
        self.0.open.fetch_sub(1, Ordering::SeqCst);
        self.0.ended.notify_one();
    }
}

pub(crate) fn own_open(server: &str) -> u32 {
    OWN.lock()
        .unwrap()
        .get(server)
        .map_or(0, |o| o.open.load(Ordering::SeqCst))
}

pub(crate) async fn own_connection_ends(server: &str, most: Duration) -> bool {
    let o = own(server);
    tokio::time::timeout(most, o.ended.notified()).await.is_ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn refusals_teach_the_most_that_worked() {
        let h = HostLimits::default();
        assert_eq!(h.refused("x.org", 1), None, "one refusal can be a hiccup");
        assert_eq!(h.cap("x.org"), None);
        assert_eq!(h.refused("x.org", 2), Some(2));
        assert_eq!(h.refused("x.org", 1), Some(2));
        assert_eq!(h.cap("x.org"), Some(2));
        h.working("x.org", 3);
        h.working("x.org", 1);
        assert_eq!(h.cap("x.org"), Some(3));
        h.working("y.org", 5);
        assert_eq!(h.cap("y.org"), None, "nothing refused there: no cap");
        assert_eq!(h.cap("other.org"), None);
        assert_eq!(h.learned(), vec![("x.org".to_owned(), 3)]);
    }

    #[test]
    fn two_seen_receiving_before_the_first_refusal_stay_the_floor() {
        let h = HostLimits::default();
        h.working("x.org", 1);
        h.working("x.org", 2);
        assert_eq!(h.cap("x.org"), None, "nothing refused yet: no cap");
        assert_eq!(h.learned(), vec![]);
        assert_eq!(h.refused("x.org", 1), None);
        assert_eq!(h.refused("x.org", 1), Some(2));
        assert_eq!(h.cap("x.org"), Some(2));
        h.working("y.org", 1);
        h.refused("y.org", 1);
        assert_eq!(h.refused("y.org", 1), Some(1));
    }
}
