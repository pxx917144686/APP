
use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Condvar, Mutex, OnceLock};

use percent_encoding::percent_decode_str;
use unicode_segmentation::UnicodeSegmentation;
use url::Url;

pub fn file_name(content_disposition: Option<&str>, url: &Url) -> String {
    answer_name(
        url,
        &Answer {
            disposition: content_disposition,
            ..Answer::default()
        },
    )
}

#[derive(Clone, Copy, Debug, Default)]
pub struct Answer<'a> {
    pub disposition: Option<&'a str>,
    pub content_type: Option<&'a str>,
    pub sniffed: Option<&'a str>,
    pub title: Option<&'a str>,
}

pub fn answer_name(url: &Url, a: &Answer) -> String {
    if let Some(name) = a.disposition.and_then(disposition_name) {
        return sanitize(last_component(&name));
    }
    if let Some(name) = crate::sites::name_in_address(url).and_then(|n| single_file_name(&n)) {
        return name;
    }
    let last = last_segment(url);
    let given = query_file_name(url).filter(|_| names_nothing(&last));
    let named = given.is_some();
    let name = given.unwrap_or(last);
    let typed = if untyped(&name) {
        a.content_type
            .and_then(type_extension)
            .or_else(|| a.sniffed.filter(|e| is_typed_extension(e)))
    } else {
        None
    };
    let title = a
        .title
        .map(clean_title)
        .filter(|t| !t.is_empty() && !named && means_nothing(&name));
    let (stem, ext) = split_extension(&name);
    let stem = match title.as_deref() {
        Some(t) => t,
        None if stem.trim().is_empty() => "download",
        None => stem,
    };
    let name = match typed.or(ext) {
        Some(e) => format!("{stem}.{e}"),
        None => stem.to_owned(),
    };
    sanitize(&name)
}

fn last_segment(url: &Url) -> String {
    url.path_segments()
        .and_then(|mut s| s.next_back())
        .map(|s| percent_decode_str(s).decode_utf8_lossy().into_owned())
        .unwrap_or_default()
}

fn last_component(name: &str) -> &str {
    name.rsplit(['/', '\\']).next().unwrap_or_default()
}

fn strip_drive_prefix(name: &str) -> &str {
    let b = name.as_bytes();
    if b.len() >= 2 && b[0].is_ascii_alphabetic() && b[1] == b':' {
        &name[2..]
    } else {
        name
    }
}

pub fn single_file_name(raw: &str) -> Option<String> {
    let tail = strip_drive_prefix(last_component(raw.trim())).trim();
    let usable = tail
        .chars()
        .any(|c| !is_format_char(c) && !matches!(c, '.' | ' '));
    usable.then(|| sanitize(tail))
}

pub fn address_name(url: &Url) -> String {
    if let Some(name) = crate::sites::name_in_address(url) {
        return name;
    }
    let last = last_segment(url);
    query_file_name(url)
        .filter(|_| names_nothing(&last))
        .unwrap_or(last)
}

fn query_file_name(url: &Url) -> Option<String> {
    url.query_pairs()
        .filter(|(k, _)| k.eq_ignore_ascii_case("file") || k.eq_ignore_ascii_case("filename"))
        .map(|(_, v)| last_component(v.trim()).trim().to_owned())
        .find(|v| match split_extension(v) {
            (stem, Some(ext)) => {
                !stem.trim().is_empty() && is_typed_extension(&ext.to_ascii_lowercase())
            }
            _ => false,
        })
}

fn split_extension(name: &str) -> (&str, Option<&str>) {
    match name.rsplit_once('.') {
        Some((stem, ext))
            if !stem.is_empty() && !ext.is_empty() && !ext.contains(char::is_whitespace) =>
        {
            (stem, Some(ext))
        }
        _ => (name, None),
    }
}

pub const SCRIPT_EXTENSIONS: &[&str] = &[
    "php", "php3", "php4", "php5", "phtml", "asp", "aspx", "ashx", "axd", "jsp", "jspx", "do",
    "action", "cgi", "pl", "cfm", "py", "rb",
];

pub const PAGE_EXTENSIONS: &[&str] = &["htm", "html", "xhtml", "shtml", "dhtml"];

pub fn is_script_name(name: &str) -> bool {
    split_extension(name)
        .1
        .is_some_and(|e| SCRIPT_EXTENSIONS.contains(&e.to_ascii_lowercase().as_str()))
}

fn untyped(name: &str) -> bool {
    match split_extension(name).1 {
        None => true,
        Some(e) => {
            let e = e.to_ascii_lowercase();
            SCRIPT_EXTENSIONS.contains(&e.as_str()) || PAGE_EXTENSIONS.contains(&e.as_str())
        }
    }
}

fn names_nothing(last: &str) -> bool {
    split_extension(last).1.is_none() || is_script_name(last)
}

pub fn means_nothing(name: &str) -> bool {
    let (stem, ext) = split_extension(name);
    ext.is_none() || is_script_name(name) || looks_hashed(stem)
}

fn looks_hashed(stem: &str) -> bool {
    let shaped = stem.chars().count() >= 24
        && stem
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '=' | '_' | '-'))
        && stem.chars().filter(|c| matches!(c, '-' | '_')).count() <= 2;
    if !shaped {
        return false;
    }
    let core = || stem.chars().filter(char::is_ascii_alphanumeric);
    if core().all(|c| c.is_ascii_hexdigit()) {
        return true;
    }
    let letters = core().filter(char::is_ascii_alphabetic).count();
    let vowels = core()
        .filter(|c| matches!(c.to_ascii_lowercase(), 'a' | 'e' | 'i' | 'o' | 'u'))
        .count();
    vowels * 4 < letters
}

pub fn clean_title(title: &str) -> String {
    let spaced: String = title
        .chars()
        .filter(|c| !is_format_char(*c))
        .map(|c| {
            if c.is_control() || r#"<>:"/\|?*"#.contains(c) {
                ' '
            } else {
                c
            }
        })
        .collect();
    let words = spaced.split_whitespace().collect::<Vec<_>>().join(" ");
    let cut: String = words.chars().take(150).collect();
    cut.trim_end_matches(['.', ' ']).to_owned()
}

pub const TYPES: &[(&str, &str)] = &[
    ("video/mp4", "mp4"),
    ("video/x-m4v", "m4v"),
    ("video/webm", "webm"),
    ("video/x-matroska", "mkv"),
    ("video/quicktime", "mov"),
    ("video/x-msvideo", "avi"),
    ("video/avi", "avi"),
    ("video/x-ms-wmv", "wmv"),
    ("video/x-flv", "flv"),
    ("video/mpeg", "mpg"),
    ("video/mp2t", "ts"),
    ("video/3gpp", "3gp"),
    ("video/3gpp2", "3g2"),
    ("video/ogg", "ogv"),
    ("audio/mpeg", "mp3"),
    ("audio/mp3", "mp3"),
    ("audio/mp4", "m4a"),
    ("audio/x-m4a", "m4a"),
    ("audio/aac", "aac"),
    ("audio/aacp", "aac"),
    ("audio/webm", "weba"),
    ("audio/ogg", "ogg"),
    ("audio/opus", "opus"),
    ("audio/flac", "flac"),
    ("audio/x-flac", "flac"),
    ("audio/wav", "wav"),
    ("audio/x-wav", "wav"),
    ("audio/wave", "wav"),
    ("audio/x-ms-wma", "wma"),
    ("application/ogg", "ogg"),
    ("image/jpeg", "jpg"),
    ("image/png", "png"),
    ("image/gif", "gif"),
    ("image/webp", "webp"),
    ("image/avif", "avif"),
    ("application/pdf", "pdf"),
    ("application/epub+zip", "epub"),
    ("application/zip", "zip"),
    ("application/x-zip-compressed", "zip"),
    ("application/x-7z-compressed", "7z"),
    ("application/vnd.rar", "rar"),
    ("application/x-rar-compressed", "rar"),
    ("application/gzip", "gz"),
    ("application/x-gzip", "gz"),
];

pub fn type_extension(content_type: &str) -> Option<&'static str> {
    let mime = content_type.split(';').next()?.trim();
    TYPES
        .iter()
        .find(|(t, _)| t.eq_ignore_ascii_case(mime))
        .map(|(_, e)| *e)
}

pub fn is_typed_extension(ext: &str) -> bool {
    TYPES.iter().any(|(_, e)| e.eq_ignore_ascii_case(ext))
}

pub const SNIFF_BYTES: usize = 64;

pub fn sniff(head: &[u8]) -> Option<&'static str> {
    let at = |i: usize, sig: &[u8]| head.get(i..i + sig.len()) == Some(sig);
    if at(4, b"ftyp") {
        return Some(match head.get(8..12).unwrap_or_default() {
            b"M4A " | b"M4B " => "m4a",
            b"qt  " => "mov",
            b if b.starts_with(b"3g") => "3gp",
            _ => "mp4",
        });
    }
    if at(0, &[0x1A, 0x45, 0xDF, 0xA3]) {
        let webm = head.windows(4).any(|w| w == b"webm");
        return Some(if webm { "webm" } else { "mkv" });
    }
    if at(0, b"OggS") {
        return Some("ogg");
    }
    if at(0, b"fLaC") {
        return Some("flac");
    }
    if at(0, b"ID3") {
        return Some("mp3");
    }
    if at(0, b"RIFF") && at(8, b"WAVE") {
        return Some("wav");
    }
    if at(0, b"RIFF") && at(8, b"AVI ") {
        return Some("avi");
    }
    if at(0, b"FLV\x01") {
        return Some("flv");
    }
    if let [0xFF, b, c, ..] = *head {
        if b & 0xF6 == 0xF0 {
            return Some("aac");
        }
        let (version, layer) = ((b >> 3) & 3, (b >> 1) & 3);
        if b & 0xE0 == 0xE0 && version != 1 && layer == 1 && c >> 4 != 0xF && (c >> 2) & 3 != 3 {
            return Some("mp3");
        }
    }
    None
}

pub fn needs_sniff(url: &Url, disposition: Option<&str>, content_type: Option<&str>) -> bool {
    disposition.and_then(disposition_name).is_none()
        && untyped(&address_name(url))
        && content_type.and_then(type_extension).is_none()
}

