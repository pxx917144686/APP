
use std::collections::HashSet;
use std::fs::File;
use std::io;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU8, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use bytes::Bytes;
use reqwest::header::{self, HeaderMap, HeaderValue};
use reqwest::{Client, RequestBuilder, Response, StatusCode};
use tokio::task::JoinSet;
use tokio_util::sync::CancellationToken;
use url::Url;

use crate::disk;
use crate::dns;
use crate::html;
use crate::headertext::header_value;
use crate::limiter::Limiter;
use crate::naming;
use crate::net;
use crate::planner::{Claim, Planner, WorkerId};
use crate::sites::{self, PageSays, Refusal};
use crate::sparse;
use crate::state::{ResumeState, Validators, state_path};

const BATCH: usize = 256 * 1024;
const SPARE_MAX: usize = WRITE_MAX / BATCH;
const FLUSH_EVERY: Duration = Duration::from_secs(1);
const HOLD_MAX: u64 = 256 << 20;
const HOLD_STEADY: u64 = 32 << 20;
const FREE_SHARE: u64 = 8;
const WRITE_MAX: usize = 4 << 20;
const DISK_HELD: Duration = Duration::from_millis(50);
const BEST_AFTER: Duration = Duration::from_millis(100);
const LINK_WINDOW: Duration = Duration::from_secs(1);

const SHED_GRACE: Duration = Duration::from_secs(2);
const SHED_RATIO: u64 = 4;
const SHED_LEFT: Duration = Duration::from_secs(2);
const INITIAL_PIECE: u64 = 64 * 1024;
const STALL_AFTER: Duration = Duration::from_secs(2);
const LOOK_UP_EVERY: Duration = Duration::from_millis(250);
const IDLE_LOOK: Duration = Duration::from_millis(200);
const PREEMPT_TTFB: u32 = 2;
const PREEMPT_MIN: Duration = Duration::from_millis(20);
pub const MAX_CONNECTIONS: u32 = 32;
pub const MAX_CONNECTIONS_UNLOCKED: u32 = 128;

#[derive(Clone, Debug)]
pub struct Options {
    pub mirrors: Vec<Url>,
    pub max_connections: u32,
    pub min_split: u64,
    pub connect_timeout: Duration,
    pub read_timeout: Duration,
    pub max_retries: u32,
    pub retry_delay: Duration,
    pub busy_give_up: Duration,
    pub user_agent: String,
    pub automatic_agent: bool,
    pub agent_fallback: Option<String>,
    pub own_agent: Option<String>,
    pub browser_final: Option<Url>,
    pub save_interval: Duration,
    pub speed_limit: Option<u64>,
    pub verify_overlap: u64,
    pub hosts: Vec<(String, Vec<std::net::IpAddr>)>,
    pub family: Vec<(String, bool)>,
    pub dns: crate::dns::DnsChoice,
    pub route: crate::net::Route,
    pub unlocker: Option<Arc<dyn crate::unlock::Unlocker>>,
    pub proxy: Proxy,
    pub global: Option<Arc<Limiter>>,
    pub checksum: Option<crate::verify::Hash>,
    pub shed_slow: bool,
    pub host_limits: Option<Arc<crate::hosts::HostLimits>>,
    pub ignore_mtime: bool,
    pub server_time: bool,
    pub replace_existing: bool,
    pub ftp_passive: bool,
    pub extra_roots: Vec<Vec<u8>>,
    pub post: Option<Bytes>,
    pub on_file_created: Option<FileHook>,
    pub expected_type: Option<String>,
    pub expected_size: Option<u64>,
    pub page_title: Option<String>,
    pub page: Option<Url>,
    pub request_cap: Option<u64>,
    #[doc(hidden)]
    pub slow_disk: Option<crate::slowdisk::SlowDisk>,
    pub keep_state: bool,
    pub browser_first: bool,
    pub allowed_certs: Vec<crate::tls::AllowedCert>,
    pub cookie_jar: Option<Arc<crate::cookies::CookieJar>>,
}

#[derive(Clone)]
pub struct FileHook(pub Arc<dyn Fn(&Path) + Send + Sync>);

impl FileHook {
    pub fn new(f: impl Fn(&Path) + Send + Sync + 'static) -> Self {
        FileHook(Arc::new(f))
    }
}

impl std::fmt::Debug for FileHook {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("FileHook")
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub enum Proxy {
    #[default]
    None,
    Direct,
    System,
    Manual {
        url: String,
        login: Option<(String, String)>,
        http: bool,
        https: bool,
    },
    Pac { script: Arc<str> },
}

pub fn supported(url: &Url) -> bool {
    matches!(url.scheme(), "http" | "https") || crate::ftp::is_ftp(url)
}

impl Default for Options {
    fn default() -> Self {
        Options {
            mirrors: Vec::new(),
            max_connections: 8,
            min_split: 12 * 1024,
            connect_timeout: Duration::from_secs(30),
            read_timeout: Duration::from_secs(30),
            max_retries: 5,
            retry_delay: Duration::from_secs(1),
            busy_give_up: BUSY_GIVE_UP,
            user_agent: crate::agent::automatic(),
            automatic_agent: true,
            agent_fallback: None,
            own_agent: None,
            browser_final: None,
            save_interval: Duration::from_secs(2),
            speed_limit: None,
            verify_overlap: 64,
            hosts: Vec::new(),
            family: Vec::new(),
            dns: Default::default(),
            route: Default::default(),
            unlocker: None,
            proxy: Proxy::None,
            global: None,
            checksum: None,
            shed_slow: true,
            host_limits: None,
            ignore_mtime: false,
            server_time: false,
            replace_existing: false,
            ftp_passive: true,
            extra_roots: Vec::new(),
            post: None,
            on_file_created: None,
            expected_type: None,
            expected_size: None,
            page_title: None,
            page: None,
            request_cap: None,
            slow_disk: None,
            keep_state: false,
            browser_first: false,
            allowed_certs: Vec::new(),
            cookie_jar: None,
        }
    }
}

impl Options {
    pub fn speak_as(&mut self, agent: String) {
        self.user_agent = agent;
        self.automatic_agent = false;
    }

    pub(crate) fn site_agent(&self) -> bool {
        self.automatic_agent || self.user_agent == crate::agent::IE11_USER_AGENT
    }

    pub fn connections(&self) -> u32 {
        self.max_connections.clamp(1, MAX_CONNECTIONS_UNLOCKED)
    }

    fn with_jar(&self) -> Options {
        let mut o = self.clone();
        if o.cookie_jar.is_none() {
            o.cookie_jar = Some(Arc::new(crate::cookies::CookieJar::new()));
        }
        o
    }

    fn without_jar(&self) -> Options {
        Options {
            cookie_jar: None,
            ..self.clone()
        }
    }

    fn cap(&self) -> Option<u64> {
        self.request_cap.filter(|c| *c > 0 && self.post.is_none())
    }
}

#[derive(Clone, Debug)]
pub enum Destination {
    Dir(PathBuf),
    File(PathBuf),
    Free(PathBuf),
}

impl Destination {
    pub fn folder(&self) -> &Path {
        match self {
            Destination::Dir(dir) => dir,
            Destination::File(p) | Destination::Free(p) => p.parent().unwrap_or(Path::new("")),
        }
    }
}

#[derive(Clone, Debug)]
pub struct Request {
    pub url: Url,
    pub headers: HeaderMap,
    pub dest: Destination,
}

#[derive(Clone, Debug, thiserror::Error)]
pub enum Error {
    #[error("{}", describe_http(.0))]
    Http(Arc<reqwest::Error>),
    #[error("server answered {0}")]
    Status(StatusCode),
    #[error("the site's bot check refused the download")]
    BotCheck,
    #[error("server busy ({0})")]
    Throttled(StatusCode, Option<Duration>),
    #[error("server sent an unexpected range: {0}")]
    BadRange(String),
    #[error("connection closed before the segment was complete")]
    ShortBody,
    #[error("the file changed on the server")]
    FileChanged,
    #[error("the server does not support ranges")]
    NoRanges,
    #[error("cannot resume: {0}")]
    BadState(String),
    #[error("disk: {0}")]
    Io(Arc<io::Error>),
    #[error("not enough disk space: {} needed, {} free", disk::human(*needed), disk::human(*free))]
    NoSpace { needed: u64, free: u64 },
    #[error("the disk is full")]
    DiskFull,
    #[error("{} is too big for this {file_system} drive (files up to 4 GB)", disk::human(*size))]
    TooBigForDrive { size: u64, file_system: String },
    #[error("cancelled")]
    Cancelled,
    #[error(transparent)]
    Adapter(#[from] crate::net::NetError),
    #[error("already being downloaded: {0}")]
    InUse(PathBuf),
    #[error("the folder {} is not available (drive removed or network share offline?)", .0.display())]
    DestinationUnavailable(PathBuf),
    #[error("the drive or network share is no longer available")]
    DriveGone,
    #[error("the path is too long for Windows: {}", .0.display())]
    PathTooLong(PathBuf),
    #[error(
        "the site sent a web page instead of the file (a waiting page, a captcha or a sign-in): open the link in your browser, finish there, and the download comes back to MDM"
    )]
    GotWebPage,
    #[error(
        "the server sent only {} where the browser's file is {} (a link that works once, or only in the browser): Alt+click the link to let the browser download it",
        disk::human(*sent),
        disk::human(*size)
    )]
    NotTheFile { size: u64, sent: u64 },
    #[error("the server did not send the requested part")]
    RangesUnavailable,
    #[error("the download link has expired (refresh the download address)")]
    LinkExpired,
    #[error("much slower than the other connections; reconnecting")]
    SlowConnection,
    #[error("the file's {0} checksum doesn't match (the data is kept; redownload it)")]
    ChecksumMismatch(&'static str),
    #[error(
        "the server sent the file compressed ({coding}) and it doesn't uncompress: {detail} (redownload it)"
    )]
    Undecodable {
        coding: &'static str,
        detail: String,
    },
    #[error("the FTP server answered {code} {text}")]
    FtpReply { code: u32, text: String },
    #[error("{}", describe_net(*.kind, .cause))]
    Net { kind: NetKind, cause: String },
    #[error("{0}")]
    Refused(Refusal),
    #[error("{0}")]
    Zip(crate::remotezip::Problem),
    #[error("{}", crate::tls::NO_ROOTS)]
    NoCertificates,
    #[error("{0}")]
    Certificate(crate::tls::CertRefusal),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum NetKind {
    Connect,
    Timeout,
    Lost,
    Tls,
}

impl Error {
    pub fn wants_new_address(&self) -> bool {
        matches!(self, Error::Status(s) if matches!(s.as_u16(), 401 | 403 | 404 | 410))
            || matches!(
                self,
                Error::LinkExpired | Error::GotWebPage | Error::NotTheFile { .. }
            )
    }

    fn link_dead(&self) -> bool {
        matches!(self, Error::Status(s) if matches!(s.as_u16(), 401 | 403 | 404 | 410 | 416))
            || matches!(
                self,
                Error::GotWebPage | Error::NotTheFile { .. } | Error::LinkExpired | Error::BotCheck
            )
            || matches!(self, Error::Refused(r) if !matches!(r, Refusal::Service { fault, .. } if fault.retry_wait().is_some()))
            || matches!(self, Error::FtpReply { code: 530 | 532 | 550 | 553, .. })
    }

    fn is_fatal(&self) -> bool {
        matches!(
            self,
            Error::FileChanged
                | Error::NoRanges
                | Error::BadState(_)
                | Error::Io(_)
                | Error::NoSpace { .. }
                | Error::DiskFull
                | Error::TooBigForDrive { .. }
                | Error::DestinationUnavailable(_)
                | Error::DriveGone
                | Error::PathTooLong(_)
                | Error::Adapter(_)
                | Error::ChecksumMismatch(_)
                | Error::Undecodable { .. }
                | Error::Cancelled
                | Error::InUse(_)
                | Error::NoCertificates
                | Error::Certificate(_)
        )
    }

    pub fn transient(&self) -> bool {
        match self {
            Error::Throttled(..) => true,
            Error::Status(_) => self.server_down(),
            Error::Http(h) => h.is_connect() || h.is_timeout() || h.is_request() || h.is_body(),
            Error::ShortBody => true,
            Error::FtpReply { code, .. } => matches!(code, 421 | 425 | 426 | 450 | 451),
            Error::Net { kind, .. } => *kind != NetKind::Tls,
            Error::Refused(Refusal::Service { fault, .. }) => fault.retry_wait().is_some(),
            _ => false,
        }
    }

    fn silent(&self) -> bool {
        match self {
            Error::Http(h) => h.is_timeout(),
            Error::Net { kind, .. } => *kind == NetKind::Timeout,
            _ => false,
        }
    }

    fn server_down(&self) -> bool {
        match self {
            Error::Status(s) => matches!(s.as_u16(), 500 | 502 | 504 | 520..=524 | 530),
            _ => false,
        }
    }

    fn refused(&self) -> bool {
        match self {
            Error::Throttled(..) => true,
            Error::Status(s) => s.as_u16() == 403,
            Error::Http(h) => h.is_connect(),
            Error::FtpReply { code, .. } => matches!(code, 421 | 530),
            Error::Net { kind, .. } => *kind == NetKind::Connect,
            _ => false,
        }
    }
}

const FIRST_SILENCES: u32 = 2;

const DOWN_PATIENCE: Duration = Duration::from_secs(600);

fn keep_trying(
    opts: &Options,
    failures: u32,
    e: &Error,
    since: Option<std::time::Instant>,
) -> bool {
    failures <= opts.max_retries
        || e.server_down() && since.is_none_or(|t| t.elapsed() < DOWN_PATIENCE)
}

fn retry_wait(opts: &Options, failures: u32, e: &Error) -> Option<Duration> {
    match e {
        Error::Throttled(_, Some(after)) => Some((*after).min(RETRY_AFTER_MAX)),
        _ if failures > 1 => {
            Some((opts.retry_delay * 2u32.pow((failures - 2).min(10))).min(Duration::from_secs(30)))
        }
        _ => None,
    }
}

pub fn download_retry_wait(e: &Error, retried: u32) -> Duration {
    let opts = Options::default();
    retry_wait(&opts, opts.max_retries + retried.max(1), e).unwrap_or(opts.retry_delay)
}

const RETRY_AFTER_MAX: Duration = Duration::from_secs(60);

pub const BUSY_GIVE_UP: Duration = Duration::from_secs(5 * 60);

#[derive(Debug, Default)]
struct Busy {
    tries: u32,
    alone_since: Option<std::time::Instant>,
}

struct BusyWait {
    most: Duration,
    wakes: bool,
}

impl Busy {
    fn reset(&mut self) {
        *self = Busy::default();
    }

    fn next(&mut self, opts: &Options, server: &str, after: Option<Duration>) -> Option<BusyWait> {
        let ours = crate::hosts::own_open(server);
        if ours > 0 {
            self.alone_since = None;
        } else if self
            .alone_since
            .get_or_insert_with(std::time::Instant::now)
            .elapsed()
            >= opts.busy_give_up
        {
            return None;
        }
        self.tries += 1;
        Some(match after {
            Some(after) => BusyWait {
                most: after.min(RETRY_AFTER_MAX).max(opts.retry_delay),
                wakes: false,
            },
            None => BusyWait {
                most: busy_step(opts.retry_delay, self.tries),
                wakes: ours > 0,
            },
        })
    }
}

fn busy_step(base: Duration, tries: u32) -> Duration {
    match tries {
        0 | 1 => base,
        2 => base * 2,
        3 => base * 4,
        4 => base * 8,
        5 => base * 15,
        _ => {
            let spread = std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .map_or(0, |d| d.subsec_nanos() % 1000);
            base * 15 + base * 15 * spread / 1000
        }
    }
}

const OWN_END_GRACE: u32 = 4;

async fn busy_wait(
    opts: &Options,
    cancel: &CancellationToken,
    server: &str,
    w: BusyWait,
) -> Result<(), Error> {
    cancellable(cancel, async {
        if !w.wakes {
            tokio::time::sleep(w.most).await;
        } else if crate::hosts::own_connection_ends(server, w.most).await {
            tokio::time::sleep(opts.retry_delay / OWN_END_GRACE).await;
        }
        Ok(())
    })
    .await
}

fn busy_event(conn: WorkerId, e: &Error, w: &BusyWait) -> String {
    let secs = w.most.as_secs_f64();
    let when = if secs >= 1.0 {
        format!("{secs:.0} s")
    } else {
        format!("{:.0} ms", secs * 1000.0)
    };
    let sooner = if w.wakes {
        ", or as soon as another of MDM's connections to it ends"
    } else {
        ""
    };
    format!(
        "Connection {}: {e}; trying again in {when}{sooner}",
        conn + 1
    )
}

fn describe_http(e: &reqwest::Error) -> String {
    use crate::fault::HttpWhat as W;
    let f = crate::fault::http_failure(e);
    let host = f.host.as_deref().unwrap_or("the server");
    let what = match f.what {
        W::TimedOut => format!("{host} did not answer in time"),
        W::NoSuchHost => format!("{host} could not be found"),
        W::Refused => format!("{host} refused the connection"),
        W::Reset => format!("the connection to {host} was reset"),
        W::Unreachable => format!("{host} could not be reached"),
        W::Lost => format!("the connection to {host} was lost while receiving data"),
        W::Secure => format!("the secure connection to {host} failed"),
        W::CannotConnect => format!("cannot connect to {host}"),
        W::Redirects => "too many redirects".to_owned(),
        W::Other => format!("the connection to {host} failed"),
    };
    match f.cause {
        Some(c) => format!("{what} ({c})"),
        None => what,
    }
}

fn describe_net(kind: NetKind, cause: &str) -> String {
    let what = match kind {
        NetKind::Connect => "cannot connect to the server",
        NetKind::Timeout => "the server did not answer in time",
        NetKind::Lost => "the connection was lost while receiving data",
        NetKind::Tls => "the secure connection failed",
    };
    if cause.is_empty() {
        what.to_owned()
    } else {
        format!("{what} ({cause})")
    }
}

pub(crate) fn strip_os_error_code(s: &str) -> String {
    let s = match s.rfind(" (os error ") {
        Some(i) if s.ends_with(')') => &s[..i],
        _ => s,
    };
    s.trim().trim_end_matches('.').to_owned()
}

fn enrich_cert(err: Error, seen: &crate::server::ServerSeen) -> Error {
    match err {
        Error::Certificate(mut refusal) => {
            if refusal.info.is_none() {
                refusal.info = seen.take_refused_cert().map(Box::new);
            }
            Error::Certificate(refusal)
        }
        other => other,
    }
}

impl From<io::Error> for Error {
    fn from(e: io::Error) -> Self {
        #[cfg(windows)]
        if matches!(e.raw_os_error(), Some(21 | 53 | 55 | 64 | 67 | 1167)) {
            return Error::DriveGone;
        }
        #[cfg(unix)]
        if matches!(e.raw_os_error(), Some(6 | 19))
            || (cfg!(target_os = "linux") && e.raw_os_error() == Some(123))
        {
            return Error::DriveGone;
        }
        match e.kind() {
            io::ErrorKind::StorageFull | io::ErrorKind::QuotaExceeded => Error::DiskFull,
            _ => Error::Io(Arc::new(e)),
        }
    }
}

impl From<reqwest::Error> for Error {
    fn from(e: reqwest::Error) -> Self {
        if crate::tls::is_no_roots(&e) {
            return Error::NoCertificates;
        }
        if let Some(problem) = crate::tls::certificate_problem(&e) {
            return Error::Certificate(problem.into());
        }
        Error::Http(Arc::new(e))
    }
}

impl From<disk::Refusal> for Error {
    fn from(r: disk::Refusal) -> Self {
        match r {
            disk::Refusal::NoSpace { needed, free } => Error::NoSpace { needed, free },
            disk::Refusal::TooBigForFileSystem { size, file_system } => {
                Error::TooBigForDrive { size, file_system }
            }
        }
    }
}

pub(crate) fn scoped_headers(headers: &HeaderMap, from: &Url, to: &Url) -> HeaderMap {
    let mut h = headers.clone();
    let same_host = (from.host_str() == to.host_str()
        && from.port_or_known_default() == to.port_or_known_default())
        || sites::same_party(from, to);
    let downgrade = from.scheme() == "https" && to.scheme() != "https";
    if !same_host || downgrade {
        for name in [
            header::COOKIE,
            header::AUTHORIZATION,
            header::PROXY_AUTHORIZATION,
        ] {
            h.remove(name);
        }
    }
    h
}

#[derive(Clone, Default)]
struct AsGet(Arc<Mutex<HashSet<Url>>>);

impl AsGet {
    fn contains(&self, url: &Url) -> bool {
        self.0.lock().unwrap().contains(url)
    }

    fn policy(&self) -> reqwest::redirect::Policy {
        let seen = self.0.clone();
        reqwest::redirect::Policy::custom(move |attempt| {
            let mut seen = seen.lock().unwrap();
            let came_as_get = attempt.previous().len() > 1
                && attempt.previous().last().is_some_and(|u| seen.contains(u));
            if came_as_get || matches!(attempt.status().as_u16(), 301..=303) {
                seen.insert(attempt.url().clone());
            } else {
                seen.remove(attempt.url());
            }
            drop(seen);
            reqwest::redirect::Policy::limited(MAX_REDIRECTS).redirect(attempt)
        })
    }
}

const MAX_REDIRECTS: usize = 20;

fn get_policy() -> reqwest::redirect::Policy {
    reqwest::redirect::Policy::custom(|attempt| {
        let party_hop = attempt.previous().last().is_some_and(|from| {
            from.host_str() != attempt.url().host_str() && sites::same_party(from, attempt.url())
        });
        if party_hop {
            attempt.stop()
        } else {
            reqwest::redirect::Policy::limited(MAX_REDIRECTS).redirect(attempt)
        }
    })
}

fn post_for(opts: &Options, as_get: bool, headers: &mut HeaderMap) -> Option<Bytes> {
    let body = opts.post.clone()?;
    if !as_get {
        return Some(body);
    }
    for name in [
        header::CONTENT_TYPE,
        header::CONTENT_LENGTH,
        header::CONTENT_ENCODING,
    ] {
        headers.remove(name);
    }
    None
}

pub(crate) fn build(
    client: &Client,
    url: Url,
    post: Option<&Bytes>,
    headers: &HeaderMap,
    site_agent: bool,
    jar: Option<&crate::cookies::CookieJar>,
) -> RequestBuilder {
    let mut headers = headers.clone();
    if let Some(jar) = jar {
        jar.ready(&url, &mut headers, false);
    }
    if let Some(site) = request_agent(site_agent, &url)
        && !headers.contains_key(header::USER_AGENT)
    {
        headers.insert(header::USER_AGENT, HeaderValue::from_static(site));
    }
    let req = match post {
        Some(body) => client.post(url).body(body.clone()),
        None => client.get(url),
    };
    req.headers(headers)
}

fn request_agent(site_agent: bool, url: &Url) -> Option<&'static str> {
    site_agent.then(|| sites::user_agent(url)).flatten()
}

fn header_text(h: &HeaderMap, name: header::HeaderName) -> Option<String> {
    let raw = h.get(name)?.as_bytes();
    Some(match std::str::from_utf8(raw) {
        Ok(s) => s.to_owned(),
        Err(_) => raw.iter().map(|&b| char::from(b)).collect(),
    })
}

const RANGES_UNKNOWN: u8 = 0;
const RANGES_YES: u8 = 1;
const RANGES_NO: u8 = 2;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum State {
    Probing,
    Downloading,
    Verifying,
    Merging,
    Completing,
    Stopping,
    Done,
    Failed,
    Cancelled,
}

#[derive(Clone, Debug)]
pub enum ConnStatus {
    Connecting,
    Receiving,
    Retrying(Error),
    Finished,
    Failed(Error),
    Retired {
        host: String,
        cap: u32,
    },
    Closed {
        wanted: u32,
    },
}

#[derive(Clone, Debug)]
pub struct ConnView {
    pub id: WorkerId,
    pub downloaded: u64,
    pub status: ConnStatus,
    pub speed: u64,
    pub mirror: Option<usize>,
}

