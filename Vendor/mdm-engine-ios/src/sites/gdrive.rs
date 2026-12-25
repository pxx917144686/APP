
use url::Url;

use super::{PageSays, Refusal};
use crate::html;

const DRIVE: &str = "drive.google.com";
const DOCS: &str = "docs.google.com";
const USERCONTENT: &str = "drive.usercontent.google.com";
const HOSTS: [&str; 3] = [DRIVE, DOCS, USERCONTENT];
const SIGN_IN: &str = "accounts.google.com";
const MESSAGE_MAX: usize = 300;

pub const USER_AGENT: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 \
                              (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    File,
    Doc(DocKind),
    Folder,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DocKind {
    Document,
    Spreadsheet,
    Presentation,
    Drawing,
}

impl DocKind {
    fn path(self) -> &'static str {
        match self {
            DocKind::Document => "document",
            DocKind::Spreadsheet => "spreadsheets",
            DocKind::Presentation => "presentation",
            DocKind::Drawing => "drawings",
        }
    }

    fn from_path(s: &str) -> Option<DocKind> {
        Some(match s {
            "document" => DocKind::Document,
            "spreadsheets" => DocKind::Spreadsheet,
            "presentation" => DocKind::Presentation,
            "drawings" => DocKind::Drawing,
            _ => return None,
        })
    }

    pub(crate) fn format(self) -> &'static str {
        match self {
            DocKind::Document => "docx",
            DocKind::Spreadsheet => "xlsx",
            DocKind::Presentation => "pptx",
            DocKind::Drawing => "png",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Link {
    pub id: String,
    pub kind: Kind,
    pub resource_key: Option<String>,
    pub authuser: Option<String>,
}

pub fn is_drive_host(url: &Url) -> bool {
    matches!(url.scheme(), "http" | "https")
        && url
            .host_str()
            .is_some_and(|h| HOSTS.iter().any(|d| h.eq_ignore_ascii_case(d)))
}

fn host_is(url: &Url, host: &str) -> bool {
    url.host_str().is_some_and(|h| h.eq_ignore_ascii_case(host))
}

pub fn is_id(s: &str) -> bool {
    s.len() >= 25
        && s.bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
}

fn query(url: &Url, key: &str) -> Option<String> {
    url.query_pairs()
        .find(|(k, v)| k == key && !v.is_empty())
        .map(|(_, v)| v.into_owned())
}

fn query_id(url: &Url) -> Option<String> {
    let mut ids = url.query_pairs().filter(|(k, _)| k == "id");
    let (_, id) = ids.next()?;
    (ids.next().is_none() && is_id(&id)).then(|| id.into_owned())
}

fn account<'a, 'b>(segs: &'a [&'b str]) -> (Option<&'b str>, &'a [&'b str]) {
    match segs {
        ["u", n, rest @ ..] if !n.is_empty() && n.bytes().all(|b| b.is_ascii_digit()) => {
            (Some(n), rest)
        }
        _ => (None, segs),
    }
}

pub fn parse(url: &Url) -> Option<Link> {
    if !is_drive_host(url) {
        return None;
    }
    let (id, kind, user) = locate(url)?;
    Some(Link {
        id,
        kind,
        resource_key: query(url, "resourcekey"),
        authuser: query(url, "authuser").or(user),
    })
}

fn locate(url: &Url) -> Option<(String, Kind, Option<String>)> {
    let mut segs: Vec<&str> = url.path_segments()?.collect();
    if segs.last() == Some(&"") {
        segs.pop();
    }
    let link =
        |id: &str, kind, user: Option<&str>| Some((id.to_owned(), kind, user.map(str::to_owned)));
    if host_is(url, DRIVE) {
        if let ["drive", rest @ ..] = segs.as_slice() {
            let (user, rest) = account(rest);
            let rest = rest.strip_prefix(&["mobile"]).unwrap_or(rest);
            if let ["folders", id, ..] = rest
                && is_id(id)
            {
                return link(id, Kind::Folder, user);
            }
            return None;
        }
        if let ["folderview" | "embeddedfolderview"] = segs.as_slice() {
            return query_id(url).and_then(|id| link(&id, Kind::Folder, None));
        }
    }
    if host_is(url, DOCS)
        && let Some((first, rest)) = segs.split_first()
        && let Some(doc) = DocKind::from_path(first)
    {
        let (user, rest) = account(rest);
        return match rest {
            ["d", id]
            | [
                "d",
                id,
                "edit" | "view" | "htmlview" | "preview" | "copy" | "mobilebasic",
            ] if is_id(id) => link(id, Kind::Doc(doc), user),
            _ => None,
        };
    }
    if (host_is(url, DRIVE) || host_is(url, DOCS))
        && let ["file", rest @ ..] = segs.as_slice()
    {
        let (user, rest) = account(rest);
        return match rest {
            ["d", id] | ["d", id, "view" | "edit" | "preview"] if is_id(id) => {
                link(id, Kind::File, user)
            }
            _ => None,
        };
    }
    if let ["uc" | "open" | "download"] = segs.as_slice() {
        if host_is(url, USERCONTENT) && url.query_pairs().any(|(k, _)| k == "confirm") {
            return None;
        }
        return query_id(url).and_then(|id| link(&id, Kind::File, None));
    }
    None
}

pub(crate) fn not_a_file(url: &Url) -> Option<Refusal> {
    parse(url)
        .filter(|l| l.kind == Kind::Folder)
        .map(|_| Refusal::Folder)
}

fn on(url: &Url, host: &str, path: &str, pairs: &[(&str, &str)]) -> Option<Url> {
    let mut next = url.clone();
    next.set_host(Some(host)).ok()?;
    next.set_path(path);
    next.set_fragment(None);
    let _ = next.set_username("");
    let _ = next.set_password(None);
    next.set_query(None);
    if !pairs.is_empty() {
        next.query_pairs_mut().extend_pairs(pairs);
    }
    Some(next)
}

pub(crate) fn rewrite(url: &Url) -> Option<Url> {
    let l = parse(url)?;
    let key = l.resource_key.as_deref();
    let next = match l.kind {
        Kind::File => {
            let mut pairs = vec![
                ("id", l.id.as_str()),
                ("export", "download"),
                ("confirm", "t"),
            ];
            pairs.extend(key.map(|k| ("resourcekey", k)));
            pairs.extend(l.authuser.as_deref().map(|u| ("authuser", u)));
            on(url, USERCONTENT, "/download", &pairs)?
        }
        Kind::Doc(DocKind::Drawing) => {
            let path = format!("/drawings/d/{}/export/{}", l.id, DocKind::Drawing.format());
            let pairs: Vec<_> = key.map(|k| ("resourcekey", k)).into_iter().collect();
            on(url, DOCS, &path, &pairs)?
        }
        Kind::Doc(doc) => {
            let path = format!("/{}/d/{}/export", doc.path(), l.id);
            let mut pairs = vec![("format", doc.format())];
            pairs.extend(key.map(|k| ("resourcekey", k)));
            on(url, DOCS, &path, &pairs)?
        }
        Kind::Folder => return None,
    };
    (next != *url).then_some(next)
}

fn file_id(url: &Url) -> Option<(String, Option<String>)> {
    if host_is(url, USERCONTENT)
        && matches!(url.path(), "/download" | "/uc")
        && let Some(id) = query_id(url)
    {
        return Some((id, query(url, "resourcekey")));
    }
    parse(url)
        .filter(|l| l.kind == Kind::File)
        .map(|l| (l.id, l.resource_key))
}

pub(crate) fn second_look(at: &Url) -> Option<Url> {
    let (id, key) = file_id(at)?;
    let mut pairs = vec![("id", id.as_str())];
    pairs.extend(key.as_deref().map(|k| ("resourcekey", k)));
    on(at, DRIVE, "/open", &pairs)
}

pub(crate) fn expects_file(at: &Url) -> bool {
    file_id(at).is_some() || parse(at).is_some_and(|l| l.kind != Kind::Folder)
}

pub(crate) fn read_page(at: &Url, page: &str) -> PageSays {
    if let Some(next) = form_target(at, page)
        .or_else(|| old_link(at, page))
        .or_else(|| data_link(page))
    {
        return PageSays::Next(next);
    }
    match html::text_of_class(page, "uc-error-subcaption")
        .or_else(|| html::text_of_class(page, "uc-error-caption"))
    {
        Some(message) => PageSays::Refused(Refusal::Drive {
            message: shorten(message),
        }),
        None => PageSays::Nothing,
    }
}

fn shorten(s: String) -> String {
    match s.char_indices().nth(MESSAGE_MAX) {
        Some((i, _)) => format!("{}…", s[..i].trim_end()),
        None => s,
    }
}

fn form_target(at: &Url, page: &str) -> Option<Url> {
    let lower = page.to_ascii_lowercase();
    let (start, tag) = html::tags(page, "form").find(|(_, tag)| {
        html::attribute(tag, "id").is_some_and(|id| html::decode(&id) == "download-form")
    })?;
    let action = html::decode(&html::attribute(tag, "action").unwrap_or_default());
    let mut next = at.join(action.trim()).ok()?;
    if !is_drive_host(&next) {
        return None;
    }
    next.set_fragment(None);
    let body = start + tag.len();
    let end = lower[body..]
        .find("</form")
        .map_or(page.len(), |e| body + e);
    let mut pairs: Vec<(String, String)> = next.query_pairs().into_owned().collect();
    for (_, input) in html::tags(&page[body..end], "input") {
        let hidden =
            html::attribute(input, "type").is_some_and(|t| t.eq_ignore_ascii_case("hidden"));
        let name = html::attribute(input, "name").map(|n| html::decode(&n));
        let Some(name) = name.filter(|n| hidden && !n.is_empty()) else {
            continue;
        };
        let value = html::decode(&html::attribute(input, "value").unwrap_or_default());
        match pairs.iter().position(|(k, _)| *k == name) {
            Some(i) => {
                pairs[i].1 = value;
                let mut seen = false;
                pairs.retain(|(k, _)| *k != name || !std::mem::replace(&mut seen, true));
            }
            None => pairs.push((name, value)),
        }
    }
    next.set_query(None);
    if !pairs.is_empty() {
        next.query_pairs_mut().extend_pairs(&pairs);
    }
    (!same_address(&next, at)).then_some(next)
}

fn same_address(a: &Url, b: &Url) -> bool {
    let sorted = |u: &Url| {
        let mut p: Vec<(String, String)> = u.query_pairs().into_owned().collect();
        p.sort();
        p
    };
    let base = |u: &Url| {
        let mut u = u.clone();
        u.set_query(None);
        u.set_fragment(None);
        u
    };
    base(a) == base(b) && sorted(a) == sorted(b)
}

fn old_link(at: &Url, page: &str) -> Option<Url> {
    const HREF: &str = "href=\"/uc?export=download";
    let mut rest = page;
    while let Some(i) = rest.find(HREF) {
        let value = &rest[i + "href=\"".len()..];
        rest = &rest[i + HREF.len()..];
        let Some(close) = value.find('"') else { break };
        let value = html::decode(&value[..close]);
        if value.contains("confirm=") {
            let base = on(at, DOCS, "/", &[])?;
            return base.join(&value).ok();
        }
    }
    None
}

fn data_link(page: &str) -> Option<Url> {
    const KEY: &str = "\"downloadUrl\":\"";
    let i = page.find(KEY)? + KEY.len();
    let raw = &page[i..];
    let raw = &raw[..raw.find('"')?];
    let s = raw
        .replace("\\u003d", "=")
        .replace("\\u003D", "=")
        .replace("\\u0026", "&")
        .replace("\\/", "/");
    if !s.starts_with("https:") {
        return None;
    }
    let url = Url::parse(&s).ok()?;
    let google_content = url
        .host_str()
        .is_some_and(|h| h.to_ascii_lowercase().ends_with(".googleusercontent.com"));
    (is_drive_host(&url) || google_content).then_some(url)
}

pub(crate) fn refused(asked: &Url, at: &Url, status: u16) -> Option<Refusal> {
    if is_drive_host(asked) && host_is(at, SIGN_IN) {
        return Some(Refusal::SignIn);
    }
    (is_drive_host(at) && matches!(status, 401 | 403)).then_some(Refusal::NoAccess)
}

pub(crate) fn user_agent(url: &Url) -> Option<&'static str> {
    is_drive_host(url).then_some(USER_AGENT)
}

pub(crate) fn same_party(a: &Url, b: &Url) -> bool {
    is_drive_host(a) && is_drive_host(b) && a.port_or_known_default() == b.port_or_known_default()
}

pub const FOLDER_PAGE: usize = 50;
const GOOGLE_TYPES: &str = "application/vnd.google-apps.";
const TITLE_END: &str = " - Google Drive";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ItemKind {
    Folder,
    File,
    Doc(DocKind),
    Other,
}

impl ItemKind {
    pub fn of(mime: &str) -> ItemKind {
        let Some(google) = mime.strip_prefix(GOOGLE_TYPES) else {
            return ItemKind::File;
        };
        match google {
            "folder" => ItemKind::Folder,
            "document" => ItemKind::Doc(DocKind::Document),
            "spreadsheet" => ItemKind::Doc(DocKind::Spreadsheet),
            "presentation" => ItemKind::Doc(DocKind::Presentation),
            "drawing" => ItemKind::Doc(DocKind::Drawing),
            _ => ItemKind::Other,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FolderItem {
    pub id: String,
    pub name: String,
    pub kind: ItemKind,
    pub size: Option<u64>,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct FolderList {
    pub title: Option<String>,
    pub items: Vec<FolderItem>,
    pub odd: usize,
}

pub fn folder_address(
    at: &Url,
    id: &str,
    resource_key: Option<&str>,
    authuser: Option<&str>,
) -> Option<Url> {
    if !is_id(id) {
        return None;
    }
    let mut pairs = Vec::new();
    pairs.extend(resource_key.map(|k| ("resourcekey", k)));
    pairs.extend(authuser.map(|u| ("authuser", u)));
    on(at, DRIVE, &format!("/drive/folders/{id}"), &pairs)
}

pub fn item_address(at: &Url, item: &FolderItem, authuser: Option<&str>) -> Option<Url> {
    if !is_id(&item.id) {
        return None;
    }
    let pairs: Vec<_> = authuser.map(|u| ("authuser", u)).into_iter().collect();
    match item.kind {
        ItemKind::File => on(at, DRIVE, &format!("/file/d/{}/view", item.id), &pairs),
        ItemKind::Doc(doc) => on(
            at,
            DOCS,
            &format!("/{}/d/{}/edit", doc.path(), item.id),
            &pairs,
        ),
        ItemKind::Folder | ItemKind::Other => None,
    }
}

pub fn is_sign_in(at: &Url) -> bool {
    host_is(at, SIGN_IN)
}

pub fn read_folder(page: &str, folder: &str) -> Option<FolderList> {
    let data = ivd(page)?;
    let value: serde_json::Value = serde_json::from_str(&data).ok()?;
    let top = value.as_array()?;
    let mut list = FolderList {
        title: title(page),
        ..FolderList::default()
    };
    let Some(items) = top.first().and_then(|v| v.as_array()) else {
        return top.first().is_some_and(|v| v.is_null()).then_some(list);
    };
    for entry in items {
        match item(entry, folder) {
            Some(i) => list.items.push(i),
            None => list.odd += 1,
        }
    }
    Some(list)
}

fn item(entry: &serde_json::Value, folder: &str) -> Option<FolderItem> {
    let e = entry.as_array()?;
    let id = e.first()?.as_str().filter(|id| is_id(id))?;
    let parents = e.get(1)?.as_array()?;
    if !parents.iter().any(|p| p.as_str() == Some(folder)) {
        return None;
    }
    let name = e.get(2)?.as_str()?;
    let mime = e.get(3)?.as_str()?;
    let kind = ItemKind::of(mime);
    let size = match kind {
        ItemKind::File => e.get(13).and_then(serde_json::Value::as_u64),
        _ => None,
    };
    Some(FolderItem {
        id: id.to_owned(),
        name: name.to_owned(),
        kind,
        size,
    })
}

fn title(page: &str) -> Option<String> {
    let t = html::element_text(page, "title")?;
    let t = t.trim();
    let t = t.strip_suffix(TITLE_END).unwrap_or(t).trim();
    (!t.is_empty()).then(|| t.to_owned())
}

fn ivd(page: &str) -> Option<String> {
    const KEY: &str = "['_DRIVE_ivd']";
    let mut rest = page;
    while let Some(i) = rest.find(KEY) {
        rest = &rest[i + KEY.len()..];
        let after = rest.trim_start();
        let Some(value) = after.strip_prefix('=') else {
            continue;
        };
        let value = value.trim_start();
        let quote = value.chars().next()?;
        if quote != '\'' && quote != '"' {
            continue;
        }
        return js_string(&value[1..], quote);
    }
    None
}

fn js_string(s: &str, quote: char) -> Option<String> {
    let mut out = String::with_capacity(s.len());
    let mut chars = s.chars();
    let hex = |chars: &mut std::str::Chars, n: usize| -> Option<u32> {
        let digits: String = chars.by_ref().take(n).collect();
        (digits.len() == n)
            .then(|| u32::from_str_radix(&digits, 16).ok())
            .flatten()
    };
    while let Some(c) = chars.next() {
        if c == quote {
            return Some(out);
        }
        if c != '\\' {
            out.push(c);
            continue;
        }
        let e = chars.next()?;
        match e {
            'x' => out.push(char::from_u32(hex(&mut chars, 2)?)?),
            'u' => {
                let high = hex(&mut chars, 4)?;
                let code = if (0xD800..0xDC00).contains(&high) {
                    let mut ahead = chars.clone();
                    let low = (ahead.next() == Some('\\') && ahead.next() == Some('u'))
                        .then(|| hex(&mut ahead, 4))
                        .flatten()
                        .filter(|l| (0xDC00..0xE000).contains(l));
                    match low {
                        Some(low) => {
                            chars = ahead;
                            0x10000 + ((high - 0xD800) << 10) + (low - 0xDC00)
                        }
                        None => 0xFFFD,
                    }
                } else {
                    high
                };
                out.push(char::from_u32(code).unwrap_or('\u{FFFD}'));
            }
            'n' => out.push('\n'),
            'r' => out.push('\r'),
            't' => out.push('\t'),
            'b' => out.push('\u{8}'),
            'f' => out.push('\u{C}'),
            'v' => out.push('\u{B}'),
            '0' => out.push('\0'),
            '\n' => {}
            other => out.push(other),
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    const ID: &str = "1s52ek_4YTDRt_EOkx1FS53u-vJa0c4nu";

    fn url(s: &str) -> Url {
        Url::parse(&s.replace("ID", ID)).unwrap()
    }

    fn kind(s: &str) -> Option<Kind> {
        parse(&url(s)).map(|l| {
            assert_eq!(l.id, ID, "{s}");
            l.kind
        })
    }

    #[test]
    fn every_link_form_is_recognised() {
        use DocKind::*;
        use Kind::*;
        let cases: &[(&str, Option<Kind>)] = &[
            (
                "https://drive.google.com/file/d/ID/view?usp=sharing",
                Some(File),
            ),
            ("https://drive.google.com/file/d/ID", Some(File)),
            ("https://drive.google.com/file/d/ID/", Some(File)),
            ("https://drive.google.com/file/d/ID/preview#t=1", Some(File)),
            ("https://drive.google.com/file/u/1/d/ID/view", Some(File)),
            ("https://docs.google.com/file/d/ID/edit", Some(File)),
            ("http://drive.google.com/file/d/ID/view", Some(File)),
            ("https://DRIVE.Google.com/file/d/ID/view", Some(File)),
            (
                "https://drive.google.com/uc?id=ID&export=download",
                Some(File),
            ),
            (
                "https://docs.google.com/uc?export=download&id=ID",
                Some(File),
            ),
            ("https://drive.google.com/open?id=ID", Some(File)),
            (
                "https://drive.usercontent.google.com/download?id=ID&export=download",
                Some(File),
            ),
            ("https://drive.usercontent.google.com/uc?id=ID", Some(File)),
            (
                "https://docs.google.com/document/d/ID/edit",
                Some(Doc(Document)),
            ),
            ("https://docs.google.com/document/d/ID", Some(Doc(Document))),
            (
                "https://docs.google.com/spreadsheets/u/0/d/ID/htmlview",
                Some(Doc(Spreadsheet)),
            ),
            (
                "https://docs.google.com/presentation/d/ID/preview#slide=1",
                Some(Doc(Presentation)),
            ),
            (
                "https://docs.google.com/drawings/d/ID/edit",
                Some(Doc(Drawing)),
            ),
            (
                "https://drive.google.com/drive/folders/ID?usp=sharing",
                Some(Folder),
            ),
            (
                "https://drive.google.com/drive/u/0/folders/ID",
                Some(Folder),
            ),
            (
                "https://drive.google.com/drive/mobile/folders/ID/",
                Some(Folder),
            ),
            ("https://drive.google.com/folderview?id=ID", Some(Folder)),
            (
                "https://drive.google.com/embeddedfolderview?id=ID",
                Some(Folder),
            ),
            (
                "https://docs.google.com/document/d/ID/export?format=pdf",
                None,
            ),
            (
                "https://docs.google.com/spreadsheets/d/ID/pub?output=csv",
                None,
            ),
            (
                "https://drive.usercontent.google.com/download?id=ID&export=download&confirm=t&uuid=x",
                None,
            ),
            ("https://drive.google.com.evil.test/file/d/ID/view", None),
            ("https://evil.test/drive.google.com/file/d/ID/view", None),
            ("https://drive.google.com/file/d/short/view", None),
            ("https://drive.google.com/file/d/ID/view/more", None),
            ("https://drive.google.com/drive/my-drive", None),
            ("https://drive.google.com/", None),
            ("https://drive.google.com/uc?id=ID&id=ID", None),
            ("https://drive.google.com/uc?export=download", None),
            ("https://docs.google.com/forms/d/ID/viewform", None),
            ("ftp://drive.google.com/file/d/ID/view", None),
        ];
        for (link, want) in cases {
            assert_eq!(kind(link), *want, "{link}");
        }
    }

    #[test]
    fn keys_and_accounts_are_kept() {
        let l = parse(&url(
            "https://drive.google.com/file/u/2/d/ID/view?resourcekey=0-K&usp=sharing",
        ))
        .unwrap();
        assert_eq!(l.resource_key.as_deref(), Some("0-K"));
        assert_eq!(l.authuser.as_deref(), Some("2"));
        let l = parse(&url("https://drive.google.com/uc?id=ID&authuser=1")).unwrap();
        assert_eq!(l.authuser.as_deref(), Some("1"));
        assert_eq!(l.resource_key, None);
    }

    #[test]
    fn links_lead_to_the_file_keeping_scheme_and_port() {
        let at = |s: &str| rewrite(&url(s)).map(|u| u.to_string().replace(ID, "ID"));
        assert_eq!(
            at("https://drive.google.com/file/d/ID/view?usp=sharing").as_deref(),
            Some("https://drive.usercontent.google.com/download?id=ID&export=download&confirm=t")
        );
        assert_eq!(
            at("http://drive.google.com:8080/open?id=ID&resourcekey=0-K&authuser=1").as_deref(),
            Some(
                "http://drive.usercontent.google.com:8080/download?id=ID&export=download&confirm=t&resourcekey=0-K&authuser=1"
            )
        );
        assert_eq!(
            at("https://docs.google.com/document/d/ID/edit?usp=sharing").as_deref(),
            Some("https://docs.google.com/document/d/ID/export?format=docx")
        );
        assert_eq!(
            at("https://docs.google.com/spreadsheets/d/ID/edit#gid=0").as_deref(),
            Some("https://docs.google.com/spreadsheets/d/ID/export?format=xlsx")
        );
        assert_eq!(
            at("https://docs.google.com/presentation/d/ID/edit?resourcekey=0-K").as_deref(),
            Some("https://docs.google.com/presentation/d/ID/export?format=pptx&resourcekey=0-K")
        );
        assert_eq!(
            at("https://docs.google.com/drawings/d/ID/edit").as_deref(),
            Some("https://docs.google.com/drawings/d/ID/export/png")
        );
        assert_eq!(at("https://drive.google.com/drive/folders/ID"), None);
        assert_eq!(
            not_a_file(&url("https://drive.google.com/drive/folders/ID")),
            Some(Refusal::Folder)
        );
        assert_eq!(
            not_a_file(&url("https://drive.google.com/file/d/ID/view")),
            None
        );
        assert!(at("https://drive.usercontent.google.com/download?id=ID").is_some());
        assert_eq!(
            at("https://drive.usercontent.google.com/download?id=ID&export=download&confirm=t"),
            None
        );
    }

    #[test]
    fn a_doc_asked_as_a_file_is_looked_up_once() {
        let at =
            url("http://drive.usercontent.google.com:81/download?id=ID&confirm=t&resourcekey=0-K");
        assert_eq!(
            second_look(&at).unwrap().as_str(),
            format!("http://drive.google.com:81/open?id={ID}&resourcekey=0-K")
        );
        assert!(expects_file(&at));
        assert!(expects_file(&url(
            "https://docs.google.com/document/d/ID/edit"
        )));
        assert!(!expects_file(&url(
            "https://drive.google.com/drive/folders/ID"
        )));
        assert!(!expects_file(&url(
            "https://docs.google.com/forms/d/ID/viewform"
        )));
    }

    fn page(name: &str) -> String {
        let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/data");
        std::fs::read_to_string(dir.join(name)).unwrap()
    }

    fn next(at: &str, html: &str) -> Option<String> {
        match read_page(&url(at), html) {
            PageSays::Next(u) => Some(u.to_string().replace(ID, "ID")),
            other => panic!("{other:?}"),
        }
    }

    #[test]
    fn the_virus_scan_page_is_confirmed() {
        let at = "https://drive.usercontent.google.com/download?id=ID&export=download";
        assert_eq!(
            next(at, &page("drive-warning.html")).as_deref(),
            Some(
                "https://drive.usercontent.google.com/download?id=ID&export=download&confirm=t&uuid=c45fcb99-500b-4ea1-8988-c8099948304d"
            )
        );
        assert_eq!(
            next(at, &page("drive-warning-at.html")).as_deref(),
            Some(
                "https://drive.usercontent.google.com/download?id=ID&export=download&confirm=t&uuid=0f1e2d3c-0000-4000-8000-000000000001&at=AENtkX%3Atoken%261"
            )
        );
        assert_eq!(
            next(
                "https://docs.google.com/uc?export=download&id=ID",
                &page("drive-old.html")
            )
            .as_deref(),
            Some("https://docs.google.com/uc?export=download&confirm=AbCd&id=ID")
        );
        assert_eq!(
            next(at, &page("drive-json.html")).as_deref(),
            Some("https://drive.usercontent.google.com/download?id=ID&export=download&confirm=t")
        );
    }

    #[test]
    fn a_form_off_drive_or_back_to_itself_is_not_followed() {
        let at = url("https://drive.usercontent.google.com/download?id=ID&export=download");
        assert_eq!(
            read_page(&at, &page("drive-offsite.html")),
            PageSays::Nothing
        );
        let itself =
            r#"<form id="download-form" action="/download?export=download&amp;id=ID"></form>"#
                .replace("ID", ID);
        assert_eq!(read_page(&at, &itself), PageSays::Nothing);
        assert_eq!(
            read_page(&at, "<html><p>Drive</p></html>"),
            PageSays::Nothing
        );
    }

    #[test]
    fn drives_error_page_is_a_refusal_in_its_words() {
        let at = url("https://drive.usercontent.google.com/download?id=ID&export=download");
        match read_page(&at, &page("drive-quota.html")) {
            PageSays::Refused(Refusal::Drive { message }) => {
                assert!(
                    message.starts_with("Too many users have viewed or downloaded"),
                    "{message}"
                );
                assert!(message.contains("can't"), "references decoded: {message}");
            }
            other => panic!("{other:?}"),
        }
        let caption_only =
            r#"<p class="uc-error-caption">Sorry, the file you have requested does not exist.</p>"#;
        assert_eq!(
            read_page(&at, caption_only),
            PageSays::Refused(Refusal::Drive {
                message: "Sorry, the file you have requested does not exist.".into()
            })
        );
        let long = format!(
            r#"<p class="uc-error-subcaption">{}</p>"#,
            "word ".repeat(200)
        );
        match read_page(&at, &long) {
            PageSays::Refused(Refusal::Drive { message }) => {
                assert!(message.chars().count() <= MESSAGE_MAX + 1 && message.ends_with('…'));
            }
            other => panic!("{other:?}"),
        }
    }

    #[test]
    fn sign_in_and_no_access_answers() {
        let link = url("https://drive.google.com/file/d/ID/view");
        let login = url("https://accounts.google.com/ServiceLogin?continue=x");
        assert_eq!(refused(&link, &login, 200), Some(Refusal::SignIn));
        assert_eq!(refused(&url("https://site.test/f"), &login, 200), None);
        let file = url("https://drive.usercontent.google.com/download?id=ID");
        assert_eq!(refused(&link, &file, 403), Some(Refusal::NoAccess));
        assert_eq!(refused(&link, &file, 401), Some(Refusal::NoAccess));
        assert_eq!(refused(&link, &file, 404), None);
        assert_eq!(refused(&link, &url("https://cdn.test/f"), 403), None);
    }

    #[test]
    fn drives_hosts_are_one_party() {
        let drive = url("https://drive.google.com/file/d/ID/view");
        let file = url("https://drive.usercontent.google.com/download?id=ID");
        assert!(same_party(&drive, &file));
        assert!(same_party(
            &drive,
            &url("https://docs.google.com/document/d/ID/export")
        ));
        assert!(!same_party(
            &drive,
            &url("https://drive.usercontent.google.com:8443/x")
        ));
        assert!(!same_party(
            &drive,
            &url("https://accounts.google.com/ServiceLogin")
        ));
        assert!(!same_party(
            &drive,
            &url("https://doc-0.docs.googleusercontent.com/export/x")
        ));
        assert!(!same_party(
            &drive,
            &url("https://drive.google.com.evil.test/x")
        ));
    }

    #[test]
    fn a_folders_page_lists_its_items() {
        const ROOT: &str = "1KpLl_1tcK0eeehzN980zbG-3M2nhbVks";
        let list = read_folder(&page("drive-folder.html"), ROOT).unwrap();
        assert_eq!(list.title.as_deref(), Some("gdown_folder_test"));
        assert_eq!(list.odd, 0);
        let got: Vec<(&str, ItemKind, Option<u64>)> = list
            .items
            .iter()
            .map(|i| (i.name.as_str(), i.kind, i.size))
            .collect();
        assert_eq!(
            got,
            [
                ("directory-0", ItemKind::Folder, None),
                ("directory-1", ItemKind::Folder, None),
                ("fractal.jpg", ItemKind::File, Some(128_292)),
                ("this is a file.txt", ItemKind::File, Some(8222)),
                ("tux.jpg", ItemKind::File, Some(9859)),
            ]
        );
        assert_eq!(list.items[2].id, "1Z2VYnXb01h-3uvEptoQ48Fo__eAn0wc1");
        let other = read_folder(&page("drive-folder.html"), ID).unwrap();
        assert!(other.items.is_empty());
        assert_eq!(other.odd, 5);
        let empty = read_folder(
            &page("drive-folder-empty.html"),
            "1aMZqPaU03E7XOQNXtjSCdguRHBaIQ82m",
        )
        .unwrap();
        assert_eq!(empty.title.as_deref(), Some("directory-0"));
        assert!(empty.items.is_empty());
        let slides = read_folder(
            &page("drive-folder-slides.html"),
            "12zxlvJtuHFV6awc3AINaNHnfvRttPv0i",
        )
        .unwrap();
        assert_eq!(slides.items.len(), 1);
        assert_eq!(
            (slides.items[0].kind, slides.items[0].size),
            (ItemKind::Doc(DocKind::Presentation), None)
        );
        assert_eq!(read_folder(&page("drive-quota.html"), ROOT), None);
        assert_eq!(read_folder("<title>x</title>", ROOT), None);
    }

    fn listing(items: &str) -> String {
        let json = format!("[{items},null,null,null,[]]");
        let mut js = String::new();
        for c in json.chars() {
            match c {
                '"' => js.push_str("\\x22"),
                '\'' => js.push_str("\\x27"),
                '[' => js.push_str("\\x5b"),
                ']' => js.push_str("\\x5d"),
                '\\' => js.push_str("\\\\"),
                '/' => js.push_str("\\/"),
                c => js.push(c),
            }
        }
        format!(
            "<html><head><title>Lab &amp; co - Google Drive</title></head><body><script>\
             window['_DRIVE_ivd'] = '{js}';</script></body></html>"
        )
    }

    #[test]
    fn hostile_or_odd_items_are_left_out() {
        let page = listing(&format!(
            r#"[["{ID}",["{ID}"],"ok.bin","application/octet-stream",0,0,0,0,0,0,0,0,0,7],
               ["../../etc",["{ID}"],"bad id","text/plain"],
               ["{ID}x",["other-folder-id-0000000000"],"another's","text/plain"],
               ["{ID}y",["{ID}"],null,"text/plain"],
               ["{ID}z",["{ID}"],"no type"],
               "not an item",
               ["{ID}w",["{ID}"],"form","application/vnd.google-apps.form"],
               ["{ID}v",["{ID}"],"quote \" and \\ slash","application/vnd.google-apps.document",0,0,0,0,0,0,0,0,0,99]]"#
        ));
        let list = read_folder(&page, ID).unwrap();
        assert_eq!(list.title.as_deref(), Some("Lab & co"));
        let names: Vec<&str> = list.items.iter().map(|i| i.name.as_str()).collect();
        assert_eq!(names, ["ok.bin", "form", "quote \" and \\ slash"]);
        assert_eq!(list.items[0].size, Some(7));
        assert_eq!(list.items[1].kind, ItemKind::Other);
        assert_eq!(
            (list.items[2].kind, list.items[2].size),
            (ItemKind::Doc(DocKind::Document), None)
        );
        assert_eq!(list.odd, 5);
    }

    #[test]
    fn javascript_strings_are_decoded() {
        let s = |js: &str| js_string(js, '\'');
        assert_eq!(s(r"a\x22b\/c\\d\'e' rest").as_deref(), Some("a\"b/c\\d'e"));
        assert_eq!(s(r"é😀\n'").as_deref(), Some("é😀\n"));
        assert_eq!(s(r"\ud83dx'").as_deref(), Some("\u{FFFD}x"));
        assert_eq!(s("abc"), None);
        assert_eq!(s(r"\x2"), None);
        assert_eq!(s(r"\xZZ'"), None);
    }

    #[test]
    fn a_folders_and_its_items_addresses() {
        let at = url("http://drive.google.com:8080/drive/folders/ID?usp=sharing");
        assert_eq!(
            folder_address(&at, ID, Some("0-K"), Some("1"))
                .unwrap()
                .as_str(),
            format!("http://drive.google.com:8080/drive/folders/{ID}?resourcekey=0-K&authuser=1")
        );
        assert_eq!(folder_address(&at, "../../x", None, None), None);
        let item = |id: &str, kind| FolderItem {
            id: id.to_owned(),
            name: "n".into(),
            kind,
            size: None,
        };
        let https = url("https://drive.google.com/drive/folders/ID");
        assert_eq!(
            item_address(&https, &item(ID, ItemKind::File), None)
                .unwrap()
                .as_str(),
            format!("https://drive.google.com/file/d/{ID}/view")
        );
        assert_eq!(
            item_address(
                &https,
                &item(ID, ItemKind::Doc(DocKind::Spreadsheet)),
                Some("2")
            )
            .unwrap()
            .as_str(),
            format!("https://docs.google.com/spreadsheets/d/{ID}/edit?authuser=2")
        );
        for none in [
            item(ID, ItemKind::Folder),
            item(ID, ItemKind::Other),
            item("a/../../b-000000000000000000000", ItemKind::File),
        ] {
            assert_eq!(item_address(&https, &none, None), None, "{none:?}");
        }
        let file = item_address(&https, &item(ID, ItemKind::File), None).unwrap();
        assert_eq!(parse(&file).map(|l| l.kind), Some(Kind::File));
        assert!(is_sign_in(&url("https://accounts.google.com/ServiceLogin")));
        assert!(!is_sign_in(&https));
    }
}
