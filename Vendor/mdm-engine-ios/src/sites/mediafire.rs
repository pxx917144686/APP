
use url::Url;

use super::PageSays;
use crate::html;

const SITE: &str = "mediafire.com";
const WWW: &str = "www.mediafire.com";
const REPAIR: &str = "/download_repair.php";
const BUTTON: &str = "downloadButton";

pub(crate) fn is_site(url: &Url) -> bool {
    matches!(url.scheme(), "http" | "https")
        && url.host_str().is_some_and(|h| {
            let h = h.to_ascii_lowercase();
            h == SITE || h.ends_with(".mediafire.com")
        })
}

fn is_file_host(url: &Url) -> bool {
    is_site(url)
        && url.host_str().is_some_and(|h| {
            let h = h.to_ascii_lowercase();
            h.strip_suffix(".mediafire.com")
                .and_then(|sub| sub.strip_prefix("download"))
                .is_some_and(|n| !n.is_empty() && n.bytes().all(|b| b.is_ascii_digit()))
        })
}

fn is_key(s: &str) -> bool {
    (6..=64).contains(&s.len()) && s.bytes().all(|b| b.is_ascii_alphanumeric())
}

fn file_page(from: &Url, key: &str) -> Option<Url> {
    let mut page = from.clone();
    page.set_host(Some(WWW)).ok()?;
    page.set_path(&format!("/file/{key}"));
    page.set_query(None);
    page.set_fragment(None);
    Some(page)
}

fn file_key(url: &Url) -> Option<&str> {
    if !is_file_host(url) {
        return None;
    }
    let mut parts = url.path_segments()?;
    let (ticket, key, name) = (parts.next()?, parts.next()?, parts.next()?);
    (!ticket.is_empty() && is_key(key) && !name.is_empty()).then_some(key)
}

pub(crate) fn origin(url: &Url) -> Option<Url> {
    file_page(url, file_key(url)?)
}

pub(crate) fn expects_file(at: &Url) -> bool {
    if !is_site(at) {
        return false;
    }
    if is_file_host(at) {
        return true;
    }
    let first = at.path_segments().and_then(|mut s| s.next()).unwrap_or("");
    at.path() == REPAIR || matches!(first, "file" | "file_premium" | "download")
}

pub(crate) fn read_page(at: &Url, page: &str) -> PageSays {
    if !is_site(at) || is_file_host(at) {
        return PageSays::Nothing;
    }
    if at.path() == REPAIR {
        return at
            .query_pairs()
            .find(|(k, _)| k == "qkey")
            .filter(|(_, v)| is_key(v))
            .and_then(|(_, key)| file_page(at, &key))
            .map_or(PageSays::Nothing, PageSays::Next);
    }
    html::tags(page, "a")
        .filter(|(_, tag)| html::attribute(tag, "id").is_some_and(|id| html::decode(&id) == BUTTON))
        .filter_map(|(_, tag)| html::attribute(tag, "href"))
        .filter_map(|href| at.join(html::decode(&href).trim()).ok())
        .find(|next| file_key(next).is_some())
        .map_or(PageSays::Nothing, PageSays::Next)
}

fn page_key(url: &Url) -> Option<&str> {
    if !is_site(url) || is_file_host(url) {
        return None;
    }
    let mut parts = url.path_segments()?;
    let kind = parts.next()?;
    let key = parts.next()?;
    (matches!(kind, "file" | "file_premium" | "download") && is_key(key)).then_some(key)
}

pub(crate) fn name_in_address(url: &Url) -> Option<String> {
    page_key(url)?;
    let mut parts = url.path_segments()?;
    let kind = parts.next()?;
    let name = parts.nth(1)?;
    let name = percent_encoding::percent_decode_str(name).decode_utf8_lossy();
    let name = name.trim();
    (matches!(kind, "file" | "file_premium") && !name.is_empty() && name != "file")
        .then(|| name.to_owned())
}

pub(crate) fn info_api(url: &Url) -> Option<Url> {
    let key = page_key(url)?;
    let mut api = url.clone();
    api.set_host(Some(WWW)).ok()?;
    if api.port().is_none() {
        api.set_scheme("https").ok()?;
    }
    api.set_path("/api/1.5/file/get_info.php");
    api.set_query(Some(&format!("quick_key={key}&response_format=json")));
    api.set_fragment(None);
    Some(api)
}