impl ConnView {
    pub fn finish(&mut self) {
        if matches!(
            self.status,
            ConnStatus::Connecting | ConnStatus::Receiving | ConnStatus::Retrying(_)
        ) {
            self.status = ConnStatus::Finished;
        }
        self.speed = 0;
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SegmentView {
    pub start: u64,
    pub cursor: u64,
    pub end: u64,
}

#[derive(Clone, Debug)]
pub struct Snapshot {
    pub state: State,
    pub url: Url,
    pub file: Option<PathBuf>,
    pub size: Option<u64>,
    pub downloaded: u64,
    pub resumable: Option<bool>,
    pub segments: Vec<SegmentView>,
    pub connections: Vec<ConnView>,
    pub error: Option<String>,
    pub failure: Option<Error>,
    pub events: Vec<Event>,
    pub at_service: Option<(String, Option<f32>)>,
    pub server: Option<crate::Server>,
    pub finishing: Option<f64>,
    pub kept: Option<Arc<ResumeState>>,
    pub checksum_warning: Option<crate::verify::Algo>,
    pub mirrors: Vec<crate::mirrors::MirrorView>,
}

impl Snapshot {
    pub fn endless(&self) -> bool {
        self.state == State::Downloading
            && self.size.is_none()
            && self.resumable == Some(false)
            && self.downloaded > 0
    }
}

#[derive(Clone, Debug)]
pub struct Event {
    pub seq: u64,
    pub at: std::time::SystemTime,
    pub text: String,
}

pub const EVENTS: usize = 50;

#[derive(Clone, Debug)]
pub struct ProbeInfo {
    pub final_url: Url,
    pub size: Option<u64>,
    pub file_name: String,
    pub server: Option<crate::Server>,
    pub web_page: bool,
}

pub async fn probe(url: Url, headers: HeaderMap, opts: &Options) -> Result<ProbeInfo, Error> {
    probe_kept(url, headers, opts).await.map(|(info, _)| info)
}

const API_INFO_MAX: usize = 64 * 1024;

async fn api_info(client: &Client, api: Url) -> Option<Result<(String, Option<u64>), ()>> {
    let resp = client
        .get(api)
        .timeout(Duration::from_secs(20))
        .send()
        .await
        .ok()?;
    if !(resp.status().is_success() || resp.status() == StatusCode::NOT_FOUND) {
        return None;
    }
    let body = read_up_to(resp, API_INFO_MAX + 1, &CancellationToken::new())
        .await
        .ok()?;
    (body.len() <= API_INFO_MAX)
        .then(|| sites::read_info(&body))
        .flatten()
}

pub struct KeptAnswer {
    url: Url,
    client: Client,
    jar: Option<Arc<crate::cookies::CookieJar>>,
    as_get: AsGet,
    head: Head,
    body: Body,
    browser: Option<Arc<crate::browserlike::Browser>>,
    own_agent: Option<String>,
    headers: HeaderMap,
    took: Duration,
    at: std::time::Instant,
    unlocked: Option<crate::unlock::Unlocked>,
    seen: Arc<crate::server::ServerSeen>,
    family: Option<FamilySwitch>,
}

impl std::fmt::Debug for KeptAnswer {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("KeptAnswer")
            .field("url", &self.url.as_str())
            .field("status", &self.head.status)
            .field("browser_like", &self.browser.is_some())
            .finish_non_exhaustive()
    }
}

const KEEP_ANSWER_FOR: Duration = Duration::from_secs(15 * 60);

pub async fn probe_kept(
    url: Url,
    headers: HeaderMap,
    opts: &Options,
) -> Result<(ProbeInfo, Option<KeptAnswer>), Error> {
    let e = match look_at(url.clone(), headers.clone(), opts).await {
        Err(e) if link_refused(&e) => e,
        looked => return looked,
    };
    let other = opts
        .browser_final
        .clone()
        .filter(|o| *o != url && supported(o) && !crate::ftp::is_ftp(o));
    let Some(other) = other.filter(|_| opts.unlocker.is_none()) else {
        return Err(e);
    };
    let mut headers = scoped_headers(&headers, &url, &other);
    post_for(opts, true, &mut headers);
    let once = Options {
        browser_final: None,
        post: None,
        ..opts.clone()
    };
    match look_at(other, headers, &once).await {
        Ok((info, kept)) => {
            if let Some(k) = &kept
                && opts.post.is_some()
            {
                k.as_get.0.lock().unwrap().insert(info.final_url.clone());
            }
            Ok((info, kept.map(|k| KeptAnswer { url, ..k })))
        }
        Err(other @ (Error::Cancelled | Error::Adapter(_))) => Err(other),
        Err(_) => Err(e),
    }
}

async fn look_at(
    url: Url,
    headers: HeaderMap,
    opts: &Options,
) -> Result<(ProbeInfo, Option<KeptAnswer>), Error> {
    let cancel = CancellationToken::new();
    let (info, kept, _) = probe_kept_with(url, headers, opts, false, &cancel).await?;
    Ok((info, kept))
}

#[derive(Clone, Debug, Default)]
pub struct FreshExpect {
    pub state_file: Option<PathBuf>,
    pub size: Option<u64>,
    pub file_name: String,
    pub expected_type: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum FreshMismatch {
    WebPage,
    Size { expected: u64, got: u64 },
    Validators,
}

pub enum FreshCheck {
    Match {
        final_url: Url,
        size: Option<u64>,
        kept: Option<Box<KeptAnswer>>,
    },
    Mismatch(FreshMismatch),
}

pub async fn check_fresh_address(
    url: Url,
    headers: HeaderMap,
    opts: &Options,
    expect: FreshExpect,
) -> Result<FreshCheck, Error> {
    let cancel = CancellationToken::new();
    let saved = match expect.state_file {
        Some(path) => tokio::task::spawn_blocking(move || ResumeState::load(&path).ok())
            .await
            .ok()
            .flatten(),
        None => None,
    };
    let (want_size, mut want_validators, web_page_ok) = match &saved {
        Some(s) => (
            Some(s.size),
            Some(s.validators.clone()),
            expects_web_page(&s.dest, s.content_type.as_deref()),
        ),
        None => (
            expect.size,
            None,
            expects_web_page(
                Path::new(&expect.file_name),
                expect.expected_type.as_deref(),
            ),
        ),
    };
    if let Some(v) = &mut want_validators
        && opts.ignore_mtime
    {
        v.last_modified = None;
    }
    let mut probe_opts = opts.clone();
    probe_opts.expected_size = None;
    probe_opts.expected_type = None;

    let range_zero = saved.is_some();
    let probed = match probe_kept_with(
        url.clone(),
        headers.clone(),
        &probe_opts,
        range_zero,
        &cancel,
    )
    .await
    {
        Err(Error::Status(StatusCode::RANGE_NOT_SATISFIABLE)) if range_zero => {
            probe_kept_with(url, headers, &probe_opts, false, &cancel).await
        }
        other => other,
    };
    let (info, kept, theirs) = match probed {
        Ok(got) => got,
        Err(Error::GotWebPage) if !web_page_ok => {
            return Ok(FreshCheck::Mismatch(FreshMismatch::WebPage));
        }
        Err(e) => return Err(e),
    };
    if info.web_page && !web_page_ok {
        return Ok(FreshCheck::Mismatch(FreshMismatch::WebPage));
    }
    if let (Some(expected), Some(got)) = (want_size, info.size)
        && got != expected
    {
        return Ok(FreshCheck::Mismatch(FreshMismatch::Size { expected, got }));
    }
    if let Some(ours) = &want_validators {
        let same_len = want_size.is_some() && info.size == want_size;
        if !validators_match(ours, &theirs, &info.final_url, same_len) {
            return Ok(FreshCheck::Mismatch(FreshMismatch::Validators));
        }
    }
    Ok(FreshCheck::Match {
        final_url: info.final_url,
        size: info.size,
        kept: kept.map(Box::new),
    })
}

pub(crate) fn validators_match(
    ours: &Validators,
    theirs: &Validators,
    at: &Url,
    same_len: bool,
) -> bool {
    match ours.same_digest(&theirs.digests) {
        Some(false) => return false,
        Some(true) => return true,
        None => {}
    }
    if is_other_server_copy(ours, theirs, at, same_len) {
        return true;
    }
    let known_date = |d: &String| ours.knows_date(d);
    if let (Some(_), Some(b)) = (&ours.etag, &theirs.etag) {
        return ours.knows_etag(b)
            || (same_len && theirs.last_modified.as_ref().is_some_and(known_date));
    }
    ours.last_modified.is_none() || theirs.last_modified.as_ref().is_none_or(known_date)
}

async fn probe_kept_with(
    url: Url,
    headers: HeaderMap,
    opts: &Options,
    range_zero: bool,
    cancel: &CancellationToken,
) -> Result<(ProbeInfo, Option<KeptAnswer>, Validators), Error> {
    if crate::ftp::is_ftp(&url) {
        let site = crate::ftp::Site::new(&url, &headers, opts)?;
        let facts = cancellable(cancel, site.check()).await?;
        let validators = Validators {
            last_modified: facts.modified.map(httpdate::fmt_http_date),
            ..Default::default()
        };
        return Ok((
            ProbeInfo {
                file_name: naming::file_name(None, &url),
                final_url: url,
                size: facts.size,
                server: None,
                web_page: false,
            },
            None,
            validators,
        ));
    }
    let opts = &opts.with_jar();
    let as_get = AsGet::default();
    let unlocked = unlock_origin(opts, &url, None, cancel).await?;
    let (target, mut headers) = match &unlocked {
        Some(u) => (u.url.clone(), HeaderMap::new()),
        None => (url.clone(), headers),
    };
    if range_zero {
        headers.insert(header::RANGE, HeaderValue::from_static("bytes=0-0"));
    }
    let seen = Arc::new(crate::server::ServerSeen::default());
    let own = own_agent(opts, &headers).filter(|_| unlocked.is_none());
    let remembered = own.clone().filter(|_| crate::agent::own_for(&target));
    let as_own = remembered.clone().map(|own| speaking_own(opts, own));
    let first_opts = as_own.as_ref().unwrap_or(opts);
    let client = client(first_opts, &target, &as_get, &seen)?;
    let expects = expects_other_file(
        opts.expected_type.as_deref(),
        opts.expected_size,
        None,
        &url,
    );
    let (asked_at, asked_with) = (target.clone(), headers.clone());
    if unlocked.is_none()
        && opts.post.is_none()
        && let Some(api) = sites::info_api(&target)
        && let Some(said) = api_info(&client, api).await
    {
        return match said {
            Ok((file_name, size)) => Ok((
                ProbeInfo {
                    final_url: url,
                    size,
                    file_name,
                    server: None,
                    web_page: false,
                },
                None,
                Validators::default(),
            )),
            Err(()) => Err(Error::Status(StatusCode::NOT_FOUND)),
        };
    }
    let early = match unlocked.is_none() {
        true => browser_at_once(opts, &target, &headers, expects, |_| {}, cancel).await?,
        false => None,
    };
    let mut family = None;
    let (mut client, mut own_agent) = (client, remembered);
    let (head, body, browser, mut headers, took) = if let Some((b, answer, switch)) = early {
        family = switch;
        let (head, body, headers, took) = answer;
        (head, body, Some(b), headers, took)
    } else {
        let (asked, by) = noting_refuser(get(
            &client,
            target.clone(),
            headers.clone(),
            opts.post.as_ref(),
            first_opts.site_agent(),
            expects,
            opts.cookie_jar.as_deref(),
            cancel,
        ))
        .await;
        let look = Look {
            url: &target,
            headers: &headers,
            as_get: &as_get,
            seen: &seen,
            expects,
        };
        let (looked, asked) = look
            .over_other_family(first_opts, client.clone(), asked, by, &mut family)
            .await?;
        let (got, asked) = match asked {
            Err(e) if agent_refused(&e) && first_opts.agent_fallback.is_some() => {
                let mut plain = opts.clone();
                plain.user_agent = opts.agent_fallback.clone().unwrap_or_default();
                let client = self::client(&plain, &target, &as_get, &seen)?;
                let (asked, by) = noting_refuser(get(
                    &client,
                    target.clone(),
                    headers.clone(),
                    opts.post.as_ref(),
                    plain.site_agent(),
                    expects,
                    plain.cookie_jar.as_deref(),
                    cancel,
                ))
                .await;
                let _ = e;
                look.over_other_family(&plain, client, asked, by, &mut family)
                    .await?
            }
            asked => (looked, asked),
        };
        client = got;
        match asked {
            Ok((resp, headers, took)) => (Head::of(&resp), Body::Http(resp), None, headers, took),
            Err(e) if refused_as_a_program(&e) && unlocked.is_none() && opts.post.is_none() => {
                if own_agent.take().is_some() {
                    crate::agent::forget_own(&asked_at);
                }
                match browser_ask(opts, &asked_at, &asked_with, expects, cancel).await {
                    Ok((b, (head, body, headers, took), switch)) => {
                        family = switch;
                        (head, body, Some(b), headers, took)
                    }
                    Err(other @ (Error::Cancelled | Error::Adapter(_))) => return Err(other),
                    Err(_) => match own.filter(|_| as_own.is_none()) {
                        Some(own) => {
                            let o = speaking_own(opts, own.clone());
                            client = self::client(&o, &asked_at, &as_get, &seen)?;
                            let (resp, headers, took) = get(
                                &client,
                                asked_at.clone(),
                                asked_with,
                                None,
                                o.site_agent(),
                                expects,
                                o.cookie_jar.as_deref(),
                                cancel,
                            )
                            .await
                            .map_err(|other| match other {
                                Error::Cancelled | Error::Adapter(_) => other,
                                _ => e,
                            })?;
                            crate::agent::remember_own(&asked_at);
                            own_agent = Some(own);
                            (Head::of(&resp), Body::Http(resp), None, headers, took)
                        }
                        None => return Err(e),
                    },
                }
            }
            Err(e) => return Err(enrich_cert(e, &seen)),
        }
    };
    seen.answered(&head);
    let final_url = head.url.clone();
    let (size, from_zero) = match head.status {
        StatusCode::PARTIAL_CONTENT => {
            let (start, _, total) = parse_content_range(&head.headers)?;
            (total, start == 0)
        }
        StatusCode::OK => (head.len, true),
        _ => (head.len, false),
    };
    if let Some(sent) = size {
        not_the_file(opts.expected_size, sent)?;
    }
    let full_body = from_zero && (!range_zero || head.status == StatusCode::OK);
    let body = if full_body
        && never_a_page(
            opts.expected_type.as_deref(),
            &name_for(&head, None, unlocked.as_ref(), opts),
        ) {
        not_a_page(body, cancel).await?
    } else {
        body
    };
    let (body, sniffed) = if full_body && names_by_bytes(&head, unlocked.as_ref()) {
        sniff_body(body, cancel).await?
    } else {
        (body, None)
    };
    let file_name = name_for(&head, sniffed, unlocked.as_ref(), opts);
    let validators = Validators {
        digests: digests_of(&head.headers),
        ..Validators::from_response(
            header_str(&head.headers, header::ETAG),
            header_str(&head.headers, header::LAST_MODIFIED),
            header_str(&head.headers, header::DATE),
            head.url.host_str(),
        )
    };
    let info = ProbeInfo {
        final_url,
        size: size.or(unlocked.as_ref().and_then(|u| u.size)),
        file_name,
        server: seen.get(),
        web_page: is_web_page(&head.headers) && !named(&head.headers),
    };
    headers.remove(header::RANGE);
    let kept = full_body.then(|| KeptAnswer {
        url,
        client,
        jar: opts.cookie_jar.clone(),
        seen,
        family,
        as_get,
        head,
        body,
        browser,
        own_agent,
        headers,
        took,
        at: std::time::Instant::now(),
        unlocked,
    });
    Ok((info, kept, validators))
}

pub fn http_client(opts: &Options, url: &Url) -> Result<Client, Error> {
    client(
        &opts.without_jar(),
        url,
        &AsGet::default(),
        &Default::default(),
    )
}

pub fn hop_client(opts: &Options, url: &Url) -> Result<Client, Error> {
    client_with(
        &opts.without_jar(),
        url,
        &AsGet::default(),
        &Default::default(),
        false,
    )
}

fn name_for(
    head: &Head,
    sniffed: Option<&str>,
    unlocked: Option<&crate::unlock::Unlocked>,
    opts: &Options,
) -> String {
    let cd = header_text(&head.headers, header::CONTENT_DISPOSITION);
    match (&cd, unlocked.and_then(|u| u.file_name.as_deref())) {
        (None, Some(name)) if !name.trim().is_empty() => naming::sanitize(name),
        _ => naming::answer_name(
            &head.url,
            &naming::Answer {
                disposition: cd.as_deref(),
                content_type: header_str(&head.headers, header::CONTENT_TYPE),
                sniffed,
                title: opts.page_title.as_deref(),
            },
        ),
    }
}

fn names_by_bytes(head: &Head, unlocked: Option<&crate::unlock::Unlocked>) -> bool {
    let cd = header_text(&head.headers, header::CONTENT_DISPOSITION);
    let service = unlocked
        .and_then(|u| u.file_name.as_deref())
        .is_some_and(|n| !n.trim().is_empty());
    !(cd.is_none() && service)
        && naming::needs_sniff(
            &head.url,
            cd.as_deref(),
            header_str(&head.headers, header::CONTENT_TYPE),
        )
}

async fn sniff_body(
    body: Body,
    cancel: &CancellationToken,
) -> Result<(Body, Option<&'static str>), Error> {
    let (body, seen) = peek(body, naming::SNIFF_BYTES, cancel).await?;
    Ok((body, naming::sniff(&seen)))
}

async fn unlock_origin(
    opts: &Options,
    url: &Url,
    shared: Option<&Shared>,
    cancel: &CancellationToken,
) -> Result<Option<crate::unlock::Unlocked>, Error> {
    let Some(u) = &opts.unlocker else {
        return Ok(None);
    };
    if opts.post.is_some() || !matches!(url.scheme(), "http" | "https") {
        return Ok(None);
    }
    unlock_noted(u, url, shared, cancel).await.map_err(|fault| {
        Error::Refused(Refusal::Service {
            service: u.name().to_owned(),
            fault,
        })
    })
}

async fn unlock_noted(
    u: &Arc<dyn crate::unlock::Unlocker>,
    url: &Url,
    shared: Option<&Shared>,
    cancel: &CancellationToken,
) -> Result<Option<crate::unlock::Unlocked>, crate::unlock::ServiceFault> {
    let note = |s: String, progress: Option<f32>| {
        if let Some(sh) = shared {
            sh.event(s);
            sh.view.lock().unwrap().at_service = Some((u.name().to_owned(), progress));
        }
    };
    let out = u.unlock(url, &note, cancel).await;
    if let Some(sh) = shared {
        sh.view.lock().unwrap().at_service = None;
        if let Ok(Some(x)) = &out {
            sh.event(u.noted(x));
        }
    }
    out
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Outcome {
    pub path: PathBuf,
    pub size: u64,
    pub checksum_warning: Option<crate::verify::Algo>,
    pub size_unchecked: bool,
}

pub struct Download {
    shared: Arc<Shared>,
    cancel: CancellationToken,
    task: tokio::task::JoinHandle<Result<Outcome, Error>>,
}

impl Download {
    pub fn start(req: Request, opts: Options) -> Download {
        Download::start_with(req, opts, None)
    }

    pub fn start_with(req: Request, opts: Options, kept: Option<KeptAnswer>) -> Download {
        Download::spawn(req.url.clone(), move |shared, cancel| {
            let sh = shared.clone();
            let body = async move {
                after_clearing(req.dest.folder(), &cancel).await?;
                after_settling(&req.dest, &cancel).await?;
                if crate::ftp::is_ftp(&req.url) {
                    run_fresh_ftp(req, opts, sh, cancel).await
                } else {
                    run_fresh(req, opts, sh, cancel, kept).await
                }
            };
            run(body, shared)
        })
    }

    pub fn resume(
        state_file: PathBuf,
        headers: HeaderMap,
        opts: Options,
    ) -> Result<Download, Error> {
        if let Some(dir) = state_file.parent().filter(|d| !d.as_os_str().is_empty())
            && !dir.is_dir()
        {
            return Err(Error::DestinationUnavailable(dir.to_owned()));
        }
        let saved = ResumeState::load(&state_file).map_err(Error::BadState)?;
        let on_disk = saved.downloaded();
        Ok(Download::spawn_showing(
            saved.url.clone(),
            on_disk,
            move |shared, cancel| {
                run(
                    run_resume(saved, state_file, headers, opts, shared.clone(), cancel),
                    shared,
                )
            },
        ))
    }

    pub fn resume_or_start(
        state_file: PathBuf,
        req: Request,
        opts: Options,
        kept: Option<KeptAnswer>,
        shown: u64,
    ) -> Download {
        Download::spawn_showing(req.url.clone(), shown, move |shared, cancel| {
            let sh = shared.clone();
            let body = async move {
                after_clearing(req.dest.folder(), &cancel).await?;
                after_settling(&req.dest, &cancel).await?;
                let look = {
                    let state_file = state_file.clone();
                    tokio::task::spawn_blocking(move || Found::look(&state_file))
                };
                let found = tokio::select! {
                    _ = cancel.cancelled() => return Err(Error::Cancelled),
                    found = look => found.unwrap_or_else(|e| {
                        Found::State(Err(format!("{}: {e}", state_file.display())))
                    }),
                };
                match found {
                    Found::State(Ok(saved)) => {
                        run_resume(*saved, state_file, req.headers, opts, sh, cancel).await
                    }
                    Found::State(Err(e)) => Err(Error::BadState(e)),
                    Found::Unavailable(dir) => Err(Error::DestinationUnavailable(dir)),
                    Found::Nothing { folder } => {
                        if folder {
                            sh.view.lock().unwrap().downloaded = 0;
                        }
                        if crate::ftp::is_ftp(&req.url) {
                            run_fresh_ftp(req, opts, sh, cancel).await
                        } else {
                            run_fresh(req, opts, sh, cancel, kept).await
                        }
                    }
                }
            };
            run(body, shared)
        })
    }

    pub fn resume_with_new_url_from_dest(
        dest: &Path,
        url: Url,
        headers: HeaderMap,
        opts: Options,
    ) -> Result<Download, Error> {
        let state_file = crate::state::state_path(dest);
        match ResumeState::load(&state_file) {
            Ok(mut saved) => {
                saved.url = url;
                let on_disk = saved.downloaded();
                Ok(Download::spawn_showing(saved.url.clone(), on_disk, move |shared, cancel| {
                    run_resume(saved, state_file, headers, opts, shared.clone(), cancel)
                }))
            }
            Err(_) => Ok(Download::start(
                Request {
                    url,
                    headers,
                    dest: Destination::File(dest.to_owned()),
                },
                opts,
            )),
        }
    }

    pub fn discard_state_for_dest(dest: &Path) {
        let _ = std::fs::remove_file(crate::state::state_path(dest));
    }

    pub fn start_or_resume_own(
        state_file: PathBuf,
        req: Request,
        opts: Options,
        kept: Option<KeptAnswer>,
    ) -> Download {
        Download::spawn(req.url.clone(), move |shared, cancel| {
            let sh = shared.clone();
            let body = async move {
                after_clearing(req.dest.folder(), &cancel).await?;
                after_settling(&req.dest, &cancel).await?;
                let look = {
                    let state_file = state_file.clone();
                    tokio::task::spawn_blocking(move || Found::look(&state_file))
                };
                let found = tokio::select! {
                    _ = cancel.cancelled() => return Err(Error::Cancelled),
                    found = look => found.ok(),
                };
                match found {
                    Some(Found::State(Ok(saved))) if saved.url == req.url => {
                        sh.event("Continuing the download this name was left by");
                        run_resume(*saved, state_file, req.headers, opts, sh, cancel).await
                    }
                    _ if crate::ftp::is_ftp(&req.url) => run_fresh_ftp(req, opts, sh, cancel).await,
                    _ => run_fresh(req, opts, sh, cancel, kept).await,
                }
            };
            run(body, shared)
        })
    }

    fn spawn<F, Fut>(url: Url, f: F) -> Download
    where
        F: FnOnce(Arc<Shared>, CancellationToken) -> Fut,
        Fut: Future<Output = Result<Outcome, Error>> + Send + 'static,
    {
        Download::spawn_showing(url, 0, f)
    }

    fn spawn_showing<F, Fut>(url: Url, downloaded: u64, f: F) -> Download
    where
        F: FnOnce(Arc<Shared>, CancellationToken) -> Fut,
        Fut: Future<Output = Result<Outcome, Error>> + Send + 'static,
    {
        let cancel = CancellationToken::new();
        let shared = Arc::new(Shared {
            view: Mutex::new(Snapshot {
                state: State::Probing,
                url,
                file: None,
                size: None,
                downloaded,
                resumable: None,
                segments: Vec::new(),
                connections: Vec::new(),
                error: None,
                failure: None,
                events: Vec::new(),
                server: None,
                at_service: None,
                finishing: None,
                kept: None,
                checksum_warning: None,
                mirrors: Vec::new(),
            }),
            seen: Default::default(),
            planner: Mutex::new(None),
            limiter: Limiter::new(None),
            best_speed: Default::default(),
            received: Default::default(),
            link: Default::default(),
            disk_held: Default::default(),
            flushing: Default::default(),
            ceiling: std::sync::atomic::AtomicU64::new(HOLD_MAX),
            held: Default::default(),
            checked: Default::default(),
            settle: Default::default(),
            sequential: Default::default(),
            keep: CancellationToken::new(),
            kept: Default::default(),
            mirrors: Default::default(),
            decode: Default::default(),
            wanted: Default::default(),
        });
        let task = tokio::spawn(f(shared.clone(), cancel.clone()));
        Download {
            shared,
            cancel,
            task,
        }
    }

    pub fn snapshot(&self) -> Snapshot {
        self.shared.snapshot()
    }

    pub fn cancel(&self) {
        self.cancel.cancel();
    }

    pub fn keep(&self) -> bool {
        if self.shared.view.lock().unwrap().endless() {
            self.shared.keep.cancel();
            true
        } else {
            self.cancel();
            false
        }
    }

    pub fn set_speed_limit(&self, rate: Option<u64>) {
        self.shared.limiter.set(rate);
    }

    pub fn speed_limit(&self) -> Option<u64> {
        self.shared.limiter.get()
    }

    pub fn set_connections(&self, n: u32) {
        let n = n.clamp(1, MAX_CONNECTIONS_UNLOCKED);
        if self.shared.wanted.set(n) {
            self.shared.event(format!(
                "Connections: {n} wanted, changed while downloading"
            ));
        }
    }

    pub fn connections(&self) -> Option<u32> {
        self.shared.wanted.get()
    }

    pub fn set_sequential(&self, on: bool) {
        self.shared.sequential.store(on, Ordering::Relaxed);
        if let Some(p) = self.shared.planner.lock().unwrap().as_mut() {
            p.set_sequential(on);
        }
    }

    pub async fn wait(self) -> Result<Outcome, Error> {
        match self.task.await {
            Ok(r) => r,
            Err(e) if e.is_cancelled() => Err(Error::Cancelled),
            Err(e) => std::panic::resume_unwind(e.into_panic()),
        }
    }
}

enum Found {
    State(Result<Box<ResumeState>, String>),
    Unavailable(PathBuf),
    Nothing { folder: bool },
}

impl Found {
    fn look(state_file: &Path) -> Found {
        let dir = state_file.parent().filter(|d| !d.as_os_str().is_empty());
        if !state_file.exists() {
            return Found::Nothing {
                folder: dir.is_none_or(Path::is_dir),
            };
        }
        if let Some(dir) = dir
            && !dir.is_dir()
        {
            return Found::Unavailable(dir.to_owned());
        }
        Found::State(ResumeState::load(state_file).map(Box::new))
    }
}

pub async fn fetch(
    url: Url,
    path: &Path,
    opts: Options,
    progress: impl Fn(u64, Option<u64>),
) -> Result<Outcome, Error> {
    fetch_while(url, path, opts, |done, total| {
        progress(done, total);
        true
    })
    .await
}

pub async fn fetch_while(
    url: Url,
    path: &Path,
    opts: Options,
    go_on: impl Fn(u64, Option<u64>) -> bool,
) -> Result<Outcome, Error> {
    let state = crate::state::state_path(path);
    let fresh = || {
        Download::start(
            Request {
                url: url.clone(),
                headers: HeaderMap::new(),
                dest: Destination::File(path.to_owned()),
            },
            opts.clone(),
        )
    };
    let dl = match crate::state::ResumeState::load(&state) {
        Ok(saved) if saved.url == url => {
            Download::resume(state, HeaderMap::new(), opts.clone()).unwrap_or_else(|_| fresh())
        }
        _ => fresh(),
    };
    loop {
        let s = dl.snapshot();
        if !go_on(s.downloaded, s.size) {
            dl.cancel();
            let _ = dl.wait().await;
            return Err(Error::Cancelled);
        }
        if matches!(s.state, State::Done | State::Failed | State::Cancelled) {
            break;
        }
        tokio::time::sleep(Duration::from_millis(150)).await;
    }
    dl.wait().await
}

struct Shared {
    view: Mutex<Snapshot>,
    seen: std::sync::OnceLock<Arc<crate::server::ServerSeen>>,
    planner: Mutex<Option<Planner>>,
    limiter: Limiter,
    best_speed: std::sync::atomic::AtomicU64,
    received: std::sync::atomic::AtomicU64,
    link: Mutex<LinkMeter>,
    disk_held: Mutex<Option<std::time::Instant>>,
    flushing: std::sync::atomic::AtomicBool,
    ceiling: std::sync::atomic::AtomicU64,
    held: std::sync::atomic::AtomicU64,
    checked: Arc<std::sync::atomic::AtomicU64>,
    settle: Mutex<Option<naming::Settling>>,
    sequential: std::sync::atomic::AtomicBool,
    keep: CancellationToken,
    kept: std::sync::atomic::AtomicBool,
    mirrors: Mutex<Vec<crate::mirrors::Slot>>,
    decode: Mutex<Vec<crate::coding::Coding>>,
    wanted: crate::wanted::Wanted,
}

impl Shared {
    fn stopping(&self, dest: &Path) {
        let mut v = self.view.lock().unwrap();
        if v.state != State::Downloading {
            return;
        }
        v.state = State::Stopping;
        drop(v);
        *self.settle.lock().unwrap() = Some(naming::settling(dest));
        self.event("Stopped");
    }

    fn snapshot(&self) -> Snapshot {
        let mut s = self.view.lock().unwrap().clone();
        s.server = self.seen.get().and_then(|seen| seen.get());
        if let Some(p) = self.planner.lock().unwrap().as_ref() {
            s.downloaded = p.downloaded() + self.held.load(Ordering::Relaxed);
            s.segments = p
                .segments()
                .iter()
                .map(|g| SegmentView {
                    start: g.start,
                    cursor: g.cursor,
                    end: g.end,
                })
                .collect();
        }
        if s.state == State::Verifying
            && let Some(size) = s.size.filter(|n| *n > 0)
        {
            let checked = self.checked.load(Ordering::Relaxed);
            s.finishing = Some((checked as f64 / size as f64).min(1.0));
        }
        s.mirrors = self
            .mirrors
            .lock()
            .unwrap()
            .iter()
            .map(crate::mirrors::Slot::view)
            .collect();
        s
    }

    fn received(&self, id: WorkerId, n: u64) {
        let mut mirror = None;
        self.conn(id, |c| {
            c.downloaded += n;
            mirror = c.mirror;
        });
        if let Some(i) = mirror
            && let Some(m) = self.mirrors.lock().unwrap().get_mut(i)
        {
            m.bytes += n;
        }
    }

    fn set_state(&self, state: State) {
        self.view.lock().unwrap().state = state;
    }

    fn every_byte_in(&self) {
        for c in &mut self.view.lock().unwrap().connections {
            c.finish();
        }
    }

    fn event(&self, text: impl Into<String>) {
        let mut v = self.view.lock().unwrap();
        let seq = v.events.last().map_or(1, |e| e.seq + 1);
        if v.events.len() >= EVENTS {
            v.events.remove(0);
        }
        v.events.push(Event {
            seq,
            at: std::time::SystemTime::now(),
            text: text.into(),
        });
    }

    fn conn(&self, id: WorkerId, f: impl FnOnce(&mut ConnView)) {
        let mut v = self.view.lock().unwrap();
        let i = match v.connections.iter().position(|c| c.id == id) {
            Some(i) => i,
            None => {
                v.connections.push(ConnView {
                    id,
                    downloaded: 0,
                    status: ConnStatus::Connecting,
                    speed: 0,
                    mirror: None,
                });
                v.connections.len() - 1
            }
        };
        f(&mut v.connections[i]);
    }

    fn with_planner<T>(&self, f: impl FnOnce(&mut Planner) -> T) -> T {
        f(self
            .planner
            .lock()
            .unwrap()
            .as_mut()
            .expect("planner exists while workers run"))
    }
}

#[derive(Clone)]
struct Target {
    url: Url,
    headers: HeaderMap,
    post: Option<Bytes>,
    generation: u64,
    mirror: Option<usize>,
}

const REFRESH_EVERY: Duration = Duration::from_secs(120);
const OTHERS_ANSWERS: Duration = Duration::from_secs(5);

struct Asking<'a>(&'a Ctx, u64);

impl<'a> Asking<'a> {
    fn new(ctx: &'a Ctx, target: &Target) -> Self {
        ctx.asking.lock().unwrap().push(target.generation);
        Asking(ctx, target.generation)
    }
}

impl Drop for Asking<'_> {
    fn drop(&mut self) {
        let mut asking = self.0.asking.lock().unwrap();
        if let Some(i) = asking.iter().position(|g| *g == self.1) {
            asking.swap_remove(i);
        }
        drop(asking);
        self.0.asked.notify_waiters();
    }
}

#[derive(Default)]
struct Refreshes {
    failed_at: Option<std::time::Instant>,
    switched_at: Option<std::time::Instant>,
}

struct Ctx {
    client: Client,
    validators: Mutex<Validators>,
    target: Mutex<Target>,
    origin: Option<(Url, HeaderMap)>,
    refreshed: tokio::sync::Mutex<Refreshes>,
    answered: std::sync::atomic::AtomicU64,
    asking: Mutex<Vec<u64>>,
    asked: tokio::sync::Notify,
    size: u64,
    file: Arc<File>,
    opts: Options,
    shared: Arc<Shared>,
    cancel: CancellationToken,
    stop: CancellationToken,
    ranges: AtomicU8,
    advertised: bool,
    wait_for_ranges: bool,
    range_answered: tokio::sync::Notify,
    digest_learned: tokio::sync::Notify,
    vetting: tokio::sync::Mutex<()>,
    as_get: AsGet,
    web_page_ok: bool,
    never_page: bool,
    ftp: Option<Arc<crate::ftp::Site>>,
    browser: Option<Arc<crate::browserlike::Browser>>,
    answer_time_unknown: AtomicBool,
    probe_answered: Option<std::time::Instant>,
}

pub(crate) enum Body {
    Http(Response),
    Ftp(crate::ftp::Transfer),
    #[cfg_attr(not(feature = "browser-connection"), allow(dead_code))]
    Browser(crate::browserlike::Stream),
    Prefixed(Option<bytes::Bytes>, Box<Body>),
}

impl Body {
    async fn chunk(&mut self) -> Result<Option<bytes::Bytes>, Error> {
        match self {
            Body::Http(r) => match r.chunk().await {
                Ok(c) => Ok(c),
                Err(e) if e.url().is_none() => Err(e.with_url(r.url().clone()).into()),
                Err(e) => Err(e.into()),
            },
            Body::Ftp(t) => t.chunk().await,
            Body::Browser(b) => b.chunk().await,
            Body::Prefixed(first, rest) => match first.take().filter(|b| !b.is_empty()) {
                Some(b) => Ok(Some(b)),
                None => Box::pin(rest.chunk()).await,
            },
        }
    }

    fn len(&self) -> Option<u64> {
        match self {
            Body::Http(r) => r.content_length(),
            Body::Ftp(t) => t.expected(),
            Body::Browser(b) => b.len(),
            Body::Prefixed(first, rest) if rest.counts_down() => rest
                .len()
                .map(|n| n.saturating_add(first.as_ref().map_or(0, |b| b.len() as u64))),
            Body::Prefixed(_, rest) => rest.len(),
        }
    }

    fn counts_down(&self) -> bool {
        match self {
            Body::Http(_) => true,
            Body::Ftp(_) | Body::Browser(_) => false,
            Body::Prefixed(_, rest) => rest.counts_down(),
        }
    }

    async fn done(self, at_end: bool) {
        match self {
            Body::Http(mut r) => {
                if !at_end {
                    let _ = r.chunk().await;
                }
            }
            Body::Ftp(t) => t.done(at_end).await,
            Body::Browser(mut b) => {
                if !at_end {
                    let _ = b.chunk().await;
                }
            }
            Body::Prefixed(_, rest) => Box::pin(rest.done(at_end)).await,
        }
    }
}

#[derive(Clone, Debug)]
pub(crate) struct Head {
    pub(crate) status: StatusCode,
    pub(crate) headers: HeaderMap,
    pub(crate) url: Url,
    pub(crate) len: Option<u64>,
    pub(crate) from: Option<std::net::SocketAddr>,
}

impl Head {
    fn of(resp: &Response) -> Head {
        Head {
            status: resp.status(),
            headers: resp.headers().clone(),
            url: resp.url().clone(),
            len: resp.content_length(),
            from: resp.remote_addr(),
        }
    }
}

impl Ctx {
    fn answered_in(&self, took: Duration) {
        if self.answer_time_unknown.swap(false, Ordering::SeqCst) {
            let wait = (took * PREEMPT_TTFB).max(PREEMPT_MIN);
            self.shared.with_planner(|p| p.set_preempt_after(wait));
        }
    }

    fn target(&self) -> Target {
        self.target.lock().unwrap().clone()
    }

    fn source_for(&self, id: WorkerId) -> Option<usize> {
        let m = self.shared.mirrors.lock().unwrap();
        if m.is_empty() {
            return None;
        }
        let in_use: Vec<usize> = (0..m.len()).filter(|i| m[*i].in_use()).collect();
        crate::mirrors::source_for(id, &in_use)
    }

    fn mirror_target(&self, i: usize) -> Option<Target> {
        let m = self.shared.mirrors.lock().unwrap();
        let slot = m.get(i)?;
        Some(Target {
            url: slot.url.clone(),
            headers: slot.headers.clone(),
            post: None,
            generation: 0,
            mirror: Some(i),
        })
    }

    fn target_for(&self, id: WorkerId) -> Target {
        self.source_for(id)
            .and_then(|i| self.mirror_target(i))
            .unwrap_or_else(|| self.target())
    }

    fn mirror_in_use(&self, i: usize) -> bool {
        self.shared
            .mirrors
            .lock()
            .unwrap()
            .get(i)
            .is_some_and(crate::mirrors::Slot::in_use)
    }

    fn mirror_answered(&self, i: usize) {
        if let Some(m) = self.shared.mirrors.lock().unwrap().get_mut(i) {
            m.failures = 0;
        }
    }

    fn mirror_failed(&self, i: usize, e: &Error) {
        let mut m = self.shared.mirrors.lock().unwrap();
        let Some(slot) = m.get_mut(i).filter(|s| s.in_use()) else {
            return;
        };
        slot.failures += 1;
        let why = crate::mirrors::drops_at_once(e).or_else(|| {
            (slot.failures >= crate::mirrors::TRIES)
                .then(|| crate::mirrors::MirrorProblem::Failed(e.clone()))
        });
        let host = crate::mirrors::place(&slot.url);
        match why {
            Some(why) => {
                slot.state = crate::mirrors::MirrorState::Dropped(why);
                self.shared.event(format!(
                    "Mirror {host}: {e}; no more parts from it ({} came from it)",
                    disk::human(slot.bytes)
                ));
            }
            None => self
                .shared
                .event(format!("Mirror {host}: {e}; trying it again")),
        }
    }

    async fn gave_a_part(&self, generation: u64) -> bool {
        let answered = || self.answered.load(Ordering::SeqCst) > generation;
        let wait = async {
            loop {
                let over = self.asked.notified();
                tokio::pin!(over);
                over.as_mut().enable();
                if answered() || !self.asking.lock().unwrap().contains(&generation) {
                    return;
                }
                over.await;
            }
        };
        tokio::select! {
            _ = tokio::time::timeout(OTHERS_ANSWERS, wait) => {}
            _ = self.cancel.cancelled() => {}
        }
        answered()
    }

    async fn refresh_target(&self, generation: u64) -> bool {
        if self.origin.is_none() && pages_of(&self.opts, &self.target_headers()).is_empty() {
            return false;
        }
        let mut refreshes = self.refreshed.lock().await;
        if self.target.lock().unwrap().generation != generation {
            return true;
        }
        if refreshes
            .failed_at
            .is_some_and(|t| t.elapsed() < REFRESH_EVERY)
        {
            return false;
        }
        if generation > 0
            && refreshes
                .switched_at
                .is_some_and(|t| t.elapsed() < REFRESH_EVERY)
            && !self.gave_a_part(generation).await
        {
            self.shared.event(
                "The fresh address was refused before it gave any of the file; not asking again for now",
            );
            refreshes.failed_at = Some(std::time::Instant::now());
            return false;
        }
        let current = self.target.lock().unwrap().url.clone();
        let mut found = match &self.origin {
            Some((origin, headers)) => refresh_final_url(
                &self.client,
                origin,
                headers,
                self.opts.post.as_ref(),
                self.opts.site_agent(),
                self.size,
                &self.cancel,
                self.opts.unlocker.as_ref(),
                &self.shared,
                self.opts.cookie_jar.as_deref(),
            )
            .await
            .filter(|(u, _)| *u != current)
            .map(|f| (f, false)),
            None => None,
        };
        if found.is_none() && self.opts.post.is_none() {
            found = self
                .fresh_from_page(&current)
                .await
                .filter(|(u, _)| *u != current)
                .map(|f| (f, true));
        }
        let Some(((url, mut headers), from_page)) = found else {
            refreshes.failed_at = Some(std::time::Instant::now());
            return false;
        };
        refreshes.failed_at = None;
        refreshes.switched_at = Some(std::time::Instant::now());
        self.shared.event(if from_page {
            format!(
                "The address stopped working; the page it came from gives the same file at {}",
                url.host_str().unwrap_or("?")
            )
        } else {
            format!(
                "The address stopped working; the original address now leads to {}",
                url.host_str().unwrap_or("?")
            )
        });
        let post = post_for(&self.opts, self.as_get.contains(&url), &mut headers);
        let mut t = self.target.lock().unwrap();
        t.headers = headers;
        t.post = post;
        t.url = url;
        t.generation += 1;
        true
    }

    fn target_headers(&self) -> HeaderMap {
        self.target.lock().unwrap().headers.clone()
    }

    async fn fresh_from_page(&self, old: &Url) -> Option<(Url, HeaderMap)> {
        let headers = self.target_headers();
        let jar = self.opts.cookie_jar.as_deref();
        for page in pages_of(&self.opts, &headers) {
            if page == *old
                || !matches!(page.scheme(), "http" | "https")
                || self.origin.as_ref().is_some_and(|(o, _)| *o == page)
            {
                continue;
            }
            let at_page = scoped_headers(&headers, old, &page);
            let Some((text, read_at)) =
                page_text(&self.client, &page, at_page, jar, &self.cancel).await
            else {
                continue;
            };
            let Some(link) = sites::same_file_link(&text, &read_at, old) else {
                continue;
            };
            let at_link = scoped_headers(&headers, old, &link);
            if let Some(found) = refresh_final_url(
                &self.client,
                &link,
                &at_link,
                None,
                self.opts.site_agent(),
                self.size,
                &self.cancel,
                None,
                &self.shared,
                jar,
            )
            .await
            {
                return Some(found);
            }
        }
        None
    }

