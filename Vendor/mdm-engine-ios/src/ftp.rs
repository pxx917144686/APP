
use std::net::{IpAddr, SocketAddr};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant, SystemTime};

use base64::Engine;
use bytes::{Bytes, BytesMut};
use percent_encoding::percent_decode_str;
use reqwest::header::{AUTHORIZATION, HeaderMap};
use suppaftp::tokio::{
    AsyncRustlsConnector, AsyncRustlsFtpStream, AsyncRustlsStream, TransferStream,
};
use suppaftp::types::FileType;
use suppaftp::{FtpError, Mode, Status};
use tokio::io::AsyncReadExt;
use url::{Host, Url};

use crate::download::{Error, NetKind, Options};

type Session = AsyncRustlsFtpStream;

const IDLE: Duration = Duration::from_secs(30);
const READ: usize = 64 * 1024;

pub fn is_ftp(url: &Url) -> bool {
    matches!(url.scheme(), "ftp" | "ftps" | "ftpes")
}

pub fn without_password(url: &Url) -> Url {
    let mut u = url.clone();
    let _ = u.set_password(None);
    u
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Security {
    Plain,
    Explicit,
    Implicit,
}

#[derive(Clone, Debug)]
pub(crate) struct Facts {
    pub size: Option<u64>,
    pub modified: Option<SystemTime>,
    pub rest: bool,
}

pub(crate) struct Site {
    host: String,
    port: u16,
    path: String,
    user: String,
    pass: String,
    security: Security,
    passive: bool,
    connect_timeout: Duration,
    read_timeout: Duration,
    hosts: Vec<(String, Vec<IpAddr>)>,
    dns: crate::dns::DnsChoice,
    extra_roots: Vec<Vec<u8>>,
    route: crate::net::Route,
    socks: Option<Socks>,
    tls: Option<tokio_rustls::TlsConnector>,
    epsv: AtomicBool,
    pool: Mutex<Vec<(Session, Instant)>>,
    max_pool: usize,
}

impl Site {
    pub fn new(url: &Url, headers: &HeaderMap, opts: &Options) -> Result<Site, Error> {
        let security = match url.scheme() {
            "ftps" => Security::Implicit,
            "ftpes" => Security::Explicit,
            _ => Security::Plain,
        };
        let host = match url.host() {
            Some(Host::Domain(d)) => d.to_owned(),
            Some(Host::Ipv4(a)) => a.to_string(),
            Some(Host::Ipv6(a)) => a.to_string(),
            None => return Err(net(NetKind::Connect, "the address has no server")),
        };
        let decode = |s: &str| percent_decode_str(s).decode_utf8_lossy().into_owned();
        let (user, pass) = if url.password().is_some() || header_login(headers).is_none() {
            (decode(url.username()), decode(url.password().unwrap_or("")))
        } else {
            header_login(headers).unwrap_or_default()
        };
        let (user, pass) = match user.as_str() {
            "" | "anonymous" | "ftp" if pass.is_empty() => ("anonymous".into(), "mdm@".into()),
            _ => (user, pass),
        };
        let tls = match security {
            Security::Plain => None,
            _ => Some(connector(&opts.extra_roots)?),
        };
        Ok(Site {
            host,
            port: url.port().unwrap_or(if security == Security::Implicit {
                990
            } else {
                21
            }),
            path: server_path(url),
            user,
            pass,
            security,
            passive: opts.ftp_passive,
            connect_timeout: opts.connect_timeout,
            read_timeout: opts.read_timeout,
            hosts: opts.hosts.clone(),
            dns: opts.dns.clone(),
            extra_roots: opts.extra_roots.clone(),
            route: opts.route.clone(),
            socks: Socks::for_url(&opts.proxy, url),
            tls,
            epsv: AtomicBool::new(false),
            pool: Mutex::new(Vec::new()),
            max_pool: opts.connections() as usize,
        })
    }

    async fn connect(&self) -> Result<Session, Error> {
        if let Some(socks) = &self.socks {
            return tokio::time::timeout(self.connect_timeout, self.open_through(socks))
                .await
                .map_err(|_| net(NetKind::Timeout, ""))?;
        }
        let mut last = net(NetKind::Connect, "the server's name has no address");
        let mut addrs = self.addresses().await?;
        if let Some(first) = addrs.first() {
            let refused = self.route.check(first.ip()).err();
            addrs.retain(|a| self.route.check(a.ip()).is_ok());
            if let (Some(e), true) = (refused, addrs.is_empty()) {
                return Err(e.into());
            }
        }
        if let crate::net::Route::Down { label } = &self.route {
            return Err(crate::net::NetError::Down {
                label: label.clone(),
            }
            .into());
        }
        for addr in addrs {
            match tokio::time::timeout(self.connect_timeout, self.open(addr)).await {
                Ok(Ok(s)) => return Ok(s),
                Ok(Err(e @ Error::Net { .. })) => last = e,
                Ok(Err(e)) => return Err(e),
                Err(_) => last = net(NetKind::Timeout, ""),
            }
        }
        Err(last)
    }

    async fn addresses(&self) -> Result<Vec<SocketAddr>, Error> {
        if let Ok(ip) = self.host.parse::<IpAddr>() {
            return Ok(vec![SocketAddr::new(ip, self.port)]);
        }
        if let Some((_, ips)) = self
            .hosts
            .iter()
            .find(|(h, _)| h.eq_ignore_ascii_case(&self.host))
        {
            return Ok(ips
                .iter()
                .map(|ip| SocketAddr::new(*ip, self.port))
                .collect());
        }
        let found = tokio::time::timeout(
            self.connect_timeout,
            crate::dns::lookup(
                &self.dns,
                &self.host,
                self.port,
                &self.extra_roots,
                &self.route,
            ),
        )
        .await
        .map_err(|_| net(NetKind::Timeout, ""))?
        .map_err(|e| net(NetKind::Connect, &e.to_string()))?;
        Ok(found
            .into_iter()
            .map(|ip| SocketAddr::new(ip, self.port))
            .collect())
    }

    async fn open_through(&self, socks: &Socks) -> Result<Session, Error> {
        if self.security == Security::Implicit {
            return Err(net(
                NetKind::Connect,
                "ftps:// (TLS from the first byte) can't go through a SOCKS proxy yet: use ftpes:// (TLS after connecting) if the server offers it",
            ));
        }
        let target = if socks.remote_dns {
            Target::Name(self.host.clone(), self.port)
        } else {
            let addr = *self
                .addresses()
                .await?
                .first()
                .ok_or_else(|| net(NetKind::Connect, "the server's name has no address"))?;
            Target::Addr(addr)
        };
        let stream = socks
            .connect(&self.route, &self.dns, &self.extra_roots, &target)
            .await
            .map_err(|e| net(NetKind::Connect, &e.to_string()))?;
        let s = Session::connect_with_stream(stream)
            .await
            .map_err(|e| failure(e, NetKind::Connect))?;
        let s = self.secure_and_login(s).await?;
        let mut s = s;
        if self.epsv.load(Ordering::Relaxed) {
            s.set_mode(Mode::ExtendedPassive);
        } else {
            s.set_mode(Mode::Passive);
        }
        let (socks, route, dns, roots) = (
            Arc::new(socks.clone()),
            Arc::new(self.route.clone()),
            Arc::new(self.dns.clone()),
            Arc::new(self.extra_roots.clone()),
        );
        Ok(s.passive_stream_builder(move |addr| {
            let (socks, route, dns, roots) =
                (socks.clone(), route.clone(), dns.clone(), roots.clone());
            let data = target.with_port(addr.port());
            let connecting =
                tokio::spawn(async move { socks.connect(&route, &dns, &roots, &data).await });
            Box::pin(async move {
                connecting
                    .await
                    .map_err(|e| FtpError::ConnectionError(std::io::Error::other(e)))?
                    .map_err(FtpError::ConnectionError)
            })
        }))
    }

    async fn open(&self, addr: SocketAddr) -> Result<Session, Error> {
        let connect = |e| failure(e, NetKind::Connect);
        let tls =
            || AsyncRustlsConnector::from(self.tls.clone().expect("TLS site has a connector"));
        let s = match (&self.security, &self.route) {
            (Security::Implicit, crate::net::Route::Any) => {
                Session::connect_secure_implicit(addr, tls(), &self.host)
                    .await
                    .map_err(connect)?
            }
            (Security::Implicit, route) => {
                return Err(crate::net::NetError::NotSupported {
                    label: route.label().unwrap_or_default().to_owned(),
                    what: "ftps://".into(),
                }
                .into());
            }
            (_, crate::net::Route::Any) => Session::connect(addr).await.map_err(connect)?,
            (_, route) => {
                let stream = crate::net::tcp_connect(route, addr)
                    .await
                    .map_err(|e| connect(FtpError::ConnectionError(e)))?;
                Session::connect_with_stream(stream)
                    .await
                    .map_err(connect)?
            }
        };
        let s = self.secure_and_login(s).await?;
        Ok(self.data_mode(s))
    }

    async fn secure_and_login(&self, mut s: Session) -> Result<Session, Error> {
        let connect = |e| failure(e, NetKind::Connect);
        let tls =
            || AsyncRustlsConnector::from(self.tls.clone().expect("TLS site has a connector"));
        match self.security {
            Security::Explicit => s = s.into_secure(tls(), &self.host).await.map_err(connect)?,
            Security::Implicit => {
                s.custom_command("PBSZ 0", &[Status::CommandOk])
                    .await
                    .map_err(connect)?;
                s.custom_command("PROT P", &[Status::CommandOk])
                    .await
                    .map_err(connect)?;
            }
            Security::Plain => {}
        }
        s.login(&self.user, &self.pass).await.map_err(connect)?;
        s.transfer_type(FileType::Binary).await.map_err(connect)?;
        Ok(s)
    }

    fn data_mode(&self, mut s: Session) -> Session {
        if !self.passive {
            return s.active_mode(self.read_timeout);
        }
        if self.epsv.load(Ordering::Relaxed) {
            s.set_mode(Mode::ExtendedPassive);
        } else {
            s.set_mode(Mode::Passive);
            s.set_passive_nat_workaround(true);
        }
        if !self.route.is_any() {
            let route = Arc::new(self.route.clone());
            s = s.passive_stream_builder(move |addr| {
                let route = route.clone();
                Box::pin(async move {
                    crate::net::tcp_connect(&route, addr)
                        .await
                        .map_err(FtpError::ConnectionError)
                })
            });
        }
        s
    }

    async fn facts(&self, s: &mut Session) -> Result<Facts, Error> {
        let lost = |e| failure(e, NetKind::Lost);
        let features = s.feat().await.unwrap_or_default();
        let has = |name: &str, value: Option<&str>| {
            features.iter().any(|(k, v)| {
                k.eq_ignore_ascii_case(name)
                    && value.is_none_or(|want| {
                        v.as_deref().is_some_and(|v| {
                            v.split_whitespace().any(|w| w.eq_ignore_ascii_case(want))
                        })
                    })
            })
        };
        if has("EPSV", None) && (self.passive || self.socks.is_some()) {
            self.epsv.store(true, Ordering::Relaxed);
            s.set_mode(Mode::ExtendedPassive);
        }
        let rest = has("REST", Some("STREAM"));
        let size = match s.size(&self.path).await {
            Ok(n) => Some(n as u64),
            Err(FtpError::UnexpectedResponse(r)) if r.status.code() == 550 => {
                return Err(reply(&r));
            }
            Err(FtpError::UnexpectedResponse(_)) => None,
            Err(e) => return Err(lost(e)),
        };
        let modified = match s.mdtm(&self.path).await {
            Ok(t) => u64::try_from(t.and_utc().timestamp())
                .ok()
                .map(|secs| SystemTime::UNIX_EPOCH + Duration::from_secs(secs)),
            Err(FtpError::UnexpectedResponse(_)) => None,
            Err(e) => return Err(lost(e)),
        };
        Ok(Facts {
            size,
            modified,
            rest,
        })
    }

    pub async fn start(self: &Arc<Self>) -> Result<(Facts, Transfer), Error> {
        let mut s = self.connect().await?;
        let facts = within(self.read_timeout, self.facts(&mut s)).await?;
        let stream = within(self.read_timeout, retr(&mut s, &self.path, 0)).await?;
        Ok((
            facts.clone(),
            Transfer {
                site: self.clone(),
                session: Some(s),
                stream: Some(stream),
                expected: facts.size,
            },
        ))
    }

    pub async fn check(&self) -> Result<Facts, Error> {
        let mut s = self.connect().await?;
        let facts = within(self.read_timeout, self.facts(&mut s)).await?;
        self.put_back(s);
        Ok(facts)
    }

    pub async fn open_at(
        self: &Arc<Self>,
        from: u64,
        size: Option<u64>,
    ) -> Result<Transfer, Error> {
        let transfer = |s, stream| Transfer {
            site: self.clone(),
            session: Some(s),
            stream: Some(stream),
            expected: size.map(|n| n.saturating_sub(from)),
        };
        if let Some(mut s) = self.take() {
            match within(self.read_timeout, retr(&mut s, &self.path, from)).await {
                Ok(stream) => return Ok(transfer(s, stream)),
                Err(e @ Error::FtpReply { code: 500.., .. }) => return Err(e),
                Err(_) => {}
            }
        }
        let mut s = self.connect().await?;
        let stream = within(self.read_timeout, retr(&mut s, &self.path, from)).await?;
        Ok(transfer(s, stream))
    }

    fn take(&self) -> Option<Session> {
        let mut pool = self.pool.lock().unwrap();
        pool.retain(|(_, at)| at.elapsed() < IDLE);
        pool.pop().map(|(s, _)| s)
    }

    fn put_back(&self, s: Session) {
        let mut pool = self.pool.lock().unwrap();
        if pool.len() < self.max_pool {
            pool.push((s, Instant::now()));
        }
    }
}

pub(crate) struct Lister {
    site: Site,
    session: Option<Session>,
    no_mlsd: bool,
}

impl Lister {
    pub async fn open(url: &Url, headers: &HeaderMap, opts: &Options) -> Result<Lister, Error> {
        let site = Site::new(url, headers, opts)?;
        let session = site.connect().await?;
        Ok(Lister {
            site,
            session: Some(session),
            no_mlsd: false,
        })
    }

    pub async fn list(&mut self, url: &Url) -> Result<Vec<crate::folder::Entry>, Error> {
        let path = server_path(url);
        if path.contains(['\r', '\n']) {
            return Err(net(
                NetKind::Connect,
                "the folder's name holds a line break",
            ));
        }
        let mut s = match self.session.take() {
            Some(s) => s,
            None => self.site.connect().await?,
        };
        let command = |verb: &str| match path.as_str() {
            "" => verb.to_owned(),
            p => format!("{verb} {p}"),
        };
        let open = [Status::AboutToSend, Status::AlreadyOpen];
        let lost = |e| failure(e, NetKind::Lost);
        let read_timeout = self.site.read_timeout;
        let stream = within(read_timeout, async {
            if !self.no_mlsd {
                match s.custom_data_command(command("MLSD"), &open).await {
                    Ok((_, stream)) => return Ok((stream, true)),
                    Err(FtpError::UnexpectedResponse(r))
                        if matches!(r.status.code(), 500 | 501 | 502 | 504) =>
                    {
                        self.no_mlsd = true;
                    }
                    Err(FtpError::UnexpectedResponse(r)) => return Err(reply(&r)),
                    Err(e) => return Err(lost(e)),
                }
            }
            match s.custom_data_command(command("LIST"), &open).await {
                Ok((_, stream)) => Ok((stream, false)),
                Err(FtpError::UnexpectedResponse(r)) => Err(reply(&r)),
                Err(e) => Err(lost(e)),
            }
        })
        .await;
        let (mut stream, mlsd) = stream?;
        let max = crate::folder::LISTING_MAX;
        let mut body = Vec::new();
        let mut buf = BytesMut::with_capacity(READ);
        let whole = loop {
            buf.clear();
            match tokio::time::timeout(read_timeout, stream.read_buf(&mut buf)).await {
                Err(_) => return Err(net(NetKind::Timeout, "")),
                Ok(Err(e)) => return Err(net(NetKind::Lost, &e.to_string())),
                Ok(Ok(0)) => break true,
                Ok(Ok(_)) => {
                    let room = max - body.len();
                    body.extend_from_slice(&buf[..buf.len().min(room)]);
                    if body.len() >= max {
                        break false;
                    }
                }
            }
        };
        if whole {
            if let Ok(Ok(())) = tokio::time::timeout(read_timeout, stream.finish()).await {
                self.session = Some(s);
            }
        } else {
            let end = body.iter().rposition(|b| *b == b'\n').unwrap_or(0);
            body.truncate(end);
            drop(stream);
        }
        let text = String::from_utf8_lossy(&body);
        let mut seen = std::collections::HashSet::new();
        Ok(text
            .lines()
            .filter_map(|l| crate::folder::ftp_entry(l.trim_end_matches('\r'), mlsd, url))
            .filter(|e| seen.insert(e.name.clone()))
            .collect())
    }

    pub async fn close(mut self) {
        if let Some(mut s) = self.session.take() {
            let _ = tokio::time::timeout(Duration::from_secs(2), s.quit()).await;
        }
    }
}

fn server_path(url: &Url) -> String {
    let raw = url.path().strip_prefix('/').unwrap_or(url.path());
    let raw = raw.rsplit_once(";type=").map_or(raw, |(p, _)| p);
    percent_decode_str(raw).decode_utf8_lossy().into_owned()
}

async fn retr(
    s: &mut Session,
    path: &str,
    from: u64,
) -> Result<TransferStream<AsyncRustlsStream>, Error> {
    let lost = |e| failure(e, NetKind::Lost);
    let offset = usize::try_from(from).map_err(|_| {
        Error::BadState("the file is over 4 GB, which this 32-bit build can't resume".into())
    })?;
    s.resume_transfer(offset).await.map_err(lost)?;
    s.retr_as_stream(path).await.map_err(lost)
}

pub(crate) struct Transfer {
    site: Arc<Site>,
    session: Option<Session>,
    stream: Option<TransferStream<AsyncRustlsStream>>,
    expected: Option<u64>,
}

impl Transfer {
    pub fn expected(&self) -> Option<u64> {
        self.expected
    }

    pub async fn chunk(&mut self) -> Result<Option<Bytes>, Error> {
        let Some(stream) = self.stream.as_mut() else {
            return Ok(None);
        };
        let mut buf = BytesMut::with_capacity(READ);
        match tokio::time::timeout(self.site.read_timeout, stream.read_buf(&mut buf)).await {
            Err(_) => Err(net(NetKind::Timeout, "")),
            Ok(Err(e)) => Err(net(NetKind::Lost, &e.to_string())),
            Ok(Ok(0)) => Ok(None),
            Ok(Ok(_)) => Ok(Some(buf.freeze())),
        }
    }

    pub async fn done(mut self, at_end: bool) {
        let Some(stream) = self.stream.take() else {
            return;
        };
        let ok = if at_end {
            matches!(
                tokio::time::timeout(self.site.read_timeout, stream.finish()).await,
                Ok(Ok(()))
            )
        } else {
            drop(stream);
            true
        };
        if ok && let Some(s) = self.session.take() {
            self.site.put_back(s);
        }
    }
}

fn connector(extra: &[Vec<u8>]) -> Result<tokio_rustls::TlsConnector, Error> {
    let config = client_config(extra).map_err(|e| net(NetKind::Tls, &e.to_string()))?;
    Ok(tokio_rustls::TlsConnector::from(Arc::new(config)))
}

pub(crate) fn client_config(extra: &[Vec<u8>]) -> Result<rustls::ClientConfig, rustls::Error> {
    if extra.is_empty() && !crate::tls::system_has_roots() {
        return Ok(crate::tls::no_roots_config());
    }
    let provider = crate::tls::provider();
    let verifier = verifier(extra, provider.clone())?;
    Ok(rustls::ClientConfig::builder_with_provider(provider)
        .with_safe_default_protocol_versions()?
        .dangerous()
        .with_custom_certificate_verifier(verifier)
        .with_no_client_auth())
}

#[cfg(not(target_os = "android"))]
pub(crate) fn verifier(
    extra: &[Vec<u8>],
    provider: Arc<rustls::crypto::CryptoProvider>,
) -> Result<Arc<dyn rustls::client::danger::ServerCertVerifier>, rustls::Error> {
    crate::tls::system_verifier(extra, provider)
}

#[cfg(target_os = "android")]
pub(crate) fn verifier(
    extra: &[Vec<u8>],
    provider: Arc<rustls::crypto::CryptoProvider>,
) -> Result<Arc<dyn rustls::client::danger::ServerCertVerifier>, rustls::Error> {
    if extra.is_empty() {
        return Ok(Arc::new(rustls_platform_verifier::Verifier::new(provider)?));
    }
    let mut roots = rustls::RootCertStore::empty();
    for c in crate::tls::mozilla_roots() {
        let _ = roots.add(c);
    }
    for c in extra {
        roots.add(rustls::pki_types::CertificateDer::from(c.clone()))?;
    }
    rustls::client::WebPkiServerVerifier::builder_with_provider(Arc::new(roots), provider)
        .build()
        .map(|v| v as Arc<dyn rustls::client::danger::ServerCertVerifier>)
        .map_err(|e| rustls::Error::General(e.to_string()))
}

fn header_login(headers: &HeaderMap) -> Option<(String, String)> {
    let v = headers.get(AUTHORIZATION)?.to_str().ok()?;
    let token = v
        .strip_prefix("Basic ")
        .or_else(|| v.strip_prefix("basic "))?;
    let text = base64::engine::general_purpose::STANDARD
        .decode(token.trim())
        .ok()?;
    let text = String::from_utf8(text).ok()?;
    let (user, pass) = text.split_once(':')?;
    Some((user.to_owned(), pass.to_owned()))
}

async fn within<T>(limit: Duration, f: impl Future<Output = Result<T, Error>>) -> Result<T, Error> {
    tokio::time::timeout(limit, f)
        .await
        .unwrap_or_else(|_| Err(net(NetKind::Timeout, "")))
}

#[derive(Clone, Debug, PartialEq, Eq)]
enum Target {
    Name(String, u16),
    Addr(SocketAddr),
}

impl Target {
    fn with_port(&self, port: u16) -> Target {
        match self {
            Target::Name(host, _) => Target::Name(host.clone(), port),
            Target::Addr(a) => Target::Addr(SocketAddr::new(a.ip(), port)),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct Socks {
    host: String,
    port: u16,
    version: u8,
    remote_dns: bool,
    login: Option<(String, String)>,
}

impl Socks {
    pub(crate) fn for_url(proxy: &crate::download::Proxy, url: &Url) -> Option<Socks> {
        use crate::download::Proxy;
        match proxy {
            Proxy::Manual {
                url: address,
                login,
                ..
            } => Socks::parse(address, login.clone()),
            Proxy::Pac { script } => match crate::pac::routes(script, url).ok()?.first()? {
                crate::pac::Route::Proxy(p) => Socks::parse(p, None),
                crate::pac::Route::Direct => None,
            },
            Proxy::None | Proxy::Direct | Proxy::System => None,
        }
    }

    pub(crate) fn parse(address: &str, login: Option<(String, String)>) -> Option<Socks> {
        let u = Url::parse(address.trim()).ok()?;
        let (version, remote_dns) = match u.scheme() {
            "socks5h" => (5, true),
            "socks5" => (5, false),
            "socks4a" => (4, true),
            "socks4" => (4, false),
            _ => return None,
        };
        let decode = |s: &str| percent_decode_str(s).decode_utf8_lossy().into_owned();
        let login = login.or_else(|| {
            (!u.username().is_empty())
                .then(|| (decode(u.username()), decode(u.password().unwrap_or(""))))
        });
        Some(Socks {
            host: u.host_str()?.trim_matches(['[', ']']).to_owned(),
            port: u.port().unwrap_or(1080),
            version,
            remote_dns,
            login: login.filter(|_| version == 5),
        })
    }

    async fn connect(
        &self,
        route: &crate::net::Route,
        dns: &crate::dns::DnsChoice,
        roots: &[Vec<u8>],
        target: &Target,
    ) -> std::io::Result<tokio::net::TcpStream> {
        let other = |e: String| std::io::Error::other(e);
        let at = match self.host.parse::<IpAddr>() {
            Ok(ip) => SocketAddr::new(ip, self.port),
            Err(_) if crate::net::is_this_computer(&self.host) => {
                SocketAddr::new(IpAddr::V4(std::net::Ipv4Addr::LOCALHOST), self.port)
            }
            Err(_) => {
                let ips = crate::dns::lookup(dns, &self.host, self.port, roots, route)
                    .await
                    .map_err(|e| other(e.to_string()))?;
                SocketAddr::new(
                    *ips.first()
                        .ok_or_else(|| other(format!("the proxy {} has no address", self.host)))?,
                    self.port,
                )
            }
        };
        let stream = crate::net::tcp_connect(route, at).await.map_err(|e| {
            other(format!(
                "the SOCKS proxy {}:{} can't be reached: {e}",
                self.host, self.port
            ))
        })?;
        let said = |e: tokio_socks::Error| {
            other(format!(
                "the SOCKS proxy {}:{} refused: {e}",
                self.host, self.port
            ))
        };
        let target: tokio_socks::TargetAddr<'_> = match target {
            Target::Name(host, port) => {
                tokio_socks::TargetAddr::Domain(host.as_str().into(), *port)
            }
            Target::Addr(a) => tokio_socks::TargetAddr::Ip(*a),
        };
        if self.version == 4 {
            return Ok(
                tokio_socks::tcp::Socks4Stream::connect_with_socket(stream, target)
                    .await
                    .map_err(said)?
                    .into_inner(),
            );
        }
        Ok(match &self.login {
            Some((user, pass)) => tokio_socks::tcp::Socks5Stream::connect_with_password_and_socket(
                stream, target, user, pass,
            )
            .await
            .map_err(said)?
            .into_inner(),
            None => tokio_socks::tcp::Socks5Stream::connect_with_socket(stream, target)
                .await
                .map_err(said)?
                .into_inner(),
        })
    }
}

fn net(kind: NetKind, cause: &str) -> Error {
    if cause.contains(crate::tls::NO_ROOTS) {
        return Error::NoCertificates;
    }
    Error::Net {
        kind,
        cause: crate::download::strip_os_error_code(cause),
    }
}

fn reply(r: &suppaftp::types::Response) -> Error {
    let text = String::from_utf8_lossy(&r.body);
    let text = text.trim();
    let code = r.status.code();
    let text = text
        .strip_prefix(&code.to_string())
        .map_or(text, |t| t.trim_start_matches(['-', ' ']));
    Error::FtpReply {
        code,
        text: text.lines().next().unwrap_or("").trim().to_owned(),
    }
}

fn failure(e: FtpError, kind: NetKind) -> Error {
    match e {
        FtpError::UnexpectedResponse(r) => reply(&r),
        FtpError::ConnectionError(io) if io.kind() == std::io::ErrorKind::TimedOut => {
            net(NetKind::Timeout, "")
        }
        FtpError::ConnectionError(io) => net(kind, &io.to_string()),
        FtpError::SecureError(s) => net(NetKind::Tls, &s),
        other => net(kind, &other.to_string()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn site(url: &str, headers: &HeaderMap) -> Site {
        Site::new(&url.parse().unwrap(), headers, &Options::default()).unwrap()
    }

    #[test]
    fn addresses_name_the_server_file_and_login() {
        let none = HeaderMap::new();
        let s = site("ftp://ftp.example.com/pub/a%20b.iso;type=i", &none);
        assert_eq!((s.host.as_str(), s.port), ("ftp.example.com", 21));
        assert_eq!(s.path, "pub/a b.iso");
        assert_eq!((s.user.as_str(), s.pass.as_str()), ("anonymous", "mdm@"));
        let s = site("ftps://me:p%40ss@[::1]/%2Fabs/x", &none);
        assert_eq!(
            (s.host.as_str(), s.port, s.security),
            ("::1", 990, Security::Implicit)
        );
        assert_eq!(
            (s.user.as_str(), s.pass.as_str(), s.path.as_str()),
            ("me", "p@ss", "/abs/x")
        );
        let s = site("ftpes://host:2121/x", &none);
        assert_eq!((s.port, s.security), (2121, Security::Explicit));
    }

    #[test]
    fn a_basic_header_logs_in_when_the_address_has_no_password() {
        let mut h = HeaderMap::new();
        let token = base64::engine::general_purpose::STANDARD.encode("bob:secret");
        h.insert(AUTHORIZATION, format!("Basic {token}").parse().unwrap());
        let s = site("ftp://bob@host/x", &h);
        assert_eq!((s.user.as_str(), s.pass.as_str()), ("bob", "secret"));
        let s = site("ftp://ann:pw@host/x", &h);
        assert_eq!((s.user.as_str(), s.pass.as_str()), ("ann", "pw"));
        let u: Url = "ftp://ann:pw@host/x".parse().unwrap();
        assert_eq!(without_password(&u).as_str(), "ftp://ann@host/x");
    }
}