pub fn disposition_name(value: &str) -> Option<String> {
    let params = disposition_params(value);
    let param = |key: &str| {
        params
            .iter()
            .find(|(k, _)| k.eq_ignore_ascii_case(key))
            .map(|(_, v)| v.as_str())
    };
    let given = |n: &String| !n.trim().is_empty();
    let extended = param("filename*").and_then(decode_extended).filter(given);
    let plain = || param("filename").map(decode_plain).filter(given);
    extended.or_else(plain)
}

fn disposition_params(value: &str) -> Vec<(String, String)> {
    let rest = match value.split_once(';') {
        Some((kind, _)) if kind.contains('=') => value,
        Some((_, rest)) => rest,
        None if value.contains('=') => value,
        None => "",
    };
    let mut out = Vec::new();
    let mut it = rest.chars().peekable();
    while it.peek().is_some() {
        let mut name = String::new();
        for c in it.by_ref() {
            match c {
                '=' => break,
                ';' => name.clear(),
                c => name.push(c),
            }
        }
        while it.next_if(|c| c.is_whitespace()).is_some() {}
        let mut value = String::new();
        if it.next_if_eq(&'"').is_some() {
            while let Some(c) = it.next() {
                match c {
                    '\\' => value.extend(it.next()),
                    '"' => break,
                    c => value.push(c),
                }
            }
            for c in it.by_ref() {
                if c == ';' {
                    break;
                }
            }
        } else {
            for c in it.by_ref() {
                if c == ';' {
                    break;
                }
                value.push(c);
            }
            value.truncate(value.trim_end().len());
        }
        let name = name.trim();
        if !name.is_empty() {
            out.push((name.to_owned(), value));
        }
    }
    out
}

fn decode_extended(v: &str) -> Option<String> {
    let mut parts = v.splitn(3, '\'');
    let (charset, _language, encoded) = (parts.next()?, parts.next()?, parts.next()?);
    let bytes: Vec<u8> = percent_decode_str(&escaped_separators(encoded.trim())).collect();
    match charset.trim().to_ascii_lowercase().as_str() {
        "utf-8" | "utf8" => String::from_utf8(bytes).ok(),
        "iso-8859-1" | "iso_8859-1" | "latin1" | "us-ascii" => {
            Some(bytes.into_iter().map(char::from).collect())
        }
        _ => None,
    }
}

fn decode_plain(v: &str) -> String {
    if let Some(decoded) = encoded_words(v) {
        return decoded;
    }
    if v.contains('%')
        && let Ok(decoded) = percent_decode_str(&escaped_separators(v)).decode_utf8()
    {
        return decoded.into_owned();
    }
    v.to_owned()
}

fn escaped_separators(v: &str) -> std::borrow::Cow<'_, str> {
    if !v.contains('%') {
        return v.into();
    }
    let mut out = String::with_capacity(v.len());
    let mut rest = v;
    while let Some(i) = rest.find('%') {
        out.push_str(&rest[..i]);
        let code = rest.get(i + 1..i + 3).unwrap_or_default();
        if code.eq_ignore_ascii_case("2F") || code.eq_ignore_ascii_case("5C") {
            out.push('_');
            rest = &rest[i + 3..];
        } else {
            out.push('%');
            rest = &rest[i + 1..];
        }
    }
    out.push_str(rest);
    out.into()
}

fn encoded_words(v: &str) -> Option<String> {
    let mut out = String::new();
    let mut rest = v;
    let mut any = false;
    while let Some(start) = rest.find("=?") {
        let Some((word, len)) = encoded_word(&rest[start..]) else {
            out.push_str(&rest[..start + 2]);
            rest = &rest[start + 2..];
            continue;
        };
        let between = &rest[..start];
        if !(any && between.chars().all(char::is_whitespace)) {
            out.push_str(between);
        }
        out.push_str(&word?);
        rest = &rest[start + len..];
        any = true;
    }
    any.then(|| out + rest)
}

fn encoded_word(s: &str) -> Option<(Option<String>, usize)> {
    let body = s.strip_prefix("=?")?;
    let mut parts = body.splitn(3, '?');
    let (charset, kind, tail) = (parts.next()?, parts.next()?, parts.next()?);
    let end = tail.find("?=")?;
    let text = &tail[..end];
    let token = |t: &str| !t.is_empty() && !t.contains(char::is_whitespace);
    if !token(charset)
        || !matches!(kind, "B" | "b" | "Q" | "q")
        || text.contains(char::is_whitespace)
    {
        return None;
    }
    let len = 2 + charset.len() + 1 + kind.len() + 1 + end + 2;
    let bytes = if kind.eq_ignore_ascii_case("b") {
        use base64::Engine;
        base64::engine::general_purpose::STANDARD_NO_PAD
            .decode(text.trim_end_matches('='))
            .ok()
    } else {
        q_bytes(text)
    };
    let charset = charset.split('*').next().unwrap_or_default();
    let decoded = bytes.and_then(|b| match charset.to_ascii_lowercase().as_str() {
        "utf-8" | "utf8" => String::from_utf8(b).ok(),
        "iso-8859-1" | "iso_8859-1" | "latin1" | "us-ascii" => {
            Some(b.into_iter().map(char::from).collect())
        }
        _ => None,
    });
    Some((decoded, len))
}

fn q_bytes(text: &str) -> Option<Vec<u8>> {
    let mut out = Vec::with_capacity(text.len());
    let mut b = text.bytes();
    while let Some(c) = b.next() {
        match c {
            b'_' => out.push(b' '),
            b'=' => {
                let hex = [b.next()?, b.next()?];
                if !hex.iter().all(u8::is_ascii_hexdigit) {
                    return None;
                }
                out.push(u8::from_str_radix(std::str::from_utf8(&hex).ok()?, 16).ok()?);
            }
            c if c.is_ascii() => out.push(c),
            _ => return None,
        }
    }
    Some(out)
}

pub fn sanitize(name: &str) -> String {
    let cleaned: String = name
        .chars()
        .filter(|c| !is_format_char(*c))
        .map(|c| {
            if c.is_control() || r#"<>:"/\|?*"#.contains(c) {
                '_'
            } else {
                c
            }
        })
        .collect();
    clamp(cleaned.trim())
}

pub fn is_windows_reserved(name: &str) -> bool {
    let stem = name
        .split('.')
        .next()
        .unwrap_or_default()
        .trim()
        .to_ascii_uppercase();
    matches!(
        stem.as_str(),
        "CON" | "PRN" | "AUX" | "NUL" | "CONIN$" | "CONOUT$"
    ) || ((stem.starts_with("COM") || stem.starts_with("LPT"))
        && stem.chars().count() == 4
        && stem
            .chars()
            .nth(3)
            .is_some_and(|c| c.is_ascii_digit() || matches!(c, '¹' | '²' | '³')))
}

pub fn is_format_char(c: char) -> bool {
    matches!(c,
        '\u{AD}'
        | '\u{600}'..='\u{605}'
        | '\u{61C}'
        | '\u{6DD}'
        | '\u{70F}'
        | '\u{890}'..='\u{891}'
        | '\u{8E2}'
        | '\u{180E}'
        | '\u{200B}'..='\u{200F}'
        | '\u{202A}'..='\u{202E}'
        | '\u{2060}'..='\u{2064}'
        | '\u{2066}'..='\u{206F}'
        | '\u{FEFF}'
        | '\u{FFF9}'..='\u{FFFB}'
        | '\u{110BD}'
        | '\u{110CD}'
        | '\u{13430}'..='\u{1343F}'
        | '\u{1BCA0}'..='\u{1BCA3}'
        | '\u{1D173}'..='\u{1D17A}'
        | '\u{E0001}'
        | '\u{E0020}'..='\u{E007F}'
    )
}

pub fn clean_display_text(text: &str, max_chars: usize) -> String {
    let mut out = String::new();
    let mut count = 0;
    let mut truncated = false;
    for c in text.chars() {
        if c.is_control() || is_format_char(c) {
            continue;
        }
        if count < max_chars {
            out.push(c);
            count += 1;
        } else {
            truncated = true;
            break;
        }
    }
    if truncated {
        out.push('…');
    }
    out
}

const MAX_NAME: usize = 230;
const SIDECAR: usize = 9;
const DUPLICATE: usize = 6;
const MIN_NAME: usize = 20;
pub const HELPER_FILES: usize = 67;
const LONG_PATH: usize = 32_000;

static LONG_PATHS: AtomicBool = AtomicBool::new(false);

pub fn set_long_paths(on: bool) {
    LONG_PATHS.store(on, Ordering::Relaxed);
}