    fn learn_ranges(&self, yes: bool) -> bool {
        let v = if yes { RANGES_YES } else { RANGES_NO };
        let learned = self
            .ranges
            .compare_exchange(RANGES_UNKNOWN, v, Ordering::SeqCst, Ordering::SeqCst)
            .is_ok();
        if learned {
            self.shared.view.lock().unwrap().resumable = Some(yes);
        }
        learned
    }
}

fn origin_of(
    given: &Url,
    headers: &HeaderMap,
    target: &Url,
    browser_like: bool,
    pages: &[Url],
) -> Option<(Url, HeaderMap)> {
    if browser_like {
        None
    } else if given != target {
        Some((given.clone(), headers.clone()))
    } else {
        sites::origin(target, pages).map(|page| {
            let headers = scoped_headers(headers, given, &page);
            (page, headers)
        })
    }
}

async fn page_text(
    client: &Client,
    page: &Url,
    headers: HeaderMap,
    jar: Option<&crate::cookies::CookieJar>,
    cancel: &CancellationToken,
) -> Option<(String, Url)> {
    let (mut resp, _, _) = get(
        client,
        page.clone(),
        headers,
        None,
        false,
        false,
        jar,
        cancel,
    )
    .await
    .ok()?;
    let html = header_text(resp.headers(), header::CONTENT_TYPE)
        .is_some_and(|t| t.to_ascii_lowercase().contains("html"));
    if !html {
        return None;
    }
    let at = resp.url().clone();
    let mut body = Vec::new();
    while body.len() < PAGE_PEEK
        && let Ok(Some(chunk)) = cancellable(cancel, async { Ok(resp.chunk().await?) }).await
    {
        body.extend_from_slice(&chunk);
    }
    body.truncate(PAGE_PEEK);
    Some((String::from_utf8_lossy(&body).into_owned(), at))
}

fn pages_of(opts: &Options, headers: &HeaderMap) -> Vec<Url> {
    let referer = header_str(headers, header::REFERER).and_then(|r| Url::parse(r).ok());
    let mut pages: Vec<Url> = opts.page.iter().cloned().collect();
    if let Some(r) = referer
        && !pages.contains(&r)
    {
        pages.push(r);
    }
    pages
}

const POOL_IDLE: Duration = Duration::from_secs(15);

fn client(
    opts: &Options,
    url: &Url,
    as_get: &AsGet,
    seen: &Arc<crate::server::ServerSeen>,
) -> Result<Client, Error> {
    client_with(opts, url, as_get, seen, true)
}

fn client_with(
    opts: &Options,
    url: &Url,
    as_get: &AsGet,
    seen: &Arc<crate::server::ServerSeen>,
    follow: bool,
) -> Result<Client, Error> {
    let port = url.port_or_known_default().unwrap_or(443);
    let route = &opts.route;
    net::check_url(route, url)?;
    let builder = Client::builder();
    let system = match (&opts.proxy, route.is_any()) {
        (Proxy::System, false) => Some(net::system_proxy(url)),
        _ => None,
    };
    let mut through_local_proxy = false;
    let mut check_proxy = |proxy: &str, covers_all: bool| -> Result<(), Error> {
        let host = Url::parse(proxy)
            .ok()
            .and_then(|u| u.host_str().map(str::to_owned))
            .unwrap_or_default();
        if net::is_this_computer(&host) {
            through_local_proxy |= covers_all;
        } else if let Ok(ip) = host.trim_matches(['[', ']']).parse() {
            route.check(ip)?;
        }
        Ok(())
    };
    let mut proxied = false;
    let builder = match (&opts.proxy, system) {
        (Proxy::None | Proxy::Direct, _) => builder.no_proxy(),
        (Proxy::System, Some(Some(proxy))) => {
            check_proxy(&proxy, true)?;
            proxied = true;
            builder.no_proxy().proxy(reqwest::Proxy::all(&proxy)?)
        }
        (Proxy::System, Some(None)) => builder.no_proxy(),
        (Proxy::System, None) => {
            proxied = net::system_proxy(url).is_some();
            net::with_system_proxy(builder)
        }
        (
            Proxy::Manual {
                url: proxy,
                login,
                http,
                https,
            },
            _,
        ) => {
            let with_login = |p: reqwest::Proxy| match login {
                Some((user, pass)) => p.basic_auth(user, pass),
                None => p,
            };
            if *http || *https {
                check_proxy(proxy, *http && *https)?;
            }
            proxied = if url.scheme() == "https" {
                *https
            } else {
                *http
            };
            let mut b = builder.no_proxy();
            if *http {
                b = b.proxy(with_login(reqwest::Proxy::http(proxy.as_str())?));
            }
            if *https {
                b = b.proxy(with_login(reqwest::Proxy::https(proxy.as_str())?));
            }
            b
        }
        (Proxy::Pac { script }, _) => {
            let first = crate::pac::routes(script, url).ok().and_then(|routes| {
                routes.into_iter().find_map(|r| match r {
                    crate::pac::Route::Direct => Some(None),
                    crate::pac::Route::Proxy(p) => reqwest::Proxy::all(&p).ok().map(|_| Some(p)),
                })
            });
            let first = match first {
                None if !route.is_any() => Some(net::system_proxy(url)),
                other => other,
            };
            match first {
                Some(Some(p)) => {
                    check_proxy(&p, true)?;
                    proxied = true;
                    builder.no_proxy().proxy(reqwest::Proxy::all(&p)?)
                }
                Some(None) => builder.no_proxy(),
                None => {
                    proxied = net::system_proxy(url).is_some();
                    net::with_system_proxy(builder)
                }
            }
        }
    };
    let to_this_computer = through_local_proxy
        || (net::is_this_computer(url.host_str().unwrap_or_default())
            && !matches!(opts.proxy, Proxy::Manual { .. } | Proxy::Pac { .. }));
    let ports = Arc::new(std::sync::Mutex::new(std::collections::HashMap::new()));
    if let Some(h) = url.host_str() {
        crate::tls::HostPort::record(&mut ports.lock().unwrap(), h, port);
    }
    let seen_cert = seen.clone();
    let builder = crate::tls::configure_site(
        builder,
        &opts.extra_roots,
        &opts.allowed_certs,
        ports.clone(),
        port,
        Arc::new(move |info| seen_cert.record_refused_cert(info)),
    );
    let builder = net::bind_route(builder, route, to_this_computer)?;
    let inner = match opts.post {
        Some(_) => as_get.policy(),
        None => get_policy(),
    };
    let (builder, inner) = match opts.cookie_jar.clone() {
        Some(jar) => {
            let builder = builder.cookie_provider(jar.clone());
            let policy = reqwest::redirect::Policy::custom(move |attempt| {
                for at in attempt.previous() {
                    jar.note(at);
                }
                inner.redirect(attempt)
            });
            (builder, policy)
        }
        None => (builder, inner),
    };
    let builder = if !follow {
        builder.redirect(reqwest::redirect::Policy::none())
    } else if route.is_any() {
        builder.redirect(reqwest::redirect::Policy::custom(move |attempt| {
            if let Some(h) = attempt.url().host_str() {
                let p = attempt.url().port_or_known_default().unwrap_or(443);
                crate::tls::HostPort::record(&mut ports.lock().unwrap(), h, p);
            }
            inner.redirect(attempt)
        }))
    } else {
        let route = route.clone();
        let stay_here = to_this_computer && !through_local_proxy;
        builder.redirect(reqwest::redirect::Policy::custom(move |attempt| {
            if let Some(h) = attempt.url().host_str() {
                let p = attempt.url().port_or_known_default().unwrap_or(443);
                crate::tls::HostPort::record(&mut ports.lock().unwrap(), h, p);
            }
            let refused = net::check_url(&route, attempt.url()).err().or_else(|| {
                (stay_here && !net::is_this_computer(attempt.url().host_str().unwrap_or(""))).then(
                    || net::NetError::Unbound {
                        label: route.label().unwrap_or_default().to_owned(),
                    },
                )
            });
            match refused {
                Some(e) => attempt.error(e),
                None => inner.redirect(attempt),
            }
        }))
    };
    seen.set_proxied(proxied);
    Ok(builder
        .referer(false)
        .connector_layer(crate::server::Timed(seen.clone()))
        .dns_resolver(Arc::new(
            dns::Resolver::new(
                &opts.hosts,
                port,
                &opts.dns,
                &opts.extra_roots,
                route,
                Some(opts.connect_timeout),
            )
            .kept_to(&opts.family),
        ))
        .http1_only()
        .user_agent(opts.user_agent.as_bytes())
        .connect_timeout(opts.connect_timeout)
        .read_timeout(opts.read_timeout)
        .pool_max_idle_per_host(opts.connections() as usize)
        .pool_idle_timeout(POOL_IDLE)
        .tcp_nodelay(true)
        .build()?)
}

async fn run(
    body: impl Future<Output = Result<Outcome, Error>>,
    shared: Arc<Shared>,
) -> Result<Outcome, Error> {
    let result = body.await.map_err(|e| {
        shared
            .seen
            .get()
            .map_or(e.clone(), |seen| enrich_cert(e, seen))
    });
    let said = shared.view.lock().unwrap().state == State::Stopping;
    match &result {
        Ok(o) => shared.event(format!("Complete: {}", o.path.display())),
        Err(Error::Cancelled) if said => {}
        Err(Error::Cancelled) => shared.event("Stopped"),
        Err(e) => shared.event(format!("Failed: {e}")),
    }
    drop(shared.settle.lock().unwrap().take());
    let mut v = shared.view.lock().unwrap();
    v.state = match &result {
        Ok(o) => {
            v.file = Some(o.path.clone());
            State::Done
        }
        Err(Error::Cancelled) => State::Cancelled,
        Err(e) => {
            v.error = Some(e.to_string());
            v.failure = Some(e.clone());
            State::Failed
        }
    };
    drop(v);
    result
}

async fn after_settling(dest: &Destination, cancel: &CancellationToken) -> Result<bool, Error> {
    let Destination::File(place) = dest else {
        return Ok(false);
    };
    if !naming::is_settling(place) {
        return Ok(false);
    }
    let place = place.clone();
    let wait = tokio::task::spawn_blocking(move || naming::wait_settled(&place));
    tokio::select! {
        _ = cancel.cancelled() => Err(Error::Cancelled),
        _ = wait => Ok(true),
    }
}

async fn after_clearing(dir: &Path, cancel: &CancellationToken) -> Result<(), Error> {
    if !naming::being_cleared(dir) {
        return Ok(());
    }
    let dir = dir.to_owned();
    let wait = tokio::task::spawn_blocking(move || naming::wait_cleared(&dir));
    tokio::select! {
        _ = cancel.cancelled() => Err(Error::Cancelled),
        _ = wait => Ok(()),
    }
}

async fn run_fresh(
    req: Request,
    opts: Options,
    shared: Arc<Shared>,
    cancel: CancellationToken,
    kept: Option<KeptAnswer>,
) -> Result<Outcome, Error> {
    let mut opts = match kept.as_ref().and_then(|k| k.jar.clone()) {
        Some(jar) => Options {
            cookie_jar: Some(jar),
            ..opts
        },
        None => opts.with_jar(),
    };
    let mut asked_as_mdm = false;
    let mut asked_own = false;
    shared.limiter.set(opts.speed_limit);
    let (shared, cancel) = (&shared, &cancel);
    shared.conn(0, |_| {});
    let expects = expects_other_file(
        opts.expected_type.as_deref(),
        opts.expected_size,
        dest_name(&req.dest),
        &req.url,
    );
    let kept = kept.filter(|k| {
        k.url == req.url
            && k.at.elapsed() < KEEP_ANSWER_FOR
            && !(expects && is_web_page(&k.head.headers) && !named(&k.head.headers))
    });
    let mut unlocked = kept.as_ref().and_then(|k| k.unlocked.clone());
    let mut first_at = req.url.clone();
    let mut browser: Option<Arc<crate::browserlike::Browser>> = None;
    let (as_get, client0, (head, body), headers, ttfb) = match kept {
        Some(k) => {
            shared.event(
                "Connection 1: continuing from the answer the file's information window got",
            );
            let _ = shared.seen.set(k.seen);
            if let Some(switch) = k.family {
                switch.keep(&mut opts);
                shared.event(switch.said());
            }
            browser = k.browser;
            if let Some(own) = k.own_agent {
                opts = speaking_own(&opts, own);
                asked_own = true;
            }
            (k.as_get, k.client, (k.head, k.body), k.headers, k.took)
        }
        None => 'first: {
            unlocked = unlock_origin(&opts, &req.url, Some(shared), cancel).await?;
            let (target, mut asked) = match &unlocked {
                Some(u) => (u.url.clone(), u.headers.clone()),
                None => (req.url.clone(), req.headers.clone()),
            };
            if let Some(cap) = opts.cap() {
                asked.insert(header::RANGE, range_value(0, cap));
            }
            first_at = target.clone();
            let as_get = AsGet::default();
            let seen = shared.seen.get_or_init(Default::default).clone();
            let given_agent = (opts.user_agent.clone(), opts.automatic_agent);
            let own = own_agent(&opts, &asked).filter(|_| unlocked.is_none());
            if let Some(own) = own.clone().filter(|_| crate::agent::own_for(&target)) {
                shared.event(format!(
                    "{}: its bot check let only Mister Download Manager's own name through \
                     earlier; asking so",
                    target.host_str().unwrap_or("?"),
                ));
                opts = speaking_own(&opts, own);
                asked_own = true;
            }
            let own_tried = asked_own;
            let as_given = opts.clone();
            let ask = FirstAsk {
                as_get: &as_get,
                seen: &seen,
                expects,
                shared,
                cancel,
            };
            if unlocked.is_none()
                && let Some((b, answer, switch)) =
                    browser_at_once(&opts, &target, &asked, expects, |e| shared.event(e), cancel)
                        .await?
            {
                if let Some(switch) = switch {
                    switch.keep(&mut opts);
                }
                browser = Some(b);
                let (head, body, headers, ttfb) = answer;
                let client0 = client(&opts, &target, &as_get, &seen)?;
                break 'first (as_get, client0, (head, body), headers, ttfb);
            }
            let (mut client0, mut first, as_mdm) = ask.at(&mut opts, &target, &asked).await?;
            asked_as_mdm = as_mdm;
            if let Err(e) = &first
                && link_refused(e)
                && unlocked.is_none()
                && let Some(other) = opts
                    .browser_final
                    .clone()
                    .filter(|o| *o != target && supported(o) && !crate::ftp::is_ftp(o))
            {
                shared.event(format!(
                    "{}: {e}; asking where the browser's download ended ({})",
                    target.host_str().unwrap_or("?"),
                    other.host_str().unwrap_or("?"),
                ));
                let mut again = as_given.clone();
                let mut headers = scoped_headers(&asked, &target, &other);
                post_for(&again, true, &mut headers);
                again.post = None;
                match ask.at(&mut again, &other, &headers).await {
                    Ok((client1, Ok(answer), as_mdm)) => {
                        if as_given.post.is_some() {
                            as_get.0.lock().unwrap().insert(answer.0.0.url().clone());
                            again.post = as_given.post.clone();
                        }
                        (opts, client0, first, asked_as_mdm) = (again, client1, Ok(answer), as_mdm);
                    }
                    Ok((_, Err(Error::Cancelled), _)) | Err(Error::Cancelled) => {
                        return Err(Error::Cancelled);
                    }
                    Ok((_, Err(e), _)) | Err(e) => {
                        shared.event(format!("{}: {e}", other.host_str().unwrap_or("?")));
                    }
                }
            }
            if matches!(first, Err(Error::Status(StatusCode::FORBIDDEN)))
                && unlocked.is_none()
                && opts.post.is_none()
                && !asked.contains_key("sec-fetch-dest")
                && (asked.contains_key(header::REFERER) || opts.page.is_some())
            {
                let with_fetch = with_media_sec_fetch(&asked, opts.page.as_ref(), &target);
                let mut again = as_given.clone();
                match ask.at(&mut again, &target, &with_fetch).await {
                    Ok((client1, Ok(answer), as_mdm)) => {
                        (opts, client0, first, asked_as_mdm) = (again, client1, Ok(answer), as_mdm);
                    }
                    Ok((_, Err(Error::Cancelled), _)) | Err(Error::Cancelled) => {
                        return Err(Error::Cancelled);
                    }
                    Ok((_, Err(_), _)) | Err(_) => {
                        if crate::browserlike::AVAILABLE {
                            let mut b_opts = as_given.clone();
                            match browser_ask(&b_opts, &target, &with_fetch, expects, cancel).await
                            {
                                Ok((b, (head, body, headers, ttfb), switch)) => {
                                    if let Some(switch) = switch {
                                        switch.keep(&mut b_opts);
                                    }
                                    opts = b_opts;
                                    browser = Some(b);
                                    let client0 = client(&opts, &target, &as_get, &seen)?;
                                    break 'first (as_get, client0, (head, body), headers, ttfb);
                                }
                                Err(Error::Cancelled) => return Err(Error::Cancelled),
                                Err(e @ Error::Adapter(_)) => return Err(e),
                                Err(_) => {}
                            }
                        }
                    }
                }
            }
            if let Err(e) = &first
                && in_pieces_may_help(e, &opts, &asked, unlocked.is_some())
            {
                let host = target.host_str().unwrap_or("?").to_owned();
                shared.event(format!(
                    "{host}: {e}; asking for its first {} only",
                    disk::human(PIECE_CAP)
                ));
                let mut again = opts.clone();
                let mut ranged = asked.clone();
                ranged.insert(header::RANGE, range_value(0, PIECE_CAP));
                match ask.at(&mut again, &target, &ranged).await {
                    Ok((client1, Ok(answer), as_mdm))
                        if answer.0.0.status() == StatusCode::PARTIAL_CONTENT =>
                    {
                        shared.event(format!(
                            "{host} serves the file in pieces only: downloading it in pieces of {}",
                            disk::human(PIECE_CAP)
                        ));
                        again.request_cap = Some(PIECE_CAP);
                        (opts, client0, first, asked_as_mdm) = (again, client1, Ok(answer), as_mdm);
                    }
                    Ok((_, Err(Error::Cancelled), _)) | Err(Error::Cancelled) => {
                        return Err(Error::Cancelled);
                    }
                    Err(e @ Error::Adapter(_)) => return Err(e),
                    Ok((_, Ok(_), _)) => shared.event(format!("{host}: not in pieces either")),
                    Ok((_, Err(e), _)) | Err(e) => shared.event(format!("{host}: {e}")),
                }
            }
            match first {
                Ok(((resp, headers), ttfb)) => {
                    let head = Head::of(&resp);
                    (as_get, client0, (head, Body::Http(resp)), headers, ttfb)
                }
                Err(e) if refused_as_a_program(&e) && unlocked.is_none() && opts.post.is_none() => {
                    if asked_as_mdm || asked_own {
                        (opts.user_agent, opts.automatic_agent) = given_agent;
                        (asked_as_mdm, asked_own) = (false, false);
                    }
                    if own_tried {
                        crate::agent::forget_own(&target);
                    }
                    match browser_first(&opts, &target, &asked, e, expects, shared, cancel).await {
                        Ok((b, head, body, headers, ttfb, switch)) => {
                            if let Some(switch) = switch {
                                switch.keep(&mut opts);
                            }
                            browser = Some(b);
                            (as_get, client0, (head, body), headers, ttfb)
                        }
                        Err(refused) if refused_as_a_program(&refused) && !own_tried => {
                            let Some(own) = own else {
                                return Err(refused);
                            };
                            let (o, client1, ((resp, headers), ttfb)) =
                                ask.as_own(&opts, own, &target, &asked, refused).await?;
                            (opts, asked_own) = (o, true);
                            let head = Head::of(&resp);
                            (as_get, client1, (head, Body::Http(resp)), headers, ttfb)
                        }
                        Err(e) => return Err(enrich_cert(e, &seen)),
                    }
                }
                Err(e) => return Err(enrich_cert(e, &seen)),
            }
        }
    };
    let probe_answered = std::time::Instant::now();
    shared.seen.get_or_init(Default::default).answered(&head);
    if let Some(cap) = unlocked
        .as_ref()
        .and_then(|u| u.max_connections)
        .filter(|c| *c >= 1)
    {
        opts.max_connections = opts.max_connections.min(cap);
    }
    let preempt_after = (ttfb * PREEMPT_TTFB).max(PREEMPT_MIN);
    let size = match head.status {
        StatusCode::OK => head.len,
        StatusCode::PARTIAL_CONTENT => match parse_content_range(&head.headers)? {
            (0, _, total) => total,
            (start, ..) => return Err(Error::BadRange(format!("probe started at {start}"))),
        },
        s => return Err(Error::Status(s)),
    };
    let ranges = if head.status == StatusCode::PARTIAL_CONTENT {
        RANGES_YES
    } else {
        RANGES_UNKNOWN
    };
    let advertised = ranges == RANGES_YES
        || header_str(&head.headers, header::ACCEPT_RANGES)
            .is_some_and(|v| v.split(',').any(|t| t.trim().eq_ignore_ascii_case("bytes")));
    let final_url = head.url.clone();
    shared.event(format!(
        "Connected to {}{}: {}, size {}",
        final_url.host_str().unwrap_or("?"),
        if final_url != first_at {
            " (redirected)"
        } else {
            ""
        },
        head.status,
        size.map_or("unknown".to_owned(), disk::human),
    ));
    if let Some(sent) = size {
        not_the_file(opts.expected_size, sent)?;
    }
    let mut headers = headers;
    headers.remove(header::RANGE);
    let post = post_for(&opts, as_get.contains(&final_url), &mut headers);
    let wait_for_ranges = (post.is_some() || browser.is_some()) && ranges != RANGES_YES;
    let h = &head.headers;
    let checksum = opts.checksum.clone().or_else(|| {
        (head.status == StatusCode::OK)
            .then(|| crate::verify::Hash::from_headers(h))
            .flatten()
    });
    let validators = Validators {
        digests: digests_of(h),
        ..Validators::from_response(
            header_str(h, header::ETAG),
            header_str(h, header::LAST_MODIFIED),
            header_str(h, header::DATE),
            final_url.host_str(),
        )
    };
    let stamp = opts
        .server_time
        .then(|| header_str(h, header::LAST_MODIFIED))
        .flatten()
        .and_then(|lm| httpdate::parse_http_date(lm).ok());

    let content_type = head
        .headers
        .get(header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .map(str::to_owned);
    let never_page = never_a_page(
        opts.expected_type.as_deref(),
        &dest_name(&req.dest).map_or_else(
            || name_for(&head, None, unlocked.as_ref(), &opts),
            str::to_owned,
        ),
    );
    let body = if never_page {
        not_a_page(body, cancel).await?
    } else {
        body
    };
    let body = match size {
        None => not_short(body, opts.expected_size, cancel).await?,
        Some(_) => body,
    };
    let (body, sniffed) =
        if matches!(req.dest, Destination::Dir(_)) && names_by_bytes(&head, unlocked.as_ref()) {
            sniff_body(body, cancel).await?
        } else {
            (body, None)
        };
    let (dest, _reservation, file) = open_destination(&req.dest, size, &opts, || {
        name_for(&head, sniffed, unlocked.as_ref(), &opts)
    })
    .await?;
    downloading(shared, &dest, size, ranges);
    take_coding(shared, &head.headers, &dest);
    let file = Arc::new(file);
    let range_len = (head.status == StatusCode::PARTIAL_CONTENT)
        .then(|| parse_content_range(&head.headers).ok())
        .flatten()
        .map(|(start, end, _)| end.saturating_sub(start) + 1);
    let mut size_unchecked = false;

    let size = if let Some(size) = size {
        let mut planner = Planner::new(size, opts.min_split);
        planner.set_preempt_after(preempt_after);
        planner.set_sequential(shared.sequential.load(Ordering::Relaxed));
        *shared.planner.lock().unwrap() = Some(planner);
        let mut saved = ResumeState::new(
            req.url.clone(),
            final_url.clone(),
            dest.clone(),
            size,
            validators.clone(),
        );
        saved.content_type = content_type.clone();
        saved.content_encoding = content_encoding(&head.headers);
        saved.checksum = checksum.clone();
        saved.final_get = opts.post.is_some() && post.is_none();
        saved.asked_as_mdm = asked_as_mdm;
        saved.asked_as_own = asked_own;
        saved.browser_like = browser.is_some();
        saved.ipv4 = final_url.host_str().and_then(|h| opts.family_of(h));
        saved.request_cap = opts.cap();
        let ctx = Arc::new(Ctx {
            client: client0.clone(),
            validators: Mutex::new(validators),
            target: Mutex::new(Target {
                url: final_url.clone(),
                headers: headers.clone(),
                post: post.clone(),
                generation: 0,
                mirror: None,
            }),
            origin: origin_of(
                &req.url,
                &req.headers,
                &final_url,
                browser.is_some(),
                &pages_of(&opts, &req.headers),
            ),
            refreshed: Default::default(),
            answered: Default::default(),
            asking: Default::default(),
            asked: Default::default(),
            size,
            file: file.clone(),
            opts: opts.clone(),
            shared: shared.clone(),
            cancel: cancel.child_token(),
            stop: cancel.clone(),
            ranges: AtomicU8::new(ranges),
            advertised,
            wait_for_ranges,
            range_answered: Default::default(),
            digest_learned: Default::default(),
            vetting: Default::default(),
            as_get,
            web_page_ok: expects_web_page(&dest, content_type.as_deref()),
            never_page,
            ftp: None,
            browser: browser.clone(),
            answer_time_unknown: AtomicBool::new(false),
            probe_answered: Some(probe_answered),
        });
        match segmented(ctx, saved, Some(body)).await {
            Ok(()) => size,
            Err(Error::NoRanges) => {
                *shared.planner.lock().unwrap() = None;
                shared.view.lock().unwrap().resumable = Some(false);
                let body = match &browser {
                    Some(b) => {
                        let (head, body, _) = b.get(final_url, headers, false, cancel).await?;
                        crate::browserlike::check_first(&head, expects)?;
                        body
                    }
                    None => {
                        let agent = opts.site_agent();
                        let (resp, ..) = get(
                            &client0,
                            final_url,
                            headers,
                            post.as_ref(),
                            agent,
                            expects,
                            opts.cookie_jar.as_deref(),
                            cancel,
                        )
                        .await?;
                        Body::Http(resp)
                    }
                };
                let body = if never_page {
                    not_a_page(body, cancel).await?
                } else {
                    body
                };
                single_stream(body, &file, shared, opts.global.as_deref(), cancel).await?
            }
            Err(e) => return Err(e),
        }
    } else {
        let got = single_stream(body, &file, shared, opts.global.as_deref(), cancel).await?;
        let kept = shared.kept.load(Ordering::Relaxed);
        if let Some(want) = range_len.filter(|n| *n != got && !kept) {
            shared.event(format!(
                "The server's answer ended at {} of the {} its range said: it was cut short",
                disk::human(got),
                disk::human(want)
            ));
            return Err(Error::ShortBody);
        }
        if !kept {
            size_unchecked = !check_end(
                got,
                &head.headers,
                &final_url,
                &headers,
                post.as_ref(),
                &client0,
                browser.as_deref(),
                &opts,
                shared,
                cancel,
            )
            .await?;
        }
        got
    };
    verify_part(shared, &dest, checksum.as_ref()).await?;
    let (file, size) = decode_part(shared, file, &dest, size, checksum.as_ref()).await?;
    let replace = replaces(&req.dest, &opts);
    let out = finish(shared, file, &dest, size, stamp, replace, opts.keep_state)?;
    Ok(Outcome {
        size_unchecked,
        ..out
    })
}

async fn open_destination(
    dest: &Destination,
    size: Option<u64>,
    opts: &Options,
    name: impl FnOnce() -> String,
) -> Result<(PathBuf, naming::Reservation, File), Error> {
    let folder = dest.folder().to_owned();
    std::fs::create_dir_all(&folder).map_err(|_| Error::DestinationUnavailable(folder.clone()))?;
    if let Destination::File(p) | Destination::Free(p) = dest
        && !naming::path_fits(p)
    {
        return Err(Error::PathTooLong(p.clone()));
    }
    if let Some(size) = size {
        if let Some(volume) = disk::probe(folder).await {
            disk::check(&volume, size)?;
        }
    }
    let (dest, reservation, file) = match dest {
        Destination::File(p) => {
            let r = naming::reserve(p).ok_or_else(|| Error::InUse(p.clone()))?;
            let file = std::fs::OpenOptions::new()
                .read(true)
                .write(true)
                .create(true)
                .truncate(true)
                .open(naming::part_path(p))?;
            (p.clone(), r, file)
        }
        Destination::Dir(dir) => {
            let name = name();
            let name =
                naming::fit_name(dir, &name).ok_or_else(|| Error::PathTooLong(dir.join(&name)))?;
            claim_free(dir, &name, false)?
        }
        Destination::Free(p) => {
            let dir = p.parent().unwrap_or(Path::new(""));
            let name = p.file_name().unwrap_or_default().to_string_lossy();
            claim_free(dir, &name, opts.replace_existing)?
        }
    };
    if let Some(hook) = &opts.on_file_created {
        (hook.0)(&naming::part_path(&dest));
    }
    if let Some(size) = size {
        if size >= sparse::MIN_SIZE {
            sparse::set(&file, true);
        }
        file.set_len(size)?;
    }
    Ok((dest, reservation, file))
}

fn claim_free(
    dir: &Path,
    name: &str,
    replace: bool,
) -> Result<(PathBuf, naming::Reservation, File), Error> {
    let mut attempt = 0;
    loop {
        let dest = if replace {
            naming::replacing_path(dir, name)
        } else {
            naming::unique_path(dir, name)
        };
        if let Some(r) = naming::reserve(&dest) {
            match std::fs::OpenOptions::new()
                .read(true)
                .write(true)
                .create_new(true)
                .open(naming::part_path(&dest))
            {
                Ok(file) => return Ok((dest, r, file)),
                Err(e) if e.kind() == io::ErrorKind::AlreadyExists && attempt < 100 => {}
                Err(e) => return Err(e.into()),
            }
        }
        attempt += 1;
    }
}

fn downloading(shared: &Shared, dest: &Path, size: Option<u64>, ranges: u8) {
    let mut v = shared.view.lock().unwrap();
    v.state = State::Downloading;
    v.file = Some(dest.to_owned());
    v.size = size;
    v.resumable = (ranges == RANGES_YES)
        .then_some(true)
        .or(size.is_none().then_some(false));
}

async fn run_fresh_ftp(
    req: Request,
    opts: Options,
    shared: Arc<Shared>,
    cancel: CancellationToken,
) -> Result<Outcome, Error> {
    shared.limiter.set(opts.speed_limit);
    let (shared, cancel) = (&shared, &cancel);
    let site = Arc::new(crate::ftp::Site::new(&req.url, &req.headers, &opts)?);
    shared.conn(0, |_| {});
    let ((facts, first), ttfb) = first_try(
        &opts,
        shared,
        cancel,
        &crate::hosts::server_of(&req.url),
        || site.start(),
    )
    .await?;
    let probe_answered = std::time::Instant::now();
    let preempt_after = (ttfb * PREEMPT_TTFB).max(PREEMPT_MIN);
    let size = facts.size;
    shared.event(format!(
        "Connected to {} ({}), size {}",
        req.url.host_str().unwrap_or("?"),
        match req.url.scheme() {
            "ftp" => "FTP",
            _ => "FTPS",
        },
        size.map_or("unknown".to_owned(), disk::human),
    ));
    let ranges = if facts.rest {
        RANGES_YES
    } else {
        RANGES_UNKNOWN
    };
    let validators = Validators {
        last_modified: facts.modified.map(httpdate::fmt_http_date),
        ..Validators::default()
    };
    let stamp = opts.server_time.then_some(facts.modified).flatten();
    let (dest, _reservation, file) =
        open_destination(&req.dest, size, &opts, || naming::file_name(None, &req.url)).await?;
    downloading(shared, &dest, size, ranges);
    let file = Arc::new(file);
    let first = Body::Ftp(first);
    let size = if let Some(size) = size {
        let mut planner = Planner::new(size, opts.min_split);
        planner.set_preempt_after(preempt_after);
        planner.set_sequential(shared.sequential.load(Ordering::Relaxed));
        *shared.planner.lock().unwrap() = Some(planner);
        let url = crate::ftp::without_password(&req.url);
        let mut saved = ResumeState::new(
            url.clone(),
            url.clone(),
            dest.clone(),
            size,
            validators.clone(),
        );
        saved.checksum = opts.checksum.clone();
        let ctx = Arc::new(Ctx {
            client: client(&opts, &req.url, &AsGet::default(), &Default::default())?,
            validators: Mutex::new(validators),
            target: Mutex::new(Target {
                url,
                headers: HeaderMap::new(),
                post: None,
                generation: 0,
                mirror: None,
            }),
            origin: None,
            refreshed: Default::default(),
            answered: Default::default(),
            asking: Default::default(),
            asked: Default::default(),
            size,
            file: file.clone(),
            opts: opts.clone(),
            shared: shared.clone(),
            cancel: cancel.child_token(),
            stop: cancel.clone(),
            ranges: AtomicU8::new(ranges),
            advertised: true,
            wait_for_ranges: false,
            range_answered: Default::default(),
            digest_learned: Default::default(),
            vetting: Default::default(),
            as_get: AsGet::default(),
            web_page_ok: true,
            never_page: false,
            ftp: Some(site.clone()),
            browser: None,
            answer_time_unknown: AtomicBool::new(false),
            probe_answered: Some(probe_answered),
        });
        match segmented(ctx, saved, Some(first)).await {
            Ok(()) => size,
            Err(Error::NoRanges) => {
                *shared.planner.lock().unwrap() = None;
                shared.view.lock().unwrap().resumable = Some(false);
                let t = cancellable(cancel, site.open_at(0, Some(size))).await?;
                single_stream(Body::Ftp(t), &file, shared, opts.global.as_deref(), cancel).await?
            }
            Err(e) => return Err(e),
        }
    } else {
        single_stream(first, &file, shared, opts.global.as_deref(), cancel).await?
    };
    verify_part(shared, &dest, opts.checksum.as_ref()).await?;
    let replace = replaces(&req.dest, &opts);
    finish(shared, file, &dest, size, stamp, replace, opts.keep_state)
}

async fn run_resume(
    saved: ResumeState,
    state_file: PathBuf,
    mut headers: HeaderMap,
    opts: Options,
    shared: Arc<Shared>,
    cancel: CancellationToken,
) -> Result<Outcome, Error> {
    let mut opts = opts.with_jar();
    if saved.asked_as_mdm
        && let Some(agent) = opts.agent_fallback.take()
    {
        opts.user_agent = agent;
    }
    if !saved.browser_like
        && (saved.asked_as_own || crate::agent::own_for(&saved.url))
        && let Some(own) = own_agent(&opts, &headers)
    {
        shared.event(
            "Going on under Mister Download Manager's own name, as the site's bot check asked",
        );
        opts = speaking_own(&opts, own);
    }
    if let (Some(v4), Some(host)) = (saved.ipv4, saved.final_url.host_str()) {
        opts.keep_family(host, v4);
        shared.event(format!(
            "Going on over {}: {host} refused the link over {}",
            family_name(v4),
            family_name(!v4)
        ));
    }
    shared.limiter.set(opts.speed_limit);
    let bad = |what: &str| Error::BadState(format!("{}: {what}", state_file.display()));
    if state_file != state_path(&saved.dest) {
        return Err(bad("does not belong to the file it names"));
    }
    let saved = match after_settling(&Destination::File(saved.dest.clone()), &cancel).await? {
        true => ResumeState::load(&state_file).map_err(Error::BadState)?,
        false => saved,
    };
    if state_file != state_path(&saved.dest) {
        return Err(bad("does not belong to the file it names"));
    }
    if opts.request_cap.is_none()
        && let Some(cap) = saved.request_cap.filter(|c| *c > 0)
    {
        opts.request_cap = Some(cap);
        shared.event(format!(
            "Going on in pieces of {}, as its server serves the file",
            disk::human(cap)
        ));
    }
    let _reservation =
        naming::reserve(&saved.dest).ok_or_else(|| Error::InUse(saved.dest.clone()))?;
    let part = naming::part_path(&saved.dest);
    if !part.exists() && std::fs::metadata(&saved.dest).is_ok_and(|m| m.len() == saved.size) {
        let _ = std::fs::remove_file(&state_file);
        shared.set_state(State::Completing);
        return Ok(Outcome {
            path: saved.dest.clone(),
            size: saved.size,
            checksum_warning: None,
            size_unchecked: false,
        });
    }
    let as_get = AsGet::default();
    let seen = shared.seen.get_or_init(Default::default).clone();
    let client = client(&opts, &saved.url, &as_get, &seen)?;
    let browser_like = saved.browser_like || opts.browser_first && opts.post.is_none();
    let browser = match browser_like && crate::browserlike::AVAILABLE {
        true => Some(Arc::new(crate::browserlike::Browser::new(
            &opts,
            &saved.final_url,
            &headers,
        )?)),
        false => None,
    };
    if browser.is_some() {
        shared.event(if saved.browser_like {
            "Going on the way a browser connects, as the site's bot check asked"
        } else {
            "Going on the way a browser connects, as its site rule says"
        });
    }
    let refreshed =
        if browser.is_none() && (saved.url != saved.final_url || opts.unlocker.is_some()) {
            let post = opts.post.as_ref();
            let agent = opts.site_agent();
            refresh_final_url(
                &client,
                &saved.url,
                &headers,
                post,
                agent,
                saved.size,
                &cancel,
                opts.unlocker.as_ref(),
                &shared,
                opts.cookie_jar.as_deref(),
            )
            .await
        } else {
            None
        };
    let (url, final_get, refreshed_headers) = match refreshed {
        Some((url, h)) => (url.clone(), as_get.contains(&url), Some(h)),
        None => (saved.final_url.clone(), saved.final_get, None),
    };
    let origin = origin_of(
        &saved.url,
        &headers,
        &url,
        browser.is_some(),
        &pages_of(&opts, &headers),
    );
    headers = refreshed_headers.unwrap_or_else(|| scoped_headers(&headers, &saved.url, &url));
    let post = post_for(&opts, final_get, &mut headers);
    let file = std::fs::OpenOptions::new()
        .read(true)
        .write(true)
        .open(&part)
        .map_err(|e| bad(&format!("part file: {e}")))?;
    if file.metadata()?.len() != saved.size {
        return Err(bad("part file has the wrong size"));
    }
    let ftp = if crate::ftp::is_ftp(&url) {
        let site = Arc::new(crate::ftp::Site::new(&url, &headers, &opts)?);
        match cancellable(&cancel, site.check()).await {
            Ok(facts) => {
                let modified = facts.modified.map(httpdate::fmt_http_date);
                let time_changed = !opts.ignore_mtime
                    && modified.is_some()
                    && saved.validators.last_modified.is_some()
                    && modified != saved.validators.last_modified;
                if time_changed || facts.size.is_some_and(|n| n != saved.size) {
                    return Err(Error::FileChanged);
                }
            }
            Err(e) if e.transient() => {}
            Err(e) => return Err(enrich_cert(e, &seen)),
        }
        Some(site)
    } else {
        None
    };
    shared.event(format!(
        "Resuming: {} of {} on disk, from {}",
        disk::human(saved.downloaded()),
        disk::human(saved.size),
        url.host_str().unwrap_or("?"),
    ));
    let mut planner = Planner::resume(saved.size, opts.min_split, &saved.segments)
        .map_err(|_| bad("segments do not cover the file"))?;
    planner.set_preempt_after(PREEMPT_MIN);
    planner.set_sequential(shared.sequential.load(Ordering::Relaxed));
    *shared.planner.lock().unwrap() = Some(planner);
    {
        let mut v = shared.view.lock().unwrap();
        v.state = State::Downloading;
        v.file = Some(saved.dest.clone());
        v.size = Some(saved.size);
        v.resumable = Some(true);
    }
    let file = Arc::new(file);
    let (dest, size) = (saved.dest.clone(), saved.size);
    let checksum = opts.checksum.clone().or_else(|| saved.checksum.clone());
    let replace = opts.replace_existing;
    let web_page_ok = expects_web_page(&dest, saved.content_type.as_deref());
    take_coding(&shared, &saved_coding(&saved), &dest);
    let never_page = never_a_page(
        saved.content_type.as_deref(),
        &dest.file_name().unwrap_or_default().to_string_lossy(),
    );
    let ctx = Arc::new(Ctx {
        client,
        validators: Mutex::new({
            let mut v = saved.validators.clone();
            if opts.ignore_mtime {
                v.last_modified = None;
            }
            v
        }),
        wait_for_ranges: (post.is_some() || browser.is_some()) && ftp.is_none(),
        target: Mutex::new(Target {
            url,
            headers,
            post,
            generation: 0,
            mirror: None,
        }),
        origin,
        refreshed: Default::default(),
        answered: Default::default(),
            asking: Default::default(),
            asked: Default::default(),
        size,
        file: file.clone(),
        opts,
        shared: shared.clone(),
        cancel: cancel.child_token(),
        stop: cancel.clone(),
        ranges: AtomicU8::new(RANGES_YES),
        advertised: true,
        range_answered: Default::default(),
        digest_learned: Default::default(),
        vetting: Default::default(),
        as_get,
        web_page_ok,
        never_page,
        ftp,
        browser,
        answer_time_unknown: AtomicBool::new(true),
        probe_answered: None,
    });
    let stamp = ctx
        .opts
        .server_time
        .then(|| ctx.validators.lock().unwrap().last_modified.clone())
        .flatten()
        .and_then(|lm| httpdate::parse_http_date(&lm).ok());
    let keep = ctx.opts.keep_state;
    segmented(ctx, saved, None).await?;
    verify_part(&shared, &dest, checksum.as_ref()).await?;
    let (file, size) = decode_part(&shared, file, &dest, size, checksum.as_ref()).await?;
    finish(&shared, file, &dest, size, stamp, replace, keep)
}

#[allow(clippy::too_many_arguments)]
async fn refresh_final_url(
    client: &Client,
    origin: &Url,
    headers: &HeaderMap,
    post: Option<&Bytes>,
    site_agent: bool,
    size: u64,
    cancel: &CancellationToken,
    unlocker: Option<&Arc<dyn crate::unlock::Unlocker>>,
    shared: &Shared,
    jar: Option<&crate::cookies::CookieJar>,
) -> Option<(Url, HeaderMap)> {
    let unlocked = match unlocker.filter(|_| post.is_none()) {
        Some(u) => unlock_noted(u, origin, Some(shared), cancel)
            .await
            .ok()
            .flatten(),
        None => None,
    };
    let (target, mut asked) = match &unlocked {
        Some(u) => (u.url.clone(), u.headers.clone()),
        None => (origin.clone(), headers.clone()),
    };
    asked.insert(header::RANGE, HeaderValue::from_static("bytes=0-0"));
    let (resp, mut headers, _) = get(client, target, asked, post, site_agent, false, jar, cancel)
        .await
        .ok()?;
    headers.remove(header::RANGE);
    if resp.status() != StatusCode::PARTIAL_CONTENT {
        return None;
    }
    let (_, _, total) = parse_content_range(resp.headers()).ok()?;
    let url = resp.url().clone();
    if total != Some(size) {
        return None;
    }
    let mut resp = resp;
    let mut read = 0;
    while read < PAGE_SNIFF_BYTES
        && let Ok(Some(chunk)) = cancellable(cancel, async { Ok(resp.chunk().await?) }).await
    {
        read += chunk.len();
    }
    Some((url, headers))
}

async fn verify_part(
    shared: &Shared,
    dest: &Path,
    hash: Option<&crate::verify::Hash>,
) -> Result<(), Error> {
    let after_decoding = hash.is_some_and(crate::verify::Hash::binding)
        && !shared.decode.lock().unwrap().is_empty()
        && !shared.kept.load(Ordering::Relaxed);
    if after_decoding {
        shared.every_byte_in();
        return Ok(());
    }
    check_part(shared, dest, hash).await
}

async fn check_part(
    shared: &Shared,
    dest: &Path,
    hash: Option<&crate::verify::Hash>,
) -> Result<(), Error> {
    static SLOTS: tokio::sync::Semaphore = tokio::sync::Semaphore::const_new(2);
    shared.every_byte_in();
    let Some(hash) = hash.cloned() else {
        return Ok(());
    };
    if shared.kept.load(Ordering::Relaxed) {
        shared.event("Not checked against its checksum: stopped and kept before its end");
        return Ok(());
    }
    shared.set_state(State::Verifying);
    let _slot = SLOTS.acquire().await.map_err(|_| Error::Cancelled)?;
    let part = naming::part_path(dest);
    let (algo, binding) = (hash.algo, hash.binding());
    let checked = shared.checked.clone();
    checked.store(0, Ordering::Relaxed);
    let ok =
        tokio::task::spawn_blocking(move || crate::verify::matches_counted(&part, &hash, &checked))
            .await
            .expect("verifier panicked")?;
    if ok {
        shared.event(format!("Checksum verified ({})", algo.name()));
        Ok(())
    } else if binding {
        Err(Error::ChecksumMismatch(algo.name()))
    } else {
        shared.event(format!(
            "Downloaded, but the server's {} checksum didn't match; the file may still be fine",
            algo.name()
        ));
        shared.view.lock().unwrap().checksum_warning = Some(algo);
        Ok(())
    }
}

fn take_coding(shared: &Shared, h: &HeaderMap, dest: &Path) {
    use crate::coding::Plan;
    let name = dest
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_default();
    let decode = match crate::coding::plan(h, &name) {
        Plan::Plain => Vec::new(),
        Plan::Decode(list) => {
            shared.event(format!(
                "The server sends the file compressed ({}): it is uncompressed once it has arrived",
                coding_names(&list)
            ));
            list
        }
        Plan::Compressed(c) => {
            shared.event(format!(
                "The server sends it as {}, and the file is itself compressed so: saved as it comes",
                c.name()
            ));
            Vec::new()
        }
        Plan::Unknown(sent) => {
            shared.event(format!(
                "The server sends it with a content coding Mister Download Manager doesn't know \
                 ({sent}): saved as it comes, which may not be the file itself"
            ));
            Vec::new()
        }
    };
    *shared.decode.lock().unwrap() = decode;
}

fn content_encoding(h: &HeaderMap) -> Option<String> {
    let all: Vec<String> = h
        .get_all(header::CONTENT_ENCODING)
        .iter()
        .map(|v| String::from_utf8_lossy(v.as_bytes()).trim().to_owned())
        .filter(|v| !v.is_empty())
        .collect();
    (!all.is_empty()).then(|| all.join(", "))
}

fn saved_coding(saved: &ResumeState) -> HeaderMap {
    let mut h = HeaderMap::new();
    let mut put = |name: header::HeaderName, v: Option<&str>| {
        if let Some(v) = v.and_then(|v| header_value(v).ok()) {
            h.insert(name, v);
        }
    };
    put(header::CONTENT_ENCODING, saved.content_encoding.as_deref());
    put(header::CONTENT_TYPE, saved.content_type.as_deref());
    h
}

fn coding_names(list: &[crate::coding::Coding]) -> String {
    list.iter().map(|c| c.name()).collect::<Vec<_>>().join(", ")
}

async fn decode_part(
    shared: &Shared,
    file: Arc<File>,
    dest: &Path,
    size: u64,
    hash: Option<&crate::verify::Hash>,
) -> Result<(Arc<File>, u64), Error> {
    let codings = shared.decode.lock().unwrap().clone();
    if codings.is_empty() {
        return Ok((file, size));
    }
    if shared.kept.load(Ordering::Relaxed) {
        shared.event("Not uncompressed: stopped and kept before its end");
        return Ok((file, size));
    }
    shared.set_state(State::Completing);
    let file = Arc::try_unwrap(file).map_err(|_| io::Error::other("part file still in use"))?;
    file.set_len(size)?;
    file.sync_all()?;
    drop(file);
    let part = naming::part_path(dest);
    let temp = {
        let mut t = part.clone().into_os_string();
        t.push(".decoding");
        PathBuf::from(t)
    };
    let read = shared.checked.clone();
    read.store(0, Ordering::Relaxed);
    let job = (part.clone(), temp.clone(), codings.clone());
    let decoded = tokio::task::spawn_blocking(move || {
        crate::coding::decode_file(&job.0, &job.1, &job.2, &read)
    })
    .await
    .expect("decoder panicked");
    let decoded = match decoded {
        Ok(d) => d,
        Err(e) => {
            let _ = std::fs::remove_file(&temp);
            return Err(match e {
                crate::coding::DecodeError::Io(e) => e.into(),
                crate::coding::DecodeError::Data(coding, detail) => {
                    Error::Undecodable { coding, detail }
                }
            });
        }
    };
    let renamed = craft_atomic::retry_rename(craft_atomic::RenameRetry::platform(), || {
        std::fs::rename(&temp, &part)
    });
    if let Err(e) = renamed {
        let _ = std::fs::remove_file(&temp);
        return Err(e.into());
    }
    let file = std::fs::OpenOptions::new()
        .read(true)
        .write(true)
        .open(&part)?;
    shared.event(format!(
        "Uncompressed ({}): {} from the {} that arrived",
        coding_names(&codings),
        disk::human(decoded.size),
        disk::human(size)
    ));
    if decoded.trailing > 0 {
        shared.event(format!(
            "Left out {} after the end of the compressed data",
            disk::human(decoded.trailing)
        ));
    }
    *shared.planner.lock().unwrap() = None;
    {
        let mut v = shared.view.lock().unwrap();
        v.size = Some(decoded.size);
        v.downloaded = decoded.size;
        v.segments.clear();
    }
    if let Some(hash) = hash.filter(|h| h.binding()) {
        check_part(shared, dest, Some(hash)).await?;
    }
    Ok((Arc::new(file), decoded.size))
}

fn finish(
    shared: &Shared,
    file: Arc<File>,
    dest: &Path,
    size: u64,
    stamp: Option<std::time::SystemTime>,
    replace: bool,
    keep: bool,
) -> Result<Outcome, Error> {
    shared.every_byte_in();
    shared.set_state(State::Completing);
    let file = Arc::try_unwrap(file).map_err(|_| io::Error::other("part file still in use"))?;
    file.set_len(size)?;
    if size >= sparse::MIN_SIZE {
        sparse::set(&file, false);
    }
    file.sync_all()?;
    if let Some(t) = stamp {
        let times = std::fs::FileTimes::new().set_modified(t).set_accessed(t);
        #[cfg(windows)]
        let times = {
            use std::os::windows::fs::FileTimesExt;
            times.set_created(t)
        };
        let _ = file.set_times(times);
    }
    drop(file);
    let part = naming::part_path(dest);
    let original = dest;
    let numbered = || {
        let dir = original.parent().unwrap_or(Path::new("."));
        let name = original
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("download");
        naming::unique_path(dir, name)
    };
    let rename = |to: &Path| -> io::Result<PathBuf> {
        match finish_part(&part, to)? {
            Finished::Renamed => Ok(to.to_owned()),
            Finished::Copied(at, part_left) => {
                shared.event(format!(
                    "The system refused to rename the finished part file (it belongs to an \
                     earlier install of MDM): copied to {}{}",
                    at.display(),
                    if part_left {
                        "; the part file is left, as it may not be deleted"
                    } else {
                        ""
                    }
                ));
                Ok(at)
            }
        }
    };
    let dest = match final_place(dest, replace) {
        Final::Free => rename(dest)?,
        Final::Replace => match rename(dest) {
            Ok(at) if at == dest => {
                shared.event(format!("Replaced the file that was at {}", dest.display()));
                at
            }
            Ok(at) => at,
            Err(e) => {
                let other = numbered();
                shared.event(format!(
                    "Could not replace {} ({e}): saved as {}",
                    dest.display(),
                    other.display()
                ));
                rename(&other)?
            }
        },
        Final::Numbered => rename(&numbered())?,
    };
    let state = state_path(original);
    if keep
        && shared.decode.lock().unwrap().is_empty()
        && shared.view.lock().unwrap().resumable != Some(false)
        && let Ok(mut s) = ResumeState::load(&state)
        && s.size == size
        && s.downloaded() == size
    {
        s.dest = dest.clone();
        shared.view.lock().unwrap().kept = Some(Arc::new(s));
    }
    let _ = std::fs::remove_file(state);
    let checksum_warning = shared.view.lock().unwrap().checksum_warning;
    Ok(Outcome {
        path: dest,
        size,
        checksum_warning,
        size_unchecked: false,
    })
}

#[derive(Debug, PartialEq, Eq)]
enum Finished {
    Renamed,
    Copied(PathBuf, bool),
}

fn finish_part(part: &Path, to: &Path) -> io::Result<Finished> {
    finish_part_with(part, to, owner_refused, |part, to| {
        craft_atomic::retry_rename(craft_atomic::RenameRetry::platform(), || {
            std::fs::rename(part, to)
        })
    })
}

fn owner_refused(e: &io::Error) -> bool {
    #[cfg(target_os = "android")]
    {
        e.raw_os_error() == Some(1)
    }
    #[cfg(not(target_os = "android"))]
    {
        let _ = e;
        false
    }
}

fn finish_part_with(
    part: &Path,
    to: &Path,
    refused: impl Fn(&io::Error) -> bool,
    rename: impl Fn(&Path, &Path) -> io::Result<()>,
) -> io::Result<Finished> {
    match rename(part, to) {
        Ok(()) => Ok(Finished::Renamed),
        Err(e) if refused(&e) => match copy_to_own(part, to) {
            Ok(at) => {
                let part_left = std::fs::remove_file(part).is_err();
                Ok(Finished::Copied(at, part_left))
            }
            Err(_) => Err(e),
        },
        Err(e) => finish_held(part, to, e).map(|()| Finished::Renamed),
    }
}

fn copy_to_own(part: &Path, to: &Path) -> io::Result<PathBuf> {
    let dir = to.parent().unwrap_or(Path::new("."));
    let name = to
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("download");
    let (stem, ext) = match name.rfind('.') {
        Some(i) if i > 0 => (&name[..i], &name[i..]),
        _ => (name, ""),
    };
    let free = |p: &Path| !p.exists() && !naming::part_path(p).exists() && !state_path(p).exists();
    let candidates = std::iter::once(to.to_owned()).chain(
        (1u32..=999)
            .map(|n| dir.join(format!("{stem} ({n}){ext}")))
            .filter(|p| free(p)),
    );
    let mut src = File::open(part)?;
    let modified = src.metadata().and_then(|m| m.modified()).ok();
    let mut last = None;
    for at in candidates {
        let mut out = match std::fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&at)
        {
            Ok(f) => f,
            Err(e)
                if matches!(
                    e.kind(),
                    io::ErrorKind::AlreadyExists | io::ErrorKind::PermissionDenied
                ) =>
            {
                last = Some(e);
                continue;
            }
            Err(e) => return Err(e),
        };
        let copied = io::copy(&mut src, &mut out).and_then(|_| {
            if let Some(t) = modified {
                let _ = out.set_times(std::fs::FileTimes::new().set_modified(t));
            }
            out.sync_all()
        });
        return match copied {
            Ok(()) => Ok(at),
            Err(e) => {
                drop(out);
                let _ = std::fs::remove_file(&at);
                Err(e)
            }
        };
    }
    Err(last.unwrap_or_else(|| io::Error::other("no free name to copy the finished file to")))
}

