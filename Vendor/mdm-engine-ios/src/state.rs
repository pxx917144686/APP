//! Resume state: `<file>.mdm.json` beside the part file (notes/ENGINE.md §3).
//!
//! Request headers (cookies, authorization) are deliberately not stored: whoever resumes the
//! download supplies them again, so no credentials sit in the download folder.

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
    /// The URL the user asked for.
    pub url: Url,
    /// The URL after redirects; segments are fetched from here.
    pub final_url: Url,
    /// The finished file's path (the part file is `naming::part_path(dest)`).
    pub dest: PathBuf,
    pub size: u64,
    /// What identifies the version of the file the data so far was fetched under.
    #[serde(default)]
    pub validators: Validators,
    /// Before `validators`: the one `If-Range` value used (read once, then migrated).
    #[serde(default, rename = "validator", skip_serializing)]
    legacy_validator: Option<String>,
    /// Bytes `[start, cursor)` of each segment are on disk.
    pub segments: Vec<SavedSegment>,
    /// The `Content-Type` the file was first served with (an HTML answer to a file that wasn't
    /// HTML is a sign-in wall, not data).
    #[serde(default)]
    pub content_type: Option<String>,
    /// The `Content-Encoding` it was first served with (#2643): its coded bytes are fetched, and
    /// the coding undone once every byte is in (`coding::plan`).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub content_encoding: Option<String>,
    /// The hash the finished file is checked against (the user's, a published one, or the
    /// server's, which only warns: `Hash::origin`), if known. One saved without its origin is
    /// the server's (`verify::state_hash`).
    #[serde(default, deserialize_with = "crate::verify::state_hash::deserialize")]
    pub checksum: Option<crate::verify::Hash>,
    /// The first run got past a refusal by asking with `Options::agent_fallback` instead of the
    /// browser's User-Agent (#372): a resume asks the same way.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub asked_as_mdm: bool,
    /// Only MDM's own name (`Options::own_agent`) got past the site's bot check (#1422): a
    /// resume asks under it too.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub asked_as_own: bool,
    /// A POST download (`Options::post`, its body not stored) whose redirects turned it into
    /// a GET (301, 302, 303): `final_url` is asked with GET.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub final_get: bool,
    /// Only the browser-like connection got past the site's bot check (#668): a resume goes on
    /// through it, on one connection.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub browser_like: bool,
    /// The file's host is asked over one IP family only, IPv4 (true) or IPv6: it refused the
    /// link with 403 over the other one (#1660, a link signed for one family's address). A
    /// resume in another session asks over it too.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ipv4: Option<bool>,
    /// The file is asked for in pieces of at most this many bytes (`Options::request_cap`):
    /// its server refused anything else (#2996), so a resume, which may come in another
    /// session, asks so too.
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

    /// Persist with `segments`. `part` is flushed first, so the saved positions never claim
    /// bytes that are not on disk yet — even across a power loss.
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

    /// Write as is (its segments must already be on disk).
    pub fn write(&self, path: &Path) -> io::Result<()> {
        let json = serde_json::to_vec_pretty(self).map_err(io::Error::other)?;
        // The states' own folder (Android's), made again if something removed it since.
        if let Some(dir) = states_dir()
            && path.parent() == Some(dir)
            && !dir.is_dir()
        {
            std::fs::create_dir_all(dir)?;
        }
        craft_atomic::atomic_write(path, &json)
    }

    /// Bytes already on disk.
    pub fn downloaded(&self) -> u64 {
        // A damaged state may hold a cursor before its segment's start (the planner refuses
        // it): nothing of that segment is on disk, and the count must not wrap or panic first.
        self.segments
            .iter()
            .map(|s| s.cursor.saturating_sub(s.start))
            .sum()
    }
}

/// What identifies a version of the file, for `If-Range` (RFC 9110 §13.1.5).
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct Validators {
    /// A strong ETag, and the host that issued it (CDN nodes may each have their own).
    pub etag: Option<String>,
    pub etag_host: Option<String>,
    /// Last-Modified, kept only when it is a strong validator (`Date` at least 1 s later).
    pub last_modified: Option<String>,
    /// The whole file's digests the server sends with every answer, whatever its range
    /// (`x-oss-hash-crc64ecma: …`, as `name=value`, `download::digests_of`): the same on every
    /// copy of the file, another for another file.
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub digests: Vec<String>,
    /// The copies behind the address differ in ETag and date but not in their digests (one file
    /// on several origins behind one CDN, #1577): ranges are asked without `If-Range`, which
    /// another copy answers with the whole file, and each answer must carry the same digest.
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub by_digest: bool,
    /// The dates of the other copies behind the address whose bytes were compared with the
    /// download's own copy's and found the same (#2730: a CDN whose origins each keep their own
    /// copy of an upload, made seconds apart, and no ETag). Ranges are then asked without
    /// `If-Range`, and an answer is taken only under one of these dates or `last_modified`.
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub same_dates: Vec<String>,
}

