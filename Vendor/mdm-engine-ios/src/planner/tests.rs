use super::*;
use proptest::prelude::*;

const MB: u64 = 1 << 20;

fn check_invariants(p: &Planner) {
    let mut expect = 0;
    let mut workers = std::collections::HashSet::new();
    for s in p.segments() {
        assert_eq!(s.start, expect, "segments contiguous: {:?}", p.segments());
        assert!(
            s.start <= s.cursor && s.cursor <= s.reserved && s.reserved <= s.end,
            "{s:?}"
        );
        assert!(s.start < s.end, "no empty segments: {s:?}");
        if let Some(w) = s.worker {
            assert!(workers.insert(w), "worker {w} holds two segments");
        }
        expect = s.end;
    }
    assert_eq!(expect, p.size());
}

#[test]
fn sequential_takes_the_next_chunk_from_the_front() {
    let mut p = Planner::new(64 * MB, 16 * 1024);
    p.set_sequential(true);
    assert_eq!(
        p.assign(0, None).map(|a| (a.from, a.to)),
        Some((0, 64 * MB))
    );
    assert_eq!(
        p.assign(1, None).map(|a| (a.from, a.to)),
        Some((4 * MB, 64 * MB))
    );
    assert_eq!(
        p.assign(2, None).map(|a| (a.from, a.to)),
        Some((8 * MB, 64 * MB))
    );
    check_invariants(&p);
    // Every connection gets work until the file is done, as without the order.
    let mut w = 3;
    while p.assign(w, None).is_some() {
        check_invariants(&p);
        w += 1;
    }
    assert!(w > 10);
}

/// #1682: in sequential order every connection keeps working until the last chunks, and a new
/// request is needed about once per chunk: Preview costs little speed.
#[test]
fn sequential_keeps_every_connection_busy() {
    let size = 256 * MB;
    let n = 8u32;
    let mut p = Planner::new(size, 16 * 1024);
    p.set_sequential(true);
    // Where each connection is (None: no work).
    let mut at: Vec<Option<u64>> = (0..n).map(|w| p.assign(w, None).map(|a| a.from)).collect();
    assert!(at.iter().all(Option::is_some), "every connection starts");
    let mut requests = u64::from(n);
    // Each round, every connection with work brings 1 MB.
    while !p.is_complete() {
        let left = size - p.downloaded();
        let busy = at.iter().filter(|a| a.is_some()).count();
        if left > u64::from(n) * 8 * MB {
            assert_eq!(
                busy,
                n as usize,
                "a connection idle with {} MB left",
                left / MB
            );
        }
        assert!(busy > 0, "nobody works with {} MB left", left / MB);
        for w in 0..n {
            let Some(pos) = at[w as usize] else {
                continue;
            };
            let Claim::Granted(k) = p.claim(w, pos, MB) else {
                // Near the end the usual rules take a slow start's place: it asks again, as the
                // engine's connections do.
                assert!(
                    left <= u64::from(n) * 8 * MB,
                    "{w} lost its place with {} MB left",
                    left / MB
                );
                at[w as usize] = p.assign(w, None).map(|a| a.from);
                continue;
            };
            at[w as usize] = if p.commit(w, pos + k).is_some() {
                let next = p.assign(w, Some(pos + k)).map(|a| a.from);
                // The requests while the order chooses (the end goes as without it).
                if left > u64::from(n) * 8 * MB {
                    requests += u64::from(next.is_some());
                }
                next
            } else {
                Some(pos + k)
            };
            check_invariants(&p);
        }
    }
    // One request per 4 MB chunk, give or take the connections' first ones.
    let ordered = size - u64::from(n) * 8 * MB;
    assert!(
        requests <= ordered / (4 * MB) + 2 * u64::from(n),
        "{requests} requests"
    );
}

/// #1682: a fast connection fetches a longer chunk (4 s of its speed, up to 64 MB), so it asks
/// the server again every few seconds rather than every 4 MB.
#[test]
fn sequential_chunks_grow_with_the_connections_speed() {
    let mut p = Planner::new(512 * MB, 16 * 1024);
    p.set_sequential(true);
    p.assign(0, None).unwrap();
    assert_eq!(p.claim(0, 0, 40 * MB), Claim::Granted(40 * MB));
    p.commit(0, 40 * MB);
    // Its 40 MB came in 2 s: 20 MB/s, of which 4 s is 80 MB, held to 64 MB.
    let Some(two_s_ago) = std::time::Instant::now().checked_sub(std::time::Duration::from_secs(2))
    else {
        return;
    };
    p.segs[0].given_at = Some(two_s_ago);
    assert_eq!(p.assign(1, None).map(|a| a.from), Some(104 * MB));
    // Connection 1 just started (its speed unknown): the next one takes over 4 MB later.
    assert_eq!(p.assign(2, None).map(|a| a.from), Some(108 * MB));
    check_invariants(&p);
}