fn finish_held(part: &Path, to: &Path, e: io::Error) -> io::Result<()> {
    if !(cfg!(windows) && e.raw_os_error() == Some(32) && !to.exists()) {
        return Err(e);
    }
    if std::fs::hard_link(part, to).is_err()
        && let Err(c) = std::fs::copy(part, to)
    {
        let _ = std::fs::remove_file(to);
        return Err(c);
    }
    let _ = std::fs::remove_file(part);
    Ok(())
}

fn replaces(dest: &Destination, opts: &Options) -> bool {
    opts.replace_existing && !matches!(dest, Destination::Dir(_))
}

#[derive(Debug, PartialEq, Eq)]
enum Final {
    Free,
    Replace,
    Numbered,
}

fn final_place(dest: &Path, replace: bool) -> Final {
    if !dest.exists() {
        Final::Free
    } else if replace && !dest.is_dir() {
        Final::Replace
    } else {
        Final::Numbered
    }
}

async fn segmented(
    ctx: Arc<Ctx>,
    mut saved: ResumeState,
    first: Option<Body>,
) -> Result<(), Error> {
    let path = state_path(&saved.dest);
    let dest = saved.dest.clone();
    let mut synced = Synced {
        at: std::time::Instant::now(),
        bytes: saved.downloaded(),
        took: Duration::ZERO,
        covered: 0,
    };
    let interval = ctx.opts.save_interval;
    ctx.shared
        .ceiling
        .store(hold_ceiling(crate::ram::available()), Ordering::Relaxed);
    let mut told = false;
    let result = {
        let stop = CancellationToken::new();
        let saver = async {
            if let Err(e) = save_state(&ctx, &mut saved, &path, &mut synced, true).await {
                return Some(e);
            }
            loop {
                tokio::select! {
                    () = tokio::time::sleep(interval) => {}
                    () = stop.cancelled() => return None,
                }
                if let Err(e) = save_state(&ctx, &mut saved, &path, &mut synced, false).await {
                    return Some(e);
                }
            }
        };
        let supervisor = supervise(ctx.clone(), first);
        tokio::pin!(saver, supervisor);
        loop {
            tokio::select! {
                r = &mut supervisor => {
                    stop.cancel();
                    let _ = saver.as_mut().await;
                    break r;
                }
                e = &mut saver => {
                    ctx.cancel.cancel();
                    let _ = supervisor.as_mut().await;
                    break Err(e.expect("the saver only stops when told to"));
                }
                () = ctx.stop.cancelled(), if !told => {
                    told = true;
                    ctx.shared.stopping(&dest);
                }
            }
        }
    };
    match &result {
        Err(Error::NoRanges) => {
            let _ = std::fs::remove_file(&path);
        }
        Ok(()) | Err(_) => save_state(&ctx, &mut saved, &path, &mut synced, true).await?,
    }
    if told && result.is_ok() {
        return Err(Error::Cancelled);
    }
    result
}

const SYNC_BYTES_MAX: u64 = 64 << 20;
const SYNC_BYTES_MIN: u64 = 1 << 20;
const SYNC_EVERY: Duration = Duration::from_secs(30);
const FIRST_SYNC_RATE: u64 = 150 << 20;

fn sync_bytes(size: u64) -> u64 {
    (size / 16).clamp(SYNC_BYTES_MIN, SYNC_BYTES_MAX)
}

struct Synced {
    at: std::time::Instant,
    bytes: u64,
    took: Duration,
    covered: u64,
}

impl Synced {
    fn due(&self, bytes: u64, size: u64, elapsed: Duration, room: u64) -> bool {
        let new = bytes.saturating_sub(self.bytes);
        (new >= sync_bytes(size) || elapsed >= SYNC_EVERY) && self.fits(new, elapsed, room)
    }

    fn fits(&self, new: u64, elapsed: Duration, room: u64) -> bool {
        let lasts = room as f64 * elapsed.as_secs_f64() / new.max(1) as f64;
        room > 0 && self.expected(new).as_secs_f64() <= lasts * 0.75
    }

    fn expected(&self, new: u64) -> Duration {
        if self.took.is_zero() || self.covered == 0 {
            return self.took + Duration::from_secs_f64(new as f64 / FIRST_SYNC_RATE as f64);
        }
        self.took.mul_f64(new as f64 / self.covered as f64)
    }
}

async fn save_state(
    ctx: &Ctx,
    saved: &mut ResumeState,
    path: &Path,
    synced: &mut Synced,
    force: bool,
) -> Result<(), Error> {
    let segments = ctx.shared.with_planner(|p| p.save());
    let validators = ctx.validators.lock().unwrap().clone();
    let target = ctx.target();
    let (final_url, final_get) = (target.url, ctx.opts.post.is_some() && target.post.is_none());
    let meta_changed = validators != saved.validators
        || final_url != saved.final_url
        || final_get != saved.final_get;
    let bytes: u64 = segments.iter().map(|s| s.cursor - s.start).sum();
    let ceiling = hold_ceiling(crate::ram::available());
    ctx.shared.ceiling.store(ceiling, Ordering::Relaxed);
    let room = flush_room(ctx, ceiling);
    let due = force || synced.due(bytes, ctx.size, synced.at.elapsed(), room);
    let file = ctx.file.clone();
    let path = path.to_owned();
    let slow = ctx.opts.slow_disk.clone();
    if !due {
        if meta_changed {
            saved.validators = validators;
            saved.final_url = final_url;
            saved.final_get = final_get;
            let s = saved.clone();
            tokio::task::spawn_blocking(move || match slow {
                Some(disk) => disk.sync(|| s.write(&path)),
                None => s.write(&path),
            })
            .await
            .expect("state writer panicked")?;
        }
        return Ok(());
    }
    if segments == saved.segments && !meta_changed && path.exists() {
        *synced = Synced {
            at: std::time::Instant::now(),
            bytes,
            took: Duration::ZERO,
            covered: 0,
        };
        return Ok(());
    }
    let mut s = saved.clone();
    s.validators = validators;
    s.final_url = final_url;
    s.final_get = final_get;
    if bytes <= saved.downloaded() {
        let began = std::time::Instant::now();
        s.segments = segments;
        let (done, real) = tokio::task::spawn_blocking(move || {
            let write = || s.write(&path).map(|()| s);
            match slow {
                Some(disk) => disk.sync(|| on_real_disk(write)),
                None => (write(), Duration::ZERO),
            }
        })
        .await
        .expect("state writer panicked");
        *saved = done?;
        if synced.covered == 0 {
            synced.took = synced.took.max(began.elapsed().saturating_sub(real));
        }
        return Ok(());
    }
    let began = std::time::Instant::now();
    let _flushing = Flushing::start(&ctx.shared.flushing);
    let (done, real) = tokio::task::spawn_blocking(move || {
        let save = || s.save(&path, segments, &file).map(|()| s);
        match slow {
            Some(disk) => disk.flush(!force, || on_real_disk(save)),
            None => (save(), Duration::ZERO),
        }
    })
    .await
    .expect("state writer panicked");
    *saved = done?;
    *synced = Synced {
        at: std::time::Instant::now(),
        bytes,
        took: forced_gap(force, began.elapsed().saturating_sub(real)),
        covered: bytes.saturating_sub(synced.bytes),
    };
    Ok(())
}

fn flush_room(ctx: &Ctx, ceiling: u64) -> u64 {
    let lately = ctx.opts.save_interval.max(LINK_WINDOW);
    let paced = ctx
        .shared
        .disk_held
        .lock()
        .unwrap()
        .is_some_and(|t| t.elapsed() < lately);
    if paced {
        return 0;
    }
    ceiling.saturating_sub(ctx.shared.held.load(Ordering::Relaxed))
}

struct Flushing<'a>(&'a std::sync::atomic::AtomicBool);

impl<'a> Flushing<'a> {
    fn start(flag: &'a std::sync::atomic::AtomicBool) -> Self {
        flag.store(true, Ordering::Relaxed);
        Flushing(flag)
    }
}

impl Drop for Flushing<'_> {
    fn drop(&mut self) {
        self.0.store(false, Ordering::Relaxed);
    }
}

fn forced_gap(force: bool, took: Duration) -> Duration {
    if force { Duration::ZERO } else { took }
}

fn on_real_disk<T>(op: impl FnOnce() -> T) -> (T, Duration) {
    let began = std::time::Instant::now();
    let done = op();
    (done, began.elapsed())
}

fn link_refused(e: &Error) -> bool {
    matches!(e, Error::Status(_) | Error::Throttled(..))
        || matches!(e, Error::GotWebPage | Error::NotTheFile { .. })
        || matches!(e, Error::BotCheck)
}

tokio::task_local! {
    static FORBIDDEN_BY: std::cell::Cell<Option<Refuser>>;
}

type Refuser = (String, std::net::IpAddr);

fn family_name(v4: bool) -> &'static str {
    if v4 { "IPv4" } else { "IPv6" }
}

#[derive(Clone, Debug)]
struct FamilySwitch {
    host: String,
    v4: bool,
}

impl FamilySwitch {
    fn begin(
        opts: &Options,
        by: Option<Refuser>,
    ) -> Result<(FamilySwitch, Options), Option<String>> {
        let Some((host, by)) = by else {
            return Err(None);
        };
        if opts.family_of(&host).is_some() {
            return Err(None);
        }
        let v4 = !by.is_ipv4();
        match dns::other_family(&host, by, &opts.route) {
            dns::OtherFamily::Has => {
                let switch = FamilySwitch { host, v4 };
                let mut kept = opts.clone();
                switch.keep(&mut kept);
                Ok((switch, kept))
            }
            dns::OtherFamily::Unreachable(adapter) => Err(Some(format!(
                "{host} refused over {}; its {} addresses can't be reached through {adapter}",
                family_name(!v4),
                family_name(v4),
            ))),
            dns::OtherFamily::No => Err(None),
        }
    }

    fn keep(&self, opts: &mut Options) {
        opts.keep_family(&self.host, self.v4);
    }

    fn said(&self) -> String {
        format!(
            "{} refused over {}, downloading over {}",
            self.host,
            family_name(!self.v4),
            family_name(self.v4)
        )
    }
}

impl Options {
    fn keep_family(&mut self, host: &str, v4: bool) {
        self.family.retain(|(h, _)| !h.eq_ignore_ascii_case(host));
        self.family.push((host.to_ascii_lowercase(), v4));
    }

    fn family_of(&self, host: &str) -> Option<bool> {
        let kept = self
            .family
            .iter()
            .find(|(h, _)| h.eq_ignore_ascii_case(host));
        kept.map(|(_, v4)| *v4)
    }
}

async fn noting_refuser<T>(asking: impl Future<Output = T>) -> (T, Option<Refuser>) {
    FORBIDDEN_BY
        .scope(Default::default(), async {
            let got = asking.await;
            (got, FORBIDDEN_BY.with(|c| c.take()))
        })
        .await
}

enum OtherFamilyAsk {
    Answered(Box<(Client, (Response, HeaderMap, Duration), FamilySwitch)>),
    No(Option<String>),
}

#[allow(clippy::too_many_arguments)]
async fn get_over_other_family(
    opts: &Options,
    url: &Url,
    headers: &HeaderMap,
    as_get: &AsGet,
    seen: &Arc<crate::server::ServerSeen>,
    expects: bool,
    by: Option<Refuser>,
    cancel: &CancellationToken,
) -> Result<OtherFamilyAsk, Error> {
    let (switch, kept) = match FamilySwitch::begin(opts, by) {
        Ok(begun) => begun,
        Err(said) => return Ok(OtherFamilyAsk::No(said)),
    };
    let again = match client(&kept, url, as_get, seen) {
        Ok(client) => {
            let (url, headers) = (url.clone(), headers.clone());
            let (post, agent) = (kept.post.as_ref(), kept.site_agent());
            cancellable(
                cancel,
                get(
                    &client,
                    url,
                    headers,
                    post,
                    agent,
                    expects,
                    kept.cookie_jar.as_deref(),
                    cancel,
                ),
            )
            .await
            .map(|answer| (client, answer))
        }
        Err(e) => Err(e),
    };
    match again {
        Ok((client, answer)) => Ok(OtherFamilyAsk::Answered(Box::new((client, answer, switch)))),
        Err(e @ (Error::Cancelled | Error::Adapter(_))) => Err(e),
        Err(_) => Ok(OtherFamilyAsk::No(None)),
    }
}

struct Look<'a> {
    url: &'a Url,
    headers: &'a HeaderMap,
    as_get: &'a AsGet,
    seen: &'a Arc<crate::server::ServerSeen>,
    expects: bool,
}

impl Look<'_> {
    async fn over_other_family(
        &self,
        opts: &Options,
        client: Client,
        asked: Result<(Response, HeaderMap, Duration), Error>,
        by: Option<Refuser>,
        family: &mut Option<FamilySwitch>,
    ) -> Result<(Client, Result<(Response, HeaderMap, Duration), Error>), Error> {
        let Err(e) = asked else {
            return Ok((client, asked));
        };
        if !family_refused(&e) {
            return Ok((client, Err(e)));
        }
        let cancel = CancellationToken::new();
        let (url, headers, expects) = (self.url, self.headers, self.expects);
        match get_over_other_family(
            opts,
            url,
            headers,
            self.as_get,
            self.seen,
            expects,
            by,
            &cancel,
        )
        .await?
        {
            OtherFamilyAsk::Answered(answered) => {
                let (client, answer, switch) = *answered;
                *family = Some(switch);
                Ok((client, Ok(answer)))
            }
            OtherFamilyAsk::No(_) => Ok((client, Err(e))),
        }
    }
}

struct FirstAsk<'a> {
    as_get: &'a AsGet,
    seen: &'a Arc<crate::server::ServerSeen>,
    expects: bool,
    shared: &'a Shared,
    cancel: &'a CancellationToken,
}

type FirstAnswer = (
    Client,
    Result<((Response, HeaderMap), Duration), Error>,
    bool,
);

impl FirstAsk<'_> {
    async fn at(
        &self,
        opts: &mut Options,
        url: &Url,
        headers: &HeaderMap,
    ) -> Result<FirstAnswer, Error> {
        let (shared, cancel, expects) = (self.shared, self.cancel, self.expects);
        let client0 = client(opts, url, self.as_get, self.seen)?;
        let (first, by) = noting_refuser(first_get(
            &client0, url, headers, opts, expects, shared, cancel,
        ))
        .await;
        let (client0, first) = self
            .over_other_family(opts, url, headers, client0, first, by)
            .await?;
        match first {
            Err(e) if agent_refused(&e) && opts.agent_fallback.is_some() => {
                opts.user_agent = opts.agent_fallback.take().unwrap_or_default();
                shared.event(
                    "The server refused the browser's User-Agent; asking as Mister Download Manager",
                );
                let client1 = client(opts, url, self.as_get, self.seen)?;
                let (first, by) = noting_refuser(first_get(
                    &client1, url, headers, opts, expects, shared, cancel,
                ))
                .await;
                let (client1, first) = self
                    .over_other_family(opts, url, headers, client1, first, by)
                    .await?;
                Ok((client1, first, true))
            }
            first => Ok((client0, first, false)),
        }
    }

    async fn over_other_family(
        &self,
        opts: &mut Options,
        url: &Url,
        headers: &HeaderMap,
        client: Client,
        first: Result<((Response, HeaderMap), Duration), Error>,
        by: Option<Refuser>,
    ) -> Result<(Client, Result<((Response, HeaderMap), Duration), Error>), Error> {
        let Err(e) = first else {
            return Ok((client, first));
        };
        if !family_refused(&e) {
            return Ok((client, Err(e)));
        }
        let (as_get, seen, expects) = (self.as_get, self.seen, self.expects);
        match get_over_other_family(opts, url, headers, as_get, seen, expects, by, self.cancel)
            .await?
        {
            OtherFamilyAsk::Answered(answered) => {
                let (client, (resp, headers, took), switch) = *answered;
                switch.keep(opts);
                self.shared.event(switch.said());
                let sized = answer_size(resp.status(), resp.headers(), resp.content_length());
                let checked = sized.map_or(Ok(()), |s| not_the_file(opts.expected_size, s));
                Ok((client, checked.map(|()| ((resp, headers), took))))
            }
            OtherFamilyAsk::No(said) => {
                if let Some(said) = said {
                    self.shared.event(said);
                }
                Ok((client, Err(e)))
            }
        }
    }

    async fn as_own(
        &self,
        opts: &Options,
        own: String,
        url: &Url,
        headers: &HeaderMap,
        refused: Error,
    ) -> Result<(Options, Client, ((Response, HeaderMap), Duration)), Error> {
        let (shared, cancel) = (self.shared, self.cancel);
        let host = url.host_str().unwrap_or("?");
        shared.event(format!(
            "{host}: refused the way a browser connects too; asking once more as Mister \
             Download Manager itself ({own})"
        ));
        let opts = speaking_own(opts, own);
        let client = client(&opts, url, self.as_get, self.seen)?;
        match first_get(&client, url, headers, &opts, self.expects, shared, cancel).await {
            Ok(answer) => {
                crate::agent::remember_own(url);
                shared.event(format!(
                    "{host}: let Mister Download Manager through under its own name; \
                     downloading so (remembered for this session)"
                ));
                Ok((opts, client, answer))
            }
            Err(e @ (Error::Cancelled | Error::Adapter(_))) => Err(e),
            Err(e) => {
                shared.event(format!("{host}, asked as Mister Download Manager: {e}"));
                Err(refused)
            }
        }
    }
}

fn family_refused(e: &Error) -> bool {
    matches!(e, Error::Status(s) if matches!(s.as_u16(), 401 | 403))
}

fn agent_refused(e: &Error) -> bool {
    matches!(e, Error::Status(s) if s.as_u16() == 403)
}

fn refused_as_a_program(e: &Error) -> bool {
    matches!(e, Error::BotCheck) || matches!(e, Error::Status(s) if s.as_u16() == 412)
}

pub const PIECE_CAP: u64 = 10 << 20;

fn in_pieces_may_help(e: &Error, opts: &Options, asked: &HeaderMap, unlocked: bool) -> bool {
    unlocked
        && (matches!(e, Error::BotCheck)
            || matches!(e, Error::Status(s) if *s == StatusCode::FORBIDDEN))
        && opts.cap().is_none()
        && opts.post.is_none()
        && !asked.contains_key(header::RANGE)
}

fn own_agent(opts: &Options, headers: &HeaderMap) -> Option<String> {
    opts.own_agent
        .clone()
        .filter(|own| *own != opts.user_agent && !headers.contains_key(header::USER_AGENT))
}

fn speaking_own(opts: &Options, own: String) -> Options {
    let mut opts = opts.clone();
    opts.speak_as(own);
    opts.agent_fallback = None;
    opts
}

async fn browser_first(
    opts: &Options,
    url: &Url,
    headers: &HeaderMap,
    refused: Error,
    expects: bool,
    shared: &Shared,
    cancel: &CancellationToken,
) -> Result<
    (
        Arc<crate::browserlike::Browser>,
        Head,
        Body,
        HeaderMap,
        Duration,
        Option<FamilySwitch>,
    ),
    Error,
> {
    if !crate::browserlike::AVAILABLE {
        return Err(refused);
    }
    let host = url.host_str().unwrap_or("?");
    shared.event(format!(
        "{host}: {refused}; asking once more the way a browser connects"
    ));
    let (b, asked, switch) = match browser_ask(opts, url, headers, expects, cancel).await {
        Ok(got) => got,
        Err(e @ (Error::Cancelled | Error::Adapter(_))) => return Err(e),
        Err(e) => {
            shared.event(format!("{host}, asked the way a browser connects: {e}"));
            return Err(refused);
        }
    };
    let (head, body, headers, took) = asked;
    if let Some(switch) = &switch {
        shared.event(switch.said());
    }
    shared.event(format!(
        "{host}: the browser-like connection got through; downloading on it"
    ));
    Ok((b, head, body, headers, took, switch))
}

type BrowserAnswer = (
    Arc<crate::browserlike::Browser>,
    (Head, Body, HeaderMap, Duration),
    Option<FamilySwitch>,
);

