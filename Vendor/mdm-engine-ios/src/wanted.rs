
use std::collections::BTreeSet;
use std::sync::Mutex;
use std::sync::atomic::{AtomicU32, Ordering};

use crate::planner::WorkerId;

#[derive(Default)]
pub struct Wanted {
    want: AtomicU32,
    open: Mutex<Open>,
    changed: tokio::sync::Notify,
}

#[derive(Default)]
struct Open {
    ids: BTreeSet<WorkerId>,
    closing: BTreeSet<WorkerId>,
}

impl Open {
    fn staying(&self) -> impl DoubleEndedIterator<Item = &WorkerId> {
        self.ids.iter().filter(|id| !self.closing.contains(id))
    }

    fn over(&self, id: WorkerId, want: u32) -> bool {
        if want == 0 || self.closing.contains(&id) {
            return false;
        }
        let staying = self.staying().count();
        let excess = staying.saturating_sub(want as usize);
        self.staying().rev().take(excess).any(|i| *i == id)
    }
}

impl Wanted {
    pub fn get(&self) -> Option<u32> {
        match self.want.load(Ordering::Relaxed) {
            0 => None,
            n => Some(n),
        }
    }

    pub fn start(&self, n: u32) {
        let _ = self
            .want
            .compare_exchange(0, n.max(1), Ordering::Relaxed, Ordering::Relaxed);
    }

    pub fn set(&self, n: u32) -> bool {
        let n = n.max(1);
        let was = self.want.swap(n, Ordering::Relaxed);
        if was != n {
            self.changed.notify_one();
        }
        was != n
    }

    pub async fn changed(&self) {
        self.changed.notified().await;
    }

    pub fn opened(&self, id: WorkerId) {
        self.open.lock().unwrap().ids.insert(id);
    }

    pub fn ended(&self, id: WorkerId) {
        let mut o = self.open.lock().unwrap();
        o.ids.remove(&id);
        o.closing.remove(&id);
    }

    pub fn staying(&self) -> usize {
        self.open.lock().unwrap().staying().count()
    }

    pub fn free_id(&self, from: WorkerId) -> WorkerId {
        let o = self.open.lock().unwrap();
        (from..).find(|id| !o.ids.contains(id)).unwrap_or(from)
    }

    pub fn over(&self, id: WorkerId) -> bool {
        let want = self.want.load(Ordering::Relaxed);
        self.open.lock().unwrap().over(id, want)
    }

    pub fn close(&self, id: WorkerId) -> bool {
        let want = self.want.load(Ordering::Relaxed);
        let mut o = self.open.lock().unwrap();
        if o.over(id, want) {
            o.closing.insert(id);
            true
        } else {
            false
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn with(open: u32, want: u32) -> Wanted {
        let w = Wanted::default();
        w.start(want);
        for id in 0..open {
            w.opened(id);
        }
        w
    }

    #[test]
    fn lowering_closes_the_highest_numbers_once_each() {
        let w = with(8, 8);
        assert!(
            !(0..8).any(|id| w.over(id)),
            "as many as wanted: none closes"
        );
        assert!(w.set(2));
        assert!(!w.set(2), "the same number again is no change");
        let over: Vec<WorkerId> = (0..8).filter(|id| w.over(*id)).collect();
        assert_eq!(over, [2, 3, 4, 5, 6, 7]);
        let closed: Vec<WorkerId> = (0..8).rev().filter(|id| w.close(*id)).collect();
        assert_eq!(closed, [7, 6, 5, 4, 3, 2]);
        assert!(!(0..8).any(|id| w.close(id)), "none twice, none more");
        assert_eq!(w.staying(), 2);
    }

    #[test]
    fn a_closing_number_is_taken_again_only_once_its_task_ended() {
        let w = with(8, 8);
        w.set(2);
        for id in 2..8 {
            assert!(w.close(id));
        }
        w.set(6);
        assert_eq!(w.free_id(1), 8);
        for id in 2..8 {
            w.ended(id);
        }
        assert_eq!(w.free_id(1), 2, "the lowest free number again");
        w.opened(2);
        assert_eq!(w.free_id(1), 3);
        assert_eq!(w.staying(), 3);
    }

    #[test]
    fn closing_counts_only_the_staying_connections() {
        let w = with(8, 6);
        assert!(w.close(7) && w.close(6));
        w.set(4);
        let over: Vec<WorkerId> = (0..8).filter(|id| w.over(*id)).collect();
        assert_eq!(over, [4, 5]);
    }

    #[test]
    fn a_number_set_before_the_start_is_kept() {
        let w = Wanted::default();
        assert_eq!(w.get(), None);
        w.set(3);
        w.start(8);
        assert_eq!(w.get(), Some(3));
        let fresh = Wanted::default();
        fresh.start(8);
        assert_eq!(fresh.get(), Some(8));
        assert!(fresh.set(0), "at least one");
        assert_eq!(fresh.get(), Some(1));
    }
}