/// #1682: Preview asked once 8 connections each own an eighth of the file and are halfway
/// through it. The ones past the front stop at their next block, and every free connection
/// then works at the start, before any byte past it.
#[test]
fn sequential_mid_download_moves_connections_to_the_front() {
    let mut p = Planner::new(128 * MB, 16 * 1024);
    for w in 0..8 {
        p.assign(w, None).unwrap();
    }
    for w in 0..8 {
        let at = p
            .segments()
            .iter()
            .find(|s| s.worker == Some(w))
            .unwrap()
            .start;
        assert_eq!(p.claim(w, at, 8 * MB), Claim::Granted(8 * MB));
        p.commit(w, at + 8 * MB);
    }
    p.set_sequential(true);
    check_invariants(&p);
    // The front window: 8 connections' 4 MB chunks past the first missing byte (8 MB).
    let window = 8 * MB + 8 * 4 * MB;
    for s in p.segments() {
        if s.worker.is_some() && s.reserved > window {
            assert!(s.end - s.reserved <= 4096, "{s:?} keeps going");
        }
    }
    // Each cut connection, done with its block, takes the earliest work left: first chunks
    // split off at the front, then the earliest unassigned rest.
    let cut: Vec<_> = p
        .segments()
        .iter()
        .filter(|s| s.worker.is_some() && s.reserved > window)
        .map(|s| (s.worker.unwrap(), s.reserved, s.end))
        .collect();
    assert!(cut.len() >= 4);
    let mut froms = Vec::new();
    for (w, at, end) in cut {
        // Its last block arrives, and it ends there.
        assert_eq!(p.claim(w, at, MB), Claim::Granted(end - at));
        assert_eq!(p.commit(w, end), Some(end));
        let a = p.assign(w, Some(end)).unwrap();
        assert!(
            !p.segments()
                .iter()
                .any(|s| s.worker.is_none() && s.cursor < s.end && s.cursor < a.from),
            "{w} sent to {} MB past work left before it: {:?}",
            a.from / MB,
            p.segments()
        );
        froms.push(a.from);
        check_invariants(&p);
    }
    // Not where it was (past 48 MB): the first ones work inside the front.
    assert!(froms[0] < window && froms[1] < window, "{froms:?}");
}

#[test]
fn first_worker_gets_whole_file_second_splits_in_half() {
    let mut p = Planner::new(100 * MB, MB);
    assert_eq!(
        p.assign(0, None),
        Some(Assignment {
            from: 0,
            to: 100 * MB,
            written: 0,
            preempted: None
        })
    );
    assert_eq!(
        p.assign(1, None),
        Some(Assignment {
            from: 50 * MB,
            to: 100 * MB,
            written: 0,
            preempted: None
        })
    );
    assert_eq!(p.segments()[0].end, 50 * MB);
    check_invariants(&p);
}

#[test]
fn reassigned_segment_reports_the_bytes_already_written() {
    let mut p = Planner::new(10 * MB, MB);
    p.assign(0, None).unwrap();
    assert_eq!(p.claim(0, 0, 3 * MB), Claim::Granted(3 * MB));
    assert_eq!(p.commit(0, 3 * MB), None);
    p.release(0); // the connection failed
    let a = p.assign(0, None).unwrap();
    assert_eq!(
        (a.from, a.written),
        (3 * MB, 3 * MB),
        "resume point and data before it"
    );
    check_invariants(&p);
}

#[test]
fn ramp_up_always_halves_the_largest() {
    let mut p = Planner::new(64 * MB, MB);
    for w in 0..8 {
        p.assign(w, None).unwrap();
        check_invariants(&p);
    }
    let starts: Vec<u64> = p.segments().iter().map(|s| s.start / MB).collect();
    // Largest first, lowest position on ties: 0|32 → 0|16|32|48 → 0|8|16|24|32|40|48|56.
    assert_eq!(starts, vec![0, 8, 16, 24, 32, 40, 48, 56]);
}