async fn browser_at_once(
    opts: &Options,
    url: &Url,
    headers: &HeaderMap,
    expects: bool,
    event: impl Fn(String),
    cancel: &CancellationToken,
) -> Result<Option<BrowserAnswer>, Error> {
    if !opts.browser_first || !crate::browserlike::AVAILABLE || opts.post.is_some() {
        return Ok(None);
    }
    let host = url.host_str().unwrap_or("?");
    match browser_ask(opts, url, headers, expects, cancel).await {
        Ok(got) => {
            event(format!(
                "{host}: asked the way a browser connects from the start, as its site rule says"
            ));
            if let Some(switch) = &got.2 {
                event(switch.said());
            }
            Ok(Some(got))
        }
        Err(e @ (Error::Cancelled | Error::Adapter(_))) => Err(e),
        Err(e) => {
            event(format!(
                "{host}, asked the way a browser connects as its site rule says: {e}; asking on                  Mister Download Manager's own connection"
            ));
            Ok(None)
        }
    }
}

async fn browser_ask(
    opts: &Options,
    url: &Url,
    headers: &HeaderMap,
    expects: bool,
    cancel: &CancellationToken,
) -> Result<
    (
        Arc<crate::browserlike::Browser>,
        (Head, Body, HeaderMap, Duration),
        Option<FamilySwitch>,
    ),
    Error,
> {
    let b = Arc::new(crate::browserlike::Browser::new(opts, url, headers)?);
    let asked = std::time::Instant::now();
    let (head, body, with) = b.get(url.clone(), headers.clone(), false, cancel).await?;
    let took = asked.elapsed();
    let by = (head.status == StatusCode::FORBIDDEN && !is_bot_check(head.status, &head.headers))
        .then(|| Some((head.url.host_str()?.to_owned(), head.from?.ip())))
        .flatten();
    if let Ok((switch, kept)) = FamilySwitch::begin(opts, by) {
        drop(body);
        let b = Arc::new(crate::browserlike::Browser::new(&kept, url, headers)?);
        let asked = std::time::Instant::now();
        let again = match b.get(url.clone(), headers.clone(), false, cancel).await {
            Ok((head, body, with)) => crate::browserlike::check_first(&head, expects)
                .map(|()| (head, body, with, asked.elapsed())),
            Err(e) => Err(e),
        };
        return match again {
            Ok(answer) => Ok((b, answer, Some(switch))),
            Err(e @ (Error::Cancelled | Error::Adapter(_))) => Err(e),
            Err(_) => Err(Error::Status(head.status)),
        };
    }
    crate::browserlike::check_first(&head, expects)?;
    Ok((b, (head, body, with, took), None))
}

#[allow(clippy::too_many_arguments)]
async fn get(
    client: &Client,
    url: Url,
    headers: HeaderMap,
    post: Option<&Bytes>,
    site_agent: bool,
    expects: bool,
    jar: Option<&crate::cookies::CookieJar>,
    cancel: &CancellationToken,
) -> Result<(Response, HeaderMap, Duration), Error> {
    let (mut url, mut headers) = (url, headers);
    let with_login = headers.contains_key(header::AUTHORIZATION)
        || !url.username().is_empty()
        || url.password().is_some();
    if post.is_none() {
        if let Some(r) = sites::not_a_file(&url) {
            return Err(Error::Refused(r));
        }
        if let Some(next) = sites::rewrite(&url) {
            headers = scoped_headers(&headers, &url, &next);
            url = next;
        }
        if let Some(transfer) = sites::wetransfer::transfer(&url) {
            let next =
                wetransfer_file(client, &url, &transfer, &headers, site_agent, jar, cancel).await?;
            headers = scoped_headers(&headers, &url, &next);
            url = next;
        }
    }
    let mut hops = 0;
    let mut held: Option<(Refusal, Url)> = None;
    let mut looked = false;
    let mut party_hops = 0;
    let mut form: Option<Bytes> = None;
    let mut posts = 0;
    loop {
        let req = match form.take() {
            Some(body) => {
                let mut with_type = headers.clone();
                with_type.insert(
                    header::CONTENT_TYPE,
                    HeaderValue::from_static("application/x-www-form-urlencoded"),
                );
                build(
                    client,
                    url.clone(),
                    Some(&body),
                    &with_type,
                    site_agent,
                    jar,
                )
            }
            None => build(client, url.clone(), post, &headers, site_agent, jar),
        };
        let asked = std::time::Instant::now();
        let resp = cancellable(cancel, async { Ok(req.send().await?) }).await?;
        let took = asked.elapsed();
        let from = resp.url().clone();
        if post.is_none()
            && resp.status().is_redirection()
            && party_hops < MAX_REDIRECTS
            && let Some(next) = header_str(resp.headers(), header::LOCATION)
                .and_then(|l| from.join(l).ok())
                .filter(|next| sites::same_party(&from, next))
        {
            headers = scoped_headers(&scoped_headers(&headers, &url, &from), &from, &next);
            if !(from.scheme() == "https" && next.scheme() != "https") {
                add_cookies(&mut headers, &set_cookies(resp.headers()));
            }
            url = next;
            party_hops += 1;
            continue;
        }
        if let Some((refusal, refused_at)) = held.take() {
            let other_way = resp.status() == StatusCode::OK
                && is_web_page(resp.headers())
                && sites::rewrite(&from).is_some_and(|n| n != refused_at);
            if !other_way {
                return Err(Error::Refused(refusal));
            }
        }
        if let Some(r) = sites::refused(&url, &from, resp.status().as_u16()) {
            return Err(Error::Refused(r));
        }
        match resp.status() {
            StatusCode::OK | StatusCode::PARTIAL_CONTENT => {}
            s if s == StatusCode::TOO_MANY_REQUESTS || s == StatusCode::SERVICE_UNAVAILABLE => {
                return Err(Error::Throttled(s, retry_after(resp.headers())));
            }
            s if is_bot_check(s, resp.headers()) => return Err(Error::BotCheck),
            s => {
                let unbound = s == StatusCode::UNAUTHORIZED && !with_login;
                if (s == StatusCode::FORBIDDEN || unbound)
                    && let (Some(host), Some(by)) = (from.host_str(), resp.remote_addr())
                {
                    let _ = FORBIDDEN_BY.try_with(|c| c.set(Some((host.to_owned(), by.ip()))));
                }
                return Err(Error::Status(s));
            }
        }
        headers = scoped_headers(&headers, &url, &from);
        let site_page = resp.status() == StatusCode::OK
            && is_web_page(resp.headers())
            && !named(resp.headers())
            && (sites::expects_file(&from) || expects);
        let untyped = post.is_none()
            && expects
            && hops < MAX_PAGE_REDIRECTS
            && resp.status() == StatusCode::OK
            && !resp.headers().contains_key(header::CONTENT_TYPE)
            && !named(resp.headers())
            && resp.content_length().is_none_or(|n| n <= PAGE_PEEK as u64);
        if post.is_some() || resp.status() != StatusCode::OK || hops >= MAX_PAGE_REDIRECTS {
            if site_page {
                return Err(Error::GotWebPage);
            }
            return Ok((resp, headers, took));
        }
        let cookies = set_cookies(resp.headers());
        let refresh =
            header_text(resp.headers(), header::REFRESH).and_then(|v| refresh_target(&v, &from));
        let site_link = is_web_page(resp.headers())
            .then(|| sites::rewrite(&from))
            .flatten();
        let transfer = is_web_page(resp.headers())
            .then(|| sites::wetransfer::transfer(&from))
            .flatten();
        let (wait, next) = if let Some(next) = refresh {
            next
        } else if let Some(next) = site_link {
            (Duration::ZERO, next)
        } else if let Some(transfer) = transfer {
            drop(resp);
            let next = wetransfer_file(client, &from, &transfer, &headers, site_agent, jar, cancel)
                .await?;
            (Duration::ZERO, next)
        } else if (is_web_page(resp.headers()) || untyped)
            && resp.content_length().is_none_or(|n| n <= PAGE_PEEK as u64)
        {
            let page = read_up_to(resp, PAGE_PEEK, cancel).await?;
            let site_page = site_page || (untyped && sniffs_as_html(&page));
            if untyped && !site_page {
                add_cookies(&mut headers, &cookies);
                url = from;
                hops = MAX_PAGE_REDIRECTS;
                continue;
            }
            match sites::read_page(&from, &page) {
                PageSays::Next(next) => (Duration::ZERO, next),
                PageSays::Form { action, body } if posts < MAX_FORM_POSTS => {
                    if posts > 0 {
                        hops -= 1;
                    }
                    let pause = form_repost_pause(posts);
                    posts += 1;
                    form = Some(Bytes::from(body));
                    (pause, action)
                }
                PageSays::Form { .. } => {
                    return Err(
                        sites::form_refused(&from).map_or(Error::GotWebPage, Error::Refused)
                    );
                }
                PageSays::Refused(r) => match sites::second_look(&from).filter(|_| !looked) {
                    Some(look) => {
                        looked = true;
                        held = Some((r, from.clone()));
                        (Duration::ZERO, look)
                    }
                    None => return Err(Error::Refused(r)),
                },
                PageSays::Nothing => match meta_refresh(&page, &from) {
                    Some(next) => next,
                    None if site_page => return Err(Error::GotWebPage),
                    None => {
                        add_cookies(&mut headers, &cookies);
                        url = from;
                        hops = MAX_PAGE_REDIRECTS;
                        continue;
                    }
                },
            }
        } else if site_page {
            return Err(Error::GotWebPage);
        } else {
            return Ok((resp, headers, took));
        };
        if !wait.is_zero() {
            cancellable(cancel, async {
                tokio::time::sleep(wait.min(PAGE_WAIT)).await;
                Ok(())
            })
            .await?;
        }
        headers = scoped_headers(&headers, &from, &next);
        if (next.host_str() == from.host_str() || sites::same_party(&from, &next))
            && !(from.scheme() == "https" && next.scheme() != "https")
        {
            add_cookies(&mut headers, &cookies);
        }
        url = next;
        hops += 1;
    }
}

#[allow(clippy::too_many_arguments)]
async fn wetransfer_file(
    client: &Client,
    link: &Url,
    transfer: &sites::wetransfer::Transfer,
    headers: &HeaderMap,
    site_agent: bool,
    jar: Option<&crate::cookies::CookieJar>,
    cancel: &CancellationToken,
) -> Result<Url, Error> {
    use sites::wetransfer::{Answer, SITE, prepare_request, read_answer, read_prepared, request};
    let refused = || {
        Error::Refused(Refusal::NeedsBrowser {
            site: SITE.to_owned(),
        })
    };
    let (api, body, extra) = request(link, transfer).ok_or_else(refused)?;
    let (status, wait, answer) = wetransfer_post(
        client, link, api, body, extra, headers, site_agent, jar, cancel,
    )
    .await?;
    match read_answer(status.as_u16(), &answer) {
        Answer::File(file) => Ok(file),
        Answer::Refused(r) => Err(Error::Refused(r)),
        Answer::NoAccess => {
            let (api, body, extra) = prepare_request(link, transfer).ok_or_else(refused)?;
            let (status, _, answer) = wetransfer_post(
                client, link, api, body, extra, headers, site_agent, jar, cancel,
            )
            .await?;
            Err(Error::Refused(read_prepared(status.as_u16(), &answer)))
        }
        Answer::Busy => Err(Error::Throttled(status, wait)),
        Answer::Other => Err(Error::Status(status)),
    }
}

#[allow(clippy::too_many_arguments)]
async fn wetransfer_post(
    client: &Client,
    link: &Url,
    api: Url,
    body: String,
    extra: sites::wetransfer::Headers,
    headers: &HeaderMap,
    site_agent: bool,
    jar: Option<&crate::cookies::CookieJar>,
    cancel: &CancellationToken,
) -> Result<(StatusCode, Option<Duration>, Vec<u8>), Error> {
    let mut with = scoped_headers(headers, link, &api);
    for name in [header::RANGE, header::IF_RANGE, header::CONTENT_LENGTH] {
        with.remove(name);
    }
    with.insert(
        header::CONTENT_TYPE,
        HeaderValue::from_static("application/json"),
    );
    with.insert(header::ACCEPT, HeaderValue::from_static("application/json"));
    for (name, value) in extra {
        if let Ok(value) = header_value(&value) {
            with.insert(name, value);
        }
    }
    let body = Bytes::from(body);
    let req = build(client, api, Some(&body), &with, site_agent, jar).timeout(WETRANSFER_API_WAIT);
    let resp = cancellable(cancel, async { Ok(req.send().await?) }).await?;
    let status = resp.status();
    let wait = retry_after(resp.headers());
    let answer = read_up_to(resp, API_INFO_MAX, cancel).await?;
    Ok((status, wait, answer))
}

const WETRANSFER_API_WAIT: Duration = Duration::from_secs(30);

const MAX_PAGE_REDIRECTS: usize = 5;
const MAX_FORM_POSTS: usize = 5;
const FORM_REPOST_PAUSE: Duration = Duration::from_millis(500);

fn form_repost_pause(posts: usize) -> Duration {
    match posts {
        0 => Duration::ZERO,
        n => FORM_REPOST_PAUSE * 2u32.pow((n - 1).min(10) as u32),
    }
}
const PAGE_PEEK: usize = 256 << 10;
const PAGE_WAIT: Duration = Duration::from_secs(10);

async fn read_up_to(
    mut resp: Response,
    max: usize,
    cancel: &CancellationToken,
) -> Result<Vec<u8>, Error> {
    let mut body = Vec::new();
    while body.len() < max {
        let chunk = cancellable(cancel, async { Ok(resp.chunk().await?) }).await?;
        let Some(chunk) = chunk else { break };
        body.extend_from_slice(&chunk);
    }
    body.truncate(max);
    Ok(body)
}

pub(crate) const PAGE_LINKS_MAX: usize = 8 << 20;
const PAGE_VIDEOS_MAX: usize = 2 << 20;

pub(crate) async fn web_page(
    url: Url,
    headers: HeaderMap,
    opts: &Options,
    max: usize,
) -> Result<(Url, Option<String>), Error> {
    let cancel = CancellationToken::new();
    let client = http_client(opts, &url)?;
    let (resp, _, _) = get(
        &client,
        url,
        headers,
        None,
        opts.site_agent(),
        false,
        None,
        &cancel,
    )
    .await?;
    let at = resp.url().clone();
    if !is_web_page(resp.headers()) {
        return Ok((at, None));
    }
    let page = read_up_to(resp, max, &cancel).await?;
    Ok((at, Some(String::from_utf8_lossy(&page).into_owned())))
}

pub async fn page_links(
    url: Url,
    headers: HeaderMap,
    opts: &Options,
) -> Result<(Url, Vec<Url>), Error> {
    let (at, page) = web_page(url, headers, opts, PAGE_LINKS_MAX).await?;
    let links = page.map(|p| html::links(&p, &at)).unwrap_or_default();
    Ok((at, links))
}

pub async fn page_videos(
    url: Url,
    headers: HeaderMap,
    opts: &Options,
) -> Result<(Url, html::DeclaredVideos), Error> {
    let (at, page) = web_page(url, headers, opts, PAGE_VIDEOS_MAX).await?;
    let videos = page
        .map(|p| html::declared_videos(&p, &at))
        .unwrap_or_default();
    Ok((at, videos))
}

pub async fn fresh_link_on_page(
    page: Url,
    old: &Url,
    headers: HeaderMap,
    opts: &Options,
    accept: impl Fn(&Url) -> bool,
) -> Result<Option<Url>, Error> {
    let (at, text) = web_page(page, headers, opts, PAGE_LINKS_MAX).await?;
    Ok(text.and_then(|t| crate::sites::same_file_link_where(&t, &at, old, accept)))
}

fn refresh_target(value: &str, base: &Url) -> Option<(Duration, Url)> {
    let (delay, rest) = value.split_once([';', ','])?;
    let delay = delay
        .trim()
        .parse::<f64>()
        .ok()
        .filter(|d| d.is_finite() && *d >= 0.0)?;
    let rest = rest.trim();
    let target = match rest.get(..3) {
        Some(u) if u.eq_ignore_ascii_case("url") && rest[3..].trim_start().starts_with('=') => {
            rest[3..].trim_start()[1..].trim()
        }
        _ => rest,
    };
    let target = target
        .strip_prefix(['"', '\''])
        .map_or(target, |t| t.trim_end_matches(['"', '\'']));
    let target = html::decode(target);
    let next = base.join(target.trim()).ok()?;
    let mut same = next.clone();
    same.set_fragment(base.fragment());
    (matches!(next.scheme(), "http" | "https") && same != *base).then(|| {
        (
            Duration::from_secs_f64(delay.min(PAGE_WAIT.as_secs_f64())),
            next,
        )
    })
}

fn meta_refresh(page: &[u8], base: &Url) -> Option<(Duration, Url)> {
    let page = String::from_utf8_lossy(page);
    html::tags(&page, "meta").find_map(|(_, tag)| {
        html::attribute(tag, "http-equiv")
            .is_some_and(|v| v.trim().eq_ignore_ascii_case("refresh"))
            .then(|| html::attribute(tag, "content"))
            .flatten()
            .and_then(|c| refresh_target(&c, base))
    })
}

pub(crate) fn set_cookies(h: &HeaderMap) -> Vec<String> {
    h.get_all(header::SET_COOKIE)
        .iter()
        .filter_map(|v| v.to_str().ok())
        .filter_map(|v| v.split(';').next())
        .map(str::trim)
        .filter(|c| c.contains('='))
        .map(str::to_owned)
        .collect()
}

pub(crate) fn add_cookies(headers: &mut HeaderMap, cookies: &[String]) {
    if cookies.is_empty() {
        return;
    }
    let name = |c: &str| c.split('=').next().unwrap_or_default().trim().to_owned();
    let new: HashSet<String> = cookies.iter().map(|c| name(c)).collect();
    let mut all: Vec<String> = header_str(headers, header::COOKIE)
        .unwrap_or_default()
        .split(';')
        .map(str::trim)
        .filter(|c| !c.is_empty() && !new.contains(&name(c)))
        .map(str::to_owned)
        .collect();
    all.extend(cookies.iter().cloned());
    if let Ok(v) = header_value(&all.join("; ")) {
        headers.insert(header::COOKIE, v);
    }
}

async fn first_get(
    client: &Client,
    url: &Url,
    headers: &HeaderMap,
    opts: &Options,
    expects: bool,
    shared: &Shared,
    cancel: &CancellationToken,
) -> Result<((Response, HeaderMap), Duration), Error> {
    let server = crate::hosts::server_of(url);
    let ((resp, headers, took), _) = first_try(opts, shared, cancel, &server, || {
        get(
            client,
            url.clone(),
            headers.clone(),
            opts.post.as_ref(),
            opts.site_agent(),
            expects,
            opts.cookie_jar.as_deref(),
            cancel,
        )
    })
    .await?;
    if let Some(sent) = answer_size(resp.status(), resp.headers(), resp.content_length()) {
        not_the_file(opts.expected_size, sent)?;
    }
    Ok(((resp, headers), took))
}

fn answer_size(status: StatusCode, headers: &HeaderMap, len: Option<u64>) -> Option<u64> {
    match status {
        StatusCode::OK => len,
        StatusCode::PARTIAL_CONTENT => parse_content_range(headers).ok().and_then(|(.., t)| t),
        _ => None,
    }
}

fn not_the_file(size: Option<u64>, sent: u64) -> Result<(), Error> {
    match size {
        Some(size) if size > PAGE_PEEK as u64 && sent <= PAGE_PEEK as u64 => {
            Err(Error::NotTheFile { size, sent })
        }
        _ => Ok(()),
    }
}