pub fn long_paths() -> bool {
    LONG_PATHS.load(Ordering::Relaxed)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Limits {
    pub path: usize,
    pub name: usize,
    pub bytes: bool,
}

impl Limits {
    pub fn here() -> Limits {
        if cfg!(windows) {
            Limits {
                path: if long_paths() { LONG_PATH } else { 259 },
                name: 255,
                bytes: false,
            }
        } else if cfg!(target_os = "macos") {
            Limits {
                path: 1023,
                name: 255,
                bytes: true,
            }
        } else {
            Limits {
                path: 4095,
                name: 255,
                bytes: true,
            }
        }
    }

    pub fn len(&self, s: &str) -> usize {
        if self.bytes {
            s.len()
        } else {
            s.encode_utf16().count()
        }
    }

    fn of(&self, p: &Path) -> usize {
        self.len(&p.to_string_lossy())
    }

    fn fit(&self, dest: &Path, extra: usize) -> bool {
        let name = dest
            .file_name()
            .map_or(0, |n| self.len(&n.to_string_lossy()));
        self.of(dest) + extra <= self.path && name + extra <= self.name
    }

    fn room(&self, dir: &Path, extra: usize) -> Option<usize> {
        let by_path = self.path.checked_sub(self.of(dir) + 1 + extra)?;
        let by_name = self.name.checked_sub(extra)?;
        Some(by_path.min(by_name))
    }
}

pub fn fits(path: &Path) -> bool {
    let limits = Limits::here();
    limits.of(path) <= limits.path
        && path
            .iter()
            .all(|name| limits.len(&name.to_string_lossy()) <= limits.name)
}

pub fn path_fits(dest: &Path) -> bool {
    Limits::here().fit(dest, SIDECAR)
}

pub fn stem_fits(dir: &Path, stem: &str) -> bool {
    Limits::here().fit(&dir.join(stem), HELPER_FILES)
}

pub fn stem_room(dir: &Path) -> Option<usize> {
    Limits::here().room(dir, HELPER_FILES)
}

pub fn fit_name(dir: &Path, name: &str) -> Option<String> {
    fit_name_in(dir, name, Limits::here())
}

fn fit_name_in(dir: &Path, name: &str, limits: Limits) -> Option<String> {
    let room = limits.room(dir, SIDECAR + DUPLICATE)?;
    (room >= MIN_NAME).then(|| clamp_to(name, room.min(MAX_NAME), limits))
}

pub fn fit_stem(dir: &Path, name: &str) -> Option<String> {
    fit_stem_in(dir, name, Limits::here())
}

fn fit_stem_in(dir: &Path, name: &str, limits: Limits) -> Option<String> {
    let room = limits.room(dir, DUPLICATE + HELPER_FILES)?;
    if room < MIN_NAME {
        return None;
    }
    let name = name.trim_end_matches(|c: char| c == '.' || c.is_whitespace());
    let (stem, ext) = stem_and_ext(name);
    let mut stem = if limits.len(stem) <= room {
        stem.to_owned()
    } else {
        cut(stem, room, limits)
    };
    if stem.is_empty() {
        stem = "download".to_owned();
    } else if is_windows_reserved(&stem) {
        stem = cut(&format!("_{stem}"), room, limits);
    }
    Some(format!("{stem}{ext}"))
}

fn stem_and_ext(name: &str) -> (&str, &str) {
    match name.rfind('.') {
        Some(i) if i > 0 => (&name[..i], &name[i..]),
        _ => (name, ""),
    }
}

pub fn destination(dir: &Path, name: &str) -> PathBuf {
    unique_path(dir, &fitted(dir, name))
}

pub fn guess(dir: &Path, name: &str) -> PathBuf {
    dir.join(fitted(dir, name))
}

fn fitted(dir: &Path, name: &str) -> String {
    fit_name(dir, name).unwrap_or_else(|| name.to_owned())
}

pub fn stem_destination(dir: &Path, name: &str, in_use: impl Fn(&str) -> bool) -> PathBuf {
    let name = fit_stem(dir, name).unwrap_or_else(|| name.to_owned());
    stem_place(dir, &name, in_use)
}

pub fn typed_stem_destination(dir: &Path, name: &str, in_use: impl Fn(&str) -> bool) -> PathBuf {
    stem_place(dir, name, in_use)
}

pub fn stem_guess(dir: &Path, name: &str, typed: bool) -> PathBuf {
    if typed {
        return dir.join(name);
    }
    dir.join(fit_stem(dir, name).unwrap_or_else(|| name.to_owned()))
}

fn stem_place(dir: &Path, name: &str, in_use: impl Fn(&str) -> bool) -> PathBuf {
    let (stem, ext) = stem_and_ext(name);
    let there: Vec<String> = std::fs::read_dir(dir)
        .map(|rd| {
            rd.filter_map(Result::ok)
                .map(|e| e.file_name().to_string_lossy().to_lowercase())
                .collect()
        })
        .unwrap_or_default();
    let free = |s: &str| {
        let prefix = format!("{}.", s.to_lowercase());
        let p = dir.join(format!("{s}{ext}"));
        !there
            .iter()
            .any(|n| n.starts_with(&prefix) || *n == s.to_lowercase())
            && !is_reserved(&p)
            && !stem_reserved(dir, s)
            && !in_use(s)
    };
    std::iter::once(stem.to_owned())
        .chain((1u32..).map(|n| format!("{stem} ({n})")))
        .find(|s| free(s))
        .map(|s| dir.join(format!("{s}{ext}")))
        .expect("unbounded search finds a free name")
}

pub struct Stems {
    dir: PathBuf,
    taken: HashSet<String>,
}

impl Stems {
    pub fn new(dir: &Path, in_use: impl IntoIterator<Item = String>) -> Stems {
        let mut stems = Stems::listed(dir, in_use);
        if let Ok(rd) = std::fs::read_dir(dir) {
            for e in rd.filter_map(Result::ok) {
                let name = e.file_name().to_string_lossy().to_lowercase();
                for (i, _) in name.match_indices('.') {
                    stems.taken.insert(name[..i].to_owned());
                }
                stems.taken.insert(name);
            }
        }
        stems
    }

    pub fn listed(dir: &Path, in_use: impl IntoIterator<Item = String>) -> Stems {
        Stems {
            dir: dir.to_owned(),
            taken: in_use.into_iter().map(|s| s.to_lowercase()).collect(),
        }
    }

    pub fn pick(&mut self, name: &str) -> PathBuf {
        let name = fit_stem(&self.dir, name).unwrap_or_else(|| name.to_owned());
        let (stem, ext) = stem_and_ext(&name);
        let s = std::iter::once(stem.to_owned())
            .chain((1u32..).map(|n| format!("{stem} ({n})")))
            .find(|s| {
                !self.taken.contains(&s.to_lowercase())
                    && !is_reserved(&self.dir.join(format!("{s}{ext}")))
                    && !stem_reserved(&self.dir, s)
            })
            .expect("unbounded search finds a free name");
        self.taken.insert(s.to_lowercase());
        self.dir.join(format!("{s}{ext}"))
    }
}

fn clamp(name: &str) -> String {
    clamp_to(name, MAX_NAME, Limits::here())
}

fn clamp_to(name: &str, max: usize, limits: Limits) -> String {
    let out = clamp_raw(name, max, limits);
    if out.is_empty() {
        return cut("download", max, limits);
    }
    if is_windows_reserved(&out) {
        return clamp_raw(&format!("_{out}"), max, limits);
    }
    out
}

fn clamp_raw(name: &str, max: usize, limits: Limits) -> String {
    let name = name.trim_end_matches(|c: char| c == '.' || c.is_whitespace());
    let len = |s: &str| limits.len(s);
    if len(name) <= max {
        return name.to_owned();
    }
    let (stem, ext) = match name.rfind('.') {
        Some(i)
            if i > 0
                && len(&name[i..]) > 1
                && len(&name[i..]) <= 16
                && !name[i + 1..].contains(char::is_whitespace) =>
        {
            (&name[..i], &name[i..])
        }
        _ => (name, ""),
    };
    let kept = cut(stem, max.saturating_sub(len(ext)), limits);
    if kept.is_empty() {
        let whole = cut(name, max, limits);
        if !whole.is_empty() {
            return whole;
        }
        if !ext.is_empty() && len("download") + len(ext) <= max {
            return format!("download{ext}");
        }
        return cut("download", max, limits);
    }
    format!("{kept}{ext}")
        .trim_end_matches(|c: char| c == '.' || c.is_whitespace())
        .to_owned()
}

fn cut(s: &str, max: usize, limits: Limits) -> String {
    if limits.len(s) <= max {
        return s.to_owned();
    }
    let mut end = 0;
    let mut used = 0;
    for g in s.graphemes(true) {
        let n = limits.len(g);
        if used + n > max {
            break;
        }
        used += n;
        end += g.len();
    }
    let kept = &s[..end];
    let mid_word =
        !s[end..].starts_with(char::is_whitespace) && !kept.ends_with(char::is_whitespace);
    let kept = match kept.rfind(char::is_whitespace) {
        Some(i) if mid_word && limits.len(&kept[..i]) * 4 >= max * 3 => &kept[..i],
        _ => kept,
    };
    kept.trim_end_matches(|c: char| c == '.' || c.is_whitespace())
        .to_owned()
}

pub fn part_path(dest: &Path) -> PathBuf {
    let mut s = dest.as_os_str().to_owned();
    s.push(".mdm.part");
    PathBuf::from(s)
}

pub fn unique_path(dir: &Path, name: &str) -> PathBuf {
    let taken = |p: &Path| {
        p.exists()
            || part_path(p).exists()
            || crate::state::state_path(p).exists()
            || is_reserved(p)
    };
    let first = dir.join(name);
    if !taken(&first) {
        return first;
    }
    let (stem, ext) = match name.rfind('.') {
        Some(i) if i > 0 => (&name[..i], &name[i..]),
        _ => (name, ""),
    };
    (1u32..)
        .map(|n| dir.join(format!("{stem} ({n}){ext}")))
        .find(|p| !taken(p))
        .expect("unbounded search finds a free name")
}

pub fn replacing_path(dir: &Path, name: &str) -> PathBuf {
    let first = dir.join(name);
    if first.is_dir()
        || part_path(&first).exists()
        || crate::state::state_path(&first).exists()
        || is_reserved(&first)
    {
        unique_path(dir, name)
    } else {
        first
    }
}

fn active() -> &'static Mutex<HashSet<PathBuf>> {
    static ACTIVE: OnceLock<Mutex<HashSet<PathBuf>>> = OnceLock::new();
    ACTIVE.get_or_init(Default::default)
}

fn is_reserved(p: &Path) -> bool {
    active().lock().unwrap().contains(p)
}

fn stem_reserved(dir: &Path, stem: &str) -> bool {
    let stem = stem.to_lowercase();
    let prefix = format!("{stem}.");
    active().lock().unwrap().iter().any(|p| {
        p.parent() == Some(dir)
            && p.file_name().is_some_and(|n| {
                let n = n.to_string_lossy().to_lowercase();
                n == stem || n.starts_with(&prefix)
            })
    })
}

#[derive(Debug)]
pub struct Reservation(PathBuf);

impl Drop for Reservation {
    fn drop(&mut self) {
        active().lock().unwrap().remove(&self.0);
    }
}

pub fn reserve(dest: &Path) -> Option<Reservation> {
    active()
        .lock()
        .unwrap()
        .insert(dest.to_owned())
        .then(|| Reservation(dest.to_owned()))
}

fn clearings() -> &'static (Mutex<std::collections::HashMap<String, usize>>, Condvar) {
    static CLEARING: OnceLock<(Mutex<std::collections::HashMap<String, usize>>, Condvar)> =
        OnceLock::new();
    CLEARING.get_or_init(Default::default)
}

fn clearing_key(dir: &Path) -> String {
    dir.components()
        .collect::<PathBuf>()
        .to_string_lossy()
        .to_lowercase()
}

#[derive(Debug)]
pub struct Clearing(String);

impl Drop for Clearing {
    fn drop(&mut self) {
        let (map, done) = clearings();
        let mut map = map.lock().unwrap();
        if let Some(n) = map.get_mut(&self.0) {
            *n -= 1;
            if *n == 0 {
                map.remove(&self.0);
            }
        }
        done.notify_all();
    }
}