#[test]
fn finished_worker_takes_over_next_segment_not_yet_receiving() {
    let mut p = Planner::new(10 * MB, MB);
    p.assign(0, None).unwrap(); // [0, 10)
    let a1 = p.assign(1, None).unwrap(); // [5, 10), worker 1 still connecting
    assert_eq!(p.claim(0, 0, 5 * MB), Claim::Granted(5 * MB));
    assert_eq!(
        p.commit(0, 5 * MB),
        Some(5 * MB),
        "worker 0 reached the start marker"
    );

    let a = p.assign(0, Some(5 * MB)).unwrap();
    assert_eq!(
        a,
        Assignment {
            from: a1.from,
            to: a1.to,
            written: 0,
            preempted: Some(1)
        }
    );
    assert_eq!(
        p.claim(1, a1.from, 1),
        Claim::Lost,
        "preempted worker must re-ask"
    );
    check_invariants(&p);
}

#[test]
fn a_request_still_on_its_way_is_not_taken_over() {
    // With a grace, the pending connection keeps its segment until it has waited that long;
    // the free one splits instead.
    let grace = std::time::Duration::from_millis(60);
    let setup = || {
        let mut p = Planner::new(10 * MB, MB);
        p.set_preempt_after(grace);
        p.assign(0, None).unwrap(); // [0, 10)
        p.assign(1, None).unwrap(); // [5, 10), worker 1 still connecting
        assert_eq!(p.claim(0, 0, 5 * MB), Claim::Granted(5 * MB));
        assert_eq!(p.commit(0, 5 * MB), Some(5 * MB));
        p
    };
    let mut p = setup();
    let a = p.assign(0, Some(5 * MB)).unwrap();
    assert_eq!(a.preempted, None, "worker 1 only just got its segment");
    check_invariants(&p);
    // Once it has waited past the grace, IDM's rule applies.
    let mut p = setup();
    std::thread::sleep(grace + std::time::Duration::from_millis(10));
    let a = p.assign(0, Some(5 * MB)).unwrap();
    assert_eq!(a.preempted, Some(1));
    check_invariants(&p);
}

#[test]
fn finished_worker_splits_largest_when_next_already_receiving() {
    let mut p = Planner::new(10 * MB, MB);
    p.assign(0, None).unwrap();
    p.assign(1, None).unwrap(); // [5, 10)
    assert_eq!(p.claim(1, 5 * MB, 1024), Claim::Granted(1024)); // worker 1 is receiving
    p.claim(0, 0, 5 * MB);
    p.commit(0, 5 * MB);

    let a = p.assign(0, Some(5 * MB)).unwrap();
    assert_eq!(a.preempted, None);
    assert!(
        a.from > 5 * MB + 1024 && a.to == 10 * MB,
        "split worker 1's remainder: {a:?}"
    );
    check_invariants(&p);
}

#[test]
fn no_split_below_min_split() {
    let mut p = Planner::new(MB, MB);
    assert!(p.assign(0, None).is_some());
    assert_eq!(p.assign(1, None), None, "halves would be < min_split");
}

#[test]
fn split_shortens_the_owner_who_then_finishes_early() {
    let mut p = Planner::new(8 * MB, MB);
    p.assign(0, None).unwrap();
    assert_eq!(p.claim(0, 0, MB), Claim::Granted(MB)); // reserved = 1 MB, not committed yet
    let a = p.assign(1, None).unwrap();
    assert_eq!(a.from, MB + 7 * MB / 2 - (MB + 7 * MB / 2) % ALIGN); // half of the unclaimed part
    p.commit(0, MB);
    // Worker 0 asks for more than is left before the new boundary.
    assert_eq!(p.claim(0, MB, 100 * MB), Claim::Granted(a.from - MB));
    assert_eq!(p.commit(0, a.from), Some(a.from));
    check_invariants(&p);
}

#[test]
fn release_drops_uncommitted_claims() {
    let mut p = Planner::new(4 * MB, MB);
    p.assign(0, None).unwrap();
    p.claim(0, 0, 3000);
    p.commit(0, 1000);
    p.release(0);
    assert_eq!(p.segments()[0].reserved, 1000);
    assert_eq!(
        p.assign(7, None).unwrap().from,
        1000,
        "resumes from the committed cursor"
    );
}

#[test]
fn save_resume_round_trip() {
    let mut p = Planner::new(16 * MB, MB);
    p.assign(0, None).unwrap();
    p.assign(1, None).unwrap();
    p.claim(0, 0, 3 * MB);
    p.commit(0, 2 * MB);
    let saved = p.save();
    let mut r = Planner::resume(16 * MB, MB, &saved).unwrap();
    assert_eq!(r.downloaded(), 2 * MB);
    assert_eq!(r.active_workers(), 0);
    assert_eq!(r.assign(5, None).unwrap().from, 2 * MB);
    check_invariants(&r);
}

