
use url::Url;

const MOST: usize = 4096;

pub(crate) fn same_file_link(page: &str, at: &Url, old: &Url) -> Option<Url> {
    same_file_link_where(page, at, old, |_| true)
}

pub(crate) fn same_file_link_where(
    page: &str,
    at: &Url,
    old: &Url,
    accept: impl Fn(&Url) -> bool,
) -> Option<Url> {
    let name = file_name(old);
    let mut by_name = None;
    for raw in quoted(page) {
        let Ok(url) = at.join(&unescape(raw)) else {
            continue;
        };
        if !matches!(url.scheme(), "http" | "https") || url == *old {
            continue;
        }
        if same_place(&url, old) {
            if accept(&url) {
                return Some(url);
            }
            continue;
        }
        if by_name.is_none() && name.is_some() && file_name(&url) == name && accept(&url) {
            by_name = Some(url);
        }
    }
    by_name
}

fn same_place(a: &Url, b: &Url) -> bool {
    a.scheme() == b.scheme()
        && a.host_str().map(str::to_ascii_lowercase) == b.host_str().map(str::to_ascii_lowercase)
        && a.port_or_known_default() == b.port_or_known_default()
        && a.path() == b.path()
}

fn file_name(url: &Url) -> Option<String> {
    let last = url.path_segments()?.next_back()?;
    let (stem, ext) = last.rsplit_once('.')?;
    (!stem.is_empty() && !ext.is_empty() && ext.len() <= 10).then(|| last.to_owned())
}

fn quoted(page: &str) -> impl Iterator<Item = &str> {
    page.split(['"', '\''])
        .filter(|s| {
            s.len() <= MOST && !s.contains(|c: char| c.is_whitespace() || c == '<' || c == '>')
        })
        .filter(|s| {
            s.starts_with("http://")
                || s.starts_with("https://")
                || s.starts_with("http:\\/\\/")
                || s.starts_with("https:\\/\\/")
                || s.starts_with("//")
                || s.starts_with('/')
        })
}

fn unescape(raw: &str) -> String {
    raw.replace("\\/", "/")
        .replace("&amp;", "&")
        .replace("\\u0026", "&")
        .replace("&#38;", "&")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn url(s: &str) -> Url {
        Url::parse(s).unwrap()
    }

    #[test]
    fn the_same_address_under_a_new_key_is_found() {
        let old = url("https://cdn.example.com/files/Film.mkv?token=old&exp=1");
        let at = url("https://example.com/watch/42");
        let page = r#"<a href="https://cdn.example.com/files/Other.mkv?token=x">other</a>
            <a href="https://cdn.example.com/files/Film.mkv?token=new&amp;exp=2">Download</a>"#;
        assert_eq!(
            same_file_link(page, &at, &old).unwrap().as_str(),
            "https://cdn.example.com/files/Film.mkv?token=new&exp=2"
        );
        let script = r#"<script>var src = {"url":"https:\/\/cdn.example.com\/files\/Film.mkv?token=js"};</script>"#;
        assert_eq!(
            same_file_link(script, &at, &old).unwrap().as_str(),
            "https://cdn.example.com/files/Film.mkv?token=js"
        );
    }

    #[test]
    fn a_link_naming_the_same_file_is_taken_next() {
        let old = url("https://s3.example.net/bucket/abc/Report%202026.pdf?X-Amz-Signature=old");
        let at = url("https://example.com/docs/report");
        let page = r#"<a href='/get/9f/Report%202026.pdf?k=1'>PDF</a>
                      <a href="/get/9f/Summary.pdf?k=1">Summary</a>"#;
        assert_eq!(
            same_file_link(page, &at, &old).unwrap().as_str(),
            "https://example.com/get/9f/Report%202026.pdf?k=1"
        );
    }

    #[test]
    fn nothing_else_is_taken() {
        let old = url("https://dl.example.com/download?id=7&key=old");
        let at = url("https://example.com/f/7");
        let page = r#"<a href="https://dl.example.com/download?id=7&key=old">same</a>
            <a href="https://dl.example.com/other?id=7">x</a>
            <a href="/download">no name</a><a href="ftp://dl.example.com/download?id=7">ftp</a>
            <script>alert("download the file now")</script>"#;
        assert_eq!(same_file_link(page, &at, &old), None);
        let named = url("https://cdn.example.com/a/Film.mkv?t=1");
        let others = r#"<a href="https://cdn.example.com/a/Film.mkv.torrent">t</a>
            <a href="https://cdn.example.com/a/Film.mp4?t=2">mp4</a>"#;
        assert_eq!(same_file_link(others, &at, &named), None);
    }

    #[test]
    fn a_refused_first_link_does_not_hide_the_next() {
        let old = url("https://hls.example.com/v/42/master.m3u8?id=7&hash=old");
        let at = url("https://example.com/watch/42");
        let page = r#"<a href="https://hls.example.com/v/42/master.m3u8?id=8&amp;hash=new">x</a>
            <a href="https://hls.example.com/v/42/master.m3u8?id=7&amp;hash=new">y</a>"#;
        let same_id = |u: &Url| u.query_pairs().any(|(k, v)| k == "id" && v == "7");
        assert_eq!(
            same_file_link(page, &at, &old).unwrap().as_str(),
            "https://hls.example.com/v/42/master.m3u8?id=8&hash=new",
            "unfiltered: the first"
        );
        assert_eq!(
            same_file_link_where(page, &at, &old, same_id)
                .unwrap()
                .as_str(),
            "https://hls.example.com/v/42/master.m3u8?id=7&hash=new"
        );
        assert_eq!(same_file_link_where(page, &at, &old, |_| false), None);
    }
}
