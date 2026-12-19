//! Dynamic segmentation planner — pure logic, no I/O.
//!
//! Implements IDM's documented rule (notes/ENGINE.md §1). When a connection is free it:
//! 1. takes an unassigned, unfinished segment (e.g. after a resume or a failed worker);
//! 2. else takes over the segment right after the one it just finished, if that segment's
//!    connection has not started receiving yet and has waited at least `preempt_after` (ours:
//!    a request still on its way would be sent twice) — that connection is preempted;
//! 3. else splits the largest remaining segment in half and takes the upper half,
//!    unless each half would be smaller than `min_split`.
//!
//! A fresh download is first [`spread`](Planner::spread) over its first connections in equal
//! segments, so their first requests ask for no more than they will keep.
//!
//! Workers must [`claim`](Planner::claim) bytes before writing them and
//! [`commit`](Planner::commit) after. Splits are measured from the claimed position, so a
//! split can never cut into bytes that are being written.

use serde::{Deserialize, Serialize};

pub type WorkerId = u32;

/// Split points are rounded down to this boundary when possible.
const ALIGN: u64 = 4096;

/// In sequential order (Preview), how much a connection fetches before the next free one takes
/// what follows: at least this much, or `SEQ_SECS` of its own speed (up to `SEQ_CHUNK_MAX`).
const SEQ_CHUNK: u64 = 4 << 20;
/// A connection in sequential order asks the server again about this often (each chunk is a new
/// request): a fast one fetches a longer chunk, not a new request several times a second.
const SEQ_SECS: f64 = 4.0;
/// The longest chunk, so the connections stay near the start of the file.
const SEQ_CHUNK_MAX: u64 = 64 << 20;

/// One contiguous part of the file. Positions are byte offsets; ranges are half-open.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Segment {
    /// Where the segment began (a start marker on the progress bar).
    pub start: u64,
    /// `[start, cursor)` is written to disk.
    pub cursor: u64,
    /// `[cursor, reserved)` is claimed by the worker and being written.
    pub reserved: u64,
    /// Exclusive end; moves down when the segment is split.
    pub end: u64,
    pub worker: Option<WorkerId>,
    /// The worker has received data for this assignment (it can no longer be preempted).
    pub receiving: bool,
    /// When the current worker got it.
    pub given_at: Option<std::time::Instant>,
    /// When its worker last claimed bytes (or got it): its connection's last byte.
    pub heard_at: Option<std::time::Instant>,
    /// Since when its worker has been waiting for bytes: its last claim, or its return from
    /// waiting for the disk (`Planner::disk_wait`); `None` while it waits for the disk. How long
    /// its connection has been silent (`quiet`): a connection that stands still for the disk
    /// isn't reading its socket, so that time is the disk's, not its path's.
    pub listening_since: Option<std::time::Instant>,
    /// The longest silence between two claims of this assignment, waits for the disk left out:
    /// what is normal for its pace.
    pub longest_gap: std::time::Duration,
    /// When this assignment's first bytes were claimed, and how many it has claimed since:
    /// its connection's speed.
    pub since: Option<std::time::Instant>,
    pub got: u64,
    /// Where the current worker began in it (its speed: what it fetched since `given_at`).
    pub given_from: u64,
}

impl Segment {
    fn unclaimed(&self) -> u64 {
        self.end - self.reserved
    }
}

/// The persisted form of a segment (resume state).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct SavedSegment {
    pub start: u64,
    pub cursor: u64,
    pub end: u64,
}

