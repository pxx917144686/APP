//! A download's other addresses for the same file (#1693, the per-download part of #2066):
//! parts of the file are fetched from them beside the download's own address, so the bytes come
//! from several servers at once.
//!
//! A mirror is used only once it proved to be the same file (`same_bytes`): it takes ranges, its
//! whole-file size is the download's, a whole-file digest it sends is the download's, and the
//! bytes it sends at a few places of the file are the very bytes the download's own address sends
//! there. A mirror that fails, refuses or sends anything else is dropped, and the parts it had
//! left go to the other sources; the download itself never fails because of a mirror.
//!
//! Nothing of the download's own request goes to a mirror: no Cookie, Authorization or Referer,
//! no header a browser or the user gave for the download's site (`mirror_headers`). A mirror's
//! requests go through the download's own client (its proxy, network adapter, DNS and
//! certificates), and its cookie jar gives each host only its own cookies.
//!
//! A download without mirrors works exactly as before: nothing here runs for it.

use reqwest::header::{self, HeaderMap};
use url::Url;

use crate::download::Error;

/// Where a mirror stands in its download.
#[derive(Clone, Debug)]
pub enum MirrorState {
    /// Not looked at yet: the download hasn't started taking parts.
    Waiting,
    /// Being compared with the download's own address.
    Checking,
    /// The same file: parts come from it.
    InUse,
    /// Not used (any more), and why.
    Dropped(MirrorProblem),
}

/// Why a mirror isn't used.
#[derive(Clone, Debug)]
pub enum MirrorProblem {
    /// This download can't take parts from elsewhere: an FTP download, a form's POST, the
    /// browser-like connection (#668), or a server that sends no size or takes no ranges.
    Unsupported,
    /// Not the same file: its size, its digest or its bytes differ from the download's.
    NotTheFile,
    /// It sends the whole file where a part is asked for.
    NoRanges,
    /// It failed: the last error (a refusal, a dead link, or one failure too many).
    Failed(Error),
}

/// In English, for the command line and the log.
impl std::fmt::Display for MirrorState {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            MirrorState::Waiting => f.write_str("not used yet"),
            MirrorState::Checking => f.write_str("being compared"),
            MirrorState::InUse => f.write_str("in use"),
            MirrorState::Dropped(MirrorProblem::Unsupported) => {
                f.write_str("not used: this download can't take parts from elsewhere")
            }
            MirrorState::Dropped(MirrorProblem::NotTheFile) => {
                f.write_str("dropped: not the same file")
            }
            MirrorState::Dropped(MirrorProblem::NoRanges) => {
                f.write_str("dropped: it sends no parts")
            }
            MirrorState::Dropped(MirrorProblem::Failed(e)) => write!(f, "dropped: {e}"),
        }
    }
}

/// A mirror as a progress display shows it.
#[derive(Clone, Debug)]
pub struct MirrorView {
    /// Its address, as given (its host is what the windows show).
    pub url: Url,
    pub state: MirrorState,
    /// The bytes it sent that went into the file.
    pub bytes: u64,
}

impl MirrorView {
    /// Where it is, as the windows and the log name it: its host, and its port when the
    /// address gives one (two mirrors on one host differ by it).
    pub fn place(&self) -> String {
        place(&self.url)
    }
}

/// `url`'s host, with its port when it gives one.
pub(crate) fn place(url: &Url) -> String {
    let host = url.host_str().unwrap_or("?");
    match url.port() {
        Some(port) => format!("{host}:{port}"),
        None => host.to_owned(),
    }
}

/// A mirror's failures in a row (no part completed from it in between) after which it is
/// dropped. A refusal, a dead link or another file drop it at the first.
pub(crate) const TRIES: u32 = 3;

/// One mirror of a running download.
pub(crate) struct Slot {
    pub(crate) url: Url,
    /// What its requests carry (`mirror_headers`).
    pub(crate) headers: HeaderMap,
    pub(crate) state: MirrorState,
    pub(crate) bytes: u64,
    /// Failures since its last complete part.
    pub(crate) failures: u32,
}

impl Slot {
    pub(crate) fn view(&self) -> MirrorView {
        MirrorView {
            url: self.url.clone(),
            state: self.state.clone(),
            bytes: self.bytes,
        }
    }