#[test]
fn resume_rejects_bad_state() {
    let s = |start, cursor, end| SavedSegment { start, cursor, end };
    assert!(Planner::resume(10, 1, &[s(0, 0, 5)]).is_err(), "short");
    assert!(
        Planner::resume(10, 1, &[s(0, 0, 5), s(6, 6, 10)]).is_err(),
        "gap"
    );
    assert!(
        Planner::resume(10, 1, &[s(0, 6, 5), s(5, 5, 10)]).is_err(),
        "cursor past end"
    );
    assert!(Planner::resume(10, 1, &[s(0, 0, 10)]).is_ok());
    assert!(Planner::resume(0, 1, &[]).is_ok());
}

#[test]
fn make_single_returns_the_file_to_the_first_connection() {
    let mut p = Planner::new(8 * MB, MB);
    p.assign(0, None).unwrap();
    p.assign(1, None).unwrap(); // [4, 8) — its range request will come back 200
    p.claim(0, 0, MB);
    assert!(p.make_single(0));
    assert_eq!(p.segments().len(), 1);
    assert_eq!(p.segments()[0].end, 8 * MB);
    assert_eq!(p.claim(1, 4 * MB, 1), Claim::Lost);
    assert_eq!(p.assign(2, None), None, "no more splitting");
    assert_eq!(p.claim(0, MB, 7 * MB), Claim::Granted(7 * MB));
    check_invariants(&p);
}

#[test]
fn make_single_refuses_when_others_have_data() {
    let mut p = Planner::new(8 * MB, MB);
    p.assign(0, None).unwrap();
    p.assign(1, None).unwrap();
    p.claim(1, 4 * MB, 10);
    p.commit(1, 4 * MB + 10);
    assert!(!p.make_single(0));
    assert!(!p.make_single(1), "worker 1 doesn't own byte 0");
}

#[test]
fn the_probe_takes_over_the_split_off_segments_nothing_arrived_for() {
    // The probe's plain GET runs to the end of the file while connections 1 and 2 split
    // its segment; their range requests got a 200 and they stopped (CI saw the probe then end
    // at its shortened boundary and the whole file fetched again).
    let mut p = Planner::new(8 * MB, MB);
    p.assign(0, None).unwrap(); // [0, 8)
    p.assign(1, None).unwrap(); // [4, 8)
    p.assign(2, None).unwrap(); // [2, 4) or [6, 8)
    p.release(1);
    p.release(2);
    assert!(p.holds(0) && !p.holds(1));
    let end0 = p.segments()[0].end;
    assert_eq!(p.claim(0, 0, end0), Claim::Granted(end0));
    assert_eq!(p.room(0, end0), Some(0));
    while p.absorb_next(0) {
        check_invariants(&p);
    }
    assert_eq!(p.segments().len(), 1);
    assert_eq!(p.room(0, end0), Some(8 * MB - end0));
    assert_eq!(p.claim(0, end0, 8 * MB), Claim::Granted(8 * MB - end0));
    assert_eq!(p.commit(0, 8 * MB), Some(8 * MB));
    assert!(p.is_complete());
}

#[test]
fn a_segment_with_data_is_not_taken_over() {
    let mut p = Planner::new(8 * MB, MB);
    p.assign(0, None).unwrap();
    p.assign(1, None).unwrap(); // [4, 8)
    assert_eq!(p.claim(1, 4 * MB, 10), Claim::Granted(10));
    assert!(!p.absorb_next(0), "connection 1 is receiving it");
    assert_eq!(p.claim(1, 4 * MB + 10, 10), Claim::Granted(10));
    assert!(!p.absorb_next(1), "the last segment has nothing after it");
    assert!(!p.absorb_next(7), "no segment");
    check_invariants(&p);
}

#[test]
fn room_shrinks_when_split() {
    let mut p = Planner::new(8 * MB, MB);
    p.assign(0, None).unwrap();
    assert_eq!(p.room(0, MB), Some(7 * MB));
    let a = p.assign(1, None).unwrap();
    assert_eq!(p.room(0, MB), Some(a.from - MB));
    assert_eq!(p.room(0, a.from + 5), Some(0));
    assert_eq!(p.room(9, 0), None);
}

#[test]
fn empty_file_is_complete() {
    let mut p = Planner::new(0, 1);
    assert!(p.is_complete());
    assert_eq!(p.assign(0, None), None);
}

