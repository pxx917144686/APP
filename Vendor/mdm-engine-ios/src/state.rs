
use std::fs::File;
use std::io;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};
use url::Url;

use crate::planner::SavedSegment;

const VERSION: u32 = 1;

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ResumeState {
    pub version: u32,
    pub url: Url,
    pub final_url: Url,
    pub dest: PathBuf,
    pub size: u64,
    #[serde(default)]
    pub validators: Validators,
    #[serde(default, rename = "validator", skip_serializing)]
    legacy_validator: Option<String>,
    pub segments: Vec<SavedSegment>,
    #[serde(default)]
    pub content_type: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub content_encoding: Option<String>,
    #[serde(default, deserialize_with = "crate::verify::state_hash::deserialize")]
    pub checksum: Option<crate::verify::Hash>,
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub asked_as_mdm: bool,
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub asked_as_own: bool,
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub final_get: bool,
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub browser_like: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ipv4: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub request_cap: Option<u64>,
}

impl ResumeState {
    pub fn new(url: Url, final_url: Url, dest: PathBuf, size: u64, validators: Validators) -> Self {
        ResumeState {
            version: VERSION,
            url,
            final_url,
            dest,
            size,
            validators,
            legacy_validator: None,
            segments: Vec::new(),
            content_type: None,
            content_encoding: None,
            checksum: None,
            asked_as_mdm: false,
            asked_as_own: false,
            final_get: false,
            browser_like: false,
            ipv4: None,
            request_cap: None,
        }
    }

    pub fn load(path: &Path) -> Result<Self, String> {
        let text = std::fs::read(path).map_err(|e| format!("{}: {e}", path.display()))?;
        let mut s: ResumeState =
            serde_json::from_slice(&text).map_err(|e| format!("{}: {e}", path.display()))?;
        if let Some(v) = s.legacy_validator.take()
            && s.validators == Validators::default()
        {
            s.validators = Validators::migrate(&v, s.final_url.host_str());
        }
        if s.version != VERSION {
            return Err(format!(
                "{}: unsupported version {}",
                path.display(),
                s.version
            ));
        }
        Ok(s)
    }

    pub fn save(
        &mut self,
        path: &Path,
        segments: Vec<SavedSegment>,
        part: &File,
    ) -> io::Result<()> {
        part.sync_data()?;
        self.segments = segments;
        self.write(path)
    }

    pub fn write(&self, path: &Path) -> io::Result<()> {
        let json = serde_json::to_vec_pretty(self).map_err(io::Error::other)?;
        if let Some(dir) = states_dir()
            && path.parent() == Some(dir)
            && !dir.is_dir()
        {
            std::fs::create_dir_all(dir)?;
        }
        craft_atomic::atomic_write(path, &json)
    }