async fn not_short(
    body: Body,
    size: Option<u64>,
    cancel: &CancellationToken,
) -> Result<Body, Error> {
    if size.is_none_or(|n| n <= PAGE_PEEK as u64) {
        return Ok(body);
    }
    let (body, first) = peek(body, PAGE_PEEK + 1, cancel).await?;
    not_the_file(size, first.len() as u64)?;
    Ok(body)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum EndSays {
    Whole,
    Short(Option<u64>),
    Unknown,
}

const END_CHECK_WAIT: Duration = Duration::from_secs(30);

fn end_check_from(got: u64) -> u64 {
    got.saturating_sub(1)
}

fn end_says(got: u64, first: &HeaderMap, status: StatusCode, headers: &HeaderMap) -> EndSays {
    let differs = |name: header::HeaderName| match (
        header_str(first, name.clone()),
        header_str(headers, name),
    ) {
        (Some(a), Some(b)) => a.trim() != b.trim(),
        _ => false,
    };
    if differs(header::ETAG)
        || differs(header::LAST_MODIFIED)
        || content_encoding(first) != content_encoding(headers)
    {
        return EndSays::Unknown;
    }
    let size = |total: u64| match total.cmp(&got) {
        std::cmp::Ordering::Equal => EndSays::Whole,
        std::cmp::Ordering::Greater => EndSays::Short(Some(total)),
        std::cmp::Ordering::Less => EndSays::Unknown,
    };
    match status {
        StatusCode::PARTIAL_CONTENT => match parse_content_range(headers) {
            Ok((.., Some(total))) => size(total),
            Ok((start, end, None)) if start <= got && end >= got => EndSays::Short(None),
            _ => EndSays::Unknown,
        },
        StatusCode::OK => {
            let same_version = || {
                let strong = |h: &HeaderMap| {
                    header_str(h, header::ETAG)
                        .map(str::trim)
                        .filter(|e| !e.starts_with("W/"))
                        .map(str::to_owned)
                };
                let date = |h: &HeaderMap| {
                    header_str(h, header::LAST_MODIFIED).map(|d| d.trim().to_owned())
                };
                matches!((strong(first), strong(headers)), (Some(a), Some(b)) if a == b)
                    || matches!((date(first), date(headers)), (Some(a), Some(b)) if a == b)
            };
            match header_str(headers, header::CONTENT_LENGTH).and_then(|n| n.trim().parse().ok()) {
                Some(len) if len == got => EndSays::Whole,
                Some(len) if len > got && same_version() => EndSays::Short(Some(len)),
                _ => EndSays::Unknown,
            }
        }
        StatusCode::RANGE_NOT_SATISFIABLE if got == 0 => EndSays::Whole,
        _ => EndSays::Unknown,
    }
}

#[allow(clippy::too_many_arguments)]
async fn check_end(
    got: u64,
    first: &HeaderMap,
    url: &Url,
    headers: &HeaderMap,
    post: Option<&Bytes>,
    client: &Client,
    browser: Option<&crate::browserlike::Browser>,
    opts: &Options,
    shared: &Shared,
    cancel: &CancellationToken,
) -> Result<bool, Error> {
    let says = if post.is_some() {
        EndSays::Unknown
    } else {
        let mut asked = headers.clone();
        asked.insert(header::RANGE, range_value_open(end_check_from(got)));
        let look = async {
            match browser {
                Some(b) => {
                    let (head, body, _) = b.get(url.clone(), asked, true, cancel).await?;
                    drop(body);
                    Ok((head.status, head.headers))
                }
                None => {
                    let req = build(
                        client,
                        url.clone(),
                        None,
                        &asked,
                        opts.site_agent(),
                        opts.cookie_jar.as_deref(),
                    );
                    let resp = req.send().await?;
                    Ok((resp.status(), resp.headers().clone()))
                }
            }
        };
        match cancellable(cancel, async {
            Ok(tokio::time::timeout(END_CHECK_WAIT, look).await)
        })
        .await?
        {
            Ok(Ok((status, h))) => end_says(got, first, status, &h),
            Ok(Err(Error::Cancelled)) => return Err(Error::Cancelled),
            Ok(Err(_)) | Err(_) => EndSays::Unknown,
        }
    };
    match says {
        EndSays::Whole => {
            shared.event(format!(
                "The server didn't say the file's size until asked again: {}, all of it arrived",
                disk::human(got)
            ));
            Ok(true)
        }
        EndSays::Short(total) => {
            shared.event(match total {
                Some(total) => format!(
                    "The server's answer ended at {} without saying its size, but the file is {}: it was cut short",
                    disk::human(got),
                    disk::human(total)
                ),
                None => format!(
                    "The server's answer ended at {} without saying its size, but the file goes on: it was cut short",
                    disk::human(got)
                ),
            });
            Err(Error::ShortBody)
        }
        EndSays::Unknown => {
            shared.event(format!(
                "The server never said the file's size, and asking again didn't tell: whether all of it arrived ({}) can't be checked",
                disk::human(got)
            ));
            Ok(false)
        }
    }
}

async fn first_try<T, F, Fut>(
    opts: &Options,
    shared: &Shared,
    cancel: &CancellationToken,
    server: &str,
    mut attempt: F,
) -> Result<(T, Duration), Error>
where
    F: FnMut() -> Fut,
    Fut: Future<Output = Result<T, Error>>,
{
    let mut failures = 0;
    let mut silences = 0;
    let mut busy = Busy::default();
    let mut since = None;
    loop {
        let asked = std::time::Instant::now();
        match cancellable(cancel, attempt()).await {
            Ok(got) => return Ok((got, asked.elapsed())),
            Err(e) if e.silent() && silences + 1 >= FIRST_SILENCES => return Err(e),
            Err(e @ Error::Throttled(_, after)) => {
                let Some(wait) = busy.next(opts, server, after) else {
                    return Err(e);
                };
                shared.event(busy_event(0, &e, &wait));
                shared.conn(0, |c| c.status = ConnStatus::Retrying(e.clone()));
                busy_wait(opts, cancel, server, wait).await?;
            }
            Err(e) if e.transient() && keep_trying(opts, failures + 1, &e, since) => {
                failures += 1;
                silences += u32::from(e.silent());
                since.get_or_insert_with(std::time::Instant::now);
                shared.event(format!("Connection 1: {e}; retrying"));
                shared.conn(0, |c| c.status = ConnStatus::Retrying(e.clone()));
                if let Some(delay) = retry_wait(opts, failures, &e) {
                    cancellable(cancel, async {
                        tokio::time::sleep(delay).await;
                        Ok(())
                    })
                    .await?;
                }
            }
            Err(e) => return Err(e),
        }
    }
}

async fn supervise(ctx: Arc<Ctx>, first: Option<Body>) -> Result<(), Error> {
    let mut set = JoinSet::new();
    let probing = first.is_some();
    ctx.shared.with_planner(|p| p.set_stall_after(STALL_AFTER));
    if let Some(body) = first {
        ctx.shared.with_planner(|p| p.assign(0, None));
        open_connection(&ctx, &mut set, 0, Some(body));
    }
    let host = ctx.target().url.host_str().unwrap_or("").to_owned();
    ctx.shared.wanted.start(ctx.opts.connections());
    let max = allowed(&ctx, &host, true);
    let size = ctx.shared.with_planner(|p| p.size());
    let by_size = u32::try_from(size.div_ceil(INITIAL_PIECE)).unwrap_or(u32::MAX);
    let max = max.min(by_size.max(1)).max(1);
    if !ctx.opts.mirrors.is_empty() {
        vet_mirrors(&ctx).await;
    }
    let mut held = ctx.wait_for_ranges;
    let scouts = if probing && ctx.browser.is_some() {
        2
    } else {
        1
    };
    if !held {
        ctx.shared.with_planner(|p| p.spread(max));
    }
    open_up_to(&ctx, &mut set, if held { scouts.min(max) } else { max }, 0);
    let mut last_err = None;
    loop {
        let joined = tokio::select! {
            joined = set.join_next() => match joined {
                Some(joined) => joined,
                None => break,
            },
            () = ctx.range_answered.notified(), if held => {
                held = false;
                let max = allowed(&ctx, &host, false).min(by_size.max(1)).max(1);
                if ctx.browser.is_some() && ctx.shared.wanted.staying() < max as usize {
                    ctx.shared.event(format!(
                        "{host} takes ranges on the browser-like connection: {max} connections"
                    ));
                }
                open_up_to(&ctx, &mut set, max, 1);
                continue;
            }
            () = ctx.shared.wanted.changed() => {
                if !held
                    && ctx.ranges.load(Ordering::SeqCst) != RANGES_NO
                    && !ctx.shared.with_planner(|p| p.is_complete())
                {
                    let max = allowed(&ctx, &host, true);
                    let more = open_up_to(&ctx, &mut set, max, 1);
                    if more > 0 {
                        ctx.shared.event(format!(
                            "Connections: {more} more opened, {max} in all"
                        ));
                    }
                }
                continue;
            }
        };
        match joined.expect("worker panicked") {
            Err(e) if e.is_fatal() => {
                stop_connections(&ctx, &mut set).await;
                return Err(e);
            }
            Err(e)
                if ctx
                    .shared
                    .with_planner(|p| p.active_workers() == 0 && !p.is_complete()) =>
            {
                stop_connections(&ctx, &mut set).await;
                return Err(e);
            }
            Err(e) => last_err = Some(e),
            Ok(()) => {}
        }
        let complete = ctx.shared.with_planner(|p| p.is_complete());
        if complete {
            stop_connections(&ctx, &mut set).await;
            break;
        }
        if set.is_empty() {
            if let Some(e) = last_err.take() {
                return Err(e);
            }
            let id = ctx.shared.wanted.free_id(1);
            open_connection(&ctx, &mut set, id, None);
        }
    }
    mirror_summary(&ctx);
    Ok(())
}

fn allowed(ctx: &Ctx, host: &str, say: bool) -> u32 {
    let wanted = ctx
        .shared
        .wanted
        .get()
        .unwrap_or_else(|| ctx.opts.connections());
    let learned = ctx.opts.host_limits.as_ref().and_then(|h| h.cap(host));
    if let Some(cap) = learned.filter(|c| say && *c < wanted) {
        ctx.shared
            .event(format!("{host} allows {cap} connection(s) (learned)"));
    }
    learned.map_or(wanted, |c| c.min(wanted)).max(1)
}

fn open_up_to(
    ctx: &Arc<Ctx>,
    set: &mut JoinSet<Result<(), Error>>,
    max: u32,
    from: WorkerId,
) -> u32 {
    let mut opened = 0;
    while ctx.shared.wanted.staying() < max as usize {
        let id = ctx.shared.wanted.free_id(from);
        open_connection(ctx, set, id, None);
        opened += 1;
    }
    opened
}

fn open_connection(
    ctx: &Arc<Ctx>,
    set: &mut JoinSet<Result<(), Error>>,
    id: WorkerId,
    first: Option<Body>,
) {
    struct Ended(Arc<Shared>, WorkerId);
    impl Drop for Ended {
        fn drop(&mut self) {
            self.0.wanted.ended(self.1);
        }
    }
    ctx.shared.wanted.opened(id);
    let ended = Ended(ctx.shared.clone(), id);
    let ctx = ctx.clone();
    set.spawn(async move {
        let _ended = ended;
        worker(ctx, id, first).await
    });
}

fn mirror_summary(ctx: &Ctx) {
    let m = ctx.shared.mirrors.lock().unwrap();
    if m.is_empty() {
        return;
    }
    let from_mirrors: u64 = m.iter().map(|s| s.bytes).sum();
    let each: Vec<String> = m
        .iter()
        .map(|s| {
            format!(
                "mirror {} {}",
                crate::mirrors::place(&s.url),
                disk::human(s.bytes)
            )
        })
        .collect();
    drop(m);
    ctx.shared.event(format!(
        "Bytes by source: its own address {}, {}",
        disk::human(ctx.size.saturating_sub(from_mirrors)),
        each.join(", ")
    ));
}

async fn stop_connections(ctx: &Ctx, set: &mut JoinSet<Result<(), Error>>) {
    ctx.cancel.cancel();
    while set.join_next().await.is_some() {}
    for c in &mut ctx.shared.view.lock().unwrap().connections {
        c.finish();
    }
}

async fn worker(ctx: Arc<Ctx>, id: WorkerId, mut first: Option<Body>) -> Result<(), Error> {
    let mut after = None;
    let mut failures = 0u32;
    let mut busy = Busy::default();
    let mut at_last_failure = 0u64;
    let mut since = None;
    loop {
        if ctx.cancel.is_cancelled() {
            return Err(Error::Cancelled);
        }
        if ctx.shared.wanted.close(id) {
            ctx.shared.with_planner(|p| p.release(id));
            let wanted = ctx.shared.wanted.get().unwrap_or(1);
            ctx.shared.event(format!(
                "Connection {}: closed, {wanted} connection(s) wanted",
                id + 1
            ));
            ctx.shared.conn(id, |c| {
                c.status = ConnStatus::Closed { wanted };
                c.speed = 0;
            });
            return Ok(());
        }
        let stalls = minds_slowness(&ctx);
        let next = ctx.shared.with_planner(|p| {
            let a = p
                .assign(id, after.take())
                .or_else(|| stalls.then(|| p.take_stalled(id)).flatten());
            (a, p.is_complete())
        });
        let a = match next {
            (Some(a), _) => a,
            (None, true) => {
                ctx.shared.conn(id, ConnView::finish);
                return Ok(());
            }
            (None, false) => {
                ctx.shared.conn(id, ConnView::finish);
                cancellable(&ctx.cancel, async {
                    tokio::time::sleep(IDLE_LOOK).await;
                    Ok(())
                })
                .await?;
                continue;
            }
        };
        let mut target = if first.is_some() {
            ctx.target()
        } else {
            ctx.target_for(id)
        };
        ctx.shared.conn(id, |c| {
            c.status = ConnStatus::Connecting;
            c.speed = 0;
            c.mirror = target.mirror;
        });

        if first.is_none() && ctx.ranges.load(Ordering::SeqCst) == RANGES_NO {
            ctx.shared.with_planner(|p| p.release(id));
            return if ctx.shared.with_planner(|p| p.holds(0)) {
                ctx.shared.conn(id, ConnView::finish);
                Ok(())
            } else {
                Err(Error::NoRanges)
            };
        }
        let whole = first.is_some();
        let overlap = if first.is_some() {
            0
        } else {
            a.written.min(ctx.opts.verify_overlap)
        };
        let result = match first.take() {
            Some(body) if a.from == 0 => {
                let to = request_end(&ctx, id, 0).unwrap_or(a.to);
                receive_all(&ctx, id, &mut target, Some(body), 0, to, 0, whole).await
            }
            Some(_) => Err(Error::BadRange(
                "probe segment no longer starts at 0".into(),
            )),
            None => {
                let to = request_end(&ctx, id, a.from).unwrap_or(a.to);
                receive_all(&ctx, id, &mut target, None, a.from, to, overlap, false).await
            }
        };
        let mirror = target.mirror;
        match result {
            Ok(Some(end)) => {
                failures = 0;
                busy.reset();
                if let Some(i) = mirror {
                    ctx.mirror_answered(i);
                }
                after = Some(end);
            }
            Err(e) if mirror.is_some() && crate::mirrors::mirror_fault(&e) => {
                ctx.shared.with_planner(|p| p.release(id));
                if !matches!(e, Error::SlowConnection) {
                    ctx.mirror_failed(mirror.unwrap_or(0), &e);
                }
            }
            Ok(None) => {
                busy.reset();
                ctx.shared.with_planner(|p| p.release(id));
            }
            Err(Error::NoRanges) => {
                ctx.shared.with_planner(|p| p.release(id));
                return if ctx.shared.with_planner(|p| p.make_single(0) || p.holds(0)) {
                    ctx.shared.conn(id, ConnView::finish);
                    Ok(())
                } else {
                    Err(Error::NoRanges)
                };
            }
            Err(e) => {
                ctx.shared.with_planner(|p| p.release(id));
                if e.is_fatal() {
                    if !matches!(e, Error::Cancelled) {
                        ctx.shared
                            .conn(id, |c| c.status = ConnStatus::Failed(e.clone()));
                    }
                    return Err(e);
                }
                if matches!(e, Error::SlowConnection) {
                    ctx.shared.event(format!("Connection {}: {e}", id + 1));
                    continue;
                }
                let (working, receiving) = ctx
                    .shared
                    .with_planner(|p| (p.active_workers(), p.receiving_workers()));
                let others = working > 0;
                let server = crate::hosts::server_of(&target.url);
                if e.refused()
                    && others
                    && let Some(limits) = &ctx.opts.host_limits
                {
                    let host = ctx.target().url.host_str().unwrap_or("").to_owned();
                    let ours = (receiving as u32).max(crate::hosts::own_open(&server));
                    if let Some(cap) = limits.refused(&host, ours)
                        && working as u32 >= cap
                    {
                        ctx.shared.event(format!(
                            "Connection {}: {host} allows {cap} connection(s) (learned)",
                            id + 1
                        ));
                        ctx.shared
                            .conn(id, |c| c.status = ConnStatus::Retired { host, cap });
                        return Ok(());
                    }
                }
                if e.link_dead() {
                    if !matches!(e, Error::LinkExpired)
                        && ctx.refresh_target(target.generation).await
                    {
                        ctx.shared.conn(id, |c| c.status = ConnStatus::Connecting);
                        continue;
                    }
                    let e = match e {
                        Error::Status(_)
                            if ctx.origin.is_some() || sites::expiring(&target.url) =>
                        {
                            Error::LinkExpired
                        }
                        e => e,
                    };
                    ctx.shared
                        .conn(id, |c| c.status = ConnStatus::Failed(e.clone()));
                    return if others { Ok(()) } else { Err(e) };
                }
                let mut received = 0;
                ctx.shared.conn(id, |c| received = c.downloaded);
                if received > at_last_failure {
                    failures = 0;
                    busy.reset();
                    since = None;
                }
                at_last_failure = received;
                if let Error::Throttled(_, wait_after) = e {
                    let Some(wait) = busy.next(&ctx.opts, &server, wait_after) else {
                        let others = ctx.shared.with_planner(|p| p.active_workers()) > 0;
                        ctx.shared
                            .conn(id, |c| c.status = ConnStatus::Failed(e.clone()));
                        return if others { Ok(()) } else { Err(e) };
                    };
                    ctx.shared.event(busy_event(id, &e, &wait));
                    ctx.shared
                        .conn(id, |c| c.status = ConnStatus::Retrying(e.clone()));
                    busy_wait(&ctx.opts, &ctx.cancel, &server, wait).await?;
                    continue;
                }
                failures += 1;
                since.get_or_insert_with(std::time::Instant::now);
                if !keep_trying(&ctx.opts, failures, &e, since) {
                    let others = ctx.shared.with_planner(|p| p.active_workers()) > 0;
                    ctx.shared
                        .conn(id, |c| c.status = ConnStatus::Failed(e.clone()));
                    return if others { Ok(()) } else { Err(e) };
                }
                ctx.shared
                    .event(format!("Connection {}: {e}; retrying", id + 1));
                ctx.shared
                    .conn(id, |c| c.status = ConnStatus::Retrying(e.clone()));
                if let Some(delay) = retry_wait(&ctx.opts, failures, &e) {
                    cancellable(&ctx.cancel, async {
                        tokio::time::sleep(delay).await;
                        Ok(())
                    })
                    .await?;
                }
            }
        }
    }
}

fn range_value(from: u64, len: u64) -> HeaderValue {
    HeaderValue::from_str(&format!("bytes={from}-{}", from + len - 1)).expect("ascii")
}

fn range_value_open(from: u64) -> HeaderValue {
    HeaderValue::from_str(&format!("bytes={from}-")).expect("ascii")
}

fn request_end(ctx: &Ctx, id: WorkerId, from: u64) -> Option<u64> {
    let end = from + ctx.shared.with_planner(|p| p.room(id, from))?;
    Some(match ctx.opts.cap().filter(|_| ctx.ftp.is_none()) {
        Some(cap) => end.min(from.saturating_add(cap)),
        None => end,
    })
}

#[allow(clippy::too_many_arguments)]
async fn receive_all(
    ctx: &Ctx,
    id: WorkerId,
    target: &mut Target,
    body: Option<Body>,
    from: u64,
    to: u64,
    overlap: u64,
    whole: bool,
) -> Result<Option<u64>, Error> {
    let (mut from, mut to, mut overlap, mut whole) = (from, to, overlap, whole);
    let mut body = body;
    loop {
        let b = match body.take() {
            Some(b) => b,
            None => {
                if target.mirror.is_some_and(|i| !ctx.mirror_in_use(i)) {
                    *target = ctx.target_for(id);
                    ctx.shared.conn(id, |c| c.mirror = target.mirror);
                }
                if let Some(cap) = ctx.opts.cap().filter(|c| overlap < *c && ctx.ftp.is_none()) {
                    to = to.min(from - overlap + cap);
                }
                let asked = std::time::Instant::now();
                let b = request(ctx, target, from - overlap, to).await?;
                ctx.answered_in(asked.elapsed());
                b
            }
        };
        let _ours = crate::hosts::OwnConnection::open(&crate::hosts::server_of(&target.url));
        match receive(ctx, id, b, from, to, overlap, whole).await? {
            Received::Complete(end) => return Ok(Some(end)),
            Received::Lost => return Ok(None),
            Received::More(pos) => {
                let Some(end) = request_end(ctx, id, pos) else {
                    return Ok(None);
                };
                (from, to, overlap, whole) = (pos, end, 0, false);
            }
        }
    }
}

enum Received {
    Complete(u64),
    Lost,
    More(u64),
}

async fn request(ctx: &Ctx, target: &Target, from: u64, to: u64) -> Result<Body, Error> {
    let _asking = Asking::new(ctx, target);
    if let Some(site) = &ctx.ftp {
        return match cancellable(&ctx.cancel, site.open_at(from, Some(ctx.size))).await {
            Ok(t) => {
                if from > 0 {
                    ctx.learn_ranges(true);
                }
                Ok(Body::Ftp(t))
            }
            Err(Error::FtpReply {
                code: 500 | 501 | 502 | 504,
                ..
            }) if from > 0 && ctx.ranges.load(Ordering::SeqCst) != RANGES_YES => {
                ctx.learn_ranges(false);
                Err(Error::NoRanges)
            }
            Err(e) => Err(e),
        };
    }
    if target.mirror.is_some() {
        return request_mirror(ctx, target, from, to).await;
    }
    let if_range = ctx
        .validators
        .lock()
        .unwrap()
        .if_range(target.url.host_str())
        .and_then(|v| header_value(v).ok());
    let range = format!("bytes={from}-{}", to - 1);
    let (head, body) = match &ctx.browser {
        Some(b) => {
            let mut headers = target.headers.clone();
            headers.insert(header::RANGE, HeaderValue::from_str(&range).expect("ascii"));
            if let Some(v) = &if_range {
                headers.insert(header::IF_RANGE, v.clone());
            }
            let (head, body, _) = b
                .get(target.url.clone(), headers, true, &ctx.cancel)
                .await?;
            (head, body)
        }
        None => {
            let mut req = build(
                &ctx.client,
                target.url.clone(),
                target.post.as_ref(),
                &target.headers,
                ctx.opts.site_agent(),
                ctx.opts.cookie_jar.as_deref(),
            )
            .header(header::RANGE, range);
            if let Some(v) = &if_range {
                req = req.header(header::IF_RANGE, v);
            }
            let resp = cancellable(&ctx.cancel, async { Ok(req.send().await?) }).await?;
            (Head::of(&resp), Body::Http(resp))
        }
    };
    if let Some(seen) = ctx.shared.seen.get() {
        seen.connection_answered(&head);
    }
    if ctx.browser.is_some()
        && ctx.ranges.load(Ordering::SeqCst) == RANGES_UNKNOWN
        && matches!(head.status.as_u16(), 403 | 412)
    {
        browser_ranges_refused(ctx, &head, &format!("refused ({})", head.status));
        return Err(Error::NoRanges);
    }
    if head.status.is_success() && !ctx.web_page_ok && is_web_page(&head.headers) {
        return Err(Error::GotWebPage);
    }
    if head.status == StatusCode::OK && unproven_copy(ctx, if_range.as_ref(), &head) {
        await_digest(ctx).await?;
    }
    match other_copy(ctx, target, &head) {
        Some(OtherCopy::Vet(theirs)) => {
            drop(body);
            return match vet_copy(ctx, target, &theirs).await? {
                true => Err(Error::RangesUnavailable),
                false => Err(Error::FileChanged),
            };
        }
        Some(OtherCopy::Unknown) => {
            drop(body);
            ctx.shared.event(format!(
                "{} sent a part of the file from a copy that can't be compared with the download's",
                target.url.host_str().unwrap_or("?")
            ));
            return Err(Error::FileChanged);
        }
        None => {}
    }
    match head.status {
        StatusCode::PARTIAL_CONTENT if !digest_agrees(ctx, if_range.is_some(), &head) => {
            return Err(Error::FileChanged);
        }
        StatusCode::PARTIAL_CONTENT => {
            ctx.learn_ranges(true);
            ctx.range_answered.notify_one();
        }
        StatusCode::OK if per_node_etag(ctx, if_range.as_ref(), &head) => {
            return Err(Error::RangesUnavailable);
        }
        StatusCode::OK if other_server_copy(ctx, &head) => {
            return Err(Error::RangesUnavailable);
        }
        StatusCode::OK if copy_by_digest(ctx, if_range.as_ref(), &head) => {
            return Err(Error::RangesUnavailable);
        }
        StatusCode::OK if ctx.ranges.load(Ordering::SeqCst) == RANGES_YES => {
            if same_file(ctx, &head) {
                return Err(Error::RangesUnavailable);
            }
            if ctx.never_page && !ctx.web_page_ok {
                not_a_page(body, &ctx.cancel).await?;
            }
            return Err(Error::FileChanged);
        }
        StatusCode::OK if other_version(ctx, &head) => {
            return Err(Error::FileChanged);
        }
        StatusCode::OK if ctx.browser.is_some() => {
            browser_ranges_refused(ctx, &head, "answered with the whole file");
            return Err(Error::NoRanges);
        }
        StatusCode::OK => {
            ctx.learn_ranges(false);
            return Err(Error::NoRanges);
        }
        s if s == StatusCode::TOO_MANY_REQUESTS || s == StatusCode::SERVICE_UNAVAILABLE => {
            return Err(Error::Throttled(s, retry_after(&head.headers)));
        }
        s => return Err(Error::Status(s)),
    }
    let (start, _, total) = parse_content_range(&head.headers)?;
    if start != from || total.is_some_and(|t| t != ctx.size) {
        return Err(Error::BadRange(format!(
            "asked {from}-{}, got {start}..",
            to - 1
        )));
    }
    ctx.answered
        .fetch_max(target.generation + 1, Ordering::SeqCst);
    Ok(body)
}

async fn request_mirror(ctx: &Ctx, target: &Target, from: u64, to: u64) -> Result<Body, Error> {
    let req = build(
        &ctx.client,
        target.url.clone(),
        None,
        &target.headers,
        ctx.opts.site_agent(),
        ctx.opts.cookie_jar.as_deref(),
    )
    .header(header::RANGE, format!("bytes={from}-{}", to - 1));
    let resp = cancellable(&ctx.cancel, async { Ok(req.send().await?) }).await?;
    mirror_part(ctx, &Head::of(&resp), from)?;
    Ok(Body::Http(resp))
}

fn mirror_part(ctx: &Ctx, head: &Head, from: u64) -> Result<(), Error> {
    match head.status {
        StatusCode::PARTIAL_CONTENT => {}
        s if s == StatusCode::TOO_MANY_REQUESTS || s == StatusCode::SERVICE_UNAVAILABLE => {
            return Err(Error::Throttled(s, retry_after(&head.headers)));
        }
        s if s.is_success() => return Err(Error::NoRanges),
        s => return Err(Error::Status(s)),
    }
    if !ctx.web_page_ok && is_web_page(&head.headers) {
        return Err(Error::GotWebPage);
    }
    let digests = digests_of(&head.headers);
    if ctx.validators.lock().unwrap().same_digest(&digests) == Some(false) {
        return Err(Error::FileChanged);
    }
    let (start, _, total) = parse_content_range(&head.headers)?;
    if total != Some(ctx.size) {
        return Err(Error::FileChanged);
    }
    if start != from {
        return Err(Error::BadRange(format!("asked {from}.., got {start}..")));
    }
    Ok(())
}

const VET_WAIT: Duration = Duration::from_secs(20);

async fn vet_mirrors(ctx: &Ctx) {
    use crate::mirrors::{MirrorProblem, MirrorState};
    let own = ctx.target();
    let slots = crate::mirrors::slots(&ctx.opts.mirrors, &own.url, &own.headers);
    if slots.is_empty() {
        return;
    }
    let n = slots.len();
    *ctx.shared.mirrors.lock().unwrap() = slots;
    let set = |i: usize, state: MirrorState| {
        if let Some(m) = ctx.shared.mirrors.lock().unwrap().get_mut(i) {
            m.state = state;
        }
    };
    if ctx.ftp.is_some()
        || ctx.browser.is_some()
        || own.post.is_some()
        || ctx.size == 0
        || ctx.ranges.load(Ordering::SeqCst) == RANGES_NO
    {
        (0..n).for_each(|i| set(i, MirrorState::Dropped(MirrorProblem::Unsupported)));
        ctx.shared.event(
            "This download can't take parts from other addresses (FTP, a form, the browser-like connection or a server without ranges): its mirrors aren't used",
        );
        return;
    }
    (0..n).for_each(|i| set(i, MirrorState::Checking));
    ctx.shared.event(format!(
        "Comparing {n} mirror(s) with the download's own address"
    ));
    let ranges = crate::mirrors::sample_ranges(ctx.size);
    let compared = tokio::time::timeout(VET_WAIT, async {
        let own_bytes = match sample(ctx, &own, &ranges).await {
            Ok(b) => b,
            Err(e) => {
                ctx.shared.event(format!(
                    "The download's own address didn't send its parts to compare ({e}): its mirrors aren't used"
                ));
                return false;
            }
        };
        let checks = (0..n).filter_map(|i| ctx.mirror_target(i)).map(|t| {
            let (own_bytes, ranges) = (&own_bytes, &ranges);
            async move {
                let same = sample(ctx, &t, ranges).await.map(|b| b == *own_bytes);
                (t.mirror.unwrap_or(0), t.url, same)
            }
        });
        for (i, url, same) in futures::future::join_all(checks).await {
            let host = crate::mirrors::place(&url);
            let state = match same {
                Ok(true) => {
                    ctx.shared.event(format!(
                        "Mirror {host}: the same file (its size and its bytes at {} places match); parts come from it too",
                        ranges.len()
                    ));
                    MirrorState::InUse
                }
                Ok(false) => {
                    ctx.shared
                        .event(format!("Mirror {host}: its bytes differ; not used"));
                    MirrorState::Dropped(MirrorProblem::NotTheFile)
                }
                Err(e) => {
                    ctx.shared.event(format!("Mirror {host}: {e}; not used"));
                    MirrorState::Dropped(
                        crate::mirrors::drops_at_once(&e).unwrap_or(MirrorProblem::Failed(e)),
                    )
                }
            };
            set(i, state);
        }
        true
    })
    .await;
    let gave_up = !matches!(compared, Ok(true));
    let mut m = ctx.shared.mirrors.lock().unwrap();
    for slot in m.iter_mut() {
        if gave_up && matches!(slot.state, MirrorState::Checking | MirrorState::Waiting) {
            slot.state = MirrorState::Dropped(MirrorProblem::Unsupported);
        }
    }
}

async fn sample(ctx: &Ctx, target: &Target, ranges: &[(u64, u64)]) -> Result<Vec<u8>, Error> {
    let mut out = Vec::new();
    for &(from, to) in ranges {
        let body = request(ctx, target, from, to).await?;
        out.extend_from_slice(&take_bytes(ctx, body, (to - from) as usize).await?);
    }
    Ok(out)
}

async fn take_bytes(ctx: &Ctx, mut body: Body, want: usize) -> Result<Vec<u8>, Error> {
    let mut got = Vec::with_capacity(want);
    while got.len() < want {
        match cancellable(&ctx.cancel, body.chunk()).await? {
            Some(chunk) => got.extend_from_slice(&chunk),
            None => break,
        }
    }
    if got.len() < want {
        return Err(Error::ShortBody);
    }
    got.truncate(want);
    Ok(got)
}

const COPY_TRIES: usize = 8;

#[derive(Debug, PartialEq, Eq)]
enum OtherCopy {
    Vet(String),
    Unknown,
}

fn other_copy(ctx: &Ctx, target: &Target, head: &Head) -> Option<OtherCopy> {
    if ctx.browser.is_some() || target.post.is_some() || target.mirror.is_some() {
        return None;
    }
    let host = target.url.host_str();
    let etag = header_str(&head.headers, header::ETAG)
        .map(str::trim)
        .filter(|e| crate::state::is_strong_etag(e));
    let date = header_str(&head.headers, header::LAST_MODIFIED)
        .map(str::trim)
        .filter(|d| httpdate::parse_http_date(d).is_ok());
    let v = ctx.validators.lock().unwrap();
    if v.by_digest || !v.digests.is_empty() {
        return None;
    }
    let known = etag.is_some_and(|e| v.knows_etag(e)) || date.is_some_and(|d| v.knows_date(d));
    let theirs = etag.or(date).map(str::to_owned);
    match head.status {
        StatusCode::PARTIAL_CONTENT if !v.by_copies() || known => None,
        StatusCode::PARTIAL_CONTENT => {
            let whole =
                matches!(parse_content_range(&head.headers), Ok((.., Some(t))) if t == ctx.size);
            Some(match theirs.filter(|_| whole) {
                Some(t) => OtherCopy::Vet(t),
                None => OtherCopy::Unknown,
            })
        }
        StatusCode::OK => {
            if known
                || (header_str(&head.headers, header::ETAG).is_some() && etag.is_none())
                || v.etag
                    .as_ref()
                    .is_some_and(|_| v.etag_host.as_deref() != host)
                || v.own_validator(host).is_none()
                || ctx.ranges.load(Ordering::SeqCst) != RANGES_YES
                || head.len != Some(ctx.size)
            {
                return None;
            }
            theirs.map(OtherCopy::Vet)
        }
        _ => None,
    }
}

fn is_etag(validator: &str) -> bool {
    validator.starts_with('"')
}

async fn vet_copy(ctx: &Ctx, target: &Target, theirs: &str) -> Result<bool, Error> {
    let _one = ctx.vetting.lock().await;
    let ours = {
        let v = ctx.validators.lock().unwrap();
        if if_known(&v, theirs) {
            return Ok(true);
        }
        match v.own_validator(target.url.host_str()) {
            Some(d) => d.to_owned(),
            None => return Ok(false),
        }
    };
    let host = target.url.host_str().unwrap_or("?").to_owned();
    let what = match is_etag(theirs) {
        true => format!("ETag {theirs}"),
        false => format!("dated {theirs}"),
    };
    let ranges = crate::mirrors::sample_ranges(ctx.size);
    for &(from, to) in &ranges {
        let (Some(a), Some(b)) = (
            fetch_copy(ctx, target, from, to, &ours).await?,
            fetch_copy(ctx, target, from, to, theirs).await?,
        ) else {
            ctx.shared.event(format!(
                "{host} serves another copy of the file ({what}), which couldn't be compared with the download's"
            ));
            return Ok(false);
        };
        if a != b {
            ctx.shared.event(format!(
                "{host} serves another copy of the file ({what}) whose bytes differ"
            ));
            return Ok(false);
        }
    }
    {
        let mut v = ctx.validators.lock().unwrap();
        match is_etag(theirs) {
            true => v.same_etags.push(theirs.to_owned()),
            false => v.same_dates.push(theirs.to_owned()),
        }
    }
    ctx.shared.event(format!(
        "{host} serves another copy of the file ({what}): the same bytes at {} places; going on with both",
        ranges.len()
    ));
    Ok(true)
}

fn if_known(v: &Validators, validator: &str) -> bool {
    match is_etag(validator) {
        true => v.knows_etag(validator),
        false => v.knows_date(validator),
    }
}

async fn fetch_copy(
    ctx: &Ctx,
    target: &Target,
    from: u64,
    to: u64,
    validator: &str,
) -> Result<Option<Vec<u8>>, Error> {
    let Ok(if_range) = header_value(validator) else {
        return Ok(None);
    };
    for _ in 0..COPY_TRIES {
        let req = build(
            &ctx.client,
            target.url.clone(),
            None,
            &target.headers,
            ctx.opts.site_agent(),
            ctx.opts.cookie_jar.as_deref(),
        )
        .header(header::RANGE, format!("bytes={from}-{}", to - 1))
        .header(header::IF_RANGE, if_range.clone())
        .header(header::CONNECTION, "close");
        let resp = cancellable(&ctx.cancel, async { Ok(req.send().await?) }).await?;
        let head = Head::of(&resp);
        match head.status {
            StatusCode::PARTIAL_CONTENT => {}
            s if s.is_success() => continue,
            s if s == StatusCode::TOO_MANY_REQUESTS || s == StatusCode::SERVICE_UNAVAILABLE => {
                return Err(Error::Throttled(s, retry_after(&head.headers)));
            }
            s => return Err(Error::Status(s)),
        }
        let from_there = parse_content_range(&head.headers)?.0 == from;
        let theirs = match is_etag(validator) {
            true => header_str(&head.headers, header::ETAG).map(str::trim) == Some(validator),
            false => header_str(&head.headers, header::LAST_MODIFIED).is_some_and(|d| {
                Validators {
                    last_modified: Some(validator.to_owned()),
                    ..Validators::default()
                }
                .knows_date(d)
            }),
        };
        if !from_there || !theirs {
            continue;
        }
        return take_bytes(ctx, Body::Http(resp), (to - from) as usize)
            .await
            .map(Some);
    }
    Ok(None)
}

fn browser_ranges_refused(ctx: &Ctx, head: &Head, why: &str) {
    if ctx.learn_ranges(false) {
        ctx.shared.event(format!(
            "{}: a part of the file asked on the browser-like connection was {why}; going on with one connection",
            head.url.host_str().unwrap_or("?")
        ));
    }
}

fn same_file(ctx: &Ctx, resp: &Head) -> bool {
    let host = resp.url.host_str();
    let v = ctx.validators.lock().unwrap();
    let h = &resp.headers;
    let theirs = match v.if_range(host) {
        None => return resp.len == Some(ctx.size),
        Some(ours) if Some(ours) == v.etag.as_deref() => header_str(h, header::ETAG),
        Some(_) => header_str(h, header::LAST_MODIFIED),
    };
    resp.len == Some(ctx.size) && theirs.is_some() && theirs == v.if_range(host)
}

fn per_node_etag(ctx: &Ctx, sent: Option<&HeaderValue>, resp: &Head) -> bool {
    let mut v = ctx.validators.lock().unwrap();
    let sent_etag = sent.is_some_and(|s| s.as_bytes().starts_with(b"\""));
    let theirs = header_str(&resp.headers, header::ETAG);
    let other_node = ctx.advertised
        || (theirs.is_some() && theirs.map(str::as_bytes) != sent.map(HeaderValue::as_bytes));
    let same = sent_etag
        && other_node
        && resp.len == Some(ctx.size)
        && v.last_modified.is_some()
        && header_str(&resp.headers, header::LAST_MODIFIED) == v.last_modified.as_deref();
    if same {
        v.etag = None;
        v.etag_host = None;
    }
    same
}

fn other_server_copy(ctx: &Ctx, resp: &Head) -> bool {
    let mut v = ctx.validators.lock().unwrap();
    let host = resp.url.host_str();
    let theirs = Validators {
        digests: digests_of(&resp.headers),
        ..Validators::from_response(
            header_str(&resp.headers, header::ETAG),
            header_str(&resp.headers, header::LAST_MODIFIED),
            header_str(&resp.headers, header::DATE),
            host,
        )
    };
    let same = is_other_server_copy(&v, &theirs, &resp.url, resp.len == Some(ctx.size));
    if same {
        ctx.shared.event(format!(
            "{} has its own copy of the file (same size): going on with its version",
            host.unwrap_or("?")
        ));
        *v = theirs;
    }
    same
}

fn is_other_server_copy(ours: &Validators, theirs: &Validators, at: &Url, same_len: bool) -> bool {
    let host = at.host_str();
    let Some(old) = ours.etag_host.as_deref().filter(|old| Some(*old) != host) else {
        return false;
    };
    let mut was = at.clone();
    let party =
        sites::expiring(at) && was.set_host(Some(old)).is_ok() && sites::same_party(&was, at);
    party && same_len && theirs.etag.is_some() && theirs != ours
}

fn copy_by_digest(ctx: &Ctx, sent: Option<&HeaderValue>, resp: &Head) -> bool {
    if !refused_if_range(ctx, sent, resp) {
        return false;
    }
    let mut v = ctx.validators.lock().unwrap();
    if v.same_digest(&digests_of(&resp.headers)) != Some(true) {
        return false;
    }
    if !v.by_digest {
        v.etag = None;
        v.etag_host = None;
        v.last_modified = None;
        v.by_digest = true;
        ctx.shared.event(format!(
            "{} serves another copy of the file (its own ETag and date, the same content digest): going on by the digest",
            resp.url.host_str().unwrap_or("?")
        ));
    }
    true
}

fn refused_if_range(ctx: &Ctx, sent: Option<&HeaderValue>, resp: &Head) -> bool {
    let Some(sent) = sent.and_then(|s| s.to_str().ok()) else {
        return false;
    };
    let h = &resp.headers;
    let theirs = match sent.starts_with('"') {
        true => header_str(h, header::ETAG),
        false => header_str(h, header::LAST_MODIFIED),
    };
    theirs != Some(sent) && resp.len == Some(ctx.size)
}

fn other_version(ctx: &Ctx, resp: &Head) -> bool {
    let v = ctx.validators.lock().unwrap();
    v.same_digest(&digests_of(&resp.headers)) == Some(false)
}

const DIGEST_WAIT: Duration = Duration::from_secs(10);

fn unproven_copy(ctx: &Ctx, sent: Option<&HeaderValue>, resp: &Head) -> bool {
    let v = ctx.validators.lock().unwrap();
    v.digests.is_empty()
        && !v.by_digest
        && refused_if_range(ctx, sent, resp)
        && !digests_of(&resp.headers).is_empty()
}

async fn await_digest(ctx: &Ctx) -> Result<(), Error> {
    let learned = ctx.digest_learned.notified();
    tokio::pin!(learned);
    learned.as_mut().enable();
    if !ctx.validators.lock().unwrap().digests.is_empty() {
        return Ok(());
    }
    cancellable(&ctx.cancel, async {
        let _ = tokio::time::timeout(DIGEST_WAIT, learned).await;
        Ok(())
    })
    .await
}

fn digest_agrees(ctx: &Ctx, validated: bool, resp: &Head) -> bool {
    let mut v = ctx.validators.lock().unwrap();
    let theirs = digests_of(&resp.headers);
    match v.same_digest(&theirs) {
        Some(same) => same,
        None if v.by_digest => false,
        None => {
            if validated && v.digests.is_empty() && !theirs.is_empty() {
                v.digests = theirs;
                ctx.digest_learned.notify_waiters();
            }
            true
        }
    }
}

pub(crate) fn digests_of(h: &HeaderMap) -> Vec<String> {
    let mut found = Vec::new();
    for name in ["x-oss-hash-crc64ecma", "x-cos-hash-crc64ecma"] {
        if let Some(v) = h.get(name).and_then(|v| v.to_str().ok()).map(str::trim)
            && !v.is_empty()
            && v.bytes().all(|b| b.is_ascii_digit())
        {
            found.push(format!("{name}={v}"));
        }
    }
    if let Some(v) = h
        .get("x-linked-etag")
        .and_then(|v| v.to_str().ok())
        .map(|v| v.trim().trim_matches('"').to_ascii_lowercase())
        .filter(|v| v.len() == 64 && v.bytes().all(|b| b.is_ascii_hexdigit()))
    {
        found.push(format!("x-linked-etag={v}"));
    }
    for name in ["x-goog-hash", "repr-digest"] {
        for v in h.get_all(name).iter().filter_map(|v| v.to_str().ok()) {
            for part in v.split(',') {
                if let Some((algo, value)) = part.trim().split_once('=') {
                    let algo = algo.trim().to_ascii_lowercase();
                    let value = value.trim().trim_matches(':');
                    if !algo.is_empty() && !value.is_empty() {
                        found.push(format!("{name}:{algo}={value}"));
                    }
                }
            }
        }
    }
    found
}

fn header_str(h: &HeaderMap, name: header::HeaderName) -> Option<&str> {
    h.get(name).and_then(|v| v.to_str().ok())
}

pub(crate) fn is_bot_check(status: StatusCode, h: &HeaderMap) -> bool {
    status == StatusCode::FORBIDDEN
        && (h
            .get("cf-mitigated")
            .is_some_and(|v| v.as_bytes().eq_ignore_ascii_case(b"challenge"))
            || (header_str(h, header::SERVER)
                .is_some_and(|s| s.trim().eq_ignore_ascii_case("AkamaiGHost"))
                && is_web_page(h)))
}

#[cfg(test)]
mod bot_check_tests {
    use super::*;

    fn headers(pairs: &[(&'static str, &'static str)]) -> HeaderMap {
        let mut h = HeaderMap::new();
        for (k, v) in pairs {
            h.insert(*k, header::HeaderValue::from_static(v));
        }
        h
    }

    #[test]
    fn bot_checks_are_cloudflares_challenge_and_akamais_edge_page() {
        let forbidden = StatusCode::FORBIDDEN;
        assert!(is_bot_check(
            forbidden,
            &headers(&[("cf-mitigated", "challenge")])
        ));
        let akamai = headers(&[("server", "AkamaiGHost"), ("content-type", "text/html")]);
        assert!(is_bot_check(forbidden, &akamai));
        assert!(!is_bot_check(StatusCode::NOT_FOUND, &akamai));
        assert!(!is_bot_check(
            forbidden,
            &headers(&[
                ("server", "AkamaiGHost"),
                ("content-type", "application/pdf")
            ])
        ));
        assert!(!is_bot_check(
            forbidden,
            &headers(&[("server", "nginx"), ("content-type", "text/html")])
        ));
        assert!(!is_bot_check(forbidden, &HeaderMap::new()));
    }

    #[test]
    fn sec_fetch_site_classifies_origin_site_and_cross() {
        let target = Url::parse("https://video.cizgivedizi.net/abc").unwrap();
        let same_site = Url::parse("https://cizgivedizi.net/dizi/bluey").unwrap();
        let same_origin = Url::parse("https://video.cizgivedizi.net/player").unwrap();
        let cross_site = Url::parse("https://example.com/watch").unwrap();

        assert_eq!(sec_fetch_site(Some(&same_origin), &target), "same-origin");
        assert_eq!(sec_fetch_site(Some(&same_site), &target), "same-site");
        assert_eq!(sec_fetch_site(Some(&cross_site), &target), "cross-site");
        assert_eq!(sec_fetch_site(None, &target), "none");
    }

    #[test]
    fn with_media_sec_fetch_sets_browser_media_headers() {
        let target = Url::parse("https://video.cizgivedizi.net/abc").unwrap();
        let mut h = HeaderMap::new();
        h.insert(
            header::REFERER,
            HeaderValue::from_static("https://cizgivedizi.net/dizi/bluey"),
        );
        let out = with_media_sec_fetch(&h, None, &target);
        assert_eq!(out.get("sec-fetch-site").unwrap(), "same-site");
        assert_eq!(out.get("sec-fetch-mode").unwrap(), "no-cors");
        assert_eq!(out.get("sec-fetch-dest").unwrap(), "video");
    }
}

pub(crate) fn is_web_page(h: &HeaderMap) -> bool {
    h.get(header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .is_some_and(is_web_page_type)
}

pub fn sec_fetch_site(origin: Option<&Url>, target: &Url) -> &'static str {
    let Some(from) = origin else {
        return "none";
    };
    let (Some(fh), Some(th)) = (from.host_str(), target.host_str()) else {
        return "cross-site";
    };
    let fh = fh.to_ascii_lowercase();
    let th = th.to_ascii_lowercase();
    if from.scheme() == target.scheme()
        && fh == th
        && from.port_or_known_default() == target.port_or_known_default()
    {
        return "same-origin";
    }
    if matches!(from.scheme(), "http" | "https")
        && from.scheme() == target.scheme()
        && registrable_domain(&fh) == registrable_domain(&th)
    {
        return "same-site";
    }
    "cross-site"
}

pub fn registrable_domain(host: &str) -> &str {
    let host = host.trim_end_matches('.');
    let mut parts = host.rsplit('.');
    let Some(tld) = parts.next() else {
        return host;
    };
    let Some(sld) = parts.next() else {
        return host;
    };
    let two_part_tld =
        tld.len() == 2 && matches!(sld, "co" | "com" | "org" | "net" | "edu" | "gov" | "ac");
    let keep = if two_part_tld { 3 } else { 2 };
    let mut dots = 0;
    for (idx, b) in host.bytes().enumerate().rev() {
        if b == b'.' {
            dots += 1;
            if dots == keep {
                return &host[idx + 1..];
            }
        }
    }
    host
}

fn with_media_sec_fetch(headers: &HeaderMap, page: Option<&Url>, target: &Url) -> HeaderMap {
    let mut out = headers.clone();
    let referer = header_str(headers, header::REFERER).and_then(|r| Url::parse(r).ok());
    let site = sec_fetch_site(referer.as_ref().or(page), target);
    if !out.contains_key("sec-fetch-site") {
        out.insert(
            header::HeaderName::from_static("sec-fetch-site"),
            HeaderValue::from_static(site),
        );
    }
    if !out.contains_key("sec-fetch-mode") {
        out.insert(
            header::HeaderName::from_static("sec-fetch-mode"),
            HeaderValue::from_static("no-cors"),
        );
    }
    if !out.contains_key("sec-fetch-dest") {
        out.insert(
            header::HeaderName::from_static("sec-fetch-dest"),
            HeaderValue::from_static("video"),
        );
    }
    out
}

fn is_web_page_type(content_type: &str) -> bool {
    let mime = content_type.split(';').next().unwrap_or("").trim();
    mime.eq_ignore_ascii_case("text/html") || mime.eq_ignore_ascii_case("application/xhtml+xml")
}

pub(crate) fn named(h: &HeaderMap) -> bool {
    h.contains_key(header::CONTENT_DISPOSITION)
}

fn dest_name(dest: &Destination) -> Option<&str> {
    match dest {
        Destination::File(p) | Destination::Free(p) => p.file_name().and_then(|n| n.to_str()),
        Destination::Dir(_) => None,
    }
}

const FILE_EXTENSIONS: &[&str] = &[
    "doc",
    "docx",
    "docm",
    "dot",
    "dotx",
    "xls",
    "xlsx",
    "xlsm",
    "xlsb",
    "ppt",
    "pptx",
    "pps",
    "ppsx",
    "odt",
    "ods",
    "odp",
    "rtf",
    "pdf",
    "epub",
    "mobi",
    "djvu",
    "zip",
    "rar",
    "7z",
    "gz",
    "tgz",
    "bz2",
    "xz",
    "zst",
    "tar",
    "cab",
    "arj",
    "lz",
    "lzh",
    "exe",
    "msi",
    "msix",
    "msixbundle",
    "appx",
    "apk",
    "deb",
    "rpm",
    "appimage",
    "dmg",
    "pkg",
    "jar",
    "iso",
    "img",
    "vhd",
    "vhdx",
    "mp3",
    "m4a",
    "aac",
    "flac",
    "wav",
    "wma",
    "ogg",
    "opus",
    "mp4",
    "m4v",
    "mkv",
    "avi",
    "mov",
    "wmv",
    "flv",
    "webm",
    "mpg",
    "mpeg",
    "jpg",
    "jpeg",
    "png",
    "gif",
    "bmp",
    "webp",
    "tif",
    "tiff",
    "psd",
    "torrent",
];

const PAGE_LIKE_EXTENSIONS: &[&str] = &["doc", "dot", "xls", "ppt", "pps"];

const PAGE_EXTENSIONS: &[&str] = &["htm", "html", "xhtml", "shtml"];

fn extension_in(name: &str, list: &[&str]) -> bool {
    Path::new(name)
        .extension()
        .and_then(|e| e.to_str())
        .is_some_and(|e| list.iter().any(|x| e.eq_ignore_ascii_case(x)))
}

fn expects_other_file(
    expected_type: Option<&str>,
    expected_size: Option<u64>,
    name: Option<&str>,
    url: &Url,
) -> bool {
    if let Some(t) = expected_type.map(str::trim).filter(|t| !t.is_empty()) {
        return !is_web_page_type(t);
    }
    let name = name.map_or_else(|| naming::file_name(None, url), str::to_owned);
    extension_in(&name, FILE_EXTENSIONS)
        || (expected_size.is_some_and(|n| n > PAGE_PEEK as u64)
            && !extension_in(&name, PAGE_EXTENSIONS))
}

const FILE_TYPES: &[&str] = &[
    "application/zip",
    "application/x-zip-compressed",
    "application/x-rar-compressed",
    "application/x-rar",
    "application/vnd.rar",
    "application/x-7z-compressed",
    "application/gzip",
    "application/x-gzip",
    "application/x-tar",
    "application/x-bzip2",
    "application/x-xz",
    "application/zstd",
    "application/x-zstd",
    "application/pdf",
    "application/epub+zip",
    "application/x-msdownload",
    "application/x-msdos-program",
    "application/x-dosexec",
    "application/vnd.microsoft.portable-executable",
    "application/x-msi",
    "application/x-ms-installer",
    "application/vnd.android.package-archive",
    "application/x-iso9660-image",
    "application/x-cd-image",
    "application/x-apple-diskimage",
    "application/vnd.debian.binary-package",
    "application/x-debian-package",
    "application/x-rpm",
    "application/x-redhat-package-manager",
    "application/java-archive",
    "application/x-bittorrent",
];

fn never_a_page(expected_type: Option<&str>, name: &str) -> bool {
    let expected = expected_type.map(str::trim).filter(|t| !t.is_empty());
    if expected.is_some_and(is_web_page_type) {
        return false;
    }
    if extension_in(name, FILE_EXTENSIONS) {
        return !extension_in(name, PAGE_LIKE_EXTENSIONS);
    }
    !extension_in(name, PAGE_EXTENSIONS)
        && expected.is_some_and(|t| {
            let mime = t
                .split(';')
                .next()
                .unwrap_or("")
                .trim()
                .to_ascii_lowercase();
            match mime.split_once('/') {
                Some(("image", sub)) => sub != "svg+xml",
                Some(("audio" | "video", _)) => true,
                _ => {
                    FILE_TYPES.contains(&mime.as_str())
                        || mime.starts_with("application/vnd.openxmlformats-officedocument.")
                        || mime.starts_with("application/vnd.oasis.opendocument.")
                }
            }
        })
}

const PAGE_SNIFF_BYTES: usize = 1024;

async fn peek(
    mut body: Body,
    want: usize,
    cancel: &CancellationToken,
) -> Result<(Body, Bytes), Error> {
    let mut seen: Vec<u8> = Vec::new();
    while seen.len() < want {
        let next = tokio::select! {
            _ = cancel.cancelled() => return Err(Error::Cancelled),
            n = body.chunk() => n?,
        };
        match next {
            Some(c) => seen.extend_from_slice(&c),
            None => break,
        }
    }
    let seen = Bytes::from(seen);
    Ok((Body::Prefixed(Some(seen.clone()), Box::new(body)), seen))
}

async fn not_a_page(body: Body, cancel: &CancellationToken) -> Result<Body, Error> {
    let (body, first) = peek(body, PAGE_SNIFF_BYTES, cancel).await?;
    if sniffs_as_html(&first) {
        return Err(Error::GotWebPage);
    }
    Ok(body)
}

fn sniffs_as_html(body: &[u8]) -> bool {
    let body = body.strip_prefix(b"\xEF\xBB\xBF").unwrap_or(body);
    let start = body
        .iter()
        .position(|b| !b.is_ascii_whitespace())
        .unwrap_or(body.len());
    let head: Vec<u8> = body[start..]
        .iter()
        .take(16)
        .map(u8::to_ascii_lowercase)
        .collect();
    [
        "<!doctype html",
        "<html",
        "<head",
        "<body",
        "<title",
        "<meta",
        "<script",
        "<!--",
    ]
    .iter()
    .any(|t| head.starts_with(t.as_bytes()))
}

fn expects_web_page(dest: &Path, content_type: Option<&str>) -> bool {
    content_type.is_some_and(is_web_page_type)
        || dest
            .file_name()
            .and_then(|n| n.to_str())
            .is_some_and(|n| extension_in(n, PAGE_EXTENSIONS))
}

#[cfg(test)]
mod web_page_tests {
    use super::*;

    fn url(u: &str) -> Url {
        u.parse().unwrap()
    }

    #[test]
    fn a_file_is_expected_by_type_name_or_announced_size() {
        let link = url("https://drop.example/dl/AbC123");
        assert!(expects_other_file(
            Some("application/zip"),
            None,
            None,
            &link
        ));
        assert!(!expects_other_file(
            Some("text/html; charset=utf-8"),
            Some(300 << 20),
            Some("KtK.zip"),
            &link
        ));
        assert!(expects_other_file(None, None, Some("KtK.zip"), &link));
        assert!(expects_other_file(
            None,
            None,
            None,
            &url("https://host.example/cedbo/hwinfo_8.60.zip")
        ));
        assert!(!expects_other_file(None, None, None, &link));
        assert!(expects_other_file(None, Some(320 << 20), None, &link));
        assert!(!expects_other_file(None, Some(40 << 10), None, &link));
        assert!(!expects_other_file(
            None,
            Some(320 << 20),
            Some("big.html"),
            &link
        ));
    }

    #[test]
    fn archives_programs_and_media_are_never_pages() {
        for name in [
            "KtK.zip",
            "a.RAR",
            "x.7z",
            "setup.exe",
            "disk.iso",
            "v.mp4",
            "b.pdf",
        ] {
            assert!(never_a_page(None, name), "{name}");
        }
        for name in [
            "report.xls",
            "letter.doc",
            "deck.ppt",
            "page.html",
            "AbC123",
            "x.bin",
        ] {
            assert!(!never_a_page(None, name), "{name}");
        }
        for t in [
            "application/zip",
            "application/x-rar-compressed",
            "video/mp4",
            "image/png",
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        ] {
            assert!(never_a_page(Some(t), "AbC123"), "{t}");
        }
        for t in [
            "application/octet-stream",
            "image/svg+xml",
            "text/plain",
            "",
        ] {
            assert!(!never_a_page(Some(t), "AbC123"), "{t}");
        }
        assert!(!never_a_page(Some("text/html"), "KtK.zip"));
        assert!(!never_a_page(
            Some("application/vnd.ms-excel"),
            "report.xls"
        ));
    }

    #[test]
    fn a_pages_first_bytes_are_told_from_a_files() {
        for page in [
            &b"<!DOCTYPE html><html>"[..],
            b"\r\n\r\n   <html lang=ru>",
            b"\xEF\xBB\xBF<!-- generated --><!doctype html>",
            b"<HEAD><meta charset=utf-8>",
            b"<script>location='x'</script>",
        ] {
            assert!(sniffs_as_html(page), "{page:?}");
        }
        for file in [
            &b"PK\x03\x04\x14\0"[..],
            b"Rar!\x1a\x07\x01\0",
            b"MZ\x90\0",
            b"%PDF-1.7",
            b"",
            b"   ",
            b"<?xml version=\"1.0\"?><svg",
        ] {
            assert!(!sniffs_as_html(file), "{file:?}");
        }
    }

    fn answer(chunks: &[&'static [u8]]) -> Body {
        let stream = futures::stream::iter(
            chunks
                .iter()
                .map(|c| Ok::<_, std::io::Error>(Bytes::from_static(c)))
                .collect::<Vec<_>>(),
        );
        let resp = http::Response::new(reqwest::Body::wrap_stream(stream));
        Body::Http(Response::from(resp))
    }

    async fn all(mut body: Body) -> Vec<u8> {
        let mut out = Vec::new();
        while let Some(c) = body.chunk().await.unwrap() {
            out.extend_from_slice(&c);
        }
        out
    }

    #[tokio::test]
    async fn not_a_page_keeps_a_files_bytes() {
        let cancel = CancellationToken::new();
        let page = answer(&[
            b"\r\n",
            b"\r\n  ",
            b"<!doctype html><title>Wait 30 s</title>",
        ]);
        assert!(matches!(
            not_a_page(page, &cancel).await,
            Err(Error::GotWebPage)
        ));
        let mut file: Vec<u8> = (0..5000u32).map(|i| (i % 251) as u8).collect();
        file[..4].copy_from_slice(b"PK\x03\x04");
        let leaked: &'static [u8] = Box::leak(file.clone().into_boxed_slice());
        let body = answer(&[&leaked[..4], &leaked[4..700], &leaked[700..]]);
        let kept = not_a_page(body, &cancel).await.unwrap();
        assert_eq!(all(kept).await, file);
        let short = not_a_page(answer(&[b"Rar!"]), &cancel).await.unwrap();
        assert_eq!(all(short).await, b"Rar!");
    }

    #[test]
    fn an_answer_far_smaller_than_the_browsers_file_is_not_it() {
        let page = PAGE_PEEK as u64;
        let report = 123_365_000;
        assert!(matches!(
            not_the_file(Some(report), 4_762),
            Err(Error::NotTheFile {
                size: 123_365_000,
                sent: 4_762
            })
        ));
        assert!(not_the_file(Some(report), 0).is_err(), "an empty answer");
        assert!(not_the_file(Some(page + 1), page).is_err());
        assert!(not_the_file(Some(report), report).is_ok());
        assert!(not_the_file(Some(report), report - (5 << 20)).is_ok());
        assert!(not_the_file(Some(page + 1), page + 1).is_ok());
        assert!(not_the_file(Some(page), 10).is_ok());
        assert!(not_the_file(Some(40 << 10), 4_762).is_ok());
        assert!(not_the_file(None, 0).is_ok());
    }

    #[test]
    fn an_answers_size_by_its_status() {
        let mut h = HeaderMap::new();
        assert_eq!(answer_size(StatusCode::OK, &h, Some(4_762)), Some(4_762));
        assert_eq!(answer_size(StatusCode::OK, &h, None), None);
        h.insert(
            header::CONTENT_RANGE,
            HeaderValue::from_static("bytes 0-1023/123365000"),
        );
        assert_eq!(
            answer_size(StatusCode::PARTIAL_CONTENT, &h, Some(1024)),
            Some(123_365_000)
        );
        h.insert(
            header::CONTENT_RANGE,
            HeaderValue::from_static("bytes 0-1023/*"),
        );
        assert_eq!(
            answer_size(StatusCode::PARTIAL_CONTENT, &h, Some(1024)),
            None
        );
        assert_eq!(answer_size(StatusCode::NO_CONTENT, &h, Some(0)), None);
    }

    #[tokio::test]
    async fn a_chunked_answer_is_read_as_far_as_a_page() {
        let cancel = CancellationToken::new();
        let big = Some(123_365_000);
        let json: &'static [u8] = b"{\"zt\":0,\"info\":\"link expired\"}";
        assert!(matches!(
            not_short(answer(&[&json[..5], &json[5..]]), big, &cancel).await,
            Err(Error::NotTheFile { sent: 30, .. })
        ));
        assert!(matches!(
            not_short(answer(&[]), big, &cancel).await,
            Err(Error::NotTheFile { sent: 0, .. })
        ));
        let file: Vec<u8> = (0..(PAGE_PEEK as u32 + 5000))
            .map(|i| (i % 251) as u8)
            .collect();
        let leaked: &'static [u8] = Box::leak(file.clone().into_boxed_slice());
        let body = answer(&[&leaked[..100], &leaked[100..70_000], &leaked[70_000..]]);
        let kept = not_short(body, big, &cancel).await.unwrap();
        assert_eq!(all(kept).await, file);
        let small = not_short(answer(&[json]), Some(40 << 10), &cancel)
            .await
            .unwrap();
        assert_eq!(all(small).await, json);
        let none = not_short(answer(&[json]), None, &cancel).await.unwrap();
        assert_eq!(all(none).await, json);
    }
}

async fn receive(
    ctx: &Ctx,
    id: WorkerId,
    mut body: Body,
    from: u64,
    to: u64,
    mut verify: u64,
    whole: bool,
) -> Result<Received, Error> {
    ctx.shared.conn(id, |c| c.status = ConnStatus::Receiving);
    let mut out = Writer::new(ctx, id, from);
    let mut pace = match ctx.probe_answered.filter(|_| whole) {
        Some(answered) => Pace::since(answered),
        None => Pace::new(),
    };
    let mut checked = std::time::Instant::now();
    let mut look_up = tokio::time::interval(LOOK_UP_EVERY);
    look_up.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
    loop {
        let next = {
            let mut read = std::pin::pin!(body.chunk());
            loop {
                tokio::select! {
                    _ = ctx.cancel.cancelled() => break None,
                    n = &mut read => break Some(n),
                    _ = look_up.tick() => {
                        if out.pending() > 0
                            && let Some(end) = out.step(&mut pace).await?
                        {
                            return Ok(Received::Complete(end));
                        }
                        if ctx.shared.wanted.over(id) {
                            return Ok(match out.finish(&mut pace).await? {
                                Some(end) => Received::Complete(end),
                                None => Received::Lost,
                            });
                        }
                        if minds_slowness(ctx)
                            && !disk_sets_the_pace(ctx)
                            && ctx.shared.with_planner(|p| p.stalled(id))
                        {
                            return match out.finish(&mut pace).await? {
                                Some(end) => Ok(Received::Complete(end)),
                                None => Err(Error::SlowConnection),
                            };
                        }
                    }
                }
            }
        };
        let Some(next) = next else {
            drop(body);
            out.finish(&mut pace).await?;
            return Err(Error::Cancelled);
        };
        let (ended, err, complete) = match next {
            Ok(Some(mut chunk)) => {
                if verify > 0 {
                    let k = verify.min(chunk.len() as u64);
                    let (file, at) = (ctx.file.clone(), from - verify);
                    let disk = tokio::task::spawn_blocking(move || read_at(&file, at, k as usize))
                        .await
                        .expect("reader panicked")?;
                    if disk[..] != chunk[..k as usize] {
                        out.finish(&mut pace).await?;
                        return Err(Error::FileChanged);
                    }
                    verify -= k;
                    chunk = chunk.slice(k as usize..);
                    if chunk.is_empty() {
                        continue;
                    }
                }
                let want = chunk.len() as u64;
                let paid = async {
                    ctx.shared.limiter.acquire(want).await;
                    if let Some(g) = &ctx.opts.global {
                        g.acquire(want).await;
                    }
                };
                let stopped = tokio::select! {
                    _ = ctx.cancel.cancelled() => true,
                    _ = paid => false,
                };
                if stopped {
                    drop(body);
                    out.finish(&mut pace).await?;
                    return Err(Error::Cancelled);
                }
                let at = out.next();
                let keep_reading = whole && ctx.ranges.load(Ordering::SeqCst) != RANGES_YES;
                let claimed = ctx.shared.with_planner(|p| {
                    let Claim::Granted(mut n) = p.claim(id, at, want) else {
                        return None;
                    };
                    while keep_reading && n < want && p.absorb_next(id) {
                        match p.claim(id, at + n, want - n) {
                            Claim::Granted(m) => n += m,
                            Claim::Lost => break,
                        }
                    }
                    let full =
                        p.room(id, at + n) == Some(0) && !(keep_reading && p.absorb_next(id));
                    Some((n, full))
                });
                let refund = |n: u64| {
                    ctx.shared.limiter.refund(n);
                    if let Some(g) = &ctx.opts.global {
                        g.refund(n);
                    }
                };
                let Some((n, full)) = claimed else {
                    refund(want);
                    out.finish(&mut pace).await?;
                    return Ok(Received::Lost);
                };
                if n < want {
                    refund(want - n);
                }
                if pace.received == 0
                    && n > 0
                    && let Some(limits) = &ctx.opts.host_limits
                {
                    let now = ctx.shared.with_planner(|p| p.receiving_workers()) as u32;
                    limits.working(ctx.target().url.host_str().unwrap_or(""), now);
                }
                out.push(&chunk[..n as usize]);
                pace.received += n;
                ctx.shared.received.fetch_add(n, Ordering::Relaxed);
                if checked.elapsed() >= Duration::from_millis(500) {
                    checked = std::time::Instant::now();
                    ctx.shared.conn(id, |c| c.speed = pace.speed());
                    note_best(ctx, &pace);
                    if should_shed(ctx, id, &pace, out.next()) {
                        out.finish(&mut pace).await?;
                        return Err(Error::SlowConnection);
                    }
                    if ctx.shared.wanted.over(id) {
                        return Ok(match out.finish(&mut pace).await? {
                            Some(end) => Received::Complete(end),
                            None => Received::Lost,
                        });
                    }
                }
                if full {
                    (false, None, None)
                } else {
                    match out.step(&mut pace).await? {
                        Some(end) => (false, None, Some(end)),
                        None => continue,
                    }
                }
            }
            Err(e) => (true, Some(e), None),
            Ok(None) => (true, None, None),
        };
        let complete = match complete {
            Some(end) => Some(end),
            None => out.finish(&mut pace).await?,
        };
        match complete {
            Some(end) => {
                note_best(ctx, &pace);
                if err.is_none() && (out.pos >= to || matches!(body, Body::Ftp(_))) {
                    tokio::select! {
                        _ = ctx.cancel.cancelled() => {}
                        () = body.done(ended) => {}
                    }
                }
                return Ok(Received::Complete(end));
            }
            None if ended && err.is_none() && out.pos >= to && ctx.opts.cap().is_some() => {
                return Ok(Received::More(out.pos));
            }
            None if ended => return Err(err.unwrap_or(Error::ShortBody)),
            None => {}
        }
    }
}

struct Writer<'a> {
    ctx: &'a Ctx,
    id: WorkerId,
    pos: u64,
    writing: Option<Writing>,
    queue: std::collections::VecDeque<Vec<u8>>,
    queued: u64,
    buf: Vec<u8>,
    spare: Vec<Vec<u8>>,
    closed_at: std::time::Instant,
    real_disk: Duration,
}

struct Writing {
    task: tokio::task::JoinHandle<(io::Result<Vec<Vec<u8>>>, Duration)>,
    bytes: u64,
    batches: usize,
}

impl<'a> Writer<'a> {
    fn new(ctx: &'a Ctx, id: WorkerId, from: u64) -> Self {
        Writer {
            ctx,
            id,
            pos: from,
            writing: None,
            queue: Default::default(),
            queued: 0,
            buf: Vec::new(),
            spare: Vec::new(),
            closed_at: std::time::Instant::now(),
            real_disk: Duration::ZERO,
        }
    }

    fn pending(&self) -> u64 {
        self.writing.as_ref().map_or(0, |w| w.bytes) + self.queued + self.buf.len() as u64
    }

    fn in_memory(&self) -> u64 {
        in_memory(
            self.writing.as_ref().map_or(0, |w| w.batches),
            self.queue.len(),
            self.buf.capacity(),
        )
    }

    fn next(&self) -> u64 {
        self.pos + self.pending()
    }

    fn push(&mut self, mut data: &[u8]) {
        self.ctx
            .shared
            .held
            .fetch_add(data.len() as u64, Ordering::Relaxed);
        while !data.is_empty() {
            if self.buf.capacity() == 0 {
                self.buf = self
                    .spare
                    .pop()
                    .unwrap_or_else(|| Vec::with_capacity(BATCH));
            }
            let n = (BATCH - self.buf.len()).min(data.len());
            self.buf.extend_from_slice(&data[..n]);
            data = &data[n..];
            if self.buf.len() == BATCH {
                self.close();
            }
        }
    }

    async fn step(&mut self, pace: &mut Pace) -> Result<Option<u64>, Error> {
        if self.writing.as_ref().is_some_and(|w| w.task.is_finished())
            && let Some(end) = self.wait().await?
        {
            return Ok(Some(end));
        }
        if self.closed_at.elapsed() >= FLUSH_EVERY {
            self.close();
        }
        if self.writing.is_some() && self.in_memory() >= hold_cap(self.ctx) {
            let began = std::time::Instant::now();
            self.real_disk = Duration::ZERO;
            self.on_disk(true);
            let done = self.wait().await;
            self.on_disk(false);
            pace.waited(self.ctx, began.elapsed(), self.real_disk);
            if let Some(end) = done? {
                return Ok(Some(end));
            }
        }
        if self.writing.is_none() {
            self.send();
        }
        Ok(None)
    }

    async fn finish(&mut self, pace: &mut Pace) -> Result<Option<u64>, Error> {
        let began = std::time::Instant::now();
        self.real_disk = Duration::ZERO;
        self.close();
        self.on_disk(true);
        let mut end = None;
        let done = loop {
            match self.wait().await {
                Ok(e) => end = e.or(end),
                Err(e) => break Err(e),
            }
            if self.queue.is_empty() {
                break Ok(end);
            }
            self.send();
        };
        self.on_disk(false);
        pace.waited(self.ctx, began.elapsed(), self.real_disk);
        done
    }

    fn on_disk(&self, waiting: bool) {
        self.ctx
            .shared
            .with_planner(|p| p.disk_wait(self.id, waiting));
    }

    fn close(&mut self) {
        self.closed_at = std::time::Instant::now();
        if !self.buf.is_empty() {
            let batch = std::mem::take(&mut self.buf);
            debug_assert_eq!(batch.capacity(), BATCH, "a batch never grows");
            self.queued += batch.len() as u64;
            self.queue.push_back(batch);
        }
    }

    fn send(&mut self) {
        debug_assert!(self.writing.is_none());
        let most = WRITE_MAX.min((hold_cap(self.ctx) / 2) as usize);
        let mut batches = Vec::new();
        let mut n = 0;
        while let Some(next) = self.queue.front()
            && (batches.is_empty() || n + next.len() <= most)
        {
            n += next.len();
            batches.extend(self.queue.pop_front());
        }
        if batches.is_empty() {
            return;
        }
        let n = n as u64;
        self.queued -= n;
        let count = batches.len();
        let (file, at) = (self.ctx.file.clone(), self.pos);
        let slow = self.ctx.opts.slow_disk.clone();
        let task = tokio::task::spawn_blocking(move || {
            let write = || write_batches(&file, at, &batches);
            let (done, real) = match slow {
                Some(disk) => disk.write(n, || on_real_disk(write)),
                None => (write(), Duration::ZERO),
            };
            (done.map(|()| batches), real)
        });
        self.writing = Some(Writing {
            task,
            bytes: n,
            batches: count,
        });
    }

    async fn wait(&mut self) -> Result<Option<u64>, Error> {
        let Some(Writing { task, bytes: n, .. }) = self.writing.take() else {
            return Ok(None);
        };
        let (written, real) = task.await.expect("writer panicked");
        self.real_disk += real;
        self.ctx.shared.held.fetch_sub(n, Ordering::Relaxed);
        let cap = hold_cap(self.ctx);
        for mut batch in written? {
            let kept = self.in_memory() + ((self.spare.len() + 1) * BATCH) as u64;
            if self.spare.len() < SPARE_MAX && kept <= cap {
                batch.clear();
                self.spare.push(batch);
            }
        }
        self.pos += n;
        self.ctx.shared.received(self.id, n);
        Ok(self
            .ctx
            .shared
            .with_planner(|p| p.commit(self.id, self.pos)))
    }
}

impl Drop for Writer<'_> {
    fn drop(&mut self) {
        let left = self.pending();
        self.ctx.shared.held.fetch_sub(left, Ordering::Relaxed);
    }
}

