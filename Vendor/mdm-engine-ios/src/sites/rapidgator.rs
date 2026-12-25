
use url::Url;

use super::PageSays;
use crate::html;

const SITE: &str = "rapidgator.net";
const SHORT: &str = "rg.to";

fn under(host: &str, domain: &str) -> bool {
    host == domain
        || host
            .strip_suffix(domain)
            .is_some_and(|sub| sub.len() > 1 && sub.ends_with('.'))
}

fn host_of(url: &Url) -> Option<String> {
    matches!(url.scheme(), "http" | "https")
        .then(|| url.host_str().map(str::to_ascii_lowercase))
        .flatten()
}

pub(crate) fn is_site(url: &Url) -> bool {
    host_of(url).is_some_and(|h| under(&h, SITE) || under(&h, SHORT))
}

fn is_file_host(url: &Url) -> bool {
    host_of(url).is_some_and(|h| {
        h.strip_suffix(".rapidgator.net").is_some_and(|label| {
            !label.is_empty()
                && label != "www"
                && label
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b == b'-')
        })
    })
}

fn is_file_link(url: &Url) -> bool {
    if !is_file_host(url) {
        return false;
    }
    let mut parts = url
        .path_segments()
        .into_iter()
        .flatten()
        .filter(|s| !s.is_empty());
    let by_path = parts.next() == Some("download") && parts.next().is_some();
    by_path
        || url
            .query_pairs()
            .any(|(k, v)| k == "r" && v.starts_with("download"))
}

fn is_id(s: &str) -> bool {
    (1..=64).contains(&s.len()) && s.bytes().all(|b| b.is_ascii_alphanumeric())
}

fn file_page(url: &Url) -> Option<Url> {
    let host = host_of(url)?;
    let pages_host = matches!(
        host.as_str(),
        SITE | SHORT | "www.rapidgator.net" | "www.rg.to"
    );
    if !pages_host {
        return None;
    }
    let mut parts = url.path_segments()?;
    if parts.next() != Some("file") || !parts.next().is_some_and(is_id) {
        return None;
    }
    let mut page = url.clone();
    page.set_host(Some(SITE)).ok()?;
    page.set_fragment(None);
    Some(page)
}

pub(crate) fn origin(url: &Url, pages: &[Url]) -> Option<Url> {
    if !is_file_link(url) {
        return None;
    }
    pages.iter().find_map(file_page)
}

pub(crate) fn expiring(url: &Url) -> bool {
    is_file_link(url)
}

pub(crate) fn same_party(a: &Url, b: &Url) -> bool {
    let ours = |u: &Url| host_of(u).is_some_and(|h| under(&h, SITE));
    ours(a) && ours(b) && a.port_or_known_default() == b.port_or_known_default()
}

pub(crate) fn expects_file(at: &Url) -> bool {
    is_file_link(at) || file_page(at).is_some()
}

pub(crate) fn read_page(at: &Url, page: &str) -> PageSays {
    if file_page(at).is_none() {
        return PageSays::Nothing;
    }
    html::links(page, at)
        .into_iter()
        .find(is_file_link)
        .or_else(|| script_link(page))
        .map_or(PageSays::Nothing, PageSays::Next)
}

