//! How many connections a running download keeps open (#2687): the number it started with, and
//! the one the user picks while it runs ([`crate::download::Download::set_connections`]). Which
//! connections close when it goes down (the highest numbers: connection 1, the first answer,
//! always stays), and which numbers the new ones take when it goes up (the lowest free ones, so
//! the progress window's table keeps its rows).
//!
//! A connection closes only between two pieces of its work, or after writing what it received:
//! nothing it got is dropped, and the rest of its part goes back to the others.

use std::collections::BTreeSet;
use std::sync::Mutex;
use std::sync::atomic::{AtomicU32, Ordering};

use crate::planner::WorkerId;

/// A download's wanted number of connections and the connections it has open.
#[derive(Default)]
pub struct Wanted {
    /// 0: not set yet (the download's options decide when its connections start).
    want: AtomicU32,
    open: Mutex<Open>,
    changed: tokio::sync::Notify,
}

#[derive(Default)]
struct Open {
    /// Every connection whose task runs, closing or not: a number is taken again only once its
    /// task has ended.
    ids: BTreeSet<WorkerId>,
    /// Those told to close: they finish what they hold and end.
    closing: BTreeSet<WorkerId>,
}

impl Open {
    fn staying(&self) -> impl DoubleEndedIterator<Item = &WorkerId> {
        self.ids.iter().filter(|id| !self.closing.contains(id))
    }

    /// Whether `id` is one of the connections over `want`: the highest-numbered staying ones.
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
    /// The number wanted now; None until set.
    pub fn get(&self) -> Option<u32> {
        match self.want.load(Ordering::Relaxed) {
            0 => None,
            n => Some(n),
        }
    }

    /// The number its connections start with, unless one was set already.
    pub fn start(&self, n: u32) {
        let _ = self
            .want
            .compare_exchange(0, n.max(1), Ordering::Relaxed, Ordering::Relaxed);
    }

    /// Set the number (at least 1); whether it changed. The connections' supervisor is woken.
    pub fn set(&self, n: u32) -> bool {
        let n = n.max(1);
        let was = self.want.swap(n, Ordering::Relaxed);
        if was != n {
            self.changed.notify_one();
        }
        was != n
    }

    /// Wait for the next change of the number (one set before this is waited for keeps).
    pub async fn changed(&self) {
        self.changed.notified().await;
    }

    /// Connection `id`'s task started.
    pub fn opened(&self, id: WorkerId) {
        self.open.lock().unwrap().ids.insert(id);
    }

    /// Connection `id`'s task ended: its number is free again.
    pub fn ended(&self, id: WorkerId) {
        let mut o = self.open.lock().unwrap();
        o.ids.remove(&id);
        o.closing.remove(&id);
    }

    /// The connections open and not closing.
    pub fn staying(&self) -> usize {
        self.open.lock().unwrap().staying().count()
    }

    /// The lowest number from `from` on that no running connection has.
    pub fn free_id(&self, from: WorkerId) -> WorkerId {
        let o = self.open.lock().unwrap();
        (from..).find(|id| !o.ids.contains(id)).unwrap_or(from)
    }

    /// Whether connection `id` should close (more are open than wanted, and it is one of the
    /// highest numbers): it stops receiving, writes what it holds, then [`Wanted::close`]s.
    pub fn over(&self, id: WorkerId) -> bool {
        let want = self.want.load(Ordering::Relaxed);
        self.open.lock().unwrap().over(id, want)
    }

    /// Connection `id`, between two pieces of work: true when it is to close now (marked
    /// closing, so the others count it gone and no second one closes in its place).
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
        // Each closes once; connection 1 (the first answer's) and 2 stay.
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
        // Raised to 6 before the closing ones ended: the new ones take numbers no task has.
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
        // 8 open, 2 already closing (lowered to 6 before): lowered to 4, two more close.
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