    pub fn downloaded(&self) -> u64 {
        self.segments
            .iter()
            .map(|s| s.cursor.saturating_sub(s.start))
            .sum()
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct Validators {
    pub etag: Option<String>,
    pub etag_host: Option<String>,
    pub last_modified: Option<String>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub digests: Vec<String>,
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub by_digest: bool,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub same_dates: Vec<String>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub same_etags: Vec<String>,
}

impl Validators {
    pub fn from_response(
        etag: Option<&str>,
        last_modified: Option<&str>,
        date: Option<&str>,
        host: Option<&str>,
    ) -> Self {
        let etag = match etag.map(str::trim) {
            Some(e) if is_strong_etag(e) => Some(e.to_owned()),
            Some(_) => return Validators::default(),
            None => None,
        };
        let last_modified = last_modified
            .filter(|lm| is_strong_date(lm, date))
            .map(str::to_owned);
        Validators {
            etag_host: etag.as_ref().and(host.map(str::to_owned)),
            etag,
            last_modified,
            ..Validators::default()
        }
    }

    pub fn same_digest(&self, theirs: &[String]) -> Option<bool> {
        let name = |d: &str| d.split_once('=').map_or("", |(n, _)| n).to_owned();
        let mut same = None;
        for ours in &self.digests {
            for t in theirs.iter().filter(|t| name(t) == name(ours)) {
                if t != ours {
                    return Some(false);
                }
                same = Some(true);
            }
        }
        same
    }

    pub fn if_range(&self, host: Option<&str>) -> Option<&str> {
        if self.by_copies() {
            return None;
        }
        self.own_validator(host)
    }

    pub fn own_validator(&self, host: Option<&str>) -> Option<&str> {
        self.etag
            .as_deref()
            .filter(|_| self.etag_host.as_deref() == host)
            .or(self.last_modified.as_deref())
    }

    pub fn by_copies(&self) -> bool {
        !self.same_dates.is_empty() || !self.same_etags.is_empty()
    }

    pub fn knows_etag(&self, etag: &str) -> bool {
        let etag = etag.trim();
        self.etag.as_deref() == Some(etag) || self.same_etags.iter().any(|e| e == etag)
    }

    pub fn knows_date(&self, date: &str) -> bool {
        let at = |d: &str| httpdate::parse_http_date(d.trim()).ok();
        let theirs = at(date);
        self.last_modified
            .iter()
            .chain(&self.same_dates)
            .any(|d| d.trim() == date.trim() || (theirs.is_some() && at(d) == theirs))
    }

    fn migrate(v: &str, host: Option<&str>) -> Self {
        if is_strong_etag(v) {
            Validators {
                etag: Some(v.to_owned()),
                etag_host: host.map(str::to_owned),
                ..Validators::default()
            }
        } else {
            Validators {
                last_modified: httpdate::parse_http_date(v).is_ok().then(|| v.to_owned()),
                ..Validators::default()
            }
        }
    }
}

pub(crate) fn is_strong_etag(e: &str) -> bool {
    e.len() >= 2 && e.starts_with('"') && e.ends_with('"') && !e[1..e.len() - 1].contains('"')
}

fn is_strong_date(last_modified: &str, date: Option<&str>) -> bool {
    let (Ok(lm), Some(Ok(date))) = (
        httpdate::parse_http_date(last_modified),
        date.map(httpdate::parse_http_date),
    ) else {
        return false;
    };
    date >= lm + std::time::Duration::from_secs(1)
}

pub fn state_path(dest: &Path) -> PathBuf {
    state_path_in(states_dir(), dest)
}

static STATES: std::sync::OnceLock<PathBuf> = std::sync::OnceLock::new();

pub fn keep_states_in(dir: PathBuf) -> io::Result<()> {
    std::fs::create_dir_all(&dir)?;
    if STATES.get_or_init(|| dir.clone()) != &dir {
        return Err(io::Error::other("another folder holds the resume states"));
    }
    Ok(())
}

pub fn states_dir() -> Option<&'static Path> {
    STATES.get().map(PathBuf::as_path)
}

const NAME_BYTES: usize = 200;

pub fn state_path_in(dir: Option<&Path>, dest: &Path) -> PathBuf {
    let Some(dir) = dir else {
        let mut s = dest.as_os_str().to_owned();
        s.push(".mdm.json");
        return PathBuf::from(s);
    };
    use sha2::Digest;
    let name = dest
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_default();
    let mut cut = 0;
    for (i, c) in name.char_indices() {
        if i + c.len_utf8() > NAME_BYTES {
            break;
        }
        cut = i + c.len_utf8();
    }
    let digest = sha2::Sha256::digest(path_key(dest).as_bytes());
    dir.join(format!(
        "{}.{}.mdm.json",
        &name[..cut],
        hex::encode(&digest[..8])
    ))
}

fn path_key(dest: &Path) -> String {
    let whole = dest.to_string_lossy();
    let parts: Vec<&str> = whole
        .split('/')
        .filter(|p| !p.is_empty() && *p != ".")
        .collect();
    let text = format!(
        "{}{}",
        if whole.starts_with('/') { "/" } else { "" },
        parts.join("/")
    );
    for other in ["/sdcard", "/storage/self/primary", "/mnt/sdcard"] {
        if let Some(rest) = text.strip_prefix(other)
            && (rest.is_empty() || rest.starts_with('/'))
        {
            return format!("/storage/emulated/0{rest}");
        }
    }
    text
}

pub fn adopt_beside(dest: &Path) -> bool {
    states_dir().is_some_and(|dir| adopt_beside_in(dir, dest))
}

fn adopt_beside_in(dir: &Path, dest: &Path) -> bool {
    let (beside, kept) = (state_path_in(None, dest), state_path_in(Some(dir), dest));
    if kept.exists() || !beside.is_file() {
        return false;
    }
    let Ok(state) = ResumeState::load(&beside) else {
        return false;
    };
    if path_key(&state.dest) != path_key(dest) {
        return false;
    }
    let Ok(bytes) = std::fs::read(&beside) else {
        return false;
    };
    if craft_atomic::atomic_write(&kept, &bytes).is_err() {
        return false;
    }
    let _ = std::fs::remove_file(&beside);
    true
}

pub fn migrate_legacy(dest: &Path) -> bool {
    let legacy = |suffix: &str| {
        let mut s = dest.as_os_str().to_owned();
        s.push(suffix);
        PathBuf::from(s)
    };
    let (old_state, old_part) = (legacy(".idmnext.json"), legacy(".idmnext.part"));
    let (new_state, new_part) = (state_path(dest), crate::naming::part_path(dest));
    if !old_state.exists() || new_state.exists() || new_part.exists() {
        return false;
    }
    if old_part.exists() && std::fs::rename(&old_part, &new_part).is_err() {
        return false;
    }
    std::fs::rename(&old_state, &new_state).is_ok()
}

#[cfg(test)]
mod place_tests {
    use super::*;