fn script_link(page: &str) -> Option<Url> {
    let text = page.replace("\\/", "/");
    let mut rest = text.as_str();
    while let Some(i) = rest.find("://") {
        let start = rest[..i]
            .char_indices()
            .rev()
            .find(|(_, c)| !c.is_ascii_alphabetic())
            .map_or(0, |(s, c)| s + c.len_utf8());
        let tail = &rest[i..];
        let end = tail
            .find(|c: char| {
                c.is_whitespace() || matches!(c, '"' | '\'' | '<' | '>' | '\\' | '`' | ')')
            })
            .unwrap_or(tail.len());
        let candidate = html::decode(&rest[start..i + end]);
        if let Ok(url) = Url::parse(&candidate)
            && is_file_link(&url)
        {
            return Some(url);
        }
        rest = &rest[i + 3..];
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    fn url(s: &str) -> Url {
        Url::parse(s).unwrap()
    }

    const LINK: &str = "https://s118.rapidgator.net/download/0f3c9a2e-6b1d-4c8e-9a7f-2d5b8e1c4a60";
    const PAGE: &str =
        "https://rapidgator.net/file/6e2d0c8a3a7b4f1e9d5c2b1a0f9e8d7c/Lab.Archive.part1.rar.html";

    fn premium_page(link: &str) -> String {
        format!(
            r#"<!DOCTYPE html><html><head><title>Download file Lab.Archive.part1.rar</title></head>
<body><a href="/article/premium">Premium</a>
<a href="/download/AjaxStartTimer?fid=1">Slow download</a>
<div class="btm"><a class="btn btn-download"
   href="{link}">Download</a></div></body></html>"#
        )
    }

    #[test]
    fn a_file_link_has_its_page_as_origin() {
        let pages = [url("https://rapidgator.net/"), url(PAGE)];
        assert_eq!(origin(&url(LINK), &pages), Some(url(PAGE)));
        for (page, want) in [
            (
                "https://rg.to/file/6e2d0c8a3a7b4f1e9d5c2b1a0f9e8d7c/a.rar.html",
                "https://rapidgator.net/file/6e2d0c8a3a7b4f1e9d5c2b1a0f9e8d7c/a.rar.html",
            ),
            (
                "https://www.rapidgator.net/file/12345678#top",
                "https://rapidgator.net/file/12345678",
            ),
            (
                "http://RAPIDGATOR.net:8080/file/lab4Mt1500/a.zip.html",
                "http://rapidgator.net:8080/file/lab4Mt1500/a.zip.html",
            ),
        ] {
            assert_eq!(origin(&url(LINK), &[url(page)]), Some(url(want)), "{page}");
        }
        assert_eq!(
            origin(
                &url("https://pr12.rapidgator.net//?r=download/index&session_id=abc"),
                &[url(PAGE)]
            ),
            Some(url(PAGE))
        );
    }

    #[test]
    fn no_page_or_no_file_link_no_origin() {
        for pages in [
            vec![],
            vec![url("https://rapidgator.net/")],
            vec![url("https://rapidgator.net/folder/123/Stuff.html")],
            vec![url("https://rapidgator.net/file/")],
            vec![url("https://rapidgator.net/file/not-an-id/a.html")],
            vec![url("https://rapidgator.net.example/file/123/a.html")],
            vec![url("https://example.com/file/123/a.html")],
            vec![url("https://s118.rapidgator.net/file/123/a.html")],
        ] {
            assert_eq!(origin(&url(LINK), &pages), None, "{pages:?}");
        }
        for other in [
            PAGE,
            "https://rapidgator.net/download/AjaxStartTimer?fid=1",
            "https://www.rapidgator.net/download/abc",
            "https://s118.rapidgator.net/",
            "https://s118.rapidgator.net/download/",
            "https://s118.rapidgator.net.example/download/abc",
            "https://s118.notrapidgator.net/download/abc",
            "https://a.b.rapidgator.net/download/abc",
            "ftp://s118.rapidgator.net/download/abc",
        ] {
            assert_eq!(origin(&url(other), &[url(PAGE)]), None, "{other}");
            assert!(!expiring(&url(other)), "{other}");
        }
        assert!(expiring(&url(LINK)));
    }

    #[test]
    fn a_premium_page_gives_its_link() {
        let at = url(PAGE);
        assert_eq!(
            read_page(&at, &premium_page(LINK)),
            PageSays::Next(url(LINK))
        );
        let amp = format!("{LINK}?a=1&amp;b=2");
        assert_eq!(
            read_page(&at, &premium_page(&amp)),
            PageSays::Next(url(&format!("{LINK}?a=1&b=2")))
        );
        for script in [
            format!("<script>var premium_download_link = '{LINK}';</script>"),
            format!(
                "<script>window.dl = {{\"url\":\"{}\"}};</script>",
                LINK.replace('/', "\\/")
            ),
            format!("<div data-href=\"{LINK}\"></div>"),
        ] {
            let page = format!(
                "<html><body><a href=\"https://rapidgator.net/\">Home</a>\
                 <script src=\"https://static.rapidgator.net/js/app.js\"></script>{script}</body></html>"
            );
            assert_eq!(read_page(&at, &page), PageSays::Next(url(LINK)), "{script}");
        }
    }

    #[test]
    fn a_link_after_multibyte_punctuation_is_read() {
        let at = url(PAGE);
        for before in ["«", "\u{a0}", "—", "“", "日本語", "é", "🦀"] {
            let page =
                format!("<html><body><script>var s = '{before}{LINK}';</script></body></html>");
            assert_eq!(read_page(&at, &page), PageSays::Next(url(LINK)), "{before}");
        }
        assert_eq!(
            script_link("«https://s1.rapidgator.net/download/x"),
            Some(url("https://s1.rapidgator.net/download/x"))
        );
        for text in [
            format!("«{LINK}"),
            format!("🦀{}\u{2003}after", LINK.replace('/', "\\/")),
            format!("—:// «ftp://s1.rapidgator.net/download/x\u{a0}é{LINK}"),
        ] {
            assert_eq!(script_link(&text), Some(url(LINK)), "{text}");
        }
        assert_eq!(script_link("—://"), None);
    }

    #[test]
    fn other_pages_say_nothing() {
        let free = "<html><a href=\"/download/AjaxStartTimer?fid=1\">Slow download</a>\
                    <a href=\"https://rapidgator.net/auth/login\">Log in</a>\
                    <script>var timer = 'https://rapidgator.net/download/AjaxGetDownloadLink';</script></html>";
        assert_eq!(read_page(&url(PAGE), free), PageSays::Nothing);
        assert_eq!(
            read_page(&url("https://rapidgator.net/"), &premium_page(LINK)),
            PageSays::Nothing
        );
        assert_eq!(
            read_page(
                &url("https://example.com/file/123/a.html"),
                &premium_page(LINK)
            ),
            PageSays::Nothing
        );
        assert_eq!(
            read_page(
                &url(PAGE),
                &premium_page("https://s118.example.net/download/abc")
            ),
            PageSays::Nothing
        );
    }

    #[test]
    fn its_file_hosts_and_pages_expect_files() {
        for at in [LINK, PAGE, "https://rg.to/file/123"] {
            assert!(expects_file(&url(at)), "{at}");
        }
        for at in [
            "https://rapidgator.net/",
            "https://rapidgator.net/article/premium",
            "https://s118.rapidgator.net/",
            "https://example.com/download/abc",
        ] {
            assert!(!expects_file(&url(at)), "{at}");
        }
    }

    #[test]
    fn its_hosts_are_one_party() {
        assert!(same_party(&url(LINK), &url(PAGE)));
        assert!(same_party(
            &url("http://s1.rapidgator.net:9000/download/a"),
            &url("http://rapidgator.net:9000/file/1")
        ));
        for (a, b) in [
            (LINK, "https://rg.to/file/1"),
            (LINK, "https://rapidgator.net.example/file/1"),
            (LINK, "https://example.com/"),
            (
                "http://s1.rapidgator.net:9000/download/a",
                "http://rapidgator.net:9001/file/1",
            ),
        ] {
            assert!(!same_party(&url(a), &url(b)), "{a} {b}");
        }
    }
}