    pub(crate) fn in_use(&self) -> bool {
        matches!(self.state, MirrorState::InUse)
    }
}

/// The mirrors a download of `own` takes parts from: http and https addresses only, each once,
/// never the download's own address; each with the headers it may carry.
pub(crate) fn slots(mirrors: &[Url], own: &Url, own_headers: &HeaderMap) -> Vec<Slot> {
    let mut out: Vec<Slot> = Vec::new();
    for url in mirrors {
        if !matches!(url.scheme(), "http" | "https") || url == own {
            continue;
        }
        if out.iter().any(|s| s.url == *url) {
            continue;
        }
        out.push(Slot {
            url: url.clone(),
            headers: mirror_headers(own_headers),
            state: MirrorState::Waiting,
            bytes: 0,
            failures: 0,
        });
    }
    out
}

/// The headers of the download's own request that a mirror may get: its User-Agent and the
/// languages it accepts, which say nothing about the user. Cookies, Authorization, Referer,
/// Origin and every other header a browser or the user gave are the download's site's only.
pub(crate) fn mirror_headers(own: &HeaderMap) -> HeaderMap {
    let mut out = HeaderMap::new();
    for name in [header::USER_AGENT, header::ACCEPT_LANGUAGE] {
        if let Some(v) = own.get(&name) {
            out.insert(name, v.clone());
        }
    }
    out
}

/// How many bytes each sample of the comparison (`same_bytes`) is.
pub(crate) const SAMPLE: u64 = 16 * 1024;

/// The parts of a file of `size` bytes compared between a mirror and the download's own address:
/// its start, its middle and its end, `SAMPLE` bytes each (the whole file when it is smaller).
/// `[from, to)` each, in order, without overlaps.
pub(crate) fn sample_ranges(size: u64) -> Vec<(u64, u64)> {
    if size == 0 {
        return Vec::new();
    }
    if size <= 3 * SAMPLE {
        return vec![(0, size)];
    }
    let mid = (size / 2) / SAMPLE * SAMPLE;
    vec![(0, SAMPLE), (mid, mid + SAMPLE), (size - SAMPLE, size)]
}

/// Whether `e`, met on a mirror, is the mirror's (it is dropped or tried again, the download goes
/// on) rather than the download's own: the disk, the destination, a stop, a network adapter that
/// isn't there, which would stop it from any address.
pub(crate) fn mirror_fault(e: &Error) -> bool {
    !matches!(
        e,
        Error::Cancelled
            | Error::Io(_)
            | Error::NoSpace { .. }
            | Error::DiskFull
            | Error::TooBigForDrive { .. }
            | Error::DestinationUnavailable(_)
            | Error::DriveGone
            | Error::PathTooLong(_)
            | Error::InUse(_)
            | Error::Adapter(_)
            | Error::BadState(_)
            | Error::ChecksumMismatch(_)
            | Error::NoCertificates
    )
}

/// What a mirror's failure `e` does to it: `Some(problem)` drops it now (another file, no
/// ranges, a refusal, a dead link, a certificate it can't be trusted with), None counts the
/// failure (`TRIES` in a row drop it).
pub(crate) fn drops_at_once(e: &Error) -> Option<MirrorProblem> {
    match e {
        Error::FileChanged | Error::BadRange(_) | Error::NotTheFile { .. } => {
            Some(MirrorProblem::NotTheFile)
        }
        Error::NoRanges | Error::RangesUnavailable => Some(MirrorProblem::NoRanges),
        Error::Status(s) if matches!(s.as_u16(), 400..=499) && s.as_u16() != 429 => {
            Some(MirrorProblem::Failed(e.clone()))
        }
        Error::GotWebPage
        | Error::LinkExpired
        | Error::BotCheck
        | Error::Refused(_)
        | Error::Certificate(_) => Some(MirrorProblem::Failed(e.clone())),
        _ => None,
    }
}