    #[test]
    fn a_state_is_beside_its_download_or_in_the_states_folder() {
        let dest = Path::new("dl").join("Compressed").join("a.zip");
        assert_eq!(
            state_path_in(None, &dest),
            Path::new("dl").join("Compressed").join("a.zip.mdm.json")
        );
        let dir = Path::new("data").join("states");
        let kept = state_path_in(Some(&dir), &dest);
        assert_eq!(kept.parent(), Some(dir.as_path()));
        let name = kept.file_name().unwrap().to_str().unwrap();
        assert!(
            name.starts_with("a.zip.") && name.ends_with(".mdm.json"),
            "{name}"
        );
        assert_eq!(name.len(), "a.zip.".len() + 16 + ".mdm.json".len());
        assert_eq!(
            kept,
            state_path_in(Some(&dir), &dest),
            "the same every time"
        );
        let other = Path::new("dl").join("Other").join("a.zip");
        assert_ne!(kept, state_path_in(Some(&dir), &other));
        let long = Path::new("dl").join(format!("{}.bin", "\u{e9}".repeat(200)));
        let long = state_path_in(Some(&dir), &long);
        assert!(long.file_name().unwrap().len() <= 255);
    }

    #[test]
    fn a_long_name_in_any_script_fits() {
        let dir = Path::new("data").join("states");
        let bytes = |n: &str| {
            let p = state_path_in(Some(&dir), &Path::new("dl").join(n));
            let name = p.file_name().unwrap().to_str().unwrap().to_owned();
            assert!(name.len() <= 255, "{} bytes: {name}", name.len());
            assert!(name.ends_with(".mdm.json"));
            name
        };
        for name in [
            "\u{4e2d}".repeat(66) + ".zip",
            "\u{4e2d}".repeat(84) + ".mp4",
            "\u{1f600}".repeat(63) + ".bin",
            "\u{1f600}".repeat(50),
            "a\u{4e2d}\u{1f600}\u{e9}".repeat(25),
        ] {
            let kept = bytes(&name);
            let prefix = kept.rsplitn(4, '.').last().unwrap().to_owned();
            assert!(prefix.len() <= NAME_BYTES);
            assert!(
                name.starts_with(&prefix),
                "cut between characters: {prefix}"
            );
        }
        let at = "\u{1f600}".repeat(50);
        assert!(bytes(&at).starts_with(&at));
    }

    #[test]
    fn a_state_beside_its_download_moves_in_once() {
        let dir = tempfile::tempdir().unwrap();
        let states = dir.path().join("states");
        std::fs::create_dir_all(&states).unwrap();
        let dest = dir.path().join("a.bin");
        let url = Url::parse("http://x/a.bin").unwrap();
        let mut s = ResumeState::new(url.clone(), url, dest.clone(), 10, Validators::default());
        s.write(&state_path_in(None, &dest)).unwrap();
        assert!(adopt_beside_in(&states, &dest));
        let kept = state_path_in(Some(&states), &dest);
        assert_eq!(ResumeState::load(&kept).unwrap(), s);
        assert!(!state_path_in(None, &dest).exists(), "moved, not copied");
        assert!(!adopt_beside_in(&states, &dest), "once");
        s.size = 99;
        s.write(&state_path_in(None, &dest)).unwrap();
        assert!(!adopt_beside_in(&states, &dest));
        assert_eq!(ResumeState::load(&kept).unwrap().size, 10);
        let other = dir.path().join("b.bin");
        s.dest = dir.path().join("c.bin");
        s.write(&state_path_in(None, &other)).unwrap();
        assert!(!adopt_beside_in(&states, &other));
        let junk = dir.path().join("d.bin");
        std::fs::write(state_path_in(None, &junk), b"not a state").unwrap();
        assert!(!adopt_beside_in(&states, &junk));
        assert!(state_path_in(None, &junk).exists());
    }