// ---- randomized simulation -------------------------------------------------------------------

#[derive(Clone, Debug)]
enum Op {
    Assign(u32),
    Claim(u32, u64),
    Commit(u32),
    Release(u32),
}

fn op() -> impl Strategy<Value = Op> {
    prop_oneof![
        (0..8u32).prop_map(Op::Assign),
        (0..8u32, 1..5000u64).prop_map(|(w, n)| Op::Claim(w, n)),
        (0..8u32).prop_map(Op::Commit),
        (0..8u32).prop_map(Op::Release),
    ]
}

#[derive(Default, Clone)]
struct Sim {
    pos: Option<u64>,
    pending: Option<(u64, u64)>,
    after: Option<u64>,
}

struct World {
    p: Planner,
    written: Vec<bool>,
    w: Vec<Sim>,
}

impl World {
    fn write(&mut self, from: u64, n: u64) {
        for b in from..from + n {
            assert!(!self.written[b as usize], "byte {b} written twice");
            self.written[b as usize] = true;
        }
    }

    fn commit(&mut self, w: u32) {
        let s = &mut self.w[w as usize];
        if let Some((pos, n)) = s.pending.take() {
            s.pos = Some(pos + n);
            if let Some(end) = self.p.commit(w, pos + n) {
                s.after = Some(end);
                s.pos = None;
            }
        }
    }

    fn apply(&mut self, op: &Op) {
        match *op {
            Op::Assign(w) => {
                self.commit(w);
                let after = self.w[w as usize].after.take();
                self.w[w as usize].pos = self.p.assign(w, after).map(|a| a.from);
            }
            Op::Claim(w, n) => {
                let s = self.w[w as usize].clone();
                if let (Some(pos), None) = (s.pos, s.pending) {
                    match self.p.claim(w, pos, n) {
                        Claim::Granted(k) => {
                            self.write(pos, k);
                            self.w[w as usize].pending = Some((pos, k));
                        }
                        Claim::Lost => self.w[w as usize].pos = None,
                    }
                }
            }
            Op::Commit(w) => self.commit(w),
            Op::Release(w) => {
                // A failed write: the claimed bytes never reached disk.
                if let Some((pos, n)) = self.w[w as usize].pending.take() {
                    for b in pos..pos + n {
                        self.written[b as usize] = false;
                    }
                }
                self.p.release(w);
                self.w[w as usize] = Sim::default();
            }
        }
        check_invariants(&self.p);
    }

    fn finish(&mut self) {
        for _ in 0..100_000 {
            if self.p.is_complete() {
                break;
            }
            for w in 0..8u32 {
                self.commit(w);
                if self.w[w as usize].pos.is_none() {
                    self.apply(&Op::Assign(w));
                }
                self.apply(&Op::Claim(w, 4096));
                self.commit(w);
            }
        }
        assert!(self.p.is_complete(), "stuck: {:?}", self.p.segments());
        assert!(self.written.iter().all(|b| *b), "every byte written");
        assert_eq!(self.p.downloaded(), self.p.size());
    }
}

proptest! {
    #[test]
    fn random_workers_write_every_byte_exactly_once(
        size in 1..60_000u64,
        min_split in 1..3000u64,
        ops in prop::collection::vec(op(), 0..300),
        resume_at in prop::option::of(0..300usize),
        // Resumed on another number of connections: the saved parts are shared among them.
        resume_on in 1..40u32,
    ) {
        let mut world = World {
            p: Planner::new(size, min_split),
            written: vec![false; size as usize],
            w: vec![Sim::default(); 8],
        };
        for (i, op) in ops.iter().enumerate() {
            if resume_at == Some(i) {
                // Simulated restart: uncommitted claims are lost.
                for w in 0..8 {
                    if let Some((pos, n)) = world.w[w].pending.take() {
                        for b in pos..pos + n {
                            world.written[b as usize] = false;
                        }
                    }
                }
                world.p = Planner::resume(size, min_split, &world.p.save()).unwrap();
                let on_disk = world.p.downloaded();
                world.p.spread(resume_on);
                check_invariants(&world.p);
                prop_assert_eq!(world.p.downloaded(), on_disk);
                world.w = vec![Sim::default(); 8];
            }
            world.apply(op);
        }
        world.finish();
    }
}