pub(crate) fn read_info(answer: &[u8]) -> Option<Result<(String, Option<u64>), ()>> {
    let v: serde_json::Value = serde_json::from_slice(answer).ok()?;
    let r = v.get("response")?;
    let info = r
        .get("file_info")
        .or_else(|| r.get("file_infos").and_then(|l| l.get(0)))
        .filter(|i| i.is_object());
    match info {
        Some(i) => {
            let name = i.get("filename")?.as_str()?.trim();
            if name.is_empty() || name.contains(['/', '\\']) {
                return None;
            }
            let name = crate::naming::single_file_name(name)?;
            let size = i.get("size").and_then(|s| {
                s.as_u64()
                    .or_else(|| s.as_str().and_then(|s| s.parse().ok()))
            });
            Some(Ok((name, size)))
        }
        None if r.get("error").and_then(|e| e.as_u64()) == Some(110)
            || r.get("result").and_then(|e| e.as_str()) == Some("Success") =>
        {
            Some(Err(()))
        }
        None => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn url(s: &str) -> Url {
        Url::parse(s).unwrap()
    }

    const FILE: &str = "https://download850.mediafire.com/w6kt4imij6hgYO_vTSXBgkKJTdz0bgmrxu/k4makp2pk726bmb/Fonts%20and%20more.zip";

    fn file_page_html(href: &str) -> String {
        format!(
            r#"<!DOCTYPE html><html><head><title>Fonts - MediaFire</title></head><body>
<a href="/login/">Log in</a>
<a class="download_link" href="https://app.mediafire.example/get">Get the app</a>
<div class="download_link"><a class="input popsok"
           aria-label="Download file"
           href="{href}"           id="downloadButton"
           rel="nofollow">Download (1.2MB)</a></div>
</body></html>"#
        )
    }

    #[test]
    fn a_file_address_has_its_page_as_origin() {
        assert_eq!(
            origin(&url(FILE)),
            Some(url("https://www.mediafire.com/file/k4makp2pk726bmb"))
        );
        assert_eq!(
            origin(&url(
                "http://DOWNLOAD1589.MediaFire.com:8080/c89ag42y1swg7/k4makp2pk726bmb/a.bin?x=1#y"
            )),
            Some(url("http://www.mediafire.com:8080/file/k4makp2pk726bmb"))
        );
        for other in [
            "https://www.mediafire.com/file/k4makp2pk726bmb/Fonts.zip/file",
            "https://mediafire.com/",
            "https://download.mediafire.com/t/k4makp2pk726bmb/a.zip",
            "https://downloadx1.mediafire.com/t/k4makp2pk726bmb/a.zip",
            "https://download850.mediafire.com.example/t/k4makp2pk726bmb/a.zip",
            "https://download850.notmediafire.com/t/k4makp2pk726bmb/a.zip",
            "https://download850.mediafire.com/t/k4makp2pk726bmb",
            "https://download850.mediafire.com/t/k4m/a.zip",
            "https://download850.mediafire.com/t/key-with-dash/a.zip",
            "ftp://download850.mediafire.com/t/k4makp2pk726bmb/a.zip",
        ] {
            assert_eq!(origin(&url(other)), None, "{other}");
        }
    }

    #[test]
    fn a_file_page_gives_its_button() {
        let at = url("https://www.mediafire.com/file/k4makp2pk726bmb/Fonts.zip/file");
        assert_eq!(
            read_page(&at, &file_page_html(FILE)),
            PageSays::Next(url(FILE))
        );
        let amp = FILE.replace("Fonts%20and%20more.zip", "a.zip?b=1&amp;c=2");
        for at in [
            "https://www.mediafire.com/file_premium/k4makp2pk726bmb/Fonts.zip",
            "https://www.mediafire.com/download/k4makp2pk726bmb",
        ] {
            assert_eq!(
                read_page(&url(at), &file_page_html(&amp)),
                PageSays::Next(url(&FILE.replace("Fonts%20and%20more.zip", "a.zip?b=1&c=2"))),
                "{at}"
            );
        }
        for (at, page) in [
            (
                at.as_str(),
                file_page_html("https://www.mediafire.com/upgrade/"),
            ),
            (at.as_str(), file_page_html("javascript:void(0)")),
            (
                at.as_str(),
                "<html><a href=\"/login/\">Log in</a></html>".to_owned(),
            ),
            ("https://example.com/file/x", file_page_html(FILE)),
        ] {
            assert_eq!(read_page(&url(at), &page), PageSays::Nothing, "{at}");
        }
    }

    #[test]
    fn the_repair_page_leads_to_the_files_page() {
        let repair = url(
            "https://www.mediafire.com/download_repair.php?flag=1&dkey=w6kt4imij6hg&qkey=k4makp2pk726bmb&ip=192%2E0%2E2%2E1&ref=3",
        );
        assert_eq!(
            read_page(&repair, "<html><a href=\"/help/\">Help</a></html>"),
            PageSays::Next(url("https://www.mediafire.com/file/k4makp2pk726bmb"))
        );
        for bad in [
            "https://www.mediafire.com/download_repair.php?flag=1",
            "https://www.mediafire.com/download_repair.php?qkey=..%2F..",
        ] {
            assert_eq!(read_page(&url(bad), ""), PageSays::Nothing, "{bad}");
        }
    }

    #[test]
    fn its_pages_and_file_hosts_expect_files() {
        for at in [
            FILE,
            "https://www.mediafire.com/file/k4makp2pk726bmb/Fonts.zip/file",
            "https://www.mediafire.com/file_premium/k4makp2pk726bmb/Fonts.zip",
            "https://www.mediafire.com/download/k4makp2pk726bmb",
            "https://www.mediafire.com/download_repair.php?qkey=k4makp2pk726bmb",
        ] {
            assert!(expects_file(&url(at)), "{at}");
        }
        for at in [
            "https://www.mediafire.com/",
            "https://www.mediafire.com/folder/abc123/Stuff",
            "https://blog.mediafire.com/post",
            "https://example.com/file/k4makp2pk726bmb",
        ] {
            assert!(!expects_file(&url(at)), "{at}");
        }
    }

    #[test]
    fn file_pages_are_looked_up_through_the_api() {
        assert_eq!(
            info_api(&url(
                "https://www.mediafire.com/file/bh3c2xcde57eqpf/a.part01.rar/file"
            )),
            Some(url(
                "https://www.mediafire.com/api/1.5/file/get_info.php?quick_key=bh3c2xcde57eqpf&response_format=json"
            ))
        );
        assert_eq!(
            info_api(&url(
                "http://mediafire.com/file/bh3c2xcde57eqpf/a.part01.rar/file"
            )),
            Some(url(
                "https://www.mediafire.com/api/1.5/file/get_info.php?quick_key=bh3c2xcde57eqpf&response_format=json"
            ))
        );
        for other in [
            FILE,
            "https://www.mediafire.com/folder/abc123/x",
            "https://example.com/file/bh3c2xcde57eqpf/a",
        ] {
            assert_eq!(info_api(&url(other)), None, "{other}");
        }
        let one = br#"{"response":{"action":"file/get_info","file_info":{"quickkey":"k","filename":"a.part01.rar","size":"5315022028"},"result":"Success"}}"#;
        assert_eq!(
            read_info(one),
            Some(Ok(("a.part01.rar".into(), Some(5315022028))))
        );
        let list = br#"{"response":{"file_infos":[{"quickkey":"k","filename":"b.rar","size":"12"}],"result":"Success"}}"#;
        assert_eq!(read_info(list), Some(Ok(("b.rar".into(), Some(12)))));
        let gone = br#"{"response":{"action":"file/get_info","message":"Unknown or invalid QuickKey","error":110,"result":"Error"}}"#;
        assert_eq!(read_info(gone), Some(Err(())));
        let device =
            br#"{"response":{"file_info":{"filename":"CON","size":"1"},"result":"Success"}}"#;
        assert!(matches!(read_info(device), Some(Ok((n, _))) if n != "CON"));
        for odd in [
            &b"<html>"[..],
            br#"{"response":{"result":"Error","error":1}}"#,
            br#"{"response":{"file_info":{"filename":"../x"}}}"#,
        ] {
            assert_eq!(read_info(odd), None);
        }
    }

    #[test]
    fn a_file_pages_address_names_its_file() {
        let name = |u: &str| name_in_address(&url(u));
        assert_eq!(
            name("https://www.mediafire.com/file/k4makp2pk726bmb/Fonts%20and%20more.zip/file")
                .as_deref(),
            Some("Fonts and more.zip")
        );
        assert_eq!(
            name("https://www.mediafire.com/file_premium/k4makp2pk726bmb/a.part1.rar").as_deref(),
            Some("a.part1.rar")
        );
        for none in [
            "https://www.mediafire.com/file/k4makp2pk726bmb",
            "https://www.mediafire.com/file/k4makp2pk726bmb/file",
            "https://www.mediafire.com/download/k4makp2pk726bmb",
            FILE,
            "https://example.com/file/k4makp2pk726bmb/a.zip/file",
        ] {
            assert_eq!(name(none), None, "{none}");
        }
    }
}