/// The source connection `id` fetches from: None for the download's own address, else the index
/// of a mirror in use. Connection 0 always takes the own address (it carries the first answer);
/// the others go round the own address and the mirrors in use.
pub(crate) fn source_for(id: u32, in_use: &[usize]) -> Option<usize> {
    if id == 0 || in_use.is_empty() {
        return None;
    }
    match id as usize % (in_use.len() + 1) {
        0 => None,
        k => Some(in_use[k - 1]),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use reqwest::StatusCode;
    use reqwest::header::HeaderValue;

    #[test]
    fn a_mirror_gets_none_of_the_sites_credentials() {
        let mut own = HeaderMap::new();
        own.insert(header::COOKIE, HeaderValue::from_static("session=secret"));
        own.insert(header::AUTHORIZATION, HeaderValue::from_static("Bearer t"));
        own.insert(
            header::REFERER,
            HeaderValue::from_static("https://site.test/p"),
        );
        own.insert(
            header::ORIGIN,
            HeaderValue::from_static("https://site.test"),
        );
        own.insert("x-custom", HeaderValue::from_static("1"));
        own.insert(header::USER_AGENT, HeaderValue::from_static("Agent/1"));
        own.insert(header::ACCEPT_LANGUAGE, HeaderValue::from_static("de"));
        let m = mirror_headers(&own);
        assert_eq!(m.len(), 2);
        assert_eq!(m.get(header::USER_AGENT).unwrap(), "Agent/1");
        assert_eq!(m.get(header::ACCEPT_LANGUAGE).unwrap(), "de");
    }

    #[test]
    fn mirrors_are_web_addresses_each_once_never_the_own() {
        let own: Url = "https://a.test/f.bin".parse().unwrap();
        let list: Vec<Url> = [
            "https://b.test/f.bin",
            "https://a.test/f.bin",
            "ftp://c.test/f.bin",
            "https://b.test/f.bin",
            "http://d.test/f.bin",
        ]
        .iter()
        .map(|u| u.parse().unwrap())
        .collect();
        let got: Vec<String> = slots(&list, &own, &HeaderMap::new())
            .iter()
            .map(|s| s.url.to_string())
            .collect();
        assert_eq!(got, ["https://b.test/f.bin", "http://d.test/f.bin"]);
    }

    #[test]
    fn samples_are_the_start_the_middle_and_the_end() {
        assert!(sample_ranges(0).is_empty());
        assert_eq!(sample_ranges(1000), [(0, 1000)]);
        assert_eq!(sample_ranges(3 * SAMPLE), [(0, 3 * SAMPLE)]);
        let size = 10 * 1024 * 1024 + 7;
        let r = sample_ranges(size);
        assert_eq!(r.len(), 3);
        assert_eq!(r[0], (0, SAMPLE));
        assert_eq!(r[2], (size - SAMPLE, size));
        assert!(r[0].1 <= r[1].0 && r[1].1 <= r[2].0, "{r:?}");
    }

    #[test]
    fn the_disk_and_a_stop_are_the_downloads_not_the_mirrors() {
        assert!(!mirror_fault(&Error::Cancelled));
        assert!(!mirror_fault(&Error::DiskFull));
        assert!(mirror_fault(&Error::ShortBody));
        assert!(mirror_fault(&Error::FileChanged));
        assert!(mirror_fault(&Error::Status(StatusCode::NOT_FOUND)));
    }

    #[test]
    fn another_file_or_a_refusal_drops_a_mirror_at_once_a_hiccup_does_not() {
        assert!(matches!(
            drops_at_once(&Error::FileChanged),
            Some(MirrorProblem::NotTheFile)
        ));
        assert!(matches!(
            drops_at_once(&Error::NoRanges),
            Some(MirrorProblem::NoRanges)
        ));
        assert!(drops_at_once(&Error::Status(StatusCode::NOT_FOUND)).is_some());
        assert!(drops_at_once(&Error::Status(StatusCode::TOO_MANY_REQUESTS)).is_none());
        assert!(drops_at_once(&Error::Status(StatusCode::BAD_GATEWAY)).is_none());
        assert!(drops_at_once(&Error::ShortBody).is_none());
    }

    #[test]
    fn connections_go_round_the_own_address_and_the_mirrors() {
        assert_eq!(source_for(0, &[0, 1]), None, "the first answer's");
        assert_eq!(source_for(1, &[]), None, "no mirror in use");
        let got: Vec<Option<usize>> = (0..6).map(|id| source_for(id, &[0, 2])).collect();
        assert_eq!(got, [None, Some(0), Some(2), None, Some(0), Some(2)]);
    }
}