pub fn clear(place: &Path) -> Clearing {
    let key = clearing_key(place.parent().unwrap_or(Path::new("")));
    *clearings()
        .0
        .lock()
        .unwrap()
        .entry(key.clone())
        .or_default() += 1;
    Clearing(key)
}

pub fn being_cleared(dir: &Path) -> bool {
    clearings()
        .0
        .lock()
        .unwrap()
        .contains_key(&clearing_key(dir))
}

pub fn wait_cleared(dir: &Path) {
    let key = clearing_key(dir);
    let (map, done) = clearings();
    let map = map.lock().unwrap();
    let _unused = done.wait_while(map, |m| m.contains_key(&key)).unwrap();
}

fn settlings() -> &'static (Mutex<std::collections::HashMap<PathBuf, usize>>, Condvar) {
    static SETTLING: OnceLock<(Mutex<std::collections::HashMap<PathBuf, usize>>, Condvar)> =
        OnceLock::new();
    SETTLING.get_or_init(Default::default)
}

#[derive(Debug)]
pub struct Settling(PathBuf);

impl Drop for Settling {
    fn drop(&mut self) {
        let (map, done) = settlings();
        let mut map = map.lock().unwrap();
        if let Some(n) = map.get_mut(&self.0) {
            *n -= 1;
            if *n == 0 {
                map.remove(&self.0);
            }
        }
        done.notify_all();
    }
}

pub fn settling(dest: &Path) -> Settling {
    *settlings()
        .0
        .lock()
        .unwrap()
        .entry(dest.to_owned())
        .or_default() += 1;
    Settling(dest.to_owned())
}

pub fn is_settling(dest: &Path) -> bool {
    settlings().0.lock().unwrap().contains_key(dest)
}

pub fn wait_settled(dest: &Path) {
    let (map, done) = settlings();
    let map = map.lock().unwrap();
    let _unused = done.wait_while(map, |m| m.contains_key(dest)).unwrap();
}