impl Validators {
    /// The validators a response offers. A weak or malformed ETag means none at all: the
    /// server says its bytes may differ between equivalent versions, and a date may then not
    /// stand in for the ETag.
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

    /// Whether an answer carrying `theirs` (its digests, `name=value`) is this file: Some(true)
    /// when they share a digest and none of the same name differs, Some(false) when one
    /// differs, None when there is nothing to compare.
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

    /// The `If-Range` value for a request to `host`: the ETag only to the host that issued it,
    /// else the date; none once copies under other dates are known to be the same file
    /// (`same_dates`), which an `If-Range` by one date would have answered in full.
    pub fn if_range(&self, host: Option<&str>) -> Option<&str> {
        if !self.same_dates.is_empty() {
            return None;
        }
        self.etag
            .as_deref()
            .filter(|_| self.etag_host.as_deref() == host)
            .or(self.last_modified.as_deref())
    }

    /// Whether `date` (a Last-Modified) is the download's own copy's or one of the copies found
    /// the same (`same_dates`): compared as times, whatever way each is written.
    pub fn knows_date(&self, date: &str) -> bool {
        let at = |d: &str| httpdate::parse_http_date(d.trim()).ok();
        let theirs = at(date);
        self.last_modified
            .iter()
            .chain(&self.same_dates)
            .any(|d| d.trim() == date.trim() || (theirs.is_some() && at(d) == theirs))
    }

    /// From the single value older versions stored.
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

/// `"…"` without inner quotes (a weak `W/"…"` or an unquoted value is not).
fn is_strong_etag(e: &str) -> bool {
    e.len() >= 2 && e.starts_with('"') && e.ends_with('"') && !e[1..e.len() - 1].contains('"')
}

/// A Last-Modified is strong only if the response's `Date` is at least a second later (RFC
/// 9110 §8.8.2.2): a file modified within the second it was served may change again unseen.
fn is_strong_date(last_modified: &str, date: Option<&str>) -> bool {
    let (Ok(lm), Some(Ok(date))) = (
        httpdate::parse_http_date(last_modified),
        date.map(httpdate::parse_http_date),
    ) else {
        return false;
    };
    date >= lm + std::time::Duration::from_secs(1)
}

/// Where a download's resume state is: `<dest>.mdm.json` beside it, or in the folder
/// [`keep_states_in`] named (Android's), as [`state_path_in`] says.
pub fn state_path(dest: &Path) -> PathBuf {
    state_path_in(states_dir(), dest)
}

/// The folder resume states are kept in instead of beside their downloads, once set.
static STATES: std::sync::OnceLock<PathBuf> = std::sync::OnceLock::new();

/// Keep every resume state in `dir` (the app's own storage) instead of beside its download,
/// from now on in this process: set once, at the start, before any download. Android's (the
/// app's `android.rs`): its downloads are in the phone's shared storage (`Download/`), where
/// MediaProvider's file system (FUSE, Android 11 and later) keeps a database row for every file
/// and can fail a rename over a file that is there (`UNIQUE constraint failed: files._data`),
/// which is how [`ResumeState::write`] replaces a state, crash-safe; the app's own storage is a
/// plain file system, where that rename is atomic, and no other app sees the states there. The
/// folder is made here; an error if it can't be, or another folder was set already.
pub fn keep_states_in(dir: PathBuf) -> io::Result<()> {
    std::fs::create_dir_all(&dir)?;
    if STATES.get_or_init(|| dir.clone()) != &dir {
        return Err(io::Error::other("another folder holds the resume states"));
    }
    Ok(())
}

/// The folder [`keep_states_in`] set, if any.
pub fn states_dir() -> Option<&'static Path> {
    STATES.get().map(PathBuf::as_path)
}

/// How much of the download's name a state's own name keeps ([`state_path_in`]), in bytes: with
/// the hash and `.mdm.json` (26 bytes) it stays under file systems' 255 bytes for a name, whatever
/// its script (a Chinese or Japanese character takes 3 bytes in UTF-8, an emoji 4).
const NAME_BYTES: usize = 200;