/// Planner with `n` workers on equal segments of `n` MiB, all receiving, stall time `after`.
fn receiving(n: u32, after: std::time::Duration) -> Planner {
    let mut p = Planner::new(u64::from(n) * MB, 1024);
    p.set_stall_after(after);
    p.assign(0, None).unwrap();
    p.spread(n);
    for w in 1..n {
        p.assign(w, None).unwrap();
    }
    for w in 0..n {
        let from = u64::from(w) * MB;
        assert_eq!(p.claim(w, from, 1024), Claim::Granted(1024));
    }
    p
}

#[test]
fn a_silent_connection_is_stalled_only_while_others_receive() {
    let quiet = std::time::Duration::from_millis(40);
    let mut p = receiving(3, quiet);
    assert!(!p.stalled(0), "just heard from");
    std::thread::sleep(quiet + std::time::Duration::from_millis(10));
    assert!(!p.stalled(0), "all quiet: the line, not this connection");
    assert_eq!(p.claim(1, MB + 1024, 1024), Claim::Granted(1024));
    assert!(p.stalled(0), "silent while another receives");
    assert!(!p.stalled(1));
    assert!(!p.stalled(9), "no such worker");
    // Worker 2 is as silent as worker 0 was, but connections reconnect one at a time (many
    // go quiet together when the line slows down).
    assert!(!p.stalled(2), "worker 0 has just reconnected");
    std::thread::sleep(quiet / 2);
    assert_eq!(p.claim(1, MB + 2048, 1024), Claim::Granted(1024));
    assert!(p.stalled(2), "its turn");
}

#[test]
fn a_stalled_connection_is_judged_by_its_own_pauses() {
    // A connection that always pauses long between bytes (a slow path) isn't stalled for one
    // more such pause.
    let quiet = std::time::Duration::from_millis(20);
    let mut p = receiving(2, quiet);
    std::thread::sleep(std::time::Duration::from_millis(60));
    assert_eq!(p.claim(0, 1024, 1024), Claim::Granted(1024)); // a 60 ms pause
    std::thread::sleep(std::time::Duration::from_millis(70));
    assert_eq!(p.claim(1, MB + 1024, 1024), Claim::Granted(1024));
    assert!(!p.stalled(0), "70 ms is not 4x its 60 ms pause");
}

#[test]
fn a_wait_for_the_disk_is_not_silence() {
    // A busy disk held worker 0's writes while worker 1 kept receiving into memory: back from
    // the disk, worker 0 is not stalled (it was, at its first look, and reconnected: its 5 s
    // wait for the disk taken for its path's silence), and while it waits nobody takes its
    // part over.
    let quiet = std::time::Duration::from_millis(30);
    let mut p = receiving(2, quiet);
    p.disk_wait(0, true);
    std::thread::sleep(quiet + std::time::Duration::from_millis(10));
    assert_eq!(p.claim(1, MB + 1024, 1024), Claim::Granted(1024));
    assert!(!p.stalled(0), "it waits for the disk");
    let mut free = p.clone();
    free.release(1);
    assert_eq!(
        free.take_stalled(1),
        None,
        "a new connection would wait too"
    );
    p.disk_wait(0, false);
    assert!(!p.stalled(0), "just back from the disk");
    // Its next bytes come at once: the wait isn't one of its pauses either.
    assert_eq!(p.claim(0, 1024, 1024), Claim::Granted(1024));
    let gap = p
        .segments()
        .iter()
        .find(|s| s.worker == Some(0))
        .unwrap()
        .longest_gap;
    assert!(
        gap < quiet,
        "{gap:?}: the wait for the disk counted as a pause"
    );
    // Silent once it listens again, it is stalled as any other.
    std::thread::sleep(quiet + std::time::Duration::from_millis(10));
    assert_eq!(p.claim(1, MB + 2048, 1024), Claim::Granted(1024));
    assert!(p.stalled(0), "silent while another receives");
}

