
use url::Url;

pub fn is_archive_host(url: &Url) -> bool {
    matches!(url.scheme(), "http" | "https")
        && url.host_str().is_some_and(|h| {
            h.eq_ignore_ascii_case("archive.org")
                || h.to_ascii_lowercase().ends_with(".archive.org")
        })
}

pub(crate) fn same_party(a: &Url, b: &Url) -> bool {
    is_archive_host(a)
        && is_archive_host(b)
        && a.port_or_known_default() == b.port_or_known_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn url(s: &str) -> Url {
        Url::parse(s).unwrap()
    }

    #[test]
    fn recognizes_archive_org_and_storage_subdomains() {
        assert!(is_archive_host(&url(
            "https://archive.org/download/item/file.pdf"
        )));
        assert!(is_archive_host(&url("http://ARCHIVE.ORG/details/item")));
        assert!(is_archive_host(&url(
            "https://ia600100.us.archive.org/24/items/item/file.pdf"
        )));
        assert!(is_archive_host(&url(
            "https://ia800102.us.archive.org/items/item/file.zip"
        )));
        assert!(is_archive_host(&url(
            "https://dn720303.ca.archive.org/0/items/item/file.epub"
        )));
        assert!(is_archive_host(&url("https://services.archive.org/api/")));

        assert!(!is_archive_host(&url("https://notarchive.org/download")));
        assert!(!is_archive_host(&url("https://fake-archive.org/")));
        assert!(!is_archive_host(&url("https://archive.org.attacker.com/")));
        assert!(!is_archive_host(&url("ftp://archive.org/download/item")));
    }

    #[test]
    fn archive_org_and_petabox_storage_are_same_party() {
        let frontend = url("https://archive.org/download/item/file.pdf");
        let storage1 = url("https://ia600100.us.archive.org/24/items/item/file.pdf");
        let storage2 = url("https://ia800102.us.archive.org/items/item/file.pdf");
        let foreign = url("https://example.com/file.pdf");

        assert!(same_party(&frontend, &storage1));
        assert!(same_party(&storage1, &storage2));
        assert!(same_party(&frontend, &storage2));

        assert!(!same_party(&frontend, &foreign));
        assert!(!same_party(&storage1, &foreign));

        let different_port = url("https://ia600100.us.archive.org:8443/items/item/file.pdf");
        assert!(!same_party(&frontend, &different_port));
    }
}