/// Bytes `[from, to)` for a worker to fetch. `to` may later shrink (see [`Planner::claim`]).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Assignment {
    pub from: u64,
    pub to: u64,
    /// Bytes of this segment directly before `from` that are already on disk (resumed or
    /// taken-over segments; 0 for a fresh split). The worker re-fetches a few of them to check
    /// the file did not change (IDM's resume overlap check).
    pub written: u64,
    /// A worker whose not-yet-receiving segment was taken over; its next claim is `Lost`.
    pub preempted: Option<WorkerId>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Claim {
    /// Write this many bytes (possibly fewer than asked: the segment was split).
    Granted(u64),
    /// The worker no longer owns a segment at that position; it should ask for a new one.
    Lost,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct InvalidState;

/// A connection is stalled once it has been silent this many times its longest pause so far
/// (at least `stall_after`): a slow but steady one is never taken for stalled.
const STALL_GAPS: u32 = 4;

#[derive(Clone, Debug)]
pub struct Planner {
    size: u64,
    min_split: u64,
    /// How long a connection may wait for its first byte before a free one takes its segment.
    preempt_after: std::time::Duration,
    /// The shortest silence that makes a connection stalled (`stalled`); never by default.
    stall_after: std::time::Duration,
    /// When any connection last claimed bytes.
    last_claim: Option<std::time::Instant>,
    /// When a connection last reconnected because it had stalled (`stalled`).
    reconnected_at: Option<std::time::Instant>,
    /// The speed one connection of this download keeps, bytes/s: a running average of the
    /// assignments finished so far. What a piece that hasn't shown its own speed is judged by.
    pace: Option<f64>,
    /// Download from the start onward (Preview): a free connection takes the next `SEQ_CHUNK`
    /// after the first segment that has room, not the upper half of the largest.
    sequential: bool,
    /// Sorted by `start`, contiguous, covering `[0, size)`.
    segs: Vec<Segment>,
}

/// An assignment shows its connection's speed once it has received this much over this long.
const SHOWN: u64 = 64 * 1024;
const SHOWN_IN: std::time::Duration = std::time::Duration::from_millis(250);

impl Planner {
    /// A fresh download of `size` bytes. `min_split` (≥ 1) is the smallest half a split may leave.
    pub fn new(size: u64, min_split: u64) -> Self {
        let segs = if size == 0 {
            Vec::new()
        } else {
            vec![fresh(0, size, None)]
        };
        Planner {
            size,
            min_split: min_split.max(1),
            preempt_after: std::time::Duration::ZERO,
            stall_after: std::time::Duration::MAX,
            last_claim: None,
            reconnected_at: None,
            pace: None,
            sequential: false,
            segs,
        }
    }

    /// A connection silent this long (and much longer than its usual pauses) while others
    /// receive is stalled: its work is taken over at the end (`take_stalled`), and it reconnects.
    pub fn set_stall_after(&mut self, d: std::time::Duration) {
        self.stall_after = d;
    }

    /// Fetch the file from its start onward, so it can be played while it downloads. Turned on
    /// mid-download, the connections far from the first missing byte stop where they are (their
    /// rest left unassigned) and, free, take the chunks at the start: the head fills first.
    pub fn set_sequential(&mut self, on: bool) {
        self.sequential = on;
        if !on {
            return;
        }
        let chunk = SEQ_CHUNK.max(self.min_split);
        let Some(front) = self
            .segs
            .iter()
            .find(|s| s.unclaimed() > 0)
            .map(|s| s.reserved)
        else {
            return;
        };
        // Room at the front for every connection's chunk; the ones past it move there.
        let window = front + self.active_workers() as u64 * chunk;
        let mut i = 0;
        while i < self.segs.len() {
            let s = self.segs[i];
            // Cut at the next block past what is claimed: the bytes on their way are kept.
            let cut = (s.reserved / ALIGN + 1) * ALIGN;
            if s.worker.is_some() && s.reserved > window && cut < s.end {
                self.segs[i].end = cut;
                self.segs.insert(i + 1, fresh(cut, s.end, None));
                i += 1;
            }
            i += 1;
        }
    }

    /// A pending connection is only taken over after waiting this long (about two of the
    /// server's first-byte times): sooner, its request is usually already on its way.
    pub fn set_preempt_after(&mut self, d: std::time::Duration) {
        self.preempt_after = d;
    }

    /// Restore saved progress. Fails if the saved segments don't tile `[0, size)` exactly.
    pub fn resume(size: u64, min_split: u64, saved: &[SavedSegment]) -> Result<Self, InvalidState> {
        let mut expect = 0;
        for s in saved {
            if s.start != expect || s.cursor < s.start || s.cursor > s.end || s.end <= s.start {
                return Err(InvalidState);
            }
            expect = s.end;
        }
        if expect != size {
            return Err(InvalidState);
        }
        let segs = saved
            .iter()
            .map(|s| Segment {
                start: s.start,
                cursor: s.cursor,
                reserved: s.cursor,
                end: s.end,
                worker: None,
                receiving: false,
                given_at: None,
                heard_at: None,
                listening_since: None,
                longest_gap: std::time::Duration::ZERO,
                since: None,
                got: 0,
                given_from: s.cursor,
            })
            .collect();
        Ok(Planner {
            size,
            min_split: min_split.max(1),
            preempt_after: std::time::Duration::ZERO,
            stall_after: std::time::Duration::MAX,
            last_claim: None,
            reconnected_at: None,
            pace: None,
            sequential: false,
            segs,
        })
    }

    pub fn save(&self) -> Vec<SavedSegment> {
        self.segs
            .iter()
            .map(|s| SavedSegment {
                start: s.start,
                cursor: s.cursor,
                end: s.end,
            })
            .collect()
    }

    pub fn size(&self) -> u64 {
        self.size
    }

    pub fn segments(&self) -> &[Segment] {
        &self.segs
    }

    /// Bytes written to disk.
    pub fn downloaded(&self) -> u64 {
        self.segs.iter().map(|s| s.cursor - s.start).sum()
    }

    pub fn is_complete(&self) -> bool {
        self.segs.iter().all(|s| s.cursor == s.end)
    }

    pub fn active_workers(&self) -> usize {
        self.segs.iter().filter(|s| s.worker.is_some()).count()
    }

    /// Workers that have received data for their current segment (not just connecting).
    pub fn receiving_workers(&self) -> usize {
        self.segs
            .iter()
            .filter(|s| s.worker.is_some() && s.receiving)
            .count()
    }

    /// Next work for free worker `w`. `after` is the end of the segment it just finished, if any.
    /// `None` means there is nothing worth splitting: the worker should stop.
    pub fn assign(&mut self, w: WorkerId, after: Option<u64>) -> Option<Assignment> {
        self.release(w);

        // Sequential (Preview): whichever begins nearer the start, an unassigned segment or what
        // follows the owner's chunk (`seq_chunk`) in the first segment with room for two; near
        // the end, where neither is left, the usual rules finish the file.
        if self.sequential {
            let base = SEQ_CHUNK.max(self.min_split);
            let open = self
                .segs
                .iter()
                .position(|s| s.worker.is_none() && s.unclaimed() > 0);
            // Where no owner's whole chunk leaves room, the first with room for two short ones
            // is halved: the order holds to the end of the file.
            let owned = |s: &&Segment| s.worker.is_some();
            let split = (self.segs.iter().enumerate())
                .filter(|(_, s)| owned(s))
                .find_map(|(i, s)| {
                    let chunk = seq_chunk(s, base);
                    (s.unclaimed() >= chunk + base).then_some((i, s.reserved + chunk))
                })
                .or_else(|| {
                    (self.segs.iter().enumerate())
                        .filter(|(_, s)| owned(s) && s.unclaimed() >= 2 * base)
                        .map(|(i, s)| (i, s.reserved + s.unclaimed() / 2 / ALIGN * ALIGN))
                        .next()
                });
            match (open, split) {
                (Some(o), Some((sp, mid))) if self.segs[o].cursor > mid => {
                    return Some(self.split_at(sp, mid, w));
                }
                (Some(o), _) => return Some(self.give(o, w, None)),
                (None, Some((sp, mid))) => return Some(self.split_at(sp, mid, w)),
                (None, None) => {}
            }
        }

        // 1. An unassigned, unfinished segment — prefer the one continuing where `w` stopped.
        let open = |s: &Segment| s.worker.is_none() && s.unclaimed() > 0;
        let pick = self
            .segs
            .iter()
            .position(|s| open(s) && Some(s.start) == after)
            .or_else(|| self.segs.iter().position(open));
        if let Some(i) = pick {
            return Some(self.give(i, w, None));
        }

        // 2. IDM's reassign rule: the next segment's connection hasn't started receiving.
        if let Some(a) = after
            && let Some(i) = self.segs.iter().position(|s| {
                s.start == a
                    && s.worker.is_some()
                    && !s.receiving
                    && s.unclaimed() > 0
                    && s.given_at.is_none_or(|t| t.elapsed() >= self.preempt_after)
            })
        {
            let pre = self.segs[i].worker;
            return Some(self.give(i, w, pre));
        }

        // 3. Split the largest remaining segment in half, unless its connection will be done
        //    with it before a new request could help.
        let now = std::time::Instant::now();
        let (i, seg) = self
            .segs
            .iter()
            .enumerate()
            .filter(|(_, s)| self.worth_splitting(s, now))
            .max_by_key(|(i, s)| (s.unclaimed(), std::cmp::Reverse(*i)))?;
        let half = seg.unclaimed() / 2;
        if half < self.min_split {
            return None;
        }
        let mut mid = seg.reserved + half;
        let aligned = mid - mid % ALIGN;
        if aligned >= seg.reserved + self.min_split {
            mid = aligned;
        }
        Some(self.split_at(i, mid, w))
    }

    /// Segment `i` ends at `mid`; `w` takes the rest.
    fn split_at(&mut self, i: usize, mid: u64, w: WorkerId) -> Assignment {
        let end = self.segs[i].end;
        self.segs[i].end = mid;
        self.segs.insert(i + 1, fresh(mid, end, Some(w)));
        Assignment {
            from: mid,
            to: end,
            written: 0,
            preempted: None,
        }
    }

    /// Whether splitting `s` can make it end sooner: its connection, at the speed it has shown,
    /// still needs at least two grace periods of a pending request (about four first-byte
    /// times) for it. The second half starts a first-byte time late, so a piece its connection
    /// finishes sooner ends no earlier split, and costs a request (whose answer the old one
    /// then drops: a proxy may have fetched it ahead). At the end of a download these splits
    /// went on down to `min_split`: dozens of requests in its last second. A connection that
    /// hasn't shown a speed yet (too little, too soon) is split as before.
    fn worth_splitting(&self, s: &Segment, now: std::time::Instant) -> bool {
        // Its own speed, else what the connections of this download have kept (a piece split
        // off a moment ago hasn't shown one yet: such pieces were split again and again).
        let Some(speed) = shown_speed(s, now).or(self.pace).filter(|v| *v > 0.0) else {
            return true;
        };
        let left = std::time::Duration::from_secs_f64(s.unclaimed() as f64 / speed);
        left >= self.preempt_after * 2
    }

    /// Share what nobody has claimed yet among `n` connections, before they ask for theirs: a
    /// fresh download (one segment, its probe at work) or a resumed one (its saved parts,
    /// perhaps on more connections than it was stopped with). Splitting the largest segment in
    /// half as each connection connects leaves every early request asking for far more than its
    /// connection keeps (the second asks for half the file, the third a quarter, …: 2.5× the
    /// file for 32 connections; a resume from 8 to 32 connections asked for 2× what was left),
    /// and a proxy or CDN fetches what is asked from the origin.
    ///
    /// Each open part gets pieces in proportion to what is left of it, so that the pieces come
    /// out about equal: the next piece goes to the part whose pieces would still be the largest
    /// with one more, as long as they stay at least `min_split`. A part keeps its start, what is
    /// on disk, its worker (the probe) and what that has claimed, and its first piece. Does
    /// nothing once more than one connection is at work, or when there are already as many open
    /// parts as connections (each takes one as it is).
    pub fn spread(&mut self, n: u32) {
        if self.segs.iter().filter(|s| s.worker.is_some()).count() > 1 {
            return;
        }
        let mut pieces: Vec<u64> = self
            .segs
            .iter()
            .map(|s| u64::from(s.unclaimed() > 0))
            .collect();
        let mut given: u64 = pieces.iter().sum();
        if given >= u64::from(n) {
            return;
        }
        while given < u64::from(n) {
            let next = self
                .segs
                .iter()
                .zip(&pieces)
                .enumerate()
                .filter(|(_, (_, k))| **k > 0)
                .map(|(i, (s, k))| (i, s.unclaimed() / (k + 1)))
                .max_by_key(|&(i, piece)| (piece, std::cmp::Reverse(i)));
            match next {
                Some((i, piece)) if piece >= self.min_split => pieces[i] += 1,
                _ => break,
            }
            given += 1;
        }
        let mut segs = Vec::with_capacity(given as usize);
        for (s, &k) in self.segs.iter().zip(&pieces) {
            let cuts = cuts(s.reserved, s.end, k);
            let Some(&first_end) = cuts.first() else {
                segs.push(*s);
                continue;
            };
            segs.push(Segment {
                end: first_end,
                ..*s
            });
            for (j, &start) in cuts.iter().enumerate() {
                let end = cuts.get(j + 1).copied().unwrap_or(s.end);
                segs.push(fresh(start, end, None));
            }
        }
        self.segs = segs;
    }

    /// The current end of worker `w`'s segment (it moves down when the segment is split).
    pub fn end_of(&self, w: WorkerId) -> Option<u64> {
        self.segs
            .iter()
            .find(|s| s.worker == Some(w))
            .map(|s| s.end)
    }

    /// How many bytes worker `w` may still fetch from `at` before its segment ends (the end
    /// moves down when the segment is split). `None`: `w` no longer owns a segment.
    pub fn room(&self, w: WorkerId, at: u64) -> Option<u64> {
        let s = self.segs.iter().find(|s| s.worker == Some(w))?;
        Some(s.end.saturating_sub(at))
    }

    /// Worker `w` wants to write `len` bytes at `pos` (its next unwritten position).
    pub fn claim(&mut self, w: WorkerId, pos: u64, len: u64) -> Claim {
        let Some(s) = self.segs.iter_mut().find(|s| s.worker == Some(w)) else {
            return Claim::Lost;
        };
        if pos != s.reserved {
            return Claim::Lost;
        }
        let n = len.min(s.unclaimed());
        s.reserved += n;
        if n > 0 {
            let now = std::time::Instant::now();
            // Pauses between bytes, not the wait for the first one nor one for the disk.
            if s.receiving
                && let Some(listening) = s.listening_since
            {
                s.longest_gap = s.longest_gap.max(now - listening);
            }
            s.since.get_or_insert(now);
            s.got += n;
            s.heard_at = Some(now);
            s.listening_since = Some(now);
            s.receiving = true;
            self.last_claim = Some(now);
        }
        Claim::Granted(n)
    }

    /// Whether worker `w`'s connection should reconnect now: it is silent (`quiet`) while
    /// another connection received bytes well after it went quiet, so the link works and only
    /// this path doesn't. When they all go quiet (the line dropped), none of them reconnects;
    /// and only one does in each half stall time: behind a line that slows down (a shaper),
    /// many go quiet at once, and 25 of 32 connections used to reconnect together.
    pub fn stalled(&mut self, w: WorkerId) -> bool {
        let now = std::time::Instant::now();
        let Some((heard, limit)) = self
            .segs
            .iter()
            .position(|s| s.worker == Some(w))
            .and_then(|i| self.quiet(i, now))
        else {
            return false;
        };
        let later = heard.checked_add(limit / 4);
        let others_received = self
            .last_claim
            .zip(later)
            .is_some_and(|(t, later)| t >= later);
        let turn = self
            .reconnected_at
            .is_none_or(|t| now.saturating_duration_since(t) >= limit / 2);
        if others_received && turn {
            self.reconnected_at = Some(now);
        }
        others_received && turn
    }

    /// Worker `w`'s connection stands still for the disk (`waiting`), or is back from it and
    /// waits for bytes again. Neither the wait nor the bytes it kept the connection from reading
    /// are its silence: with the writes held 5 s by a busy disk at the start, a connection back
    /// from it was found stalled at its first look and reconnected, as if its path had failed.
    /// Nor is it taken over while it waits: a new connection would wait for the same disk.
    pub fn disk_wait(&mut self, w: WorkerId, waiting: bool) {
        if let Some(s) = self.segs.iter_mut().find(|s| s.worker == Some(w)) {
            s.listening_since = (!waiting).then(std::time::Instant::now);
        }
    }

    /// Segment `i`'s connection has been silent for `stall_after` and for `STALL_GAPS` times
    /// its longest pause, and its segment still needs it: since when it has been listening in
    /// vain, and the silence that makes it stalled. Never while it waits for the disk.
    fn quiet(
        &self,
        i: usize,
        now: std::time::Instant,
    ) -> Option<(std::time::Instant, std::time::Duration)> {
        let s = &self.segs[i];
        let heard = s
            .listening_since
            .filter(|_| s.worker.is_some() && s.cursor < s.end)?;
        // Never sooner than two grace periods of a pending request (about four first-byte
        // times): a request still on its way is not a stalled one.
        let normal = (s.longest_gap * STALL_GAPS).max(self.preempt_after * 2);
        let limit = self.stall_after.max(normal);
        (now.saturating_duration_since(heard) >= limit).then_some((heard, limit))
    }

    /// Free worker `w`, with nothing left worth splitting, takes over what a quiet connection
    /// hasn't received (the most of it, if several are): all of its segment if nothing has
    /// arrived for it (that worker is preempted), else everything past what it has claimed.
    /// Without it the end of the download waits for the stalled connection to wake up or time
    /// out (30 s) on its last piece. Unlike `stalled`, no other connection need be receiving:
    /// at the end there is none, and one new request costs little if the line is what dropped.
    pub fn take_stalled(&mut self, w: WorkerId) -> Option<Assignment> {
        self.release(w);
        let now = std::time::Instant::now();
        let i = (0..self.segs.len())
            .filter(|&i| self.segs[i].unclaimed() > 0 && self.quiet(i, now).is_some())
            .max_by_key(|&i| self.segs[i].unclaimed())?;
        let s = self.segs[i];
        if !s.receiving {
            return Some(self.give(i, w, s.worker));
        }
        self.segs[i].end = s.reserved;
        self.segs.insert(i + 1, fresh(s.reserved, s.end, Some(w)));
        Some(Assignment {
            from: s.reserved,
            to: s.end,
            written: 0,
            preempted: None,
        })
    }

    /// Worker `w` has written everything up to `upto`. Returns `Some(end)` when its segment is
    /// now complete (the worker is released and should call [`assign`](Self::assign) with
    /// `after = Some(end)`).
    pub fn commit(&mut self, w: WorkerId, upto: u64) -> Option<u64> {
        let s = self.segs.iter_mut().find(|s| s.worker == Some(w))?;
        s.cursor = upto.clamp(s.cursor, s.reserved);
        if s.cursor < s.end {
            return None;
        }
        // Its connection's speed, from its first bytes to its last: a part done in a fraction
        // of a second still tells (not as `shown_speed`, which waits for a steadier figure).
        let speed = s
            .since
            .zip(s.heard_at)
            .map(|(first, last)| last.saturating_duration_since(first))
            .filter(|took| s.got >= SHOWN && *took >= std::time::Duration::from_millis(50))
            .map(|took| s.got as f64 / took.as_secs_f64());
        s.worker = None;
        s.receiving = false;
        let end = s.end;
        if let Some(v) = speed {
            self.pace = Some(self.pace.map_or(v, |p| p * 0.7 + v * 0.3));
        }
        Some(end)
    }

    /// Worker `w` failed or stopped: its segment becomes unassigned and uncommitted claims are
    /// dropped (those bytes will be fetched again).
    pub fn release(&mut self, w: WorkerId) {
        if let Some(s) = self.segs.iter_mut().find(|s| s.worker == Some(w)) {
            s.worker = None;
            s.reserved = s.cursor;
            s.receiving = false;
        }
    }

    /// Whether worker `w` holds a segment (it is fetching one).
    pub fn holds(&self, w: WorkerId) -> bool {
        self.segs.iter().any(|s| s.worker == Some(w))
    }

    /// Worker `w`, at the end of its segment, takes over the next one if nothing of it has
    /// arrived yet: a connection whose answer runs on to the end of the file (the probe's plain
    /// GET) keeps reading instead of leaving those bytes to a range request the server may
    /// ignore. The next segment's worker, if any, loses it (its claims come back `Lost`).
    pub fn absorb_next(&mut self, w: WorkerId) -> bool {
        let Some(i) = self.segs.iter().position(|s| s.worker == Some(w)) else {
            return false;
        };
        let Some(next) = self.segs.get(i + 1).copied() else {
            return false;
        };
        if next.start != self.segs[i].end || next.reserved > next.start {
            return false;
        }
        self.segs[i].end = next.end;
        self.segs.remove(i + 1);
        true
    }

    /// The server turned out not to support ranges: give the whole file back to `w` (the
    /// connection streaming from byte 0) and never split again. Fails if `w` doesn't own the
    /// segment at 0 or another segment already has data — then the download must restart.
    pub fn make_single(&mut self, w: WorkerId) -> bool {
        let Some(first) = self.segs.first().copied() else {
            return false;
        };
        if first.worker != Some(w) || self.segs[1..].iter().any(|s| s.cursor > s.start) {
            return false;
        }
        self.segs = vec![Segment {
            end: self.size,
            ..first
        }];
        self.min_split = u64::MAX;
        true
    }

    fn give(&mut self, i: usize, w: WorkerId, preempted: Option<WorkerId>) -> Assignment {
        let s = &mut self.segs[i];
        let now = std::time::Instant::now();
        s.worker = Some(w);
        s.receiving = false;
        s.given_at = Some(now);
        s.heard_at = Some(now);
        s.listening_since = Some(now);
        s.longest_gap = std::time::Duration::ZERO;
        s.since = None;
        s.got = 0;
        s.given_from = s.cursor;
        s.reserved = s.cursor;
        Assignment {
            from: s.cursor,
            to: s.end,
            written: s.cursor - s.start,
            preempted,
        }
    }
}

/// The speed `s`'s connection has shown on it, bytes/s, once it has received enough to tell.
fn shown_speed(s: &Segment, now: std::time::Instant) -> Option<f64> {
    let since = s.since.filter(|_| s.worker.is_some() && s.got >= SHOWN)?;
    let took = now.saturating_duration_since(since);
    (took >= SHOWN_IN).then(|| s.got as f64 / took.as_secs_f64())
}

/// The points that cut `[from, end)` into `k` about equal pieces (none for `k` under 2), on
/// `ALIGN` boundaries where that keeps each piece above the one before.
fn cuts(from: u64, end: u64, k: u64) -> Vec<u64> {
    if k < 2 {
        return Vec::new();
    }
    let piece = (end - from) / k;
    let mut cuts: Vec<u64> = (1..k)
        .map(|i| {
            let at = from + i * piece;
            let aligned = at - at % ALIGN;
            if aligned > from + (i - 1) * piece {
                aligned
            } else {
                at
            }
        })
        .collect();
    cuts.dedup();
    cuts
}

fn fresh(start: u64, end: u64, worker: Option<WorkerId>) -> Segment {
    let given_at = worker.map(|_| std::time::Instant::now());
    Segment {
        start,
        cursor: start,
        reserved: start,
        end,
        worker,
        receiving: false,
        given_at,
        heard_at: given_at,
        listening_since: given_at,
        longest_gap: std::time::Duration::ZERO,
        since: None,
        got: 0,
        given_from: start,
    }
}

/// How much the connection on `s` fetches in sequential order before the next free one takes
/// what follows: `base` until its speed is known (a second in), then `SEQ_SECS` of that speed,
/// up to `SEQ_CHUNK_MAX`, so each connection's next request comes every few seconds (#1682).
fn seq_chunk(s: &Segment, base: u64) -> u64 {
    let secs = s.given_at.map_or(0.0, |t| t.elapsed().as_secs_f64());
    if secs < 1.0 {
        return base;
    }
    let speed = s.reserved.saturating_sub(s.given_from) as f64 / secs;
    ((speed * SEQ_SECS) as u64 / ALIGN * ALIGN).clamp(base, SEQ_CHUNK_MAX.max(base))
}

#[cfg(test)]
mod tests;