fn hold_cap(ctx: &Ctx) -> u64 {
    let connections = ctx
        .shared
        .wanted
        .get()
        .unwrap_or_else(|| ctx.opts.connections());
    (hold_budget(&ctx.shared) / u64::from(connections.max(1))).max(2 * BATCH as u64)
}

fn hold_budget(shared: &Shared) -> u64 {
    budget(
        shared.ceiling.load(Ordering::Relaxed),
        shared.flushing.load(Ordering::Relaxed),
    )
}

fn budget(ceiling: u64, flushing: bool) -> u64 {
    if flushing {
        ceiling
    } else {
        ceiling.min(HOLD_STEADY)
    }
}

fn hold_ceiling(free: Option<u64>) -> u64 {
    free.map_or(HOLD_MAX, |f| (f / FREE_SHARE).clamp(HOLD_STEADY, HOLD_MAX))
}

fn in_memory(writing: usize, queued: usize, filling: usize) -> u64 {
    ((writing + queued) * BATCH + filling) as u64
}

struct Pace {
    started: std::time::Instant,
    received: u64,
    on_disk: Duration,
}

impl Pace {
    fn new() -> Self {
        Pace::since(std::time::Instant::now())
    }

    fn since(started: std::time::Instant) -> Self {
        Pace {
            started,
            received: 0,
            on_disk: Duration::ZERO,
        }
    }

    fn speed(&self) -> u64 {
        rate(self.received, self.started.elapsed())
    }

    fn on_net(&self) -> Duration {
        self.started.elapsed().saturating_sub(self.on_disk)
    }

    fn net_speed(&self) -> u64 {
        rate(self.received, self.on_net())
    }

    fn waited(&mut self, ctx: &Ctx, d: Duration, real: Duration) {
        self.on_disk += d;
        if d.saturating_sub(real) >= DISK_HELD {
            *ctx.shared.disk_held.lock().unwrap() = Some(std::time::Instant::now());
        }
    }
}

fn rate(bytes: u64, d: Duration) -> u64 {
    let secs = d.as_secs_f64();
    if secs > 0.0 {
        (bytes as f64 / secs) as u64
    } else {
        u64::MAX
    }
}

fn note_best(ctx: &Ctx, pace: &Pace) {
    if let Some(speed) = yardstick(pace.received, pace.started.elapsed()) {
        ctx.shared.best_speed.fetch_max(speed, Ordering::Relaxed);
    }
    note_link(&ctx.shared);
}

fn minds_slowness(ctx: &Ctx) -> bool {
    let limited = ctx.shared.limiter.get().is_some()
        || ctx.opts.global.as_ref().is_some_and(|g| g.get().is_some());
    ctx.opts.shed_slow && !limited && ctx.opts.cap().is_none()
}

#[derive(Debug, Default)]
struct LinkMeter {
    since: Option<(std::time::Instant, u64)>,
    best: u64,
}

fn note_link(shared: &Shared) {
    let now = std::time::Instant::now();
    let total = shared.received.load(Ordering::Relaxed);
    let held = *shared.disk_held.lock().unwrap();
    let mut m = shared.link.lock().unwrap();
    let Some((since, then)) = m.since else {
        m.since = Some((now, total));
        return;
    };
    let took = now.saturating_duration_since(since);
    if took < LINK_WINDOW {
        return;
    }
    let disk = held.is_some_and(|t| now.saturating_duration_since(t) < took + LINK_WINDOW);
    if !disk {
        m.best = m.best.max(rate(total.saturating_sub(then), took));
    }
    m.since = Some((now, total));
}

fn shed_bar(one: u64, link: u64, receiving: usize) -> u64 {
    if link == 0 {
        return one;
    }
    one.min(link.max(one) / receiving.max(1) as u64)
}

fn yardstick(received: u64, elapsed: Duration) -> Option<u64> {
    (received >= 256 * 1024 && elapsed >= BEST_AFTER).then(|| rate(received, elapsed))
}

fn disk_sets_the_pace(ctx: &Ctx) -> bool {
    ctx.shared
        .disk_held
        .lock()
        .unwrap()
        .is_some_and(|t| t.elapsed() < SHED_GRACE)
}

fn should_shed(ctx: &Ctx, id: WorkerId, pace: &Pace, at: u64) -> bool {
    if !minds_slowness(ctx) {
        return false;
    }
    let held = ctx.shared.disk_held.lock().unwrap().map(|t| t.elapsed());
    let one = ctx.shared.best_speed.load(Ordering::Relaxed);
    let link = ctx.shared.link.lock().unwrap().best;
    let (left, receiving) = ctx
        .shared
        .with_planner(|p| (p.room(id, at).unwrap_or(0), p.receiving_workers()));
    too_slow(
        pace.net_speed(),
        pace.on_net(),
        shed_bar(one, link, receiving),
        left,
        held,
    )
}

fn too_slow(speed: u64, on_net: Duration, best: u64, left: u64, held: Option<Duration>) -> bool {
    if on_net < SHED_GRACE || held.is_some_and(|ago| ago < SHED_GRACE) {
        return false;
    }
    speed.saturating_mul(SHED_RATIO) < best
        && left as f64 / speed.max(1) as f64 > SHED_LEFT.as_secs_f64()
}

async fn single_stream(
    mut body: Body,
    file: &Arc<File>,
    shared: &Arc<Shared>,
    global: Option<&Limiter>,
    cancel: &CancellationToken,
) -> Result<u64, Error> {
    shared.conn(0, |c| c.status = ConnStatus::Receiving);
    let expected = body.len();
    let endless = expected.is_none();
    let mut pos = 0u64;
    loop {
        let next = tokio::select! {
            biased;
            _ = cancel.cancelled() => return Err(Error::Cancelled),
            _ = shared.keep.cancelled(), if endless => {
                if pos == 0 {
                    return Err(Error::Cancelled);
                }
                shared.kept.store(true, Ordering::Relaxed);
                shared.event(format!("Stopped and kept what arrived: {}", disk::human(pos)));
                break;
            }
            n = body.chunk() => n,
        };
        let Some(chunk) = next? else { break };
        let paid = async {
            shared.limiter.acquire(chunk.len() as u64).await;
            if let Some(g) = global {
                g.acquire(chunk.len() as u64).await;
            }
        };
        tokio::select! {
            biased;
            _ = cancel.cancelled() => return Err(Error::Cancelled),
            _ = shared.keep.cancelled(), if endless => {}
            _ = paid => {}
        }
        let (f, at, n) = (file.clone(), pos, chunk.len() as u64);
        tokio::task::spawn_blocking(move || write_all_at(&f, at, &chunk))
            .await
            .expect("writer panicked")?;
        pos += n;
        let mut v = shared.view.lock().unwrap();
        v.downloaded = pos;
        if let Some(c) = v.connections.first_mut() {
            c.downloaded = pos;
        }
    }
    if expected.is_some_and(|e| e != pos) {
        return Err(Error::ShortBody);
    }
    shared.conn(0, ConnView::finish);
    Ok(pos)
}

fn read_at(file: &File, mut at: u64, len: usize) -> io::Result<Vec<u8>> {
    let mut buf = vec![0u8; len];
    let mut got = 0;
    while got < len {
        #[cfg(windows)]
        let n = std::os::windows::fs::FileExt::seek_read(file, &mut buf[got..], at)?;
        #[cfg(unix)]
        let n = std::os::unix::fs::FileExt::read_at(file, &mut buf[got..], at)?;
        if n == 0 {
            return Err(io::ErrorKind::UnexpectedEof.into());
        }
        got += n;
        at += n as u64;
    }
    Ok(buf)
}

fn write_batches(file: &File, mut at: u64, batches: &[Vec<u8>]) -> io::Result<()> {
    for b in batches {
        write_all_at(file, at, b)?;
        at += b.len() as u64;
    }
    Ok(())
}

fn write_all_at(file: &File, mut at: u64, mut data: &[u8]) -> io::Result<()> {
    while !data.is_empty() {
        #[cfg(windows)]
        let n = std::os::windows::fs::FileExt::seek_write(file, data, at)?;
        #[cfg(unix)]
        let n = std::os::unix::fs::FileExt::write_at(file, data, at)?;
        if n == 0 {
            return Err(io::ErrorKind::WriteZero.into());
        }
        at += n as u64;
        data = &data[n..];
    }
    Ok(())
}

pub(crate) fn parse_content_range(h: &HeaderMap) -> Result<(u64, u64, Option<u64>), Error> {
    let raw = h
        .get(header::CONTENT_RANGE)
        .and_then(|v| v.to_str().ok())
        .unwrap_or("");
    let bad = || Error::BadRange(raw.to_owned());
    let rest = raw.strip_prefix("bytes ").ok_or_else(bad)?;
    let (range, total) = rest.split_once('/').ok_or_else(bad)?;
    let (a, b) = range.split_once('-').ok_or_else(bad)?;
    let a = a.trim().parse().map_err(|_| bad())?;
    let b = b.trim().parse().map_err(|_| bad())?;
    let total = match total.trim() {
        "*" => None,
        t => Some(t.parse().map_err(|_| bad())?),
    };
    Ok((a, b, total))
}

pub(crate) fn retry_after(h: &HeaderMap) -> Option<Duration> {
    let v = h.get(header::RETRY_AFTER)?.to_str().ok()?.trim();
    if let Ok(secs) = v.parse::<u64>() {
        return Some(Duration::from_secs(secs));
    }
    let when = httpdate::parse_http_date(v).ok()?;
    Some(
        when.duration_since(std::time::SystemTime::now())
            .unwrap_or_default(),
    )
}