#[test]
fn a_free_connection_takes_over_what_a_stalled_one_has_not_received() {
    let quiet = std::time::Duration::from_millis(30);
    let mut p = receiving(3, quiet);
    // Workers 1 and 2 finish; worker 0 has 1 KiB of its 1 MiB and goes quiet.
    for w in 1..3 {
        let from = u64::from(w) * MB;
        assert_eq!(p.claim(w, from + 1024, MB), Claim::Granted(MB - 1024));
        assert_eq!(p.commit(w, from + MB), Some(from + MB));
    }
    assert_eq!(
        p.assign(1, Some(2 * MB)).unwrap().from,
        MB / 2,
        "splits while it can"
    );
    // The split-off half is taken by worker 1, which receives; worker 0 stays silent.
    assert_eq!(p.claim(1, MB / 2, 1024), Claim::Granted(1024));
    assert_eq!(p.take_stalled(2), None, "worker 0 isn't silent long enough");
    std::thread::sleep(quiet + std::time::Duration::from_millis(10));
    assert_eq!(p.claim(1, MB / 2 + 1024, 1024), Claim::Granted(1024));
    assert!(
        p.stalled(0),
        "silent while worker 1 receives: it reconnects"
    );
    let a = p.take_stalled(2).expect("worker 0 stalled");
    assert_eq!((a.from, a.to, a.preempted), (1024, MB / 2, None));
    check_invariants(&p);
    // Worker 0 keeps the bytes it claimed: once written, its segment is done.
    assert_eq!(p.commit(0, 1024), Some(1024));
    assert_eq!(p.claim(0, 1024, 1), Claim::Lost);
    check_invariants(&p);
}

#[test]
fn a_late_answer_is_taken_over_whole() {
    let quiet = std::time::Duration::from_millis(30);
    let mut p = Planner::new(2 * MB, 1024);
    p.set_stall_after(quiet);
    p.assign(0, None).unwrap();
    p.spread(2);
    p.assign(1, None).unwrap(); // [1, 2) MiB: nothing arrives for it
    assert_eq!(p.claim(0, 0, MB), Claim::Granted(MB));
    assert_eq!(p.commit(0, MB), Some(MB));
    assert_eq!(p.take_stalled(0), None, "not late yet");
    let mut off = p.clone();
    std::thread::sleep(quiet + std::time::Duration::from_millis(10));
    // At the end nobody else receives: a free connection takes it over all the same (worker 1
    // itself doesn't reconnect, as when the whole line is what went quiet).
    assert!(!p.stalled(1));
    let a = p.take_stalled(0).expect("worker 1 never answered");
    assert_eq!((a.from, a.to, a.preempted), (MB, 2 * MB, Some(1)));
    assert_eq!(p.claim(1, MB, 1), Claim::Lost, "the late one lost it");
    check_invariants(&p);
    off.set_stall_after(std::time::Duration::MAX);
    assert_eq!(off.take_stalled(0), None, "never without a stall time");
}

#[test]
fn a_piece_its_connection_is_about_to_finish_is_not_split() {
    // Worker 0 shows ~3 MiB/s; a first byte takes ~25 ms here, so a split must leave it at
    // least 100 ms of work to save anything.
    let shown = |rest: u64| {
        let mut p = Planner::new(MB + rest, 1024);
        p.set_preempt_after(std::time::Duration::from_millis(50));
        p.assign(0, None).unwrap();
        assert_eq!(p.claim(0, 0, MB / 2), Claim::Granted(MB / 2));
        std::thread::sleep(std::time::Duration::from_millis(300));
        assert_eq!(p.claim(0, MB / 2, MB / 2), Claim::Granted(MB / 2));
        p
    };
    let mut p = shown(64 * 1024);
    assert_eq!(p.assign(1, None), None, "64 KiB left: done in ~20 ms");
    check_invariants(&p);
    let mut p = shown(8 * MB);
    let a = p
        .assign(1, None)
        .expect("8 MiB left: worth a second connection");
    assert_eq!((a.from, a.to), (MB + 4 * MB, MB + 8 * MB));
    check_invariants(&p);
    // A piece that hasn't shown its own speed is judged by the pace the finished ones kept
    // (worker 0: 5 MiB in ~0.3 s). Pieces split off a moment ago used to be split again and
    // again, down to `min_split`.
    assert_eq!(p.claim(0, MB, 4 * MB), Claim::Granted(4 * MB));
    assert_eq!(p.commit(0, 5 * MB), Some(5 * MB));
    let a = p
        .assign(0, Some(5 * MB))
        .expect("4 MiB at the pace: ~0.25 s");
    assert_eq!((a.from, a.to), (7 * MB, 9 * MB));
    let most = 2 * MB - 64 * 1024;
    assert_eq!(p.claim(1, 5 * MB, most), Claim::Granted(most));
    assert_eq!(p.claim(0, 7 * MB, 2 * MB), Claim::Granted(2 * MB));
    assert_eq!(p.commit(0, 9 * MB), Some(9 * MB));
    assert_eq!(
        p.assign(0, Some(9 * MB)),
        None,
        "64 KiB at the pace: done in ~4 ms"
    );
    check_invariants(&p);
}

