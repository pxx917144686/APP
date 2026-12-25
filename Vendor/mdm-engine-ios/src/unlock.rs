
use std::time::Duration;

use futures::future::BoxFuture;
use tokio_util::sync::CancellationToken;
use url::Url;

pub trait Unlocker: Send + Sync + std::fmt::Debug {
    fn name(&self) -> &str;

    fn unlock<'a>(
        &'a self,
        url: &'a Url,
        note: &'a (dyn Fn(String, Option<f32>) + Send + Sync),
        cancel: &'a CancellationToken,
    ) -> BoxFuture<'a, Result<Option<Unlocked>, ServiceFault>>;

    fn noted(&self, u: &Unlocked) -> String {
        note_unlocked(self.name(), u)
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Unlocked {
    pub url: Url,
    pub file_name: Option<String>,
    pub size: Option<u64>,
    pub max_connections: Option<u32>,
    pub headers: reqwest::header::HeaderMap,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ServiceFault {
    SignIn,
    NeedsApproval,
    AccountBlocked,
    NotPremium,
    HostDown,
    LimitReached,
    TooManyActive,
    IpRefused,
    FileUnavailable,
    FileRefused,
    PasswordNeeded,
    TooManyRequests(Option<Duration>),
    ServiceDown,
    TorrentUnavailable,
    UnsafeName(String),
    ChosenFileMissing(String),
    Other(String),
}

impl ServiceFault {
    pub fn retry_wait(&self) -> Option<Duration> {
        match self {
            ServiceFault::TooManyRequests(d) => Some(d.unwrap_or(Duration::from_secs(60))),
            ServiceFault::HostDown | ServiceFault::ServiceDown => Some(Duration::from_secs(300)),
            ServiceFault::TooManyActive => Some(Duration::from_secs(120)),
            _ => None,
        }
    }
}

impl std::fmt::Display for ServiceFault {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        let s = match self {
            ServiceFault::SignIn => "sign in again",
            ServiceFault::NeedsApproval => "allow this device first (the service sent an email)",
            ServiceFault::AccountBlocked => "the account is locked or not activated",
            ServiceFault::NotPremium => "this needs a premium account",
            ServiceFault::HostDown => "the file host can't be reached through it right now",
            ServiceFault::LimitReached => "the limit for this file host is used up for now",
            ServiceFault::TooManyActive => "too many downloads at once",
            ServiceFault::IpRefused => "it refuses this connection (a VPN or server address?)",
            ServiceFault::FileUnavailable => "the file is gone or unavailable on the file host",
            ServiceFault::FileRefused => "it won't give this file",
            ServiceFault::PasswordNeeded => "the file is password-protected",
            ServiceFault::TooManyRequests(_) => "too many requests; slowing down",
            ServiceFault::ServiceDown => "it isn't responding",
            ServiceFault::TorrentUnavailable => {
                "the torrent can't be downloaded (nobody shares it, or its link can't be read)"
            }
            ServiceFault::UnsafeName(n) => {
                return write!(f, "a file's name can't be written safely: {n}");
            }
            ServiceFault::ChosenFileMissing(p) => {
                return write!(
                    f,
                    "a file chosen in Add torrent isn't in the service's list: {p}"
                );
            }
            ServiceFault::Other(m) => return f.write_str(m),
        };
        f.write_str(s)
    }
}

pub(crate) fn note_unlocked(service: &str, u: &Unlocked) -> String {
    format!(
        "Unlocked through {service}: {} ({}), from {}",
        u.file_name.as_deref().unwrap_or("?"),
        u.size
            .map_or_else(|| "size unknown".to_owned(), crate::disk::human),
        u.url.host_str().unwrap_or("?"),
    )
}