    #[test]
    fn the_shared_storage_by_any_name_is_one_place() {
        let dir = Path::new("data").join("states");
        let at = |p: &str| state_path_in(Some(&dir), Path::new(p));
        let real = at("/storage/emulated/0/Download/MisterDownloadManager/a.zip");
        assert_eq!(at("/sdcard/Download/MisterDownloadManager/a.zip"), real);
        assert_eq!(
            at("/storage/self/primary/Download/MisterDownloadManager/a.zip"),
            real
        );
        assert_eq!(
            at("/storage/emulated/0/Download/./MisterDownloadManager//a.zip"),
            real
        );
        assert_ne!(at("/sdcardx/Download/MisterDownloadManager/a.zip"), real);
    }

    #[test]
    fn a_state_in_the_states_folder_is_saved_and_replaced() {
        let dir = tempfile::tempdir().unwrap();
        let states = dir.path().join("states");
        std::fs::create_dir_all(&states).unwrap();
        let dest = dir.path().join("a.bin");
        let at = state_path_in(Some(&states), &dest);
        let url = Url::parse("http://x/a.bin").unwrap();
        let mut s = ResumeState::new(url.clone(), url, dest, 10, Validators::default());
        s.write(&at).unwrap();
        s.size = 20;
        s.write(&at).unwrap();
        assert_eq!(ResumeState::load(&at).unwrap().size, 20);
        assert_eq!(std::fs::read_dir(&states).unwrap().count(), 1);
    }
}

#[cfg(test)]
mod migrate_tests {
    use super::*;

