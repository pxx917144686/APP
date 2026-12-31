
use serde::{Deserialize, Serialize};

pub type WorkerId = u32;

const ALIGN: u64 = 4096;

const SEQ_CHUNK: u64 = 4 << 20;
const SEQ_SECS: f64 = 4.0;
const SEQ_CHUNK_MAX: u64 = 64 << 20;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Segment {
    pub start: u64,
    pub cursor: u64,
    pub reserved: u64,
    pub end: u64,
    pub worker: Option<WorkerId>,
    pub receiving: bool,
    pub given_at: Option<std::time::Instant>,
    pub heard_at: Option<std::time::Instant>,
    pub listening_since: Option<std::time::Instant>,
    pub longest_gap: std::time::Duration,
    pub since: Option<std::time::Instant>,
    pub got: u64,
    pub given_from: u64,
}

impl Segment {
    fn unclaimed(&self) -> u64 {
        self.end - self.reserved
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct SavedSegment {
    pub start: u64,
    pub cursor: u64,
    pub end: u64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Assignment {
    pub from: u64,
    pub to: u64,
    pub written: u64,
    pub preempted: Option<WorkerId>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Claim {
    Granted(u64),
    Lost,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct InvalidState;

const STALL_GAPS: u32 = 4;

#[derive(Clone, Debug)]
pub struct Planner {
    size: u64,
    min_split: u64,
    preempt_after: std::time::Duration,
    stall_after: std::time::Duration,
    last_claim: Option<std::time::Instant>,
    reconnected_at: Option<std::time::Instant>,
    pace: Option<f64>,
    speeds: std::collections::HashMap<WorkerId, f64>,
    sequential: bool,
    segs: Vec<Segment>,
}

const SHOWN: u64 = 64 * 1024;
const SHOWN_IN: std::time::Duration = std::time::Duration::from_millis(250);

impl Planner {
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
            speeds: Default::default(),
            sequential: false,
            segs,
        }
    }

    pub fn set_stall_after(&mut self, d: std::time::Duration) {
        self.stall_after = d;
    }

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
        let window = front + self.active_workers() as u64 * chunk;
        let mut i = 0;
        while i < self.segs.len() {
            let s = self.segs[i];
            let cut = (s.reserved / ALIGN + 1) * ALIGN;
            if s.worker.is_some() && s.reserved > window && cut < s.end {
                self.segs[i].end = cut;
                self.segs.insert(i + 1, fresh(cut, s.end, None));
                i += 1;
            }
            i += 1;
        }
    }

    pub fn set_preempt_after(&mut self, d: std::time::Duration) {
        self.preempt_after = d;
    }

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
            speeds: Default::default(),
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

    pub fn downloaded(&self) -> u64 {
        self.segs.iter().map(|s| s.cursor - s.start).sum()
    }

    pub fn is_complete(&self) -> bool {
        self.segs.iter().all(|s| s.cursor == s.end)
    }

    pub fn active_workers(&self) -> usize {
        self.segs.iter().filter(|s| s.worker.is_some()).count()
    }

    pub fn receiving_workers(&self) -> usize {
        self.segs
            .iter()
            .filter(|s| s.worker.is_some() && s.receiving)
            .count()
    }

    pub fn assign(&mut self, w: WorkerId, after: Option<u64>) -> Option<Assignment> {
        self.release(w);

        if self.sequential {
            let base = SEQ_CHUNK.max(self.min_split);
            let open = self
                .segs
                .iter()
                .position(|s| s.worker.is_none() && s.unclaimed() > 0);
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

        let open = |s: &Segment| s.worker.is_none() && s.unclaimed() > 0;
        let pick = self
            .segs
            .iter()
            .position(|s| open(s) && Some(s.start) == after)
            .or_else(|| self.segs.iter().position(open));
        if let Some(i) = pick {
            return Some(self.give(i, w, None));
        }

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

        let now = std::time::Instant::now();
        let usual = self.pace.or_else(|| {
            let shown: Vec<f64> = (self.segs.iter())
                .filter_map(|s| shown_speed(s, now))
                .collect();
            (!shown.is_empty()).then(|| shown.iter().sum::<f64>() / shown.len() as f64)
        });
        let speed_of = |s: &Segment| shown_speed(s, now).or(usual).filter(|v| *v > 0.0);
        let time_left = |s: &Segment| s.unclaimed() as f64 / speed_of(s).unwrap_or(1.0);
        let (i, seg) = self
            .segs
            .iter()
            .enumerate()
            .filter(|(_, s)| s.unclaimed() / 2 >= self.min_split && self.worth_splitting(s, now))
            .max_by(|(i, a), (j, b)| time_left(a).total_cmp(&time_left(b)).then(j.cmp(i)))?;
        let left = seg.unclaimed();
        let mine = self.speeds.get(&w).copied().or(self.pace);
        let keep = match (speed_of(seg), mine) {
            (Some(theirs), Some(mine)) => (left as f64 * theirs / (theirs + mine)) as u64,
            _ => left / 2,
        };
        let keep = keep.clamp(self.min_split, left - self.min_split);
        let mut mid = seg.reserved + keep;
        let aligned = mid - mid % ALIGN;
        if aligned >= seg.reserved + self.min_split {
            mid = aligned;
        }
        Some(self.split_at(i, mid, w))
    }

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

    fn worth_splitting(&self, s: &Segment, now: std::time::Instant) -> bool {
        let Some(speed) = shown_speed(s, now).or(self.pace).filter(|v| *v > 0.0) else {
            return true;
        };
        let left = std::time::Duration::from_secs_f64(s.unclaimed() as f64 / speed);
        left >= self.preempt_after * 2
    }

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

    pub fn end_of(&self, w: WorkerId) -> Option<u64> {
        self.segs
            .iter()
            .find(|s| s.worker == Some(w))
            .map(|s| s.end)
    }

    pub fn room(&self, w: WorkerId, at: u64) -> Option<u64> {
        let s = self.segs.iter().find(|s| s.worker == Some(w))?;
        Some(s.end.saturating_sub(at))
    }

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

    pub fn disk_wait(&mut self, w: WorkerId, waiting: bool) {
        if let Some(s) = self.segs.iter_mut().find(|s| s.worker == Some(w)) {
            s.listening_since = (!waiting).then(std::time::Instant::now);
        }
    }

    fn quiet(
        &self,
        i: usize,
        now: std::time::Instant,
    ) -> Option<(std::time::Instant, std::time::Duration)> {
        let s = &self.segs[i];
        let heard = s
            .listening_since
            .filter(|_| s.worker.is_some() && s.cursor < s.end)?;
        let normal = (s.longest_gap * STALL_GAPS).max(self.preempt_after * 2);
        let limit = self.stall_after.max(normal);
        (now.saturating_duration_since(heard) >= limit).then_some((heard, limit))
    }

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

    pub fn commit(&mut self, w: WorkerId, upto: u64) -> Option<u64> {
        let s = self.segs.iter_mut().find(|s| s.worker == Some(w))?;
        s.cursor = upto.clamp(s.cursor, s.reserved);
        if s.cursor < s.end {
            return None;
        }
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
            self.speeds.insert(w, v);
        }
        Some(end)
    }

    pub fn release(&mut self, w: WorkerId) {
        if let Some(s) = self.segs.iter_mut().find(|s| s.worker == Some(w)) {
            s.worker = None;
            s.reserved = s.cursor;
            s.receiving = false;
        }
    }

    pub fn holds(&self, w: WorkerId) -> bool {
        self.segs.iter().any(|s| s.worker == Some(w))
    }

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

fn shown_speed(s: &Segment, now: std::time::Instant) -> Option<f64> {
    let since = s.since.filter(|_| s.worker.is_some() && s.got >= SHOWN)?;
    let took = now.saturating_duration_since(since);
    (took >= SHOWN_IN).then(|| s.got as f64 / took.as_secs_f64())
}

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