/// `dest`'s resume state: `<dest>.mdm.json` beside it, or with `dir`, in that folder as
/// `<name>.<hash>.mdm.json`: the name (its first [`NAME_BYTES`] bytes, cut between two
/// characters) for a person looking, and 16 hex digits of the SHA-256 of `dest`'s whole path
/// ([`path_key`]), so two downloads of one name in two folders never share a state.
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

/// `dest` as one text for every way Android names the same place: the shared storage's other
/// names (`/sdcard`, `/storage/self/primary`) as `/storage/emulated/0`, and `.` and repeated `/`
/// left out. Text only: [`state_path`] is asked by the window's thread too, which makes no file
/// calls (#1292), so links aren't followed.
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

/// A state an earlier build kept beside the download (`<dest>.mdm.json`, in the phone's shared
/// storage) moved into the states' folder ([`keep_states_in`]), so the download goes on from
/// where it was: only a state that reads as one, of this download, and only when the folder
/// has none for it yet. True when one was moved.
pub fn adopt_beside(dest: &Path) -> bool {
    states_dir().is_some_and(|dir| adopt_beside_in(dir, dest))
}

/// [`adopt_beside`] into `dir`.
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

/// Downloads started under the app's former codename keep `<dest>.idmnext.json` and
/// `<dest>.idmnext.part`: rename them to today's names (only if those don't exist yet), so
/// they resume. Returns true when something was renamed.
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
    // Part first: a state file without its part would be rejected on resume anyway.
    if old_part.exists() && std::fs::rename(&old_part, &new_part).is_err() {
        return false;
    }
    std::fs::rename(&old_state, &new_state).is_ok()
}

#[cfg(test)]
mod place_tests {
    use super::*;

    /// Beside the download by default; in the states' folder (Android's) by name and path, two
    /// downloads of one name in two folders apart, and a long name kept under 255 bytes.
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

    /// A long name in any script keeps the state's name under 255 bytes, cut between two
    /// characters: Chinese (3 bytes each), emoji (4), a mix, at the limit and over it.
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
            "\u{4e2d}".repeat(66) + ".zip",        // 202 bytes: just over
            "\u{4e2d}".repeat(84) + ".mp4",        // 256 bytes: the most a file name has
            "\u{1f600}".repeat(63) + ".bin",       // 256 bytes
            "\u{1f600}".repeat(50),                // 200 bytes: at the limit
            "a\u{4e2d}\u{1f600}\u{e9}".repeat(25), // 250 bytes, every width
        ] {
            let kept = bytes(&name);
            let prefix = kept.rsplitn(4, '.').last().unwrap().to_owned();
            assert!(prefix.len() <= NAME_BYTES);
            assert!(
                name.starts_with(&prefix),
                "cut between characters: {prefix}"
            );
        }
        // 200 bytes fit whole.
        let at = "\u{1f600}".repeat(50);
        assert!(bytes(&at).starts_with(&at));
    }

    /// A state an earlier build left beside its download moves into the states' folder once,
    /// whole; not one of another download, not over one already there, nor a file that isn't a
    /// state.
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
        // One already in the folder stays as it is.
        s.size = 99;
        s.write(&state_path_in(None, &dest)).unwrap();
        assert!(!adopt_beside_in(&states, &dest));
        assert_eq!(ResumeState::load(&kept).unwrap().size, 10);
        // Another download's state, or a file that isn't one, stays where it is.
        let other = dir.path().join("b.bin");
        s.dest = dir.path().join("c.bin");
        s.write(&state_path_in(None, &other)).unwrap();
        assert!(!adopt_beside_in(&states, &other));
        let junk = dir.path().join("d.bin");
        std::fs::write(state_path_in(None, &junk), b"not a state").unwrap();
        assert!(!adopt_beside_in(&states, &junk));
        assert!(state_path_in(None, &junk).exists());
    }

    /// The shared storage's other names are the same place: the same state.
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

    /// A state written in the states' folder is read back from there, and replaced in place
    /// by the next save (the atomic rename over it), no staging file left.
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

    /// #1577: an answer is this file by its digests when they share one and none of the same
    /// name differs; another value of the same digest is another file.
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

    /// A state saved before digests (or without one) reads as before, and one saved with them
    /// keeps them.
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

    /// #2730: copies under other dates found the same are known by their time however it is
    /// written; once there are any, ranges go without `If-Range`, and they are kept.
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

    /// A damaged state whose segment ends before it starts (the planner refuses it) is counted
    /// as no bytes: the count is made before that check, and must neither panic nor wrap.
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