    #[test]
    fn legacy_files_are_renamed_once() {
        let dir = tempfile::tempdir().unwrap();
        let dest = dir.path().join("a.zip");
        std::fs::write(dir.path().join("a.zip.idmnext.json"), b"{}").unwrap();
        std::fs::write(dir.path().join("a.zip.idmnext.part"), b"data").unwrap();
        assert!(migrate_legacy(&dest));
        assert!(state_path(&dest).exists());
        assert_eq!(
            std::fs::read(crate::naming::part_path(&dest)).unwrap(),
            b"data"
        );
        assert!(!dir.path().join("a.zip.idmnext.json").exists());
        assert!(!migrate_legacy(&dest), "nothing left to migrate");
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn same_digest_needs_one_in_common_and_none_different() {
        let v = Validators {
            digests: vec!["x-oss-hash-crc64ecma=1".into(), "x-linked-etag=ab".into()],
            ..Validators::default()
        };
        let d = |list: &[&str]| list.iter().map(|s| (*s).to_owned()).collect::<Vec<_>>();
        assert_eq!(v.same_digest(&d(&["x-oss-hash-crc64ecma=1"])), Some(true));
        assert_eq!(
            v.same_digest(&d(&["x-oss-hash-crc64ecma=1", "x-linked-etag=cd"])),
            Some(false)
        );
        assert_eq!(v.same_digest(&d(&["x-oss-hash-crc64ecma=2"])), Some(false));
        assert_eq!(v.same_digest(&d(&["x-goog-hash:md5=1"])), None);
        assert_eq!(v.same_digest(&[]), None);
        assert_eq!(
            Validators::default().same_digest(&d(&["x-linked-etag=ab"])),
            None
        );
    }

    #[test]
    fn digests_are_kept_in_the_state() {
        let old: Validators = serde_json::from_str(r#"{"etag":"\"a\"","etag_host":"h"}"#).unwrap();
        assert!(old.digests.is_empty() && !old.by_digest);
        let v = Validators {
            digests: vec!["x-oss-hash-crc64ecma=1".into()],
            by_digest: true,
            ..Validators::default()
        };
        let json = serde_json::to_string(&v).unwrap();
        assert_eq!(serde_json::from_str::<Validators>(&json).unwrap(), v);
        assert!(!serde_json::to_string(&old).unwrap().contains("digest"));
    }

    #[test]
    fn save_load_round_trip() {
        let dir = tempfile::tempdir().unwrap();
        let dest = dir.path().join("a.bin");
        let part = File::create(dir.path().join("a.bin.part")).unwrap();
        let url: Url = "http://x/a.bin".parse().unwrap();
        let v = Validators::from_response(Some("\"e\""), None, None, Some("x"));
        let mut s = ResumeState::new(url.clone(), url, dest.clone(), 100, v);
        let segs = vec![
            SavedSegment {
                start: 0,
                cursor: 10,
                end: 50,
            },
            SavedSegment {
                start: 50,
                cursor: 60,
                end: 100,
            },
        ];
        s.save(&state_path(&dest), segs, &part).unwrap();
        let loaded = ResumeState::load(&state_path(&dest)).unwrap();
        assert_eq!(loaded, s);
        assert_eq!(loaded.downloaded(), 20);
    }

    const LM: &str = "Wed, 21 Oct 2015 07:28:00 GMT";
    const LATER: &str = "Wed, 21 Oct 2015 07:28:01 GMT";

    #[test]
    fn a_weak_or_malformed_etag_means_no_validator() {
        for etag in ["W/\"x\"", "unquoted", "\"a\"b\""] {
            let v = Validators::from_response(Some(etag), Some(LM), Some(LATER), Some("h"));
            assert_eq!(v, Validators::default(), "{etag}");
        }
    }

    #[test]
    fn a_date_counts_only_when_served_a_second_later() {
        let strong = Validators::from_response(None, Some(LM), Some(LATER), Some("h"));
        assert_eq!(strong.if_range(Some("h")), Some(LM));
        let same_second = Validators::from_response(None, Some(LM), Some(LM), Some("h"));
        assert_eq!(same_second.if_range(Some("h")), None);
        let no_date = Validators::from_response(None, Some(LM), None, Some("h"));
        assert_eq!(no_date.if_range(Some("h")), None);
    }

    #[test]
    fn dates_of_copies_found_the_same() {
        let mut v = Validators::from_response(None, Some(LM), Some(LATER), Some("h"));
        assert!(v.knows_date(LM) && v.knows_date(" Wed, 21 Oct 2015 07:28:00 GMT "));
        assert!(!v.knows_date(LATER) && !v.knows_date("not a date"));
        assert_eq!(v.if_range(Some("h")), Some(LM));
        v.same_dates.push(LATER.to_owned());
        assert!(v.knows_date(LATER));
        assert!(
            v.knows_date("Wednesday, 21-Oct-15 07:28:01 GMT"),
            "RFC 850's form"
        );
        assert_eq!(v.if_range(Some("h")), None);
        let json = serde_json::to_string(&v).unwrap();
        assert_eq!(serde_json::from_str::<Validators>(&json).unwrap(), v);
        let plain = serde_json::to_string(&Validators::default()).unwrap();
        assert!(!plain.contains("same_dates"), "{plain}");
    }

    #[test]
    fn the_etag_goes_only_to_its_host() {
        let v = Validators::from_response(Some("\"e\""), Some(LM), Some(LATER), Some("cdn1"));
        assert_eq!(v.if_range(Some("cdn1")), Some("\"e\""));
        assert_eq!(v.if_range(Some("cdn2")), Some(LM));
    }

    #[test]
    fn the_old_single_validator_is_migrated() {
        let dir = tempfile::tempdir().unwrap();
        let p = dir.path().join("a.bin.mdm.json");
        let old = r#"{"version":1,"url":"http://x/a","final_url":"http://cdn/a","dest":"a.bin",
            "size":5,"validator":"\"e\"","segments":[]}"#;
        std::fs::write(&p, old).unwrap();
        let s = ResumeState::load(&p).unwrap();
        assert_eq!(s.validators.if_range(Some("cdn")), Some("\"e\""));
    }

    #[test]
    fn rejects_garbage_and_other_versions() {
        let dir = tempfile::tempdir().unwrap();
        let p = dir.path().join("s.json");
        std::fs::write(&p, b"{not json").unwrap();
        assert!(ResumeState::load(&p).is_err());
        std::fs::write(&p, br#"{"version":99}"#).unwrap();
        assert!(ResumeState::load(&p).is_err());
    }

    #[test]
    fn a_segment_that_goes_backwards_holds_no_bytes() {
        let dir = tempfile::tempdir().unwrap();
        let p = dir.path().join("a.bin.mdm.json");
        std::fs::write(
            &p,
            br#"{"version":1,"url":"http://x/a","final_url":"http://x/a","dest":"a.bin",
                 "size":100,"segments":[{"start":60,"cursor":10,"end":100}]}"#,
        )
        .unwrap();
        let s = ResumeState::load(&p).unwrap();
        assert_eq!(
            s.downloaded(),
            0,
            "nothing before a segment's start is on disk"
        );
        assert!(
            crate::planner::Planner::resume(s.size, 1, &s.segments).is_err(),
            "the state is refused, not counted as progress"
        );
    }
}
