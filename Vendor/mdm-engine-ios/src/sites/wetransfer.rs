
use base64::Engine as _;
use url::Url;

use super::Refusal;

pub(crate) const SITE: &str = "WeTransfer";
const WORKER_PATH: &str = "/download/local-bartender";

pub(crate) fn is_site(url: &Url) -> bool {
    matches!(url.scheme(), "http" | "https")
        && url.host_str().is_some_and(|h| {
            let h = h.to_ascii_lowercase();
            h == "wetransfer.com" || h.ends_with(".wetransfer.com")
        })
}

fn is_id(s: &str, min: usize) -> bool {
    (min..=128).contains(&s.len()) && s.bytes().all(|b| b.is_ascii_alphanumeric())
}

#[derive(Clone, PartialEq, Eq)]
pub(crate) struct Transfer {
    pub(crate) id: String,
    security_hash: String,
    recipient_id: Option<String>,
    intent: String,
    file_ids: Vec<String>,
    domain_user_id: Option<String>,
    password: Option<String>,
    order_auth: Option<String>,
    access_token: Option<String>,
    local_storage_id: Option<String>,
    current_team: Option<String>,
}

impl std::fmt::Debug for Transfer {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Transfer")
            .field("id", &self.id)
            .field("recipient_id", &self.recipient_id)
            .field("intent", &self.intent)
            .field("file_ids", &self.file_ids)
            .finish_non_exhaustive()
    }
}

pub(crate) fn transfer(url: &Url) -> Option<Transfer> {
    if !is_site(url) {
        return None;
    }
    if url.path() == WORKER_PATH {
        return worker_transfer(url);
    }
    let parts: Vec<&str> = url.path_segments()?.filter(|p| !p.is_empty()).collect();
    let (id, recipient, hash) = match parts.as_slice() {
        ["downloads" | "previews", id, hash] => (*id, None, *hash),
        ["downloads" | "previews", id, recipient, hash] => (*id, Some(*recipient), *hash),
        _ => return None,
    };
    if !is_id(id, 8) || !is_id(hash, 4) || recipient.is_some_and(|r| !is_id(r, 8)) {
        return None;
    }
    Some(Transfer {
        id: id.to_owned(),
        security_hash: hash.to_owned(),
        recipient_id: recipient.map(str::to_owned),
        intent: "entire_transfer".to_owned(),
        file_ids: Vec::new(),
        domain_user_id: None,
        password: None,
        order_auth: None,
        access_token: None,
        local_storage_id: None,
        current_team: None,
    })
}

fn worker_transfer(url: &Url) -> Option<Transfer> {
    let id = url
        .query_pairs()
        .find(|(k, _)| k == "id")
        .map(|(_, v)| v.into_owned())?;
    let json = base64::engine::general_purpose::STANDARD
        .decode(id.trim().trim_end_matches('='))
        .or_else(|_| {
            base64::engine::general_purpose::STANDARD_NO_PAD.decode(id.trim().trim_end_matches('='))
        })
        .ok()?;
    let v: serde_json::Value = serde_json::from_slice(&json).ok()?;
    let text = |k: &str| {
        v.get(k)
            .and_then(|s| s.as_str())
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_owned)
    };
    let (id, hash) = (text("transferId")?, text("secret")?);
    if !is_id(&id, 8) || !is_id(&hash, 4) {
        return None;
    }
    let recipient = text("recipientId").filter(|r| is_id(r, 8));
    let file_ids: Vec<String> = text("fileIds")
        .map(|l| {
            l.split(',')
                .map(str::trim)
                .filter(|f| is_id(f, 4))
                .map(str::to_owned)
                .collect()
        })
        .unwrap_or_default();
    let intent = text("intent")
        .filter(|i| i.bytes().all(|b| b.is_ascii_lowercase() || b == b'_'))
        .unwrap_or_else(|| "entire_transfer".to_owned());
    Some(Transfer {
        id,
        security_hash: hash,
        recipient_id: recipient,
        intent,
        file_ids,
        domain_user_id: text("domainUserId"),
        password: text("password"),
        order_auth: text("orderAccessToken"),
        access_token: text("accessToken"),
        local_storage_id: text("localStorageId"),
        current_team: text("currentTeamId"),
    })
}

pub(crate) fn not_a_file(url: &Url) -> Option<Refusal> {
    let rest = url.path().strip_prefix(WORKER_PATH)?.strip_prefix('/')?;
    (is_site(url) && !rest.is_empty()).then(|| Refusal::NeedsBrowser {
        site: SITE.to_owned(),
    })
}

