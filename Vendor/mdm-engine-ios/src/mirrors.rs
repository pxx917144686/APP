
use reqwest::header::{self, HeaderMap};
use url::Url;

use crate::download::Error;

#[derive(Clone, Debug)]
pub enum MirrorState {
    Waiting,
    Checking,
    InUse,
    Dropped(MirrorProblem),
}

#[derive(Clone, Debug)]
pub enum MirrorProblem {
    Unsupported,
    NotTheFile,
    NoRanges,
    Failed(Error),
}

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

#[derive(Clone, Debug)]
pub struct MirrorView {
    pub url: Url,
    pub state: MirrorState,
    pub bytes: u64,
}

impl MirrorView {
    pub fn place(&self) -> String {
        place(&self.url)
    }
}

pub(crate) fn place(url: &Url) -> String {
    let host = url.host_str().unwrap_or("?");
    match url.port() {
        Some(port) => format!("{host}:{port}"),
        None => host.to_owned(),
    }
}

pub(crate) const TRIES: u32 = 3;

pub(crate) struct Slot {
    pub(crate) url: Url,
    pub(crate) headers: HeaderMap,
    pub(crate) state: MirrorState,
    pub(crate) bytes: u64,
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

pub(crate) fn mirror_headers(own: &HeaderMap) -> HeaderMap {
    let mut out = HeaderMap::new();
    for name in [header::USER_AGENT, header::ACCEPT_LANGUAGE] {
        if let Some(v) = own.get(&name) {
            out.insert(name, v.clone());
        }
    }
    out
}

pub(crate) const SAMPLE: u64 = 16 * 1024;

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