pub(crate) async fn cancellable<T>(
    cancel: &CancellationToken,
    fut: impl Future<Output = Result<T, Error>>,
) -> Result<T, Error> {
    tokio::select! {
        _ = cancel.cancelled() => Err(Error::Cancelled),
        r = fut => r,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_page_is_asked_once_and_credentials_stay_with_their_host() {
        let page = Url::parse("https://www.example.com/watch/1").unwrap();
        let opts = Options {
            page: Some(page.clone()),
            ..Default::default()
        };
        let mut headers = HeaderMap::new();
        headers.insert(header::REFERER, page.as_str().parse().unwrap());
        headers.insert(header::AUTHORIZATION, "Bearer x".parse().unwrap());
        assert_eq!(pages_of(&opts, &headers), vec![page.clone()]);
        let old = Url::parse("https://files.example.net/f/Film.mkv?token=old").unwrap();
        let link = Url::parse("https://files.example.net/f/Film.mkv?token=new").unwrap();
        assert!(!scoped_headers(&headers, &old, &page).contains_key(header::AUTHORIZATION));
        assert!(scoped_headers(&headers, &old, &link).contains_key(header::AUTHORIZATION));
    }

    #[test]
    fn a_forms_reposts_wait_longer_each_time() {
        let pauses: Vec<u64> = (0..MAX_FORM_POSTS)
            .map(|posts| form_repost_pause(posts).as_millis() as u64)
            .collect();
        assert_eq!(pauses, [0, 500, 1000, 2000, 4000]);
        assert!(form_repost_pause(MAX_FORM_POSTS - 1) <= PAGE_WAIT);
    }

    #[test]
    fn pages_lead_on_as_browsers_read_them() {
        let base = Url::parse("https://site.test/download/abc").unwrap();
        let at = |v: &str| refresh_target(v, &base).map(|(d, u)| (d.as_secs(), u.to_string()));
        assert_eq!(
            at("0; url=https://cdn.test/f.zip"),
            Some((0, "https://cdn.test/f.zip".into()))
        );
        assert_eq!(
            at("5;URL='/get/f.zip'"),
            Some((5, "https://site.test/get/f.zip".into()))
        );
        assert_eq!(
            at("3, next?a=1&amp;b=2"),
            Some((3, "https://site.test/download/next?a=1&b=2".into()))
        );
        assert_eq!(at("600; url=/x").map(|a| a.0), Some(PAGE_WAIT.as_secs()));
        assert_eq!(at("30"), None);
        assert_eq!(at("0; url=abc#top"), None);
        assert_eq!(at("0; url=javascript:alert(1)"), None);
        assert_eq!(at("soon; url=/x"), None);

        let page = |html: &str| meta_refresh(html.as_bytes(), &base).map(|(_, u)| u.to_string());
        assert_eq!(
            page(r#"<html><META HTTP-EQUIV="Refresh" CONTENT="0;URL=/file.zip"></html>"#),
            Some("https://site.test/file.zip".into())
        );
        assert_eq!(
            page("<meta content='2; url=https://cdn.test/a.bin' http-equiv=refresh>"),
            Some("https://cdn.test/a.bin".into())
        );
        assert_eq!(
            page(
                r#"<meta name="description" content="0; url=/x"><meta data-http-equiv="refresh" content="0; url=/y">"#
            ),
            None
        );
        assert_eq!(page("<p>window.location = '/x'</p>"), None);
    }

    #[test]
    fn a_pages_cookies_go_on_with_it() {
        let mut h = HeaderMap::new();
        h.insert(header::COOKIE, HeaderValue::from_static("a=1; session=old"));
        let mut set = HeaderMap::new();
        set.append(
            header::SET_COOKIE,
            HeaderValue::from_static("session=new; Path=/; HttpOnly"),
        );
        set.append(
            header::SET_COOKIE,
            HeaderValue::from_static("xsrf=t; Secure"),
        );
        add_cookies(&mut h, &set_cookies(&set));
        assert_eq!(
            header_str(&h, header::COOKIE),
            Some("a=1; session=new; xsrf=t")
        );
    }

    #[test]
    fn a_flush_starts_only_when_it_should_be_short() {
        let s = Duration::from_secs;
        let at = |took, covered| Synced {
            at: std::time::Instant::now(),
            bytes: 0,
            took,
            covered,
        };
        let (gb, mb) = (1u64 << 30, 1u64 << 20);
        let fast = at(Duration::from_millis(100), 230 * mb);
        assert!(fast.due(230 * mb, 45 * gb, s(2), HOLD_MAX));
        assert!(!fast.due(32 * mb, 45 * gb, s(2), HOLD_MAX));
        assert!(fast.due(32 * mb, 45 * gb, s(30), HOLD_MAX));
        let behind = at(s(2), 230 * mb);
        assert!(!behind.due(230 * mb, 45 * gb, s(2), HOLD_MAX));
        assert!(!behind.due(gb, 45 * gb, s(9), HOLD_MAX));
        assert!(!behind.due(7 * gb, 45 * gb, s(60), HOLD_MAX));
        assert!(behind.due(70 * mb, 45 * gb, s(7), HOLD_MAX));
        assert_eq!(behind.expected(9 * 230 * mb), s(18));
        assert!(!fast.due(230 * mb, 45 * gb, s(2), 0));
        assert!(!at(Duration::from_millis(1500), 11 * mb).due(gb, gb, s(5), HOLD_MAX));
        let after_one = at(Duration::from_millis(800), 48 * mb);
        assert!(!after_one.due(80 * mb, 768 * mb, Duration::from_millis(155), 210 * mb));
        assert!(after_one.due(80 * mb, 768 * mb, s(4), 210 * mb));
    }

    #[test]
    fn a_forced_save_does_not_push_the_next_back() {
        let at = |took| Synced {
            at: std::time::Instant::now(),
            bytes: 0,
            took,
            covered: 24 << 10,
        };
        let (slow, tick) = (Duration::from_millis(500), Duration::from_secs(2));
        assert!(at(forced_gap(true, slow)).due(15 << 20, 24 << 20, tick, HOLD_MAX));
        assert!(!at(forced_gap(false, slow)).due(15 << 20, 24 << 20, tick, HOLD_MAX));
    }

    #[test]
    fn a_late_first_flush_does_not_hold_the_whole_cache() {
        let (gb, mb) = (1u64 << 30, 1u64 << 20);
        let s = Duration::from_secs;
        let fresh = Synced {
            at: std::time::Instant::now(),
            bytes: 0,
            took: Duration::ZERO,
            covered: 0,
        };
        assert!(fresh.due(64 * mb, gb, Duration::from_millis(400), HOLD_MAX));
        assert!(fresh.due(230 * mb, 45 * gb, s(2), HOLD_MAX));
        assert!(!fresh.due(660 * mb, 45 * gb, Duration::from_millis(8600), HOLD_MAX));
        let after_forced = Synced {
            covered: 256 << 10,
            ..fresh
        };
        assert!(!after_forced.due(660 * mb, 45 * gb, Duration::from_millis(8600), HOLD_MAX));
        assert!(fresh.due(660 * mb, 45 * gb, s(66), HOLD_MAX));
        assert!(!fresh.due(64 * mb, 45 * gb, s(2), 0));
        let busy_start = Synced {
            took: s(5),
            ..fresh
        };
        assert!(!busy_start.due(185 * mb, gb, Duration::from_millis(5100), HOLD_MAX));
        assert!(!busy_start.due(228 * mb, gb, Duration::from_millis(5100), HOLD_MAX));
        assert!(busy_start.due(185 * mb, gb, s(15), HOLD_MAX));
        let brief_start = Synced {
            took: Duration::from_millis(500),
            ..fresh
        };
        assert!(brief_start.due(15 * mb, 24 * mb, s(2), HOLD_MAX));
    }

    #[test]
    fn a_busy_start_flushes_only_what_the_memory_covers() {
        use crate::slowdisk::{Clock, SlowDisk};
        let mib = 1u64 << 20;
        let ms = Duration::from_millis;
        let (size, tick) = (512 * mib, ms(100));
        let lasts = |pace: u64| Duration::from_secs_f64(HOLD_MAX as f64 / pace as f64);
        let bytes_in = |pace: u64, d: Duration| (pace as f64 * d.as_secs_f64()) as u64;
        let first_flush = |pace: u64, start: Duration| -> Option<(Duration, Duration)> {
            let now = std::time::Instant::now();
            let clock = Clock::Manual(std::sync::Arc::new(std::sync::Mutex::new(now)));
            let disk = SlowDisk::with_clock(48 * mib, 256 * mib, Duration::ZERO, clock.clone());
            disk.write(240 * mib, || ());
            clock.sleep(start);
            let began = clock.now();
            disk.sync(|| ());
            let took = clock.now() - began;
            let mut bytes = bytes_in(pace, took).min(size);
            disk.write(bytes, || ());
            let synced = Synced {
                at: now,
                bytes: 0,
                took,
                covered: 0,
            };
            let mut elapsed = took;
            while bytes < size {
                clock.sleep(tick);
                elapsed += tick;
                let got = bytes_in(pace, tick).min(size - bytes);
                disk.write(got, || ());
                bytes += got;
                assert_eq!(disk.stats().writes_waited, 0);
                if synced.due(bytes, size, elapsed, HOLD_MAX) {
                    disk.flush(true, || ());
                    return Some((start + elapsed, disk.stats().holds[0]));
                }
            }
            None
        };
        for pace in [8, 16, 24, 30, 36, 40, 44, 46, 48].map(|p| p * mib) {
            for start in [0, 250, 500, 1000, 1500, 2000, 3000, 5000].map(ms) {
                if let Some((at, held)) = first_flush(pace, start) {
                    assert!(
                        held <= lasts(pace).mul_f64(0.75),
                        "{} MiB/s, started after {start:?}: a flush at {at:?} held the writes \
                         {held:?}, the memory lasts {:?}",
                        pace / mib,
                        lasts(pace)
                    );
                }
            }
        }
        assert_eq!(first_flush(48 * mib, Duration::ZERO), None);
        assert_eq!(first_flush(46 * mib, ms(250)), None);
        let (_, held) = first_flush(30 * mib, ms(250)).expect("a flush during the transfer");
        assert!(held < lasts(30 * mib) / 2, "{held:?}");
    }

    #[test]
    fn waiting_for_the_disk_never_makes_a_connection_slow() {
        let mb = 1u64 << 20;
        let (on_net, waited) = (Duration::from_millis(250), Duration::from_secs(8));
        let burst = yardstick(32 * mb, on_net + waited).unwrap();
        assert!(burst < 14 * mb, "{burst}");
        let link = 14 * mb;
        let left = 1 << 30;
        let three = Duration::from_secs(3);
        assert!(too_slow(link, three, rate(32 * mb, on_net), left, None));
        assert!(!too_slow(link, three, burst.max(link), left, None));
        assert_eq!(rate(28 * mb, Duration::from_secs(2)), link);
        assert!(too_slow(mb, three, link, left, None));
        assert!(too_slow(
            mb,
            three,
            link,
            left,
            Some(Duration::from_secs(5))
        ));
        assert!(!too_slow(
            mb,
            three,
            link,
            left,
            Some(Duration::from_secs(1))
        ));
        assert!(!too_slow(mb, Duration::from_secs(1), link, left, None));
        assert!(!too_slow(mb, three, link, mb, None));
        assert_eq!(yardstick(32 * mb, Duration::from_millis(50)), None);
        assert_eq!(yardstick(100 << 10, Duration::from_secs(2)), None);
    }

    #[test]
    fn connections_sharing_a_line_are_measured_against_their_share() {
        let mb = 1u64 << 20;
        let (left, three) = (1 << 30, Duration::from_secs(3));
        let (first, line) = (8 * mb, 8 * mb);
        assert!(too_slow(mb, three, first, left, None), "the old bar");
        let bar = shed_bar(first, line, 8);
        assert_eq!(bar, mb);
        assert!(!too_slow(mb, three, bar, left, None));
        assert!(too_slow(64 << 10, three, bar, left, None), "a crawling one");
        assert_eq!(shed_bar(2 * mb, 16 * mb, 8), 2 * mb);
        assert_eq!(shed_bar(2 * mb, 16 * mb, 2), 2 * mb);
        assert_eq!(shed_bar(first, 0, 8), first);
        let crawl = 1 << 10;
        assert_eq!(shed_bar(first, 3 * crawl, 1), first);
        assert_eq!(shed_bar(first, 3 * crawl, 3), first / 3);
        let end = shed_bar(first, 3 * crawl, 1);
        assert!(too_slow(crawl, three, end, 62 << 10, None), "a last piece");
    }

    #[test]
    fn memory_for_the_disk_follows_the_flush_and_the_free_memory() {
        let mib = 1u64 << 20;
        assert_eq!(hold_ceiling(None), HOLD_MAX);
        assert_eq!(hold_ceiling(Some(16 << 30)), HOLD_MAX);
        assert_eq!(hold_ceiling(Some(1 << 30)), 128 * mib);
        assert_eq!(hold_ceiling(Some(64 * mib)), HOLD_STEADY);
        assert_eq!(budget(HOLD_MAX, false), HOLD_STEADY);
        assert_eq!(budget(HOLD_MAX, true), HOLD_MAX);
        assert_eq!(budget(128 * mib, true), 128 * mib);
        assert_eq!(budget(HOLD_STEADY, true), HOLD_STEADY);
    }

    #[test]
    fn flush_step_scales_with_the_file() {
        assert_eq!(sync_bytes(24 << 20), 3 << 19);
        assert_eq!(sync_bytes(100 << 10), 1 << 20);
        assert_eq!(sync_bytes(10 << 30), 64 << 20);
    }

    #[test]
    fn connections_stay_in_range() {
        let with = |n| Options {
            max_connections: n,
            ..Options::default()
        };
        assert_eq!(with(0).connections(), 1);
        assert_eq!(with(100).connections(), 100);
        assert_eq!(with(5000).connections(), MAX_CONNECTIONS_UNLOCKED);
    }

    #[tokio::test]
    async fn network_errors_read_plainly() {
        let e = reqwest::get("http://127.0.0.1:1/f.bin?token=secret")
            .await
            .unwrap_err();
        let msg = Error::from(e).to_string();
        assert!(
            msg.starts_with("127.0.0.1:1 refused the connection ("),
            "{msg}"
        );
        assert!(
            !msg.contains("os error") && !msg.contains("token") && !msg.contains("f.bin"),
            "{msg}"
        );
    }

    #[test]
    fn retry_after_seconds_or_date() {
        let mut h = HeaderMap::new();
        h.insert(header::RETRY_AFTER, HeaderValue::from_static("7"));
        assert_eq!(retry_after(&h), Some(Duration::from_secs(7)));
        let later = std::time::SystemTime::now() + Duration::from_secs(90);
        h.insert(
            header::RETRY_AFTER,
            HeaderValue::from_str(&httpdate::fmt_http_date(later)).unwrap(),
        );
        let d = retry_after(&h).unwrap();
        assert!(
            d > Duration::from_secs(80) && d <= Duration::from_secs(90),
            "{d:?}"
        );
        h.insert(header::RETRY_AFTER, HeaderValue::from_static("soon"));
        assert_eq!(retry_after(&h), None);
    }

    #[test]
    fn a_busy_server_is_waited_for_while_ours_are_open() {
        let s = Duration::from_secs;
        let opts = Options {
            busy_give_up: Duration::from_millis(200),
            ..Options::default()
        };
        let steps: Vec<_> = (1..=5).map(|t| busy_step(s(1), t)).collect();
        assert_eq!(steps, [s(1), s(2), s(4), s(8), s(15)]);
        for t in 6..40 {
            let w = busy_step(s(1), t);
            assert!(s(15) <= w && w <= s(30), "try {t}: {w:?}");
        }
        let server = "busy-unit-test.invalid:1";
        let ours = crate::hosts::OwnConnection::open(server);
        let mut busy = Busy::default();
        for t in 1..=8 {
            let w = busy
                .next(&opts, server, None)
                .expect("never given up while ours are open");
            assert!(w.wakes);
            if t == 1 {
                assert_eq!(w.most, s(1));
            }
            std::thread::sleep(Duration::from_millis(40));
        }
        let w = busy.next(&opts, server, Some(s(7))).unwrap();
        assert_eq!((w.most, w.wakes), (s(7), false));
        assert_eq!(busy.next(&opts, server, Some(s(600))).unwrap().most, s(60));
        assert_eq!(busy.next(&opts, server, Some(s(0))).unwrap().most, s(1));
        drop(ours);
        assert_eq!(crate::hosts::own_open(server), 0);
        let w = busy
            .next(&opts, server, None)
            .expect("not given up at once");
        assert!(!w.wakes);
        std::thread::sleep(Duration::from_millis(250));
        assert!(busy.next(&opts, server, None).is_none(), "given up");
        busy.reset();
        assert_eq!(busy.next(&opts, server, None).unwrap().most, s(1));
    }

    #[test]
    fn dead_links_are_not_retried() {
        for s in [401, 403, 404, 410, 416] {
            assert!(
                Error::Status(StatusCode::from_u16(s).unwrap()).link_dead(),
                "{s}"
            );
        }
        for s in [500, 502] {
            assert!(
                !Error::Status(StatusCode::from_u16(s).unwrap()).link_dead(),
                "{s}"
            );
        }
        assert!(!Error::Throttled(StatusCode::SERVICE_UNAVAILABLE, None).link_dead());
    }

    #[cfg(windows)]
    #[test]
    fn a_part_a_player_holds_open_still_finishes() {
        use std::os::windows::fs::OpenOptionsExt;
        let dir = tempfile::tempdir().unwrap();
        let part = dir.path().join("v.mkv.mdm.part");
        let to = dir.path().join("v.mkv");
        std::fs::write(&part, b"video").unwrap();
        let player = std::fs::OpenOptions::new()
            .read(true)
            .share_mode(1 | 2)
            .open(&part)
            .unwrap();
        assert!(
            std::fs::rename(&part, &to).is_err(),
            "the player stops a rename"
        );
        assert_eq!(finish_part(&part, &to).unwrap(), Finished::Renamed);
        assert_eq!(std::fs::read(&to).unwrap(), b"video");
        drop(player);
    }

    #[test]
    fn a_part_the_system_wont_let_be_renamed_is_copied_to_its_name() {
        let dir = tempfile::tempdir().unwrap();
        let part = dir.path().join("song.mp3.mdm.part");
        let to = dir.path().join("song.mp3");
        std::fs::write(&part, b"every byte").unwrap();
        let day = std::time::SystemTime::UNIX_EPOCH + Duration::from_secs(1_700_000_000);
        File::options()
            .write(true)
            .open(&part)
            .unwrap()
            .set_times(std::fs::FileTimes::new().set_modified(day))
            .unwrap();
        let eperm = |e: &io::Error| e.raw_os_error() == Some(1);
        let refuse = |_: &Path, _: &Path| Err(io::Error::from_raw_os_error(1));
        let done = finish_part_with(&part, &to, eperm, refuse).unwrap();
        assert_eq!(done, Finished::Copied(to.clone(), false));
        assert_eq!(std::fs::read(&to).unwrap(), b"every byte");
        assert_eq!(std::fs::metadata(&to).unwrap().modified().unwrap(), day);
        assert!(!part.exists(), "the part file went");

        std::fs::write(&part, b"second").unwrap();
        let done = finish_part_with(&part, &to, eperm, refuse).unwrap();
        let other = dir.path().join("song (1).mp3");
        assert_eq!(done, Finished::Copied(other.clone(), false));
        assert_eq!(std::fs::read(&to).unwrap(), b"every byte");
        assert_eq!(std::fs::read(&other).unwrap(), b"second");

        std::fs::write(&part, b"third").unwrap();
        let busy = |_: &Path, _: &Path| Err(io::Error::from_raw_os_error(13));
        let to3 = dir.path().join("three.mp3");
        let e = finish_part_with(&part, &to3, eperm, busy).unwrap_err();
        assert_eq!(e.raw_os_error(), Some(13));
        assert!(!to3.exists() && part.exists());

        #[cfg(not(target_os = "android"))]
        assert!(!owner_refused(&io::Error::from_raw_os_error(1)));
    }

    #[test]
    fn a_server_that_is_down_is_waited_out() {
        let o = Options::default();
        let many = o.max_retries + 3;
        let now = std::time::Instant::now();
        let down = Error::Status(StatusCode::from_u16(523).unwrap());
        assert!(down.transient());
        assert!(keep_trying(&o, many, &down, Some(now)));
        assert!(!Error::Throttled(StatusCode::SERVICE_UNAVAILABLE, None).server_down());
        if let Some(long_ago) = now.checked_sub(DOWN_PATIENCE) {
            assert!(!keep_trying(&o, many, &down, Some(long_ago)));
        }
        let other = Error::Status(StatusCode::from_u16(501).unwrap());
        assert!(keep_trying(&o, o.max_retries, &other, Some(now)));
        assert!(!keep_trying(&o, o.max_retries + 1, &other, Some(now)));
    }

    #[test]
    fn only_passing_failures_are_tried_again_and_the_wait_goes_on_doubling() {
        let net = |kind| Error::Net {
            kind,
            cause: "lab".into(),
        };
        let status = |n| Error::Status(StatusCode::from_u16(n).unwrap());
        for e in [
            net(NetKind::Connect),
            net(NetKind::Timeout),
            net(NetKind::Lost),
            status(502),
            Error::ShortBody,
            Error::Throttled(StatusCode::SERVICE_UNAVAILABLE, None),
        ] {
            assert!(e.transient(), "{e}");
        }
        for e in [
            status(404),
            status(401),
            status(403),
            status(410),
            net(NetKind::Tls),
            Error::DiskFull,
            Error::NoSpace { needed: 2, free: 1 },
            Error::FileChanged,
            Error::Cancelled,
        ] {
            assert!(!e.transient(), "{e}");
        }
        let lost = net(NetKind::Lost);
        assert_eq!(download_retry_wait(&lost, 1), Duration::from_secs(16));
        assert_eq!(download_retry_wait(&lost, 2), Duration::from_secs(30));
        assert_eq!(download_retry_wait(&lost, 9), Duration::from_secs(30));
        let after = Error::Throttled(StatusCode::TOO_MANY_REQUESTS, Some(Duration::from_secs(5)));
        assert_eq!(download_retry_wait(&after, 1), Duration::from_secs(5));
    }

    #[test]
    fn credentials_stay_with_their_host() {
        let mut h = HeaderMap::new();
        h.insert(header::COOKIE, HeaderValue::from_static("sid=1"));
        h.insert(header::AUTHORIZATION, HeaderValue::from_static("Basic x"));
        h.insert(header::REFERER, HeaderValue::from_static("https://site/"));
        let u = |s: &str| Url::parse(s).unwrap();
        let same = scoped_headers(&h, &u("https://site/a"), &u("https://site/b"));
        assert!(same.contains_key(header::COOKIE) && same.contains_key(header::AUTHORIZATION));
        let cdn = scoped_headers(&h, &u("https://site/a"), &u("https://cdn.example/a"));
        assert!(!cdn.contains_key(header::COOKIE) && !cdn.contains_key(header::AUTHORIZATION));
        assert!(
            cdn.contains_key(header::REFERER),
            "non-credential headers stay"
        );
        let down = scoped_headers(&h, &u("https://site/a"), &u("http://site/a"));
        assert!(
            !down.contains_key(header::COOKIE),
            "no credentials over a https -> http downgrade"
        );
        let port = scoped_headers(&h, &u("http://site/a"), &u("http://site:8080/a"));
        assert!(
            !port.contains_key(header::COOKIE),
            "another port is another origin"
        );
    }

    #[test]
    fn a_drive_links_cookies_go_to_drives_own_hosts_only() {
        let mut h = HeaderMap::new();
        h.insert(header::COOKIE, HeaderValue::from_static("SID=1"));
        let u = |s: &str| Url::parse(s).unwrap();
        let link = u("https://drive.google.com/file/d/x/view");
        for to in [
            "https://drive.usercontent.google.com/download?id=x",
            "https://docs.google.com/document/d/x/export",
        ] {
            assert!(
                scoped_headers(&h, &link, &u(to)).contains_key(header::COOKIE),
                "{to}"
            );
        }
        for to in [
            "https://accounts.google.com/ServiceLogin",
            "https://doc-0.docs.googleusercontent.com/export/x",
            "http://drive.usercontent.google.com/download?id=x",
        ] {
            assert!(
                !scoped_headers(&h, &link, &u(to)).contains_key(header::COOKIE),
                "{to}"
            );
        }
    }

    #[test]
    fn an_archive_org_links_cookies_go_to_archive_storage_nodes() {
        let mut h = HeaderMap::new();
        h.insert(
            header::COOKIE,
            HeaderValue::from_static("logged-in-user=user; logged-in-sig=sig"),
        );
        let u = |s: &str| Url::parse(s).unwrap();
        let link = u("https://archive.org/download/sample-item/sample.pdf");
        for to in [
            "https://ia600100.us.archive.org/24/items/sample-item/sample.pdf",
            "https://ia800102.us.archive.org/items/sample-item/sample.pdf",
            "https://dn720303.ca.archive.org/0/items/sample-item/sample.pdf",
        ] {
            assert!(
                scoped_headers(&h, &link, &u(to)).contains_key(header::COOKIE),
                "{to}"
            );
        }
        for to in [
            "https://attacker.example/sample.pdf",
            "https://notarchive.org/download",
            "http://ia600100.us.archive.org/sample.pdf",
        ] {
            assert!(
                !scoped_headers(&h, &link, &u(to)).contains_key(header::COOKIE),
                "{to}"
            );
        }
    }

    #[test]
    fn drive_gets_a_browsers_agent_and_only_drive() {
        let u = |s: &str| Url::parse(s).unwrap();
        let browser = Some(sites::gdrive::USER_AGENT);
        let auto = Options::default();
        assert!(auto.automatic_agent && auto.site_agent());
        for drive in [
            "https://drive.google.com/file/d/x/view",
            "https://drive.usercontent.google.com/download?id=x",
            "http://docs.google.com:8080/document/d/x/export",
        ] {
            assert_eq!(
                request_agent(auto.site_agent(), &u(drive)),
                browser,
                "{drive}"
            );
        }
        for other in [
            "https://example.com/a.zip",
            "https://accounts.google.com/ServiceLogin",
            "https://doc-0.docs.googleusercontent.com/export/x",
            "https://drive.google.com.evil.test/x",
        ] {
            assert_eq!(request_agent(auto.site_agent(), &u(other)), None, "{other}");
        }
        for own in [
            "Mozilla/5.0 Firefox/140.0".to_owned(),
            crate::agent::automatic(),
        ] {
            let mut opts = Options::default();
            opts.speak_as(own);
            assert!(!opts.site_agent());
            assert_eq!(
                request_agent(opts.site_agent(), &u("https://drive.google.com/x")),
                None
            );
        }
        let mut fallback = Options::default();
        fallback.speak_as(crate::agent::IE11_USER_AGENT.to_owned());
        assert!(fallback.site_agent());
    }

    #[test]
    fn content_range() {
        let mut h = HeaderMap::new();
        h.insert(
            header::CONTENT_RANGE,
            HeaderValue::from_static("bytes 0-99/1000"),
        );
        assert_eq!(parse_content_range(&h).unwrap(), (0, 99, Some(1000)));
        h.insert(
            header::CONTENT_RANGE,
            HeaderValue::from_static("bytes 5-9/*"),
        );
        assert_eq!(parse_content_range(&h).unwrap(), (5, 9, None));
        h.insert(
            header::CONTENT_RANGE,
            HeaderValue::from_static("items 0-1/2"),
        );
        assert!(parse_content_range(&h).is_err());
    }
    #[test]
    fn digests_of_reads_the_whole_files_digests() {
        let sha = "6b86e41dfa4757b03e8496a95bf7cb2a3bdf00eda20f1a37b7a2ed3716ffb45a";
        let mut h = HeaderMap::new();
        let mut add = |name: &'static str, v: &str| {
            h.append(name, HeaderValue::from_str(v).unwrap());
        };
        add("x-oss-hash-crc64ecma", "18197294942945379439");
        add("x-cos-hash-crc64ecma", "not-a-number");
        add("x-linked-etag", &sha.to_ascii_uppercase());
        add(
            "x-goog-hash",
            "crc32c=n03x6A==, md5=Ojk9c3dhfxgoKVVHYwFbHQ==",
        );
        add(
            "repr-digest",
            "sha-256=:RK/0qy18MlBSVnWgjwz6lZEWjP/lF5HF9bvEF8FabDg=:",
        );
        add("content-md5", "Ojk9c3dhfxgoKVVHYwFbHQ==");
        add(
            "digest",
            "SHA-256=RK/0qy18MlBSVnWgjwz6lZEWjP/lF5HF9bvEF8FabDg=",
        );
        assert_eq!(
            digests_of(&h),
            [
                "x-oss-hash-crc64ecma=18197294942945379439".to_owned(),
                format!("x-linked-etag={sha}"),
                "x-goog-hash:crc32c=n03x6A==".to_owned(),
                "x-goog-hash:md5=Ojk9c3dhfxgoKVVHYwFbHQ==".to_owned(),
                "repr-digest:sha-256=RK/0qy18MlBSVnWgjwz6lZEWjP/lF5HF9bvEF8FabDg=".to_owned(),
            ]
        );
        let mut h = HeaderMap::new();
        h.insert("x-linked-etag", HeaderValue::from_static("\"abc\""));
        assert!(digests_of(&h).is_empty(), "not a SHA-256");
    }

    fn copy_validators(etag: &str, host: &str, modified: &str) -> Validators {
        Validators::from_response(
            Some(etag),
            Some(modified),
            Some("Wed, 21 Oct 2015 08:00:00 GMT"),
            Some(host),
        )
    }

    #[test]
    fn other_server_copy_accepts_rapidgator_node_rotation() {
        let ours = copy_validators(
            "\"a\"",
            "s1.rapidgator.net",
            "Wed, 21 Oct 2015 07:28:00 GMT",
        );
        let theirs = copy_validators(
            "\"b\"",
            "s2.rapidgator.net",
            "Wed, 21 Oct 2015 07:28:12 GMT",
        );
        let at = Url::parse("https://s2.rapidgator.net/download/token").unwrap();
        assert_ne!(ours.last_modified, theirs.last_modified);
        assert!(is_other_server_copy(&ours, &theirs, &at, true));
        assert!(!is_other_server_copy(&ours, &theirs, &at, false));
        assert!(!is_other_server_copy(&theirs, &theirs, &at, true));
        assert!(!is_other_server_copy(
            &Validators::default(),
            &theirs,
            &at,
            true
        ));
        for etag in [None, Some("W/\"b\""), Some("malformed")] {
            let theirs = Validators::from_response(etag, None, None, at.host_str());
            assert!(!is_other_server_copy(&ours, &theirs, &at, true));
        }
    }

    #[test]
    fn other_server_copy_rejects_generic_mirrors_and_unrelated_hosts() {
        for (old, target) in [
            ("dl1.example.com", "https://dl2.example.com/firmware.bin"),
            (
                "dl1.example.com",
                "https://s2.rapidgator.net/download/token",
            ),
            ("rg.to", "https://s2.rapidgator.net/download/token"),
            (
                "rapidgator.net.example.com",
                "https://s2.rapidgator.net/download/token",
            ),
            (
                "s1.rapidgator.net",
                "https://s2.rapidgator.net.example.com/download/token",
            ),
            (
                "s1.rapidgator.net",
                "https://s2.rapidgator.net/firmware.bin",
            ),
        ] {
            let ours = copy_validators("\"a\"", old, "Wed, 21 Oct 2015 07:28:00 GMT");
            let at = Url::parse(target).unwrap();
            let theirs = copy_validators(
                "\"b\"",
                at.host_str().unwrap(),
                "Wed, 21 Oct 2015 07:28:12 GMT",
            );
            assert!(
                !is_other_server_copy(&ours, &theirs, &at, true),
                "{old} -> {target}"
            );
        }
    }

    #[test]
    fn fresh_validators_match_and_reject() {
        let host = "dl.example.com";
        let at = Url::parse("https://dl.example.com/file.zip").unwrap();
        let lm = "Wed, 21 Oct 2015 07:28:00 GMT";
        let lm2 = "Wed, 21 Oct 2015 08:00:00 GMT";
        let ours = copy_validators("\"v1\"", host, lm);

        let same = copy_validators("\"v1\"", host, lm);
        assert!(validators_match(&ours, &same, &at, true));

        let per_node = copy_validators("\"v2\"", host, lm);
        assert!(validators_match(&ours, &per_node, &at, true));
        assert!(!validators_match(&ours, &per_node, &at, false));

        let changed = copy_validators("\"v2\"", host, lm2);
        assert!(!validators_match(&ours, &changed, &at, true));

        assert!(validators_match(&ours, &Validators::default(), &at, true));

        let mut with_digest = ours;
        with_digest.digests = vec!["sha-256=aaaa".to_owned()];
        let wrong_digest = Validators {
            digests: vec!["sha-256=bbbb".to_owned()],
            ..Default::default()
        };
        assert!(!validators_match(&with_digest, &wrong_digest, &at, true));
        let right_digest = Validators {
            digests: vec!["sha-256=aaaa".to_owned()],
            ..Default::default()
        };
        assert!(validators_match(&with_digest, &right_digest, &at, true));
    }
}

#[cfg(test)]
mod end_check_tests {
    use super::*;

    fn h(pairs: &[(&'static str, &'static str)]) -> HeaderMap {
        let mut m = HeaderMap::new();
        for (k, v) in pairs {
            m.insert(*k, HeaderValue::from_static(v));
        }
        m
    }

    #[test]
    fn the_second_look_asks_from_the_last_byte() {
        assert_eq!(end_check_from(1000), 999);
        assert_eq!(end_check_from(0), 0);
    }

    #[test]
    fn a_206_says_whole_or_cut_short_by_its_total() {
        let first = HeaderMap::new();
        let part = StatusCode::PARTIAL_CONTENT;
        let whole = h(&[("content-range", "bytes 999-999/1000")]);
        assert_eq!(end_says(1000, &first, part, &whole), EndSays::Whole);
        let longer = h(&[("content-range", "bytes 999-1999/2000")]);
        assert_eq!(
            end_says(1000, &first, part, &longer),
            EndSays::Short(Some(2000))
        );
        let more = h(&[("content-range", "bytes 999-1500/*")]);
        assert_eq!(end_says(1000, &first, part, &more), EndSays::Short(None));
        let last = h(&[("content-range", "bytes 999-999/*")]);
        assert_eq!(end_says(1000, &first, part, &last), EndSays::Unknown);
        let shorter = h(&[("content-range", "bytes 0-499/500")]);
        assert_eq!(end_says(1000, &first, part, &shorter), EndSays::Unknown);
        assert_eq!(
            end_says(1000, &first, part, &HeaderMap::new()),
            EndSays::Unknown
        );
    }

    #[test]
    fn a_200_says_by_its_length_and_nothing_without_one() {
        let first = HeaderMap::new();
        let ok = StatusCode::OK;
        assert_eq!(
            end_says(1000, &first, ok, &h(&[("content-length", "1000")])),
            EndSays::Whole
        );
        assert_eq!(
            end_says(1000, &first, ok, &h(&[("content-length", "10")])),
            EndSays::Unknown
        );
        assert_eq!(
            end_says(1000, &first, ok, &HeaderMap::new()),
            EndSays::Unknown
        );
    }

    #[test]
    fn a_longer_200_is_cut_short_only_for_the_same_version() {
        let ok = StatusCode::OK;
        let none = HeaderMap::new();
        let longer = h(&[("content-length", "4000")]);
        assert_eq!(end_says(1000, &none, ok, &longer), EndSays::Unknown);
        let tagged = h(&[("etag", "\"v1\"")]);
        let longer_tagged = h(&[("etag", "\"v1\""), ("content-length", "4000")]);
        assert_eq!(
            end_says(1000, &tagged, ok, &longer_tagged),
            EndSays::Short(Some(4000))
        );
        let weak = h(&[("etag", "W/\"v1\"")]);
        let longer_weak = h(&[("etag", "W/\"v1\""), ("content-length", "4000")]);
        assert_eq!(end_says(1000, &weak, ok, &longer_weak), EndSays::Unknown);
        let dated = h(&[("last-modified", "Mon, 01 Jan 2024 00:00:00 GMT")]);
        let longer_dated = h(&[
            ("last-modified", "Mon, 01 Jan 2024 00:00:00 GMT"),
            ("content-length", "4000"),
        ]);
        assert_eq!(
            end_says(1000, &dated, ok, &longer_dated),
            EndSays::Short(Some(4000))
        );
        assert_eq!(end_says(1000, &none, ok, &longer_tagged), EndSays::Unknown);
        assert_eq!(end_says(1000, &tagged, ok, &longer), EndSays::Unknown);
        let same = h(&[("content-length", "1000")]);
        assert_eq!(end_says(1000, &none, ok, &same), EndSays::Whole);
    }

    #[test]
    fn refusals_and_other_versions_say_nothing() {
        let first = h(&[
            ("etag", "\"a\""),
            ("last-modified", "Mon, 01 Jan 2024 00:00:00 GMT"),
        ]);
        let part = StatusCode::PARTIAL_CONTENT;
        let other_etag = h(&[("etag", "\"b\""), ("content-range", "bytes 999-1999/2000")]);
        assert_eq!(end_says(1000, &first, part, &other_etag), EndSays::Unknown);
        let other_date = h(&[
            ("last-modified", "Tue, 02 Jan 2024 00:00:00 GMT"),
            ("content-range", "bytes 999-1999/2000"),
        ]);
        assert_eq!(end_says(1000, &first, part, &other_date), EndSays::Unknown);
        let same = h(&[("etag", "\"a\""), ("content-range", "bytes 999-1999/2000")]);
        assert_eq!(
            end_says(1000, &first, part, &same),
            EndSays::Short(Some(2000))
        );
        let coded = h(&[("content-encoding", "gzip"), ("content-length", "4000")]);
        assert_eq!(
            end_says(1000, &first, StatusCode::OK, &coded),
            EndSays::Unknown
        );
        let unsatisfiable = StatusCode::RANGE_NOT_SATISFIABLE;
        assert_eq!(
            end_says(1000, &first, unsatisfiable, &HeaderMap::new()),
            EndSays::Unknown
        );
        assert_eq!(
            end_says(0, &first, unsatisfiable, &HeaderMap::new()),
            EndSays::Whole
        );
        for refused in [
            StatusCode::FORBIDDEN,
            StatusCode::GONE,
            StatusCode::NOT_FOUND,
        ] {
            assert_eq!(
                end_says(1000, &first, refused, &HeaderMap::new()),
                EndSays::Unknown
            );
        }
    }
}