#[test]
fn spread_gives_each_first_connection_its_own_share() {
    let mut p = Planner::new(32 * MB, 12 * 1024);
    p.assign(0, None).unwrap(); // the probe
    p.spread(32);
    check_invariants(&p);
    assert_eq!(p.segments().len(), 32);
    assert!(p.segments().iter().all(|s| s.end - s.start == MB));
    assert_eq!(p.segments()[0].worker, Some(0), "the probe keeps byte 0");
    // The others take the open segments as they are: nothing left to split off.
    for w in 1..32 {
        let a = p.assign(w, None).unwrap();
        assert_eq!((a.to - a.from, a.written), (MB, 0));
    }
    check_invariants(&p);
    assert!(p.segments().iter().all(|s| s.end - s.start == MB));
}

#[test]
fn spread_shares_what_the_probe_has_not_received() {
    // The probe's connection may claim its first bytes before the others are spread (they run
    // on other threads): it keeps them, and the rest is shared equally all the same, instead of
    // halving the file as each connection comes (2.5x the file asked for).
    let mut p = Planner::new(64 * MB + 4096, 12 * 1024);
    p.assign(0, None).unwrap();
    assert_eq!(p.claim(0, 0, 4096), Claim::Granted(4096));
    p.spread(8);
    check_invariants(&p);
    let sizes: Vec<u64> = p.segments().iter().map(|s| s.end - s.start).collect();
    assert_eq!(sizes, [vec![8 * MB + 4096], vec![8 * MB; 7]].concat());
    assert_eq!(p.segments()[0].worker, Some(0));
    assert_eq!(
        p.segments()[0].reserved,
        4096,
        "what it claimed stays its own"
    );
    // Once in segments, it stays as it is.
    p.spread(4);
    assert_eq!(p.segments().len(), 8);
}

#[test]
fn spread_shares_a_resumed_download_among_more_connections() {
    // Stopped on 3 connections (one part done), resumed on 8: what is left (8, 2 and 6 MiB) is
    // cut into 8 pieces of 2 MiB before anyone asks, instead of each old part being asked for
    // whole and then halved by the newcomers (1.44x what was left asked for going from 8 to
    // 16 connections, 2x from 8 to 32).
    let saved = [
        SavedSegment {
            start: 0,
            cursor: 4 * MB,
            end: 4 * MB,
        },
        SavedSegment {
            start: 4 * MB,
            cursor: 5 * MB,
            end: 13 * MB,
        },
        SavedSegment {
            start: 13 * MB,
            cursor: 14 * MB,
            end: 16 * MB,
        },
        SavedSegment {
            start: 16 * MB,
            cursor: 16 * MB,
            end: 22 * MB,
        },
    ];
    let mut p = Planner::resume(22 * MB, 12 * 1024, &saved).unwrap();
    p.spread(8);
    check_invariants(&p);
    let open: Vec<u64> = p
        .segments()
        .iter()
        .filter(|s| s.unclaimed() > 0)
        .map(|s| s.unclaimed())
        .collect();
    assert_eq!(open, vec![2 * MB; 8], "{:?}", p.segments());
    assert_eq!(p.downloaded(), 6 * MB, "what is on disk stays where it was");
    assert_eq!(p.segments()[1].cursor, 5 * MB);
}

#[test]
fn spread_leaves_a_resumed_download_alone_on_fewer_connections() {
    // Resumed on fewer connections than it has parts: each takes a part as it is.
    let saved: Vec<SavedSegment> = (0..16)
        .map(|i| SavedSegment {
            start: i * MB,
            cursor: i * MB + 1024,
            end: (i + 1) * MB,
        })
        .collect();
    let mut p = Planner::resume(16 * MB, 12 * 1024, &saved).unwrap();
    p.spread(8);
    assert_eq!(p.save(), saved);
}

#[test]
fn spread_leaves_a_split_or_small_download_alone() {
    let mut p = Planner::new(10 * MB, MB);
    p.assign(0, None).unwrap();
    p.assign(1, None).unwrap();
    p.spread(8);
    assert_eq!(p.segments().len(), 2, "connections already at work");

    let mut p = Planner::new(4 * MB, MB);
    p.spread(8);
    check_invariants(&p);
    assert_eq!(p.segments().len(), 4, "no piece under min_split");

    let mut p = Planner::new(MB, MB);
    p.spread(8);
    assert_eq!(p.segments().len(), 1, "too small to cut");

    let mut p = Planner::new(10 * MB + 7, 1);
    p.spread(3);
    check_invariants(&p);
    assert_eq!(p.segments().len(), 3);
    assert!(p.segments().iter().all(|s| s.start % ALIGN == 0));
}