pub(crate) type Headers = Vec<(&'static str, String)>;

pub(crate) fn request(link: &Url, t: &Transfer) -> Option<(Url, String, Headers)> {
    api_request(link, t, "download", true)
}

pub(crate) fn prepare_request(link: &Url, t: &Transfer) -> Option<(Url, String, Headers)> {
    api_request(link, t, "prepare-download", false)
}

fn api_request(
    link: &Url,
    t: &Transfer,
    what: &str,
    files: bool,
) -> Option<(Url, String, Headers)> {
    let mut api = link.clone();
    if api.port().is_none() {
        api.set_scheme("https").ok()?;
    }
    api.set_path(&format!("/api/v4/transfers/{}/{what}", t.id));
    api.set_query(None);
    api.set_fragment(None);
    let mut body = serde_json::Map::new();
    body.insert("security_hash".into(), t.security_hash.clone().into());
    if files {
        body.insert("intent".into(), t.intent.clone().into());
    }
    if let Some(r) = &t.recipient_id {
        body.insert("recipient_id".into(), r.clone().into());
    }
    if files && !t.file_ids.is_empty() {
        body.insert("file_ids".into(), t.file_ids.clone().into());
    }
    if let Some(d) = &t.domain_user_id {
        body.insert("domain_user_id".into(), d.clone().into());
    }
    if let Some(p) = &t.password {
        body.insert("password".into(), p.clone().into());
    }
    let mut headers = Vec::new();
    if let Some(o) = &t.order_auth {
        headers.push(("x-order-auth", o.clone()));
    }
    if let Some(a) = &t.access_token {
        headers.push(("authorization", format!("Bearer {a}")));
    }
    if let Some(l) = &t.local_storage_id {
        headers.push(("x-local-storage-id", l.clone()));
    }
    if let Some(c) = &t.current_team {
        headers.push(("x-current-team", c.clone()));
    }
    Some((api, serde_json::Value::Object(body).to_string(), headers))
}

#[derive(Debug, PartialEq, Eq)]
pub(crate) enum Answer {
    File(Url),
    Refused(Refusal),
    NoAccess,
    Busy,
    Other,
}

pub(crate) fn read_answer(status: u16, body: &[u8]) -> Answer {
    match status {
        200..=299 => {
            let link = serde_json::from_slice::<serde_json::Value>(body)
                .ok()
                .and_then(|v| v.get("direct_link")?.as_str().map(str::to_owned))
                .and_then(|l| Url::parse(&l).ok())
                .filter(|u| matches!(u.scheme(), "http" | "https"));
            link.map_or_else(
                || {
                    Answer::Refused(Refusal::NeedsBrowser {
                        site: SITE.to_owned(),
                    })
                },
                Answer::File,
            )
        }
        404 | 410 => Answer::Refused(Refusal::Expired {
            site: SITE.to_owned(),
        }),
        403 => Answer::NoAccess,
        401 => Answer::Refused(Refusal::NeedsBrowser {
            site: SITE.to_owned(),
        }),
        429 | 502..=504 => Answer::Busy,
        _ => Answer::Other,
    }
}

pub(crate) fn read_prepared(status: u16, body: &[u8]) -> Refusal {
    let site = SITE.to_owned();
    let gone = match status {
        404 | 410 => true,
        200..=299 => serde_json::from_slice::<serde_json::Value>(body).is_ok_and(|v| {
            matches!(
                v.get("state").and_then(|s| s.as_str()),
                Some("expired" | "deleted")
            ) || v.get("deleted_at").is_some_and(|d| !d.is_null())
        }),
        _ => false,
    };
    if gone {
        Refusal::Expired { site }
    } else {
        Refusal::NeedsBrowser { site }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn url(s: &str) -> Url {
        Url::parse(s).unwrap()
    }

    const ID: &str = "4c7e2b0f9d1a3e5b6c8d0f2a4b6c8e0a20261206081500";
    const RECIPIENT: &str = "9a8b7c6d5e4f3a2b1c0d9e8f7a6b5c4d20261206081501";

    fn button(details: &str) -> Url {
        let id = base64::engine::general_purpose::STANDARD.encode(details);
        let mut u = url("https://wetransfer.com/download/local-bartender");
        u.query_pairs_mut().append_pair("id", &id);
        u
    }

    #[test]
    fn a_transfers_page_names_it() {
        let t = transfer(&url(&format!(
            "https://wetransfer.com/downloads/{ID}/1a2b3c?t_exp=1&t_lsid=x&t_network=link"
        )))
        .unwrap();
        assert_eq!(t.id, ID);
        assert_eq!(t.security_hash, "1a2b3c");
        assert_eq!(t.recipient_id, None);
        assert_eq!(t.intent, "entire_transfer");
        let t = transfer(&url(&format!(
            "https://WWW.wetransfer.com/downloads/{ID}/{RECIPIENT}/1a2b3c"
        )))
        .unwrap();
        assert_eq!(t.recipient_id.as_deref(), Some(RECIPIENT));
        assert_eq!(t.security_hash, "1a2b3c");
        let t = transfer(&url(&format!(
            "https://wetransfer.com/previews/{ID}/1a2b3c?auto_preview=true"
        )))
        .unwrap();
        assert_eq!((t.id.as_str(), t.security_hash.as_str()), (ID, "1a2b3c"));
        let t = transfer(&url(&format!(
            "https://wetransfer.com/previews/{ID}/{RECIPIENT}/1a2b3c"
        )))
        .unwrap();
        assert_eq!(t.recipient_id.as_deref(), Some(RECIPIENT));
        assert!(
            transfer(&url(&format!(
                "https://studio.wetransfer.com/downloads/{ID}/1a2b3c"
            )))
            .is_some()
        );
    }

    #[test]
    fn other_addresses_and_look_alikes_are_left_alone() {
        for link in [
            "https://wetransfer.com/".to_owned(),
            "https://wetransfer.com/downloads".to_owned(),
            format!("https://wetransfer.com/downloads/{ID}"),
            format!("https://wetransfer.com/previews/{ID}"),
            format!("https://wetransfer.com/preview/{ID}/1a2b3c"),
            format!("https://wetransfer.com/downloads/{ID}/1a2b3c/x/y"),
            format!("https://wetransfer.com/downloads/{ID}/1a%2F2b"),
            format!("https://wetransfer.com/downloads/../{ID}/1a2b3c"),
            format!("https://wetransfer.com.example/downloads/{ID}/1a2b3c"),
            format!("https://notwetransfer.com/downloads/{ID}/1a2b3c"),
            format!("ftp://wetransfer.com/downloads/{ID}/1a2b3c"),
            "https://download.wetransfer.com/eu2/abc/file.zip?token=x".to_owned(),
            "https://we.tl/t-AbCdEf1234".to_owned(),
        ] {
            assert_eq!(transfer(&url(&link)), None, "{link}");
        }
    }

    #[test]
    fn the_download_buttons_address_names_its_transfer() {
        let details = format!(
            r#"{{"apiBase":"/api/v4","ddProxyBase":"https://local-bartender-dd-proxy.wetransfer.net/api","transferId":"{ID}","secret":"1a2b3c","intent":"entire_transfer","downloadId":"0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0"}}"#
        );
        let t = transfer(&button(&details)).unwrap();
        assert_eq!(t.id, ID);
        assert_eq!(t.security_hash, "1a2b3c");
        assert_eq!(t.intent, "entire_transfer");
        assert!(t.file_ids.is_empty() && t.password.is_none() && t.access_token.is_none());

        let details = format!(
            r#"{{"apiBase":"https://evil.example/api/v4","transferId":"{ID}","secret":"1a2b3c","intent":"single_file","fileIds":"f1e2d3c4b5a6,a6b5c4d3e2f1","recipientId":"{RECIPIENT}","password":"pw","orderAccessToken":"oat","accessToken":"tok","domainUserId":"dui"}}"#
        );
        let t = transfer(&button(&details)).unwrap();
        assert_eq!(t.intent, "single_file");
        assert_eq!(t.file_ids, ["f1e2d3c4b5a6", "a6b5c4d3e2f1"]);
        assert_eq!(t.recipient_id.as_deref(), Some(RECIPIENT));
        let shown = format!("{t:?}");
        assert!(
            !shown.contains("pw") && !shown.contains("tok") && !shown.contains("oat"),
            "{shown}"
        );
        let (api, body, headers) = request(&button(&details), &t).unwrap();
        assert_eq!(
            api.as_str(),
            format!("https://wetransfer.com/api/v4/transfers/{ID}/download")
        );
        let body: serde_json::Value = serde_json::from_str(&body).unwrap();
        assert_eq!(
            body,
            serde_json::json!({
                "security_hash": "1a2b3c",
                "intent": "single_file",
                "recipient_id": RECIPIENT,
                "file_ids": ["f1e2d3c4b5a6", "a6b5c4d3e2f1"],
                "domain_user_id": "dui",
                "password": "pw",
            })
        );
        assert_eq!(
            headers,
            [
                ("x-order-auth", "oat".to_owned()),
                ("authorization", "Bearer tok".to_owned())
            ]
        );
    }

    #[test]
    fn a_broken_button_address_is_no_transfer() {
        for details in [
            "not json".to_owned(),
            r#"{"secret":"1a2b3c","intent":"entire_transfer"}"#.to_owned(),
            format!(r#"{{"transferId":"{ID}","intent":"entire_transfer"}}"#),
            format!(r#"{{"transferId":"../{ID}","secret":"1a2b3c"}}"#),
            format!(r#"{{"transferId":"{ID}","secret":"1a/2b"}}"#),
        ] {
            assert_eq!(transfer(&button(&details)), None, "{details}");
        }
        assert_eq!(
            transfer(&url("https://wetransfer.com/download/local-bartender")),
            None
        );
        assert_eq!(
            transfer(&url(
                "https://wetransfer.com/download/local-bartender?id=%%%"
            )),
            None
        );
        let t = transfer(&button(&format!(
            r#"{{"transferId":"{ID}","secret":"1a2b3c","intent":"Drop Table"}}"#
        )))
        .unwrap();
        assert_eq!(t.intent, "entire_transfer");
    }

    #[test]
    fn the_workers_own_address_needs_the_browser() {
        let needs = Some(Refusal::NeedsBrowser {
            site: SITE.to_owned(),
        });
        assert_eq!(
            not_a_file(&url(
                "https://wetransfer.com/download/local-bartender/0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0"
            )),
            needs
        );
        for other in [
            "https://wetransfer.com/download/local-bartender?id=abc",
            "https://wetransfer.com/download/local-bartender/",
            "https://example.com/download/local-bartender/abc",
            "https://wetransfer.com/download/local-bartenders/abc",
        ] {
            assert_eq!(not_a_file(&url(other)), None, "{other}");
        }
    }

    #[test]
    fn the_api_is_asked_over_https_on_the_links_site() {
        let page = url(&format!(
            "http://wetransfer.com/downloads/{ID}/{RECIPIENT}/1a2b3c?x=1#y"
        ));
        let t = transfer(&page).unwrap();
        let (api, body, headers) = request(&page, &t).unwrap();
        assert_eq!(
            api.as_str(),
            format!("https://wetransfer.com/api/v4/transfers/{ID}/download")
        );
        assert_eq!(
            serde_json::from_str::<serde_json::Value>(&body).unwrap(),
            serde_json::json!({"security_hash": "1a2b3c", "intent": "entire_transfer", "recipient_id": RECIPIENT})
        );
        assert!(headers.is_empty());
        let lab = url(&format!("http://wetransfer.com:8123/downloads/{ID}/1a2b3c"));
        let (api, ..) = request(&lab, &transfer(&lab).unwrap()).unwrap();
        assert_eq!(
            api.as_str(),
            format!("http://wetransfer.com:8123/api/v4/transfers/{ID}/download")
        );
    }

    #[test]
    fn a_recorded_button_address_asks_as_the_worker_does() {
        let details = r#"{"apiBase":"/api/v4","ddProxyBase":"https://local-bartender-dd-proxy.wetransfer.net/api","transferId":"1d06a056a212700cd6e069cfe8454d3d20261206094447","secret":"7c753c","intent":"entire_transfer","downloadId":"03aba2c2-522b-477a-a9a5-70444ec2b5f2","accessToken":"access-token","localStorageId":"storage-id","currentTeamId":"team-id"}"#;
        let link = button(details);
        let t = transfer(&link).unwrap();
        assert_eq!(t.id, "1d06a056a212700cd6e069cfe8454d3d20261206094447");
        let shown = format!("{t:?}");
        assert!(
            !shown.contains("access-token") && !shown.contains("storage-id"),
            "{shown}"
        );
        let (api, body, headers) = request(&link, &t).unwrap();
        assert_eq!(
            api.as_str(),
            "https://wetransfer.com/api/v4/transfers/1d06a056a212700cd6e069cfe8454d3d20261206094447/download"
        );
        assert_eq!(
            serde_json::from_str::<serde_json::Value>(&body).unwrap(),
            serde_json::json!({"security_hash": "7c753c", "intent": "entire_transfer"})
        );
        assert_eq!(
            headers,
            [
                ("authorization", "Bearer access-token".to_owned()),
                ("x-local-storage-id", "storage-id".to_owned()),
                ("x-current-team", "team-id".to_owned()),
            ]
        );
    }

    #[test]
    fn the_apis_recorded_answers() {
        let site = || SITE.to_owned();
        for name in [
            "mdm-test-300mb.bin",
            "wetransfer_mdm-test-files_2026-12-06_0944.zip",
        ] {
            let link = format!(
                "https://download.wetransfer.com/eugv/e924e7f8a85ad8ecc91560eb0030759c20261206093505/52cf3775fae875d6f3934d4b79bacec22383ac82/{name}?cf=y&token=t0ken"
            );
            let answer = format!("{{\n  \"direct_link\": \"{link}\"\n}}");
            assert_eq!(
                read_answer(200, answer.as_bytes()),
                Answer::File(url(&link))
            );
        }
        assert_eq!(
            read_answer(403, br#"{"message":"No download access to this Transfer"}"#),
            Answer::NoAccess
        );
        assert_eq!(
            read_answer(
                404,
                br#"{"message":"Couldn't find Transfer with [WHERE `transfers`.`public_id` = ?]"}"#
            ),
            Answer::Refused(Refusal::Expired { site: site() })
        );
        assert_eq!(
            read_answer(400, br#"{"message":"Missing parameter :security_hash"}"#),
            Answer::Other
        );
        assert_eq!(
            read_answer(
                415,
                br#"{"error":"Only JSON or Multipart request bodies are supported"}"#
            ),
            Answer::Other
        );
    }

    #[test]
    fn why_no_access() {
        let site = || SITE.to_owned();
        let gone = || Refusal::Expired { site: site() };
        let browser = || Refusal::NeedsBrowser { site: site() };
        assert_eq!(
            read_prepared(404, br#"{"message":"Transfer not found"}"#),
            gone()
        );
        assert_eq!(
            read_prepared(403, br#"{"message":"No download access to this Transfer"}"#),
            browser()
        );
        let there = br#"{"id":"1d06a056a212700cd6e069cfe8454d3d20261206094447","state":"downloadable","deleted_at":null,"expires_at":"2026-12-09T09:44:55Z","password_protected":false,"encrypted":false}"#;
        assert_eq!(read_prepared(200, there), browser());
        for gone_now in [
            br#"{"state":"expired","deleted_at":null}"#.as_slice(),
            br#"{"state":"deleted"}"#,
            br#"{"state":"downloadable","deleted_at":"2026-12-06T10:20:00Z"}"#,
        ] {
            assert_eq!(read_prepared(200, gone_now), gone());
        }
        assert_eq!(read_prepared(500, b""), browser());
        let page = url(&format!(
            "https://wetransfer.com/downloads/{ID}/{RECIPIENT}/1a2b3c"
        ));
        let (api, body, _) = prepare_request(&page, &transfer(&page).unwrap()).unwrap();
        assert_eq!(
            api.as_str(),
            format!("https://wetransfer.com/api/v4/transfers/{ID}/prepare-download")
        );
        assert_eq!(
            serde_json::from_str::<serde_json::Value>(&body).unwrap(),
            serde_json::json!({"security_hash": "1a2b3c", "recipient_id": RECIPIENT})
        );
    }

    #[test]
    fn the_apis_answers() {
        let site = || SITE.to_owned();
        let browser = || Answer::Refused(Refusal::NeedsBrowser { site: site() });
        assert_eq!(read_answer(200, b"{}"), browser());
        assert_eq!(
            read_answer(200, br#"{"direct_link":"javascript:alert(1)"}"#),
            browser()
        );
        assert_eq!(read_answer(200, b"<html>"), browser());
        assert_eq!(read_answer(401, b"{}"), browser());
        assert_eq!(read_answer(403, b""), Answer::NoAccess);
        assert_eq!(
            read_answer(410, b""),
            Answer::Refused(Refusal::Expired { site: site() })
        );
        assert_eq!(read_answer(429, b""), Answer::Busy);
        assert_eq!(read_answer(503, b""), Answer::Busy);
        assert_eq!(read_answer(500, b""), Answer::Other);
    }
}