pub fn wait_all_settled(until: std::time::Instant) -> usize {
    let (map, done) = settlings();
    let mut map = map.lock().unwrap();
    loop {
        let left = map.values().sum();
        let now = std::time::Instant::now();
        if left == 0 || now >= until {
            return left;
        }
        map = done.wait_timeout(map, until - now).unwrap().0;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_stem_is_free_for_every_extension() {
        let dir = tempfile::tempdir().unwrap();
        let d = dir.path();
        let none = |_: &str| false;
        assert_eq!(stem_destination(d, "Song.mp3", none), d.join("Song.mp3"));
        std::fs::write(d.join("song.M4A"), b"the user's").unwrap();
        assert_eq!(
            stem_destination(d, "Song.mp3", none),
            d.join("Song (1).mp3")
        );
        std::fs::write(d.join("Song (1).webm.part"), b"").unwrap();
        assert_eq!(
            stem_destination(d, "Song.mp3", none),
            d.join("Song (2).mp3")
        );
        assert_eq!(
            stem_destination(d, "Song.mp3", |s| s == "Song (2)"),
            d.join("Song (3).mp3")
        );
        let other = tempfile::tempdir().unwrap();
        std::fs::write(other.path().join("Song extra.mp3"), b"").unwrap();
        std::fs::write(other.path().join("Songs.m4a"), b"").unwrap();
        assert_eq!(
            stem_destination(other.path(), "Song.mp3", none),
            other.path().join("Song.mp3")
        );
    }

    #[test]
    fn a_stem_guess_is_the_name_before_the_folder_answers() {
        let dir = tempfile::tempdir().unwrap();
        let d = dir.path().join("not there yet");
        let long = format!("{}.mp4", "t".repeat(400));
        let none = |_: &str| false;
        let guessed = stem_guess(&d, &long, false);
        std::fs::create_dir(&d).unwrap();
        assert_eq!(guessed, stem_destination(&d, &long, none));
        assert!(guessed.file_name().unwrap().len() < long.len());
        assert_eq!(stem_guess(&d, "Talk.mp4", true), d.join("Talk.mp4"));
        std::fs::write(d.join("Talk.webm"), b"").unwrap();
        assert_eq!(stem_guess(&d, "Talk.mp4", false), d.join("Talk.mp4"));
    }

    #[test]
    fn a_folder_being_cleared_is_waited_for() {
        let dir = tempfile::tempdir().unwrap();
        let d = dir.path().join("Clear");
        let one = clear(&d.join("a.bin"));
        let two = clear(&d.join("b.bin"));
        let upper = PathBuf::from(d.to_string_lossy().to_uppercase());
        assert!(being_cleared(&d) && being_cleared(&upper));
        assert!(!being_cleared(dir.path()));
        assert!(!is_reserved(&d.join("a.bin")));
        let (tx, rx) = std::sync::mpsc::channel();
        let waiting = d.clone();
        std::thread::spawn(move || {
            wait_cleared(&waiting);
            let _ = tx.send(());
        });
        let wait = std::time::Duration::from_millis(200);
        assert!(rx.recv_timeout(wait).is_err(), "waits");
        drop(one);
        assert!(rx.recv_timeout(wait).is_err(), "for every delete there");
        drop(two);
        rx.recv_timeout(std::time::Duration::from_secs(10)).unwrap();
        assert!(!being_cleared(&d));
        wait_cleared(&d);
    }

    #[test]
    fn a_held_name_takes_its_stem() {
        let dir = tempfile::tempdir().unwrap();
        let d = dir.path();
        let none = |_: &str| false;
        let held = reserve(&d.join("Talk.MP4")).unwrap();
        assert_eq!(
            stem_destination(d, "talk.webm", none),
            d.join("talk (1).webm")
        );
        let mut stems = Stems::new(d, []);
        assert_eq!(stems.pick("Talk.mkv"), d.join("Talk (1).mkv"));
        let elsewhere = tempfile::tempdir().unwrap();
        assert_eq!(
            stem_destination(elsewhere.path(), "Talk.webm", none),
            elsewhere.path().join("Talk.webm")
        );
        drop(held);
        assert_eq!(stem_destination(d, "Talk.webm", none), d.join("Talk.webm"));
    }

    #[test]
    fn many_stems_into_one_folder() {
        let dir = tempfile::tempdir().unwrap();
        let d = dir.path();
        std::fs::write(d.join("song.M4A"), b"the user's").unwrap();
        std::fs::write(d.join("Song (1).webm.part"), b"").unwrap();
        std::fs::write(d.join("Songs.m4a"), b"").unwrap();
        let mut stems = Stems::new(d, ["Song (2)".to_owned()]);
        assert_eq!(stems.pick("Song.mp4"), d.join("Song (3).mp4"));
        assert_eq!(stems.pick("Song.mp4"), d.join("Song (4).mp4"));
        assert_eq!(stems.pick("Songs.mp3"), d.join("Songs (1).mp3"));
        assert_eq!(stems.pick("Song extra.mp4"), d.join("Song extra.mp4"));
        fn pick_all((mut stems, n): (Stems, usize)) -> Stems {
            for i in 0..n {
                stems.pick(&format!("Video {}.mp4", i % (n / 2)));
            }
            stems
        }
        stems = pick_all((stems, 5000));
        assert_eq!(stems.pick("Video 7.mp4"), d.join("Video 7 (2).mp4"));
        mdm_labserver::growth::assert_linear(500, |n| (Stems::new(d, []), n), pick_all);
    }

    #[test]
    fn names_shrink_to_fit_a_deep_folder() {
        let deep = PathBuf::from(format!(r"C:\{}", "d".repeat(200)));
        let name = fit_name(&deep, &format!("{}.zip", "n".repeat(100))).unwrap();
        assert!(name.ends_with(".zip"), "{name}");
        let dest = deep.join(&name);
        assert!(path_fits(&dest));
        let limits = Limits::here();
        assert!(limits.len(&dest.to_string_lossy()) + SIDECAR + DUPLICATE <= limits.path);
        assert_eq!(
            fit_name(Path::new(r"C:\dl"), "a.zip").as_deref(),
            Some("a.zip")
        );
    }

    #[test]
    fn a_token_named_download_fits_its_folder() {
        let dir = PathBuf::from(r"C:\Users\someone\Downloads");
        let token = format!("ag1.{}", "eyJhcyI6MTMzMTY5LCJjIjoiQU41WUMybVpz".repeat(12));
        let dest = destination(&dir, &sanitize(&token));
        assert!(path_fits(&dest), "{}", dest.display());
        assert_eq!(dest.parent(), Some(dir.as_path()));
        let named = destination(&dir, &format!("{}.zip", "x".repeat(300)));
        assert!(path_fits(&named) && named.extension().is_some_and(|e| e == "zip"));
    }

    #[cfg(windows)]
    #[test]
    fn a_folder_too_deep_for_any_name_is_refused() {
        let deeper = PathBuf::from(format!(r"C:\{}", "d".repeat(240)));
        assert_eq!(fit_name(&deeper, "a.zip"), None);
        assert!(!path_fits(&deeper.join("a-longer-file-name.zip")));
    }

    #[test]
    fn long_names_are_clamped_keeping_the_extension() {
        let long = format!("{}.mp4", "a".repeat(400));
        let s = sanitize(&long);
        assert!(s.encode_utf16().count() <= MAX_NAME);
        assert!(s.ends_with(".mp4"));
    }

    #[test]
    fn fit_name_never_leaves_trailing_space_or_dot() {
        let dir = Path::new("/tmp/downloads");
        for raw in [
            "Folder. ".to_owned(),
            format!("{}   ...", "Folder ".repeat(40)),
            format!("{}. Vol 2 ", "Episode ".repeat(35)),
            format!("{}.", "Archive".repeat(40)),
            format!("{} .mp4", "Video ".repeat(40)),
        ] {
            let fitted = fit_name(dir, &raw).unwrap();
            assert!(
                !fitted.ends_with(['.', ' ']),
                "shortened name {fitted:?} ended with a dot or space"
            );
        }
    }

    #[test]
    fn fit_name_never_returns_empty_or_escapes_folder() {
        let dir = Path::new(r"C:\Users\someone\Downloads");
        let room = WINDOWS.room(dir, SIDECAR + DUPLICATE).unwrap();
        assert!(room < MAX_NAME);

        for raw in [
            format!("{}a.txt", ".".repeat(room + 3)),
            format!(".{}a.txt", " ".repeat(room + 2)),
            format!("{}a", ".".repeat(room + 3)),
        ] {
            let sanitized = sanitize(&raw);
            let fitted = fit_name_in(dir, &sanitized, WINDOWS).unwrap();
            assert!(!fitted.is_empty(), "empty fitted name for {raw:?}");
            assert!(fitted != "." && fitted != "..", "{fitted:?}");
            assert!(
                !fitted.ends_with(|c: char| c == '.' || c.is_whitespace()),
                "{fitted:?}"
            );
            assert!(
                WINDOWS.fit(&dir.join(&fitted), SIDECAR + DUPLICATE),
                "{fitted:?}"
            );
            assert_eq!(dir.join(&fitted).parent(), Some(dir), "{fitted:?}");
        }

        for raw in ["...", ". . .", "   "] {
            let fitted = fit_name_in(dir, raw, WINDOWS).unwrap();
            assert!(!fitted.is_empty() && fitted != "." && fitted != "..");
            assert_eq!(dir.join(&fitted).parent(), Some(dir));
        }
        let tight = PathBuf::from(format!(
            r"C:\{}",
            "d".repeat(WINDOWS.path - 3 - 1 - SIDECAR - DUPLICATE - MIN_NAME)
        ));
        assert_eq!(WINDOWS.room(&tight, SIDECAR + DUPLICATE), Some(MIN_NAME));
        let tight_raw = sanitize(&format!("{}a.abcdefghijklmno", ".".repeat(MIN_NAME + 5)));
        let tight_fitted = fit_name_in(&tight, &tight_raw, WINDOWS).unwrap();
        assert!(!tight_fitted.is_empty(), "{tight_fitted:?}");
        assert!(
            WINDOWS.fit(&tight.join(&tight_fitted), SIDECAR + DUPLICATE),
            "{tight_fitted:?}"
        );
        assert_eq!(tight.join(&tight_fitted).parent(), Some(tight.as_path()));

        #[cfg(windows)]
        if !long_paths() {
            let escaped = sanitize(&format!("{}a.txt", ".".repeat(room + 3)));
            let guessed = guess(dir, &escaped);
            assert_eq!(
                guessed.parent(),
                Some(dir),
                "guess escaped folder: {}",
                guessed.display()
            );
        }
    }

    #[test]
    fn fit_name_and_fit_stem_never_produce_windows_reserved_names() {
        let win_dir = Path::new(r"C:\Users\someone\Downloads");
        let linux_dir = Path::new("/home/someone/Videos");
        let name_room = WINDOWS.room(win_dir, SIDECAR + DUPLICATE).unwrap();
        let linux_stem_room = LINUX.room(linux_dir, DUPLICATE + HELPER_FILES).unwrap();

        for device in [
            "CON", "PRN", "AUX", "NUL", "COM1", "LPT1", "CONIN$", "CONOUT$", "COM¹", "LPT³",
        ] {
            let raw = format!("{device}{}x.txt", " ".repeat(name_room - 2));
            let sanitized = sanitize(&raw);
            assert!(!is_windows_reserved(&sanitized), "{sanitized:?}");
            let fitted = fit_name_in(win_dir, &sanitized, WINDOWS).unwrap();
            assert!(
                !is_windows_reserved(&fitted),
                "fit_name produced reserved device name {fitted:?}"
            );
            assert!(
                WINDOWS.fit(&win_dir.join(&fitted), SIDECAR + DUPLICATE),
                "{fitted:?}"
            );

            let raw_vid = format!("{device}{}x.mp4", " ".repeat(linux_stem_room + 3));
            let sanitized_vid = sanitize(&raw_vid);
            assert!(!is_windows_reserved(&sanitized_vid), "{sanitized_vid:?}");
            for (d, limits) in [(win_dir, WINDOWS), (linux_dir, LINUX)] {
                let fitted_vid = fit_stem_in(d, &sanitized_vid, limits).unwrap();
                assert!(
                    !is_windows_reserved(&fitted_vid),
                    "fit_stem produced reserved device name {fitted_vid:?}"
                );
                assert!(every_file_fits(d, &fitted_vid, limits), "{fitted_vid:?}");
            }
        }

        let tight = PathBuf::from(format!(
            r"C:\{}",
            "d".repeat(WINDOWS.path - 3 - 1 - SIDECAR - DUPLICATE - MIN_NAME)
        ));
        let tight_raw = sanitize(&format!("COM1{}x.abcdefghijklmno", " ".repeat(25)));
        let tight_fitted = fit_name_in(&tight, &tight_raw, WINDOWS).unwrap();
        assert!(!is_windows_reserved(&tight_fitted), "{tight_fitted:?}");
        assert!(
            WINDOWS.fit(&tight.join(&tight_fitted), SIDECAR + DUPLICATE),
            "{tight_fitted:?}"
        );

        let word_dir = PathBuf::from(format!(
            r"C:\{}",
            "d".repeat(WINDOWS.path - 3 - 1 - SIDECAR - DUPLICATE - 22)
        ));
        let word_raw = sanitize("CONOUT$ report.abcdefghijkl");
        assert!(!is_windows_reserved(&word_raw));
        let word_fitted = fit_name_in(&word_dir, &word_raw, WINDOWS).unwrap();
        assert!(!is_windows_reserved(&word_fitted), "{word_fitted:?}");
        assert!(
            WINDOWS.fit(&word_dir.join(&word_fitted), SIDECAR + DUPLICATE),
            "{word_fitted:?}"
        );

        let full_stem = format!("CON.{}.mp4", "a".repeat(200));
        let fitted_full = fit_stem_in(win_dir, &full_stem, WINDOWS).unwrap();
        assert!(!is_windows_reserved(&fitted_full), "{fitted_full:?}");
        assert!(
            every_file_fits(win_dir, &fitted_full, WINDOWS),
            "{fitted_full:?}"
        );

        let at_max = format!("CON.{}", "a".repeat(MAX_NAME - 4));
        let sanitized_max = sanitize(&at_max);
        assert!(!is_windows_reserved(&sanitized_max), "{sanitized_max:?}");
        assert!(
            Limits::here().len(&sanitized_max) <= MAX_NAME,
            "sanitized len {} > {MAX_NAME}",
            Limits::here().len(&sanitized_max)
        );
    }

    proptest::proptest! {
        #[test]
        fn fitted_names_always_preserve_safety_invariants(
            raw in "[\\. CONPRNAUXL123456789¹²³$a-z\u{00A0}é👍]{0,280}",
            room in MIN_NAME..=MAX_NAME,
            use_windows in proptest::bool::ANY,
        ) {
            let limits = if use_windows { WINDOWS } else { LINUX };
            let sanitized = sanitize(&raw);

            let clamped = clamp_to(&sanitized, room, limits);
            proptest::prop_assert!(!clamped.is_empty());
            proptest::prop_assert!(clamped != "." && clamped != "..");
            proptest::prop_assert!(!clamped.ends_with(|c: char| c == '.' || c.is_whitespace()));
            proptest::prop_assert!(!is_windows_reserved(&clamped));
            proptest::prop_assert!(limits.len(&clamped) <= room);

            let dir = if use_windows {
                let pad = WINDOWS.path.saturating_sub(3 + 1 + DUPLICATE + HELPER_FILES + room);
                PathBuf::from(format!(r"C:\{}", "d".repeat(pad)))
            } else {
                PathBuf::from("/home/someone/Videos")
            };
            if let Some(fitted_stem) = fit_stem_in(&dir, &sanitized, limits) {
                let (stem, _) = stem_and_ext(&fitted_stem);
                proptest::prop_assert!(!fitted_stem.is_empty());
                proptest::prop_assert!(fitted_stem != "." && fitted_stem != "..");
                proptest::prop_assert!(!fitted_stem.ends_with(|c: char| c == '.' || c.is_whitespace()));
                proptest::prop_assert!(!is_windows_reserved(&fitted_stem));
                proptest::prop_assert!(!stem.is_empty());
                proptest::prop_assert!(every_file_fits(&dir, &fitted_stem, limits));
            }
        }
    }

    #[test]
    fn all_reserved_device_names() {
        for n in [
            "CONIN$.txt",
            "conout$",
            "COM¹.log",
            "LPT³",
            "com9.txt",
            "nul",
        ] {
            assert!(sanitize(n).starts_with('_'), "{n}");
        }
        assert_eq!(sanitize("COMPUTER.txt"), "COMPUTER.txt");
    }

    #[test]
    fn one_destination_one_download() {
        let p = std::env::temp_dir().join("mdm-reserve-test.bin");
        let a = reserve(&p).expect("free");
        assert!(reserve(&p).is_none(), "second download refused");
        let other = unique_path(&std::env::temp_dir(), "mdm-reserve-test.bin");
        assert_ne!(other, p, "unique_path skips reserved names");
        drop(a);
        assert!(reserve(&p).is_some(), "released when dropped");
    }

    fn url(s: &str) -> Url {
        Url::parse(s).unwrap()
    }

    #[test]
    fn header_wins_over_url() {
        let u = url("http://x/a/b.zip");
        assert_eq!(
            file_name(Some("attachment; filename=\"movie.mp4\""), &u),
            "movie.mp4"
        );
        assert_eq!(
            file_name(
                Some("attachment; filename*=UTF-8''na%C3%AFve%20file.txt"),
                &u
            ),
            "naïve file.txt"
        );
        assert_eq!(file_name(None, &u), "b.zip");
        assert_eq!(file_name(Some("inline"), &u), "b.zip");
    }

    #[test]
    fn the_encoded_name_wins_over_its_ascii_fallback() {
        let u = url("http://x/get?id=7");
        let name = "تقرير-été-日本.zip";
        let encoded: String =
            percent_encoding::utf8_percent_encode(name, percent_encoding::NON_ALPHANUMERIC)
                .to_string();
        for cd in [
            format!("attachment; filename=\"report.zip\"; filename*=UTF-8''{encoded}"),
            format!("attachment; filename*=utf-8''{encoded}; filename=report.zip"),
            format!("attachment; FILENAME*=UTF-8'ar'{encoded}; Filename=\"report.zip\""),
            format!("attachment; filename*=\"UTF-8''{encoded}\""),
        ] {
            assert_eq!(file_name(Some(&cd), &u), name, "{cd}");
            assert_eq!(disposition_name(&cd).as_deref(), Some(name), "{cd}");
        }
        assert_eq!(
            file_name(
                Some("attachment; filename*=ISO-8859-1''caf%E9%20cr%E8me.txt"),
                &u
            ),
            "café crème.txt"
        );
        for cd in [
            "attachment; filename=\"plain.txt\"; filename*=KOI8-R''%C1%C2.txt",
            "attachment; filename=\"plain.txt\"; filename*=UTF-8''%FF%FE.txt",
            "attachment; filename=\"plain.txt\"; filename*=broken",
        ] {
            assert_eq!(file_name(Some(cd), &u), "plain.txt", "{cd}");
        }
    }

    #[test]
    fn plain_names_are_unquoted_and_decoded() {
        let u = url("http://x/a.bin");
        let n = |cd: &str| file_name(Some(cd), &u);
        assert_eq!(n("attachment; filename=\"a; b.zip\"; size=3"), "a; b.zip");
        assert_eq!(
            n(r#"attachment; filename="say \"hi\".txt""#),
            "say _hi_.txt"
        );
        assert_eq!(n("attachment; filename=  spaced.txt  ; x=1"), "spaced.txt");
        assert_eq!(n("filename=no-type.pdf"), "no-type.pdf");
        assert_eq!(
            n("attachment; filename=\"%E6%97%A5%E6%9C%AC.txt\""),
            "日本.txt"
        );
        assert_eq!(n("attachment; filename=\"été.mp3\""), "été.mp3");
        assert_eq!(n("attachment; filename=\"\""), "a.bin");
        assert_eq!(n("attachment"), "a.bin");
    }

    #[test]
    fn plain_names_are_decoded_as_browsers_do() {
        let u = url("http://x/download");
        let n = |cd: &str| file_name(Some(cd), &u);
        for (cd, want) in [
            ("attachment; filename=\"My%20Report.pdf\"", "My Report.pdf"),
            (
                "attachment; filename=My%20Report%20v3.pdf",
                "My Report v3.pdf",
            ),
            (
                "attachment; filename=\"%E6%8A%A5%E5%91%8A%20v4.pdf\"",
                "报告 v4.pdf",
            ),
            ("attachment; filename=\"100%25 sure.txt\"", "100% sure.txt"),
            (
                "attachment; filename=\"50%off sale.txt\"",
                "50%off sale.txt",
            ),
            ("attachment; filename=\"a+b report.pdf\"", "a+b report.pdf"),
            (
                "attachment; filename=\"caf%E9 menu.txt\"",
                "caf%E9 menu.txt",
            ),
            (
                "attachment; filename=\"=?UTF-8?B?5oql5ZGKIHY1LnBkZg==?=\"",
                "报告 v5.pdf",
            ),
            (
                "attachment; filename=\"=?utf-8?q?My_Report_=E2=80=93_v6.pdf?=\"",
                "My Report – v6.pdf",
            ),
            (
                "attachment; filename=\"Report =?UTF-8?B?5oql5ZGK?= v7.pdf\"",
                "Report 报告 v7.pdf",
            ),
            (
                "attachment; filename=\"=?UTF-8?Q?My_?= =?UTF-8?Q?Report.pdf?=\"",
                "My Report.pdf",
            ),
            (
                "attachment; filename=\"=?ISO-8859-1?Q?caf=E9.txt?=\"",
                "café.txt",
            ),
            (
                "attachment; filename=\"=?KOI8-R?Q?=C1.txt?=\"",
                "=_KOI8-R_Q_=C1.txt_=",
            ),
            (
                "attachment; filename=\"=?UTF-8?B?not base64?=\"",
                "=_UTF-8_B_not base64_=",
            ),
            (
                "attachment; filename*=UTF-8''100%2525%20double.txt",
                "100%25 double.txt",
            ),
            (
                "attachment; filename=\"a%2Fb report.pdf\"",
                "a_b report.pdf",
            ),
            (
                "attachment; filename=\"..%2F..%5cevil.exe\"",
                ".._.._evil.exe",
            ),
            ("attachment; filename*=UTF-8''a%2Fb%5Cc.pdf", "a_b_c.pdf"),
            ("attachment; filename=\"a/b report.pdf\"", "b report.pdf"),
            ("attachment; filename=\"%2E%2E\"", "download"),
        ] {
            assert_eq!(n(cd), want, "{cd}");
        }
    }

    #[test]
    fn format_characters_are_removed() {
        assert_eq!(sanitize("invoice\u{202E}fdp.exe"), "invoicefdp.exe");
        for c in [
            '\u{200E}',
            '\u{200F}',
            '\u{202A}',
            '\u{202B}',
            '\u{202C}',
            '\u{202D}',
            '\u{2066}',
            '\u{2067}',
            '\u{2068}',
            '\u{2069}',
            '\u{200B}',
            '\u{200C}',
            '\u{200D}',
            '\u{FEFF}',
            '\u{061C}',
            '\u{00AD}',
            '\u{E0041}',
        ] {
            assert_eq!(
                sanitize(&format!("a{c}b.txt")),
                "ab.txt",
                "U+{:04X}",
                c as u32
            );
        }
        assert_eq!(sanitize("\u{202E}\u{200B}"), "download");
        assert_eq!(
            file_name(
                Some("attachment; filename*=UTF-8''photo%E2%80%AEgnp.scr"),
                &url("http://x/")
            ),
            "photognp.scr"
        );
        assert_eq!(sanitize("تقرير-été-日本.zip"), "تقرير-été-日本.zip");
    }

    fn named(u: &str, a: Answer) -> String {
        answer_name(&url(u), &a)
    }

    fn typed(content_type: &str) -> Answer<'_> {
        Answer {
            content_type: Some(content_type),
            ..Answer::default()
        }
    }

    #[test]
    fn a_scripts_answer_takes_its_types_extension() {
        let mp4 = typed("video/mp4");
        assert_eq!(named("http://x/stream.php?id=7", mp4), "stream.mp4");
        assert_eq!(
            named(
                "http://x/v/remote_control.php?a=1",
                typed("video/mp4; codecs=avc1")
            ),
            "remote_control.mp4"
        );
        assert_eq!(named("http://x/get.aspx", typed("audio/mpeg")), "get.mp3");
        assert_eq!(named("http://x/dl.cgi", typed("application/pdf")), "dl.pdf");
        assert_eq!(named("http://x/watch.html", mp4), "watch.mp4");
        assert_eq!(named("http://x/media/123456", mp4), "123456.mp4");
        assert_eq!(
            named("http://x/videoplayback?itag=18", mp4),
            "videoplayback.mp4"
        );
        assert_eq!(named("http://x/", mp4), "download.mp4");
        assert_eq!(
            named("http://x/stream.php", typed("text/html")),
            "stream.php"
        );
        assert_eq!(
            named("http://x/stream.php", typed("application/octet-stream")),
            "stream.php"
        );
        assert_eq!(
            named("http://x/stream.php", Answer::default()),
            "stream.php"
        );
    }

    #[test]
    fn a_scripts_file_value_names_it() {
        let u = "http://x/baigiang/stream.php?file=FL262-1E01-4.mp4&token=abc";
        assert_eq!(file_name(None, &url(u)), "FL262-1E01-4.mp4");
        assert_eq!(named(u, typed("video/mp4")), "FL262-1E01-4.mp4");
        assert_eq!(
            file_name(None, &url("http://x/get.php?filename=a%2Fb%2Fclip.webm")),
            "clip.webm"
        );
        assert_eq!(
            file_name(None, &url("http://x/get.php?file=notes")),
            "get.php"
        );
        assert_eq!(
            file_name(None, &url("http://x/files/movie.mkv?file=other.mp4")),
            "movie.mkv"
        );
        let titled = Answer {
            title: Some("Lecture one"),
            ..typed("video/mp4")
        };
        assert_eq!(named(u, titled), "FL262-1E01-4.mp4");
    }

    #[test]
    fn the_servers_name_wins_over_type_and_title() {
        let a = Answer {
            disposition: Some("attachment; filename=\"Lecture 1.mp4\""),
            content_type: Some("video/webm"),
            sniffed: Some("mkv"),
            title: Some("A page"),
        };
        assert_eq!(
            named("http://x/stream.php?file=other.mp4", a),
            "Lecture 1.mp4"
        );
    }

    #[test]
    fn real_names_are_left_alone() {
        let a = Answer {
            content_type: Some("video/webm"),
            sniffed: Some("mkv"),
            title: Some("A page"),
            ..Answer::default()
        };
        assert_eq!(named("http://x/clip.mp4", a), "clip.mp4");
        assert_eq!(named("http://x/setup.zip", typed("video/mp4")), "setup.zip");
        assert_eq!(named("http://x/my%20file.iso", a), "my file.iso");
    }

    #[test]
    fn a_dangerous_extension_is_never_introduced() {
        for t in [
            "application/x-msdownload",
            "application/x-msdos-program",
            "application/x-sh",
            "application/javascript",
            "application/hta",
            "application/x-ms-shortcut",
            "text/html",
        ] {
            assert_eq!(named("http://x/get.php", typed(t)), "get.php", "{t}");
            assert_eq!(named("http://x/123", typed(t)), "123", "{t}");
        }
        for v in [
            "setup.exe",
            "run.bat",
            "x.scr",
            "a.lnk",
            "b.ps1",
            "c.js",
            "d.hta",
            "e.msi",
        ] {
            assert_eq!(
                file_name(None, &url(&format!("http://x/get.php?file={v}"))),
                "get.php"
            );
        }
        let runs = [
            "exe", "bat", "cmd", "com", "scr", "msi", "lnk", "ps1", "js", "vbs", "hta",
        ];
        for (_, e) in TYPES {
            assert!(!runs.contains(e), "{e}");
        }
        assert_eq!(
            named(
                "http://x/v.php",
                Answer {
                    sniffed: Some("exe"),
                    ..Answer::default()
                }
            ),
            "v.php"
        );
    }

    #[test]
    fn a_meaningless_name_takes_the_pages_title() {
        let t = |title| Answer {
            title: Some(title),
            ..typed("video/mp4")
        };
        assert_eq!(
            named("http://x/remote_control.php?id=9", t("A clip: part 1/2")),
            "A clip part 1 2.mp4"
        );
        assert_eq!(named("http://x/videoplayback", t("Talk")), "Talk.mp4");
        assert_eq!(
            named("http://x/v/aGVsbG8gd29ybGQgdGhpcyBpcyBh.mp4", t("Talk")),
            "Talk.mp4"
        );
        assert_eq!(named("http://x/clip.mp4", t("Talk")), "clip.mp4");
        assert_eq!(
            named("http://x/5664c3610ae92f1b9c0a3dc88d94ece2.mp4", t("Talk")),
            "Talk.mp4"
        );
        assert_eq!(
            named("http://x/MicrosoftEdgeEnterpriseX64Video.mp4", t("Talk")),
            "MicrosoftEdgeEnterpriseX64Video.mp4"
        );
        assert!(means_nothing("5664c3610ae92f1b9c0a3dc88d94ece2.mkv"));
        for name in [
            "MicrosoftEdgeEnterpriseX64.msi",
            "VirtualBoxGuestAdditions7012.iso",
            "WINDOWS10PROX64ENGLISHISO.iso",
            "WhatsAppDesktopInstallerX64.exe",
            "DaVinciResolveStudioSetup.zip",
        ] {
            assert!(!means_nothing(name), "{name}");
        }
        assert_eq!(named("http://x/stream.php", t("  ")), "stream.mp4");
        let untyped = Answer {
            title: Some("Talk"),
            ..Answer::default()
        };
        assert_eq!(named("http://x/stream.php", untyped), "Talk.php");
        assert_eq!(named("http://x/12345", untyped), "Talk");
        let sniffed = Answer {
            sniffed: Some("webm"),
            ..untyped
        };
        assert_eq!(named("http://x/stream.php", sniffed), "Talk.webm");
    }

    #[test]
    fn the_extension_names_media_as_the_engine_does() {
        let cases: serde_json::Value =
            serde_json::from_str(include_str!("../tests/data/media-names.json")).unwrap();
        for c in cases["cases"].as_array().unwrap() {
            let text = |i: usize| c[i].as_str().unwrap();
            let (mime, title) = (text(1).to_owned(), text(2).to_owned());
            let a = Answer {
                content_type: Some(mime.as_str()).filter(|s| !s.is_empty()),
                title: Some(title.as_str()).filter(|s| !s.is_empty()),
                ..Answer::default()
            };
            assert_eq!(named(text(0), a), text(3), "{c}");
        }
    }

    #[test]
    fn titles_are_cleaned() {
        assert_eq!(clean_title("  a  b\t c  "), "a b c");
        assert_eq!(clean_title("Who? Me: <yes>|no*"), "Who Me yes no");
        assert_eq!(clean_title("End..."), "End");
        assert_eq!(clean_title("x\u{202E}y"), "xy");
        assert_eq!(clean_title(&"é".repeat(200)).chars().count(), 150);
    }

    #[test]
    fn bytes_say_their_type() {
        let mut mp4 = vec![0, 0, 0, 0x20];
        mp4.extend_from_slice(b"ftypisom\0\0\x02\0");
        assert_eq!(sniff(&mp4), Some("mp4"));
        assert_eq!(sniff(b"\0\0\0\x20ftypM4A \0\0"), Some("m4a"));
        assert_eq!(sniff(b"\0\0\0\x14ftypqt  "), Some("mov"));
        assert_eq!(
            sniff(b"\x1A\x45\xDF\xA3\x9F\x42\x86\x81\x01\x42\x82\x84webm"),
            Some("webm")
        );
        assert_eq!(sniff(b"\x1A\x45\xDF\xA3\x42\x82\x88matroska"), Some("mkv"));
        assert_eq!(sniff(b"OggS\0\x02"), Some("ogg"));
        assert_eq!(sniff(b"fLaC\0\0\0\x22"), Some("flac"));
        assert_eq!(sniff(b"ID3\x04\0\0"), Some("mp3"));
        assert_eq!(sniff(&[0xFF, 0xFB, 0x90, 0x64]), Some("mp3"));
        assert_eq!(sniff(&[0xFF, 0xF1, 0x50, 0x80]), Some("aac"));
        assert_eq!(sniff(b"RIFF\0\0\0\0WAVEfmt "), Some("wav"));
        assert_eq!(sniff(b"RIFF\0\0\0\0AVI LIST"), Some("avi"));
        assert_eq!(sniff(b"FLV\x01\x05"), Some("flv"));
        assert_eq!(sniff(b"<!doctype html>"), None);
        assert_eq!(sniff(b"MZ\x90\0\x03\0"), None);
        assert_eq!(sniff(&[0xFF, 0xFE, 0x3C, 0x00]), None);
        assert_eq!(sniff(b""), None);
        for e in [
            "mp4", "m4a", "mov", "3gp", "webm", "mkv", "ogg", "flac", "mp3", "aac", "wav",
        ] {
            assert!(is_typed_extension(e), "{e}");
        }
        assert!(is_typed_extension("avi") && is_typed_extension("flv"));
    }

    #[test]
    fn bytes_are_looked_at_only_when_nothing_else_says() {
        let u = url("http://x/stream.php?id=1");
        assert!(needs_sniff(&u, None, None));
        assert!(needs_sniff(&u, None, Some("application/octet-stream")));
        assert!(!needs_sniff(&u, None, Some("video/mp4")));
        assert!(!needs_sniff(&u, Some("attachment; filename=a.bin"), None));
        assert!(!needs_sniff(&url("http://x/a.zip"), None, None));
        assert!(!needs_sniff(&url("http://x/s.php?file=c.mp4"), None, None));
    }

    #[test]
    fn url_fallbacks() {
        assert_eq!(
            file_name(None, &url("http://x/dir/my%20file.iso?x=1")),
            "my file.iso"
        );
        assert_eq!(file_name(None, &url("http://x/")), "download");
    }

    #[test]
    fn sanitizes() {
        assert_eq!(
            file_name(
                Some("attachment; filename=\"../../evil.exe\""),
                &url("http://x/")
            ),
            "evil.exe"
        );
        assert_eq!(sanitize("a<b>c:d?.txt"), "a_b_c_d_.txt");
        assert_eq!(sanitize("con.txt"), "_con.txt");
        assert_eq!(sanitize("COM1"), "_COM1");
        assert_eq!(sanitize("compact.txt"), "compact.txt");
        assert_eq!(sanitize("name. . "), "name");
        assert_eq!(sanitize("..."), "download");
    }

    #[test]
    fn the_guess_is_the_destination_before_numbering() {
        let d = tempfile::tempdir().unwrap();
        assert_eq!(guess(d.path(), "a.zip"), destination(d.path(), "a.zip"));
        std::fs::write(d.path().join("a.zip"), b"").unwrap();
        assert_eq!(guess(d.path(), "a.zip"), d.path().join("a.zip"));
        assert_eq!(destination(d.path(), "a.zip"), d.path().join("a (1).zip"));
        let long = format!("{}.zip", "x".repeat(400));
        assert_eq!(
            guess(d.path(), &long),
            d.path().join(fit_name(d.path(), &long).unwrap())
        );
        let gone = d.path().join("gone");
        assert_eq!(guess(&gone, "a.zip"), gone.join("a.zip"));
    }

    #[test]
    fn numbered_duplicates() {
        let d = tempfile::tempdir().unwrap();
        assert_eq!(unique_path(d.path(), "a.zip"), d.path().join("a.zip"));
        std::fs::write(d.path().join("a.zip"), b"").unwrap();
        assert_eq!(unique_path(d.path(), "a.zip"), d.path().join("a (1).zip"));
        std::fs::write(part_path(&d.path().join("a (1).zip")), b"").unwrap();
        assert_eq!(unique_path(d.path(), "a.zip"), d.path().join("a (2).zip"));
        std::fs::write(d.path().join("README"), b"").unwrap();
        assert_eq!(unique_path(d.path(), "README"), d.path().join("README (1)"));
    }

    #[test]
    fn a_file_chosen_to_be_replaced_keeps_its_name() {
        let d = tempfile::tempdir().unwrap();
        let file = d.path().join("taken.7z");
        assert_eq!(replacing_path(d.path(), "taken.7z"), file);
        std::fs::write(&file, b"old").unwrap();
        assert_eq!(replacing_path(d.path(), "taken.7z"), file);
        assert_eq!(std::fs::read(&file).unwrap(), b"old");
        std::fs::write(part_path(&file), b"").unwrap();
        assert_eq!(
            replacing_path(d.path(), "taken.7z"),
            d.path().join("taken (1).7z")
        );
        std::fs::remove_file(part_path(&file)).unwrap();
        let held = reserve(&file).unwrap();
        assert_eq!(
            replacing_path(d.path(), "taken.7z"),
            d.path().join("taken (1).7z")
        );
        drop(held);
        assert_eq!(replacing_path(d.path(), "taken.7z"), file);
        std::fs::write(crate::state::state_path(&file), b"{}").unwrap();
        assert_eq!(
            replacing_path(d.path(), "taken.7z"),
            d.path().join("taken (1).7z")
        );
        std::fs::remove_file(crate::state::state_path(&file)).unwrap();
        std::fs::create_dir(d.path().join("box")).unwrap();
        assert_eq!(replacing_path(d.path(), "box"), d.path().join("box (1)"));
    }

    #[test]
    fn a_resume_state_makes_the_name_taken() {
        let d = tempfile::tempdir().unwrap();
        let state = crate::state::state_path(&d.path().join("song.mp3"));
        std::fs::write(&state, b"{}").unwrap();
        assert_eq!(
            destination(d.path(), "song.mp3"),
            d.path().join("song (1).mp3")
        );
    }

    const WINDOWS: Limits = Limits {
        path: 259,
        name: 255,
        bytes: false,
    };
    const LINUX: Limits = Limits {
        path: 4095,
        name: 255,
        bytes: true,
    };

    const POST: &str = "Kira on X_ _This is f_cking insane. Nvidia CEO Jensen Huang on what he expects from an engineer he pays $500,000 a year_ _If that $500,000 engineer did not consume at least $250,000 worth of tokens_ He'd be deeply alarmed";

    fn helper_suffixes() -> Vec<String> {
        let id32 = "x".repeat(32);
        let mut all = Vec::new();
        for (id, ext) in [
            ("audio-128000-Audio", "mp4"),
            ("137", "mp4"),
            (id32.as_str(), "mhtml"),
        ] {
            let stream = format!(".f{id}.{ext}");
            for after in [
                "",
                ".part",
                ".ytdl",
                ".part-Frag123456.part",
                ".mdm.part",
                ".mdm.json",
                ".mdm.pieces",
                ".mdm.pieces/000123",
                ".mdm.pieces/000123.mdm.part",
            ] {
                all.push(format!("{stream}{after}"));
            }
        }
        all.extend([".mp4", ".temp.mp4", ".en-US.srt", ".live_chat.json"].map(String::from));
        all
    }

    fn every_file_fits(dir: &Path, name: &str, limits: Limits) -> bool {
        let (stem, _) = stem_and_ext(name);
        helper_suffixes().iter().all(|suffix| {
            let tail = format!("{stem} (999){suffix}");
            let path = format!("{}/{tail}", dir.to_string_lossy());
            limits.len(&path) <= limits.path
                && tail.split('/').all(|part| limits.len(part) <= limits.name)
        })
    }

    #[test]
    fn a_long_video_title_fits_with_the_helpers_files() {
        let dir = Path::new(r"D:\Downloads\Video");
        let name = format!("{POST}.mp4");
        assert_eq!(
            WINDOWS.len(&format!(
                r"D:\Downloads\Video\{POST}.faudio-128000-Audio.mp4.ytdl"
            )),
            269,
            "the report's path"
        );
        let fitted = fit_stem_in(dir, &name, WINDOWS).unwrap();
        assert!(fitted.ends_with(".mp4"), "{fitted}");
        assert!(every_file_fits(dir, &fitted, WINDOWS), "{fitted}");
        let (stem, _) = stem_and_ext(&fitted);
        assert!(POST.starts_with(stem), "{stem}");
        assert_eq!(POST[stem.len()..].chars().next(), Some(' '), "{stem}");
        let room = WINDOWS.path - (dir.as_os_str().len() + 1) - DUPLICATE - HELPER_FILES;
        assert!(
            stem.len() <= room && stem.len() * 4 >= room * 3,
            "{stem}: within the room, less a word's few letters"
        );
        let nowhere = Path::new("/nonexistent/mdm-1102");
        assert_eq!(
            Stems::new(nowhere, []).pick(&name),
            nowhere.join(fit_stem(nowhere, &name).unwrap())
        );
        let home = Path::new("/home/someone/Videos");
        let linux = fit_stem_in(home, &name, LINUX).unwrap();
        assert!(every_file_fits(home, &linux, LINUX), "{linux}");
        assert!(linux.len() - 4 <= 255 - DUPLICATE - HELPER_FILES, "{linux}");
    }

    #[test]
    fn the_limit_is_259_with_the_longest_suffix() {
        let dir = PathBuf::from(format!(r"C:\{}", "d".repeat(97)));
        let room = 259 - 101 - DUPLICATE - HELPER_FILES;
        let exact = "a".repeat(room);
        assert_eq!(
            fit_stem_in(&dir, &format!("{exact}.mp4"), WINDOWS).as_deref(),
            Some(format!("{exact}.mp4").as_str())
        );
        assert_eq!(
            fit_stem_in(&dir, &format!("{exact}b.mp4"), WINDOWS).as_deref(),
            Some(format!("{exact}.mp4").as_str())
        );
        let longest = format!(
            "{}\\{exact} (999).f{}.mhtml.mdm.pieces\\000123.mdm.part",
            dir.display(),
            "x".repeat(32)
        );
        assert_eq!(WINDOWS.len(&longest), 259);
        assert!(WINDOWS.fit(&dir.join(format!("{exact} (999)")), HELPER_FILES));
        assert!(!WINDOWS.fit(&dir.join(format!("{exact} (9999)")), HELPER_FILES));
        assert!(every_file_fits(&dir, &format!("{exact}.mp4"), WINDOWS));
        assert!(!every_file_fits(&dir, &format!("{exact}b.mp4"), WINDOWS));
        let room = 259 - 101 - SIDECAR - DUPLICATE;
        let file = format!("{}.zip", "z".repeat(room - 4));
        assert_eq!(
            fit_name_in(&dir, &file, WINDOWS).as_deref(),
            Some(file.as_str())
        );
        let more = format!("{}.zip", "z".repeat(room - 3));
        assert_eq!(
            fit_name_in(&dir, &more, WINDOWS).as_deref(),
            Some(file.as_str())
        );
    }

    #[test]
    fn titles_in_any_script_are_cut_between_characters() {
        let dir = Path::new(r"C:\Users\someone\Videos");
        let cjk = format!("{}.mp4", "下载管理器的长标题".repeat(40));
        let windows = fit_stem_in(dir, &cjk, WINDOWS).unwrap();
        assert!(every_file_fits(dir, &windows, WINDOWS), "{windows}");
        let home = Path::new("/home/someone/Videos");
        let linux = fit_stem_in(home, &cjk, LINUX).unwrap();
        assert!(every_file_fits(home, &linux, LINUX), "{linux}");
        let (w, l) = (stem_and_ext(&windows).0, stem_and_ext(&linux).0);
        assert_eq!(l.chars().count(), (255 - DUPLICATE - HELPER_FILES) / 3);
        assert_eq!(
            w.chars().count(),
            259 - (dir.as_os_str().len() + 1) - DUPLICATE - HELPER_FILES
        );
        for unit in ["👍🏽", "🇹🇳", "e\u{301}", "👩\u{200D}💻"] {
            let title = format!("{}.mp4", unit.repeat(200));
            for (d, limits) in [(Path::new(r"C:\v"), WINDOWS), (Path::new("/v"), LINUX)] {
                let fitted = fit_stem_in(d, &title, limits).unwrap();
                let stem = stem_and_ext(&fitted).0;
                assert!(!stem.is_empty());
                assert!(
                    stem.graphemes(true).all(|g| g == unit),
                    "{unit:?} cut inside: {stem:?}"
                );
                assert!(every_file_fits(d, &fitted, limits));
            }
        }
        let clamped = clamp_to(&format!("{}.mp4", "é".repeat(300)), MAX_NAME, LINUX);
        assert!(
            clamped.len() <= MAX_NAME && clamped.ends_with(".mp4"),
            "{clamped}"
        );
        assert_eq!(
            clamped.chars().filter(|c| *c == 'é').count(),
            (MAX_NAME - 4) / 2
        );
    }

    #[test]
    fn a_folder_too_deep_for_a_video_is_said() {
        let deep = PathBuf::from(format!(r"C:\{}", "d".repeat(190)));
        assert_eq!(fit_stem_in(&deep, "Talk.mp4", WINDOWS), None);
        assert!(!WINDOWS.fit(&deep.join("Talk"), HELPER_FILES));
        assert_eq!(
            fit_stem_in(Path::new(r"C:\v"), "Talk.mp4", WINDOWS).as_deref(),
            Some("Talk.mp4")
        );
        let long = Limits {
            path: LONG_PATH,
            ..WINDOWS
        };
        let fitted = fit_stem_in(&deep, &format!("{POST}.mp4"), long).unwrap();
        assert!(every_file_fits(&deep, &fitted, long));
        assert!(stem_and_ext(&fitted).0.len() > 170, "{fitted}");
    }

    #[test]
    fn a_typed_video_name_is_kept() {
        let d = tempfile::tempdir().unwrap();
        let typed = format!("{}.mp4", "t".repeat(240));
        let none = |_: &str| false;
        assert_eq!(
            typed_stem_destination(d.path(), &typed, none),
            d.path().join(&typed)
        );
        assert!(!stem_fits(d.path(), stem_and_ext(&typed).0));
        let given = stem_destination(d.path(), &typed, none);
        let stem = given.file_stem().unwrap().to_string_lossy();
        assert!(
            given != d.path().join(&typed) && stem_fits(d.path(), &stem),
            "{given:?}"
        );
    }

    #[test]
    fn single_file_name_strips_paths_and_sanitizes() {
        assert_eq!(
            single_file_name(r"..\..\sub/dir\01: Title*.mp4").as_deref(),
            Some("01_ Title_.mp4")
        );
        assert_eq!(
            single_file_name(r"C:\folder\01 - Title.m4a").as_deref(),
            Some("01 - Title.m4a")
        );
        assert_eq!(single_file_name("D:clip.mkv").as_deref(), Some("clip.mkv"));
        assert_eq!(single_file_name("CON.txt").as_deref(), Some("_CON.txt"));
        assert_eq!(single_file_name("   "), None);
        assert_eq!(single_file_name(r"..\..\"), None);
        assert_eq!(single_file_name(r"C:\folder\"), None);
        assert_eq!(single_file_name(".."), None);
    }

    #[test]
    fn clean_display_text_strips_controls_and_bidi_and_caps() {
        assert_eq!(
            clean_display_text("evil\u{202E}domain\u{202A}.com\0", 100),
            "evildomain.com"
        );
        assert_eq!(
            clean_display_text("line\r\nbreak\t\u{001B}[31m", 100),
            "linebreak[31m"
        );
        let long = "a".repeat(150);
        let cleaned = clean_display_text(&long, 100);
        assert_eq!(cleaned.chars().count(), 101);
        assert!(cleaned.ends_with('…'));
        assert_eq!(clean_display_text("short.com", 100), "short.com");
    }

    #[test]
    fn a_mediafire_page_names_its_file() {
        let url = |s: &str| Url::parse(s).unwrap();
        let page =
            url("https://www.mediafire.com/file/k4makp2pk726bmb/Fonts%20and%20more.zip/file");
        assert_eq!(file_name(None, &page), "Fonts and more.zip");
        assert_eq!(
            file_name(Some("attachment; filename=\"other.zip\""), &page),
            "other.zip"
        );
        for (address, not) in [
            (
                "https://www.mediafire.com/file/k4makp2pk726bmb/a%3Ab.zip/file",
                "a:b.zip",
            ),
            (
                "https://www.mediafire.com/file/k4makp2pk726bmb/CON/file",
                "CON",
            ),
            (
                "https://www.mediafire.com/file/k4makp2pk726bmb/x%E2%80%AEpiz.exe/file",
                "x\u{202e}piz.exe",
            ),
        ] {
            let got = file_name(None, &url(address));
            assert_ne!(got, not, "{address}");
            assert!(!got.is_empty() && got != "file", "{address}: {got}");
            assert!(!got.contains([':', '\u{202e}']), "{address}: {got}");
        }
        assert_eq!(
            file_name(None, &url("https://example.com/file/k/a.zip/file")),
            "file"
        );
    }
}
