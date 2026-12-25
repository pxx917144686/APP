
use std::collections::HashMap;
use std::future::Future;
use std::io;
use std::net::{IpAddr, SocketAddr};
use std::pin::Pin;
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};

use hickory_resolver::config::{
    ConnectionConfig, LookupIpStrategy, NameServerConfig, ResolveHosts, ResolverConfig,
    ServerOrderingStrategy,
};
use hickory_resolver::net::runtime::iocompat::AsyncIoTokioAsStd;
use hickory_resolver::net::runtime::{
    RuntimeProvider, TokioHandle, TokioRuntimeProvider, TokioTime,
};
use reqwest::dns::{Addrs, Name, Resolve, Resolving};
use tokio::task::JoinSet;

use crate::net::Route;

type DnsResolver = hickory_resolver::Resolver<Through>;

#[derive(Clone, Default)]
struct Through {
    tokio: TokioRuntimeProvider,
    route: Route,
}

impl RuntimeProvider for Through {
    type Handle = TokioHandle;
    type Timer = TokioTime;
    type Udp = tokio::net::UdpSocket;
    type Tcp = AsyncIoTokioAsStd<tokio::net::TcpStream>;

    fn create_handle(&self) -> Self::Handle {
        self.tokio.create_handle()
    }

    fn connect_tcp(
        &self,
        server_addr: SocketAddr,
        _bind_addr: Option<SocketAddr>,
        timeout: Option<Duration>,
    ) -> Pin<Box<dyn Send + Future<Output = Result<Self::Tcp, io::Error>>>> {
        let route = self.route.clone();
        Box::pin(async move {
            let wait = timeout.unwrap_or(crate::net::CONNECT);
            let stream = tokio::time::timeout(wait, crate::net::tcp_connect(&route, server_addr))
                .await
                .map_err(|_| io::Error::new(io::ErrorKind::TimedOut, "TCP connect timed out"))??;
            stream.set_nodelay(true)?;
            Ok(AsyncIoTokioAsStd(stream))
        })
    }

    fn bind_udp(
        &self,
        _local_addr: SocketAddr,
        _server_addr: SocketAddr,
    ) -> Pin<Box<dyn Send + Future<Output = Result<Self::Udp, io::Error>>>> {
        Box::pin(async { Err(io::Error::other("MDM asks DNS over TCP only")) })
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Hash)]
pub enum Dns {
    #[default]
    System,
    Plain(Vec<SocketAddr>),
    Tls {
        name: String,
        servers: Vec<SocketAddr>,
    },
    Https { url: String, bootstrap: Vec<IpAddr> },
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Hash)]
pub struct DnsChoice {
    pub dns: Dns,
    pub fallback: bool,
    pub label: String,
}

impl DnsChoice {
    pub fn is_system(&self) -> bool {
        self.dns == Dns::System
    }
}

#[derive(Clone, Debug, PartialEq, Eq, thiserror::Error)]
pub enum DnsError {
    #[error("{dns} says {host} doesn't exist")]
    NoSuchName { dns: String, host: String },
    #[error("couldn't look up {host} with {dns}: {why}")]
    Unreachable {
        dns: String,
        host: String,
        why: String,
    },
    #[error("{dns}: {why}")]
    Setup { dns: String, why: String },
    #[error(transparent)]
    Adapter(#[from] crate::net::NetError),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mode {
    Plain,
    Tls,
    Https,
}

pub const PRESETS: &[Preset] = &[
    Preset {
        id: "cloudflare",
        name: "Cloudflare",
        plain: &[
            "1.1.1.1",
            "1.0.0.1",
            "2606:4700:4700::1111",
            "2606:4700:4700::1001",
        ],
        tls_name: "one.one.one.one",
        doh: "https://cloudflare-dns.com/dns-query",
    },
    Preset {
        id: "google",
        name: "Google",
        plain: &[
            "8.8.8.8",
            "8.8.4.4",
            "2001:4860:4860::8888",
            "2001:4860:4860::8844",
        ],
        tls_name: "dns.google",
        doh: "https://dns.google/dns-query",
    },
    Preset {
        id: "quad9",
        name: "Quad9",
        plain: &["9.9.9.9", "149.112.112.112", "2620:fe::fe", "2620:fe::9"],
        tls_name: "dns.quad9.net",
        doh: "https://dns.quad9.net/dns-query",
    },
    Preset {
        id: "adguard",
        name: "AdGuard",
        plain: &[
            "94.140.14.14",
            "94.140.15.15",
            "2a10:50c0::ad1:ff",
            "2a10:50c0::ad2:ff",
        ],
        tls_name: "dns.adguard-dns.com",
        doh: "https://dns.adguard-dns.com/dns-query",
    },
    Preset {
        id: "nextdns",
        name: "NextDNS",
        plain: &["45.90.28.0", "45.90.30.0", "2a07:a8c0::", "2a07:a8c1::"],
        tls_name: "dns.nextdns.io",
        doh: "https://dns.nextdns.io",
    },
];

#[derive(Clone, Copy, Debug)]
pub struct Preset {
    pub id: &'static str,
    pub name: &'static str,
    pub plain: &'static [&'static str],
    pub tls_name: &'static str,
    pub doh: &'static str,
}

impl Preset {
    pub fn by_id(id: &str) -> Option<&'static Preset> {
        PRESETS.iter().find(|p| p.id == id)
    }

    pub fn offers(&self, mode: Mode) -> bool {
        !(self.id == "nextdns" && mode == Mode::Plain)
    }

    pub fn choice(&self, mode: Mode, profile: &str, fallback: bool, label: String) -> DnsChoice {
        let ips: Vec<IpAddr> = self.plain.iter().filter_map(|a| a.parse().ok()).collect();
        let profile = profile.trim();
        let dns = match mode {
            Mode::Plain => Dns::Plain(ips.iter().map(|ip| SocketAddr::new(*ip, 53)).collect()),
            Mode::Tls => Dns::Tls {
                name: if self.id == "nextdns" && !profile.is_empty() {
                    format!("{profile}.{}", self.tls_name)
                } else {
                    self.tls_name.to_owned()
                },
                servers: ips.iter().map(|ip| SocketAddr::new(*ip, 853)).collect(),
            },
            Mode::Https => Dns::Https {
                url: if self.id == "nextdns" && !profile.is_empty() {
                    format!("{}/{profile}", self.doh)
                } else {
                    self.doh.to_owned()
                },
                bootstrap: ips,
            },
        };
        DnsChoice {
            dns,
            fallback,
            label,
        }
    }
}

pub fn valid_nextdns_profile(id: &str) -> bool {
    let id = id.trim();
    id.is_empty() || (id.len() == 6 && id.chars().all(|c| c.is_ascii_hexdigit()))
}

pub fn parse_servers(text: &str, default_port: u16) -> Result<Vec<SocketAddr>, String> {
    text.split([' ', ',', ';', '\n', '\t'])
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(|s| {
            s.parse::<SocketAddr>()
                .or_else(|_| {
                    s.trim_matches(['[', ']'])
                        .parse::<IpAddr>()
                        .map(|ip| SocketAddr::new(ip, default_port))
                })
                .map_err(|_| s.to_owned())
        })
        .collect()
}

fn local_name(host: &str) -> bool {
    let host = host.trim_end_matches('.');
    !host.contains('.')
        || ["localhost", "local", "lan", "home.arpa", "internal"]
            .iter()
            .any(|tld| host == *tld || host.ends_with(&format!(".{tld}")))
}

const DNS_TIMEOUT: Duration = Duration::from_secs(4);

fn ipv4_first<T: Copy>(servers: &[T], ip: impl Fn(&T) -> IpAddr) -> Vec<T> {
    let (v4, v6): (Vec<T>, Vec<T>) = servers.iter().partition(|s| ip(s).is_ipv4());
    v4.into_iter().chain(v6).collect()
}

async fn build(
    choice: &DnsChoice,
    extra_roots: &[Vec<u8>],
    route: &Route,
) -> Result<DnsResolver, DnsError> {
    let setup = |why: String| DnsError::Setup {
        dns: choice.label.clone(),
        why,
    };
    let with_port = |mut c: ConnectionConfig, port: u16| {
        c.port = port;
        c
    };
    let keep = |servers: &[SocketAddr]| {
        let reachable: Vec<SocketAddr> = servers
            .iter()
            .copied()
            .filter(|s| route.check(s.ip()).is_ok())
            .collect();
        ipv4_first(&reachable, SocketAddr::ip)
    };
    let servers: Vec<NameServerConfig> = match &choice.dns {
        Dns::System => return Err(setup("the system's DNS isn't asked through hickory".into())),
        Dns::Plain(servers) => keep(servers)
            .iter()
            .map(|a| {
                NameServerConfig::new(
                    a.ip(),
                    true,
                    vec![with_port(ConnectionConfig::tcp(), a.port())],
                )
            })
            .collect(),
        Dns::Tls { name, servers } => keep(servers)
            .iter()
            .map(|a| {
                NameServerConfig::new(
                    a.ip(),
                    true,
                    vec![with_port(
                        ConnectionConfig::tls(Arc::from(name.as_str())),
                        a.port(),
                    )],
                )
            })
            .collect(),
        Dns::Https { url, bootstrap } => {
            let u = url::Url::parse(url).map_err(|e| setup(format!("{url}: {e}")))?;
            if u.scheme() != "https" {
                return Err(setup(format!("{url}: not an https:// address")));
            }
            let host = u
                .host_str()
                .ok_or_else(|| setup(format!("{url}: no server")))?
                .trim_start_matches('[')
                .trim_end_matches(']')
                .to_owned();
            let port = u.port().unwrap_or(443);
            let ips: Vec<IpAddr> = if let Ok(ip) = host.parse::<IpAddr>() {
                vec![ip]
            } else if !bootstrap.is_empty() {
                bootstrap.clone()
            } else {
                tokio::net::lookup_host((host.as_str(), port))
                    .await
                    .map_err(|e| DnsError::Unreachable {
                        dns: choice.label.clone(),
                        host: host.clone(),
                        why: e.to_string(),
                    })?
                    .map(|a| a.ip())
                    .collect()
            };
            let path: Arc<str> = Arc::from(if u.path().is_empty() { "/" } else { u.path() });
            ipv4_first(&route.keep(ips), |ip| *ip)
                .into_iter()
                .map(|ip| {
                    NameServerConfig::new(
                        ip,
                        true,
                        vec![with_port(
                            ConnectionConfig::https(Arc::from(host.as_str()), Some(path.clone())),
                            port,
                        )],
                    )
                })
                .collect()
        }
    };
    if servers.is_empty() {
        if let Route::Down { label } = route {
            return Err(crate::net::NetError::Down {
                label: label.clone(),
            }
            .into());
        }
        if !route.is_any() {
            return Err(setup(format!(
                "none of its servers can be reached through {}: it has no address of their kind (IPv4 or IPv6)",
                route.label().unwrap_or_default()
            )));
        }
        return Err(setup("no server given".into()));
    }
    let tls = crate::ftp::client_config(extra_roots).map_err(|e| setup(e.to_string()))?;
    let mut builder = DnsResolver::builder_with_config(
        ResolverConfig::from_name_servers(servers),
        Through {
            tokio: TokioRuntimeProvider::default(),
            route: route.clone(),
        },
    )
    .with_tls_config(tls);
    let opts = builder.options_mut();
    opts.timeout = DNS_TIMEOUT;
    opts.attempts = 1;
    opts.ip_strategy = LookupIpStrategy::Ipv4AndIpv6;
    opts.server_ordering_strategy = ServerOrderingStrategy::UserProvidedOrder;
    opts.use_hosts_file = ResolveHosts::Always;
    builder.build().map_err(|e| setup(e.to_string()))
}

async fn ask(
    resolver: &DnsResolver,
    choice: &DnsChoice,
    host: &str,
    port: u16,
) -> Result<Vec<IpAddr>, DnsError> {
    match resolver.lookup_ip(host).await {
        Ok(found) => {
            let ips: Vec<IpAddr> = found.iter().collect();
            if ips.is_empty() {
                Err(DnsError::NoSuchName {
                    dns: choice.label.clone(),
                    host: host.to_owned(),
                })
            } else {
                Ok(ips)
            }
        }
        Err(e) if e.is_nx_domain() || e.is_no_records_found() => Err(DnsError::NoSuchName {
            dns: choice.label.clone(),
            host: host.to_owned(),
        }),
        Err(_) if choice.fallback => {
            system(host, port)
                .await
                .map_err(|why| DnsError::Unreachable {
                    dns: choice.label.clone(),
                    host: host.to_owned(),
                    why,
                })
        }
        Err(e) => Err(DnsError::Unreachable {
            dns: choice.label.clone(),
            host: host.to_owned(),
            why: e.to_string(),
        }),
    }
}

async fn system(host: &str, port: u16) -> Result<Vec<IpAddr>, String> {
    Ok(tokio::net::lookup_host((host, port))
        .await
        .map_err(|e| e.to_string())?
        .map(|a| a.ip())
        .collect())
}

pub fn client_resolver(choice: &DnsChoice, route: &Route) -> Arc<dyn Resolve> {
    Arc::new(Resolver::new(&[], 443, choice, &[], route, None))
}

pub async fn lookup(
    choice: &DnsChoice,
    host: &str,
    port: u16,
    extra_roots: &[Vec<u8>],
    route: &Route,
) -> Result<Vec<IpAddr>, DnsError> {
    if let Ok(ip) = host.trim_matches(['[', ']']).parse::<IpAddr>() {
        route.check(ip)?;
        return Ok(vec![ip]);
    }
    if let Route::Down { label } = route {
        return Err(crate::net::NetError::Down {
            label: label.clone(),
        }
        .into());
    }
    let found = if choice.is_system() || local_name(host) {
        system(host, port)
            .await
            .map_err(|why| DnsError::Unreachable {
                dns: "the system's DNS".into(),
                host: host.to_owned(),
                why,
            })?
    } else {
        let resolver = build(choice, extra_roots, route).await?;
        ask(&resolver, choice, host, port).await?
    };
    reachable(found, route)
}

fn reachable(ips: Vec<IpAddr>, route: &Route) -> Result<Vec<IpAddr>, DnsError> {
    let first = ips.first().copied();
    let kept = route.keep(ips);
    match first {
        Some(ip) if kept.is_empty() => Err(route.check(ip).unwrap_err().into()),
        _ => Ok(kept),
    }
}

pub async fn test(
    choice: &DnsChoice,
    host: &str,
    extra_roots: &[Vec<u8>],
    route: &Route,
) -> Result<(Duration, Vec<IpAddr>), DnsError> {
    let strict = DnsChoice {
        fallback: false,
        ..choice.clone()
    };
    let started = Instant::now();
    let ips = if strict.is_system() {
        system(host, 443)
            .await
            .map_err(|why| DnsError::Unreachable {
                dns: "the system's DNS".into(),
                host: host.to_owned(),
                why,
            })?
    } else {
        let resolver = build(&strict, extra_roots, route).await?;
        ask(&resolver, &strict, host, 443).await?
    };
    Ok((started.elapsed(), ips))
}

const STAGGER: Duration = Duration::from_millis(250);
const RACE_BUDGET: Duration = Duration::from_secs(3);
const REMEMBER: Duration = Duration::from_secs(300);

fn lookup_limit(connect_timeout: Duration) -> Duration {
    connect_timeout.mul_f64(0.9)
}

pub(crate) struct Resolver {
    hosts: HashMap<String, Vec<IpAddr>>,
    port: u16,
    dns: Arc<Chosen>,
    limit: Option<Duration>,
    family: HashMap<String, bool>,
}

struct Chosen {
    choice: DnsChoice,
    extra_roots: Vec<Vec<u8>>,
    route: Route,
    resolver: tokio::sync::OnceCell<Result<DnsResolver, DnsError>>,
}

impl Resolver {
    pub(crate) fn new(
        hosts: &[(String, Vec<IpAddr>)],
        port: u16,
        dns: &DnsChoice,
        extra_roots: &[Vec<u8>],
        route: &Route,
        connect_timeout: Option<Duration>,
    ) -> Self {
        Resolver {
            hosts: hosts
                .iter()
                .map(|(h, ips)| (h.to_ascii_lowercase(), ips.clone()))
                .collect(),
            port,
            dns: Arc::new(Chosen {
                choice: dns.clone(),
                extra_roots: extra_roots.to_vec(),
                route: route.clone(),
                resolver: tokio::sync::OnceCell::new(),
            }),
            limit: connect_timeout.map(lookup_limit),
            family: HashMap::new(),
        }
    }

    pub(crate) fn kept_to(mut self, family: &[(String, bool)]) -> Self {
        self.family = family
            .iter()
            .map(|(h, v4)| (h.to_ascii_lowercase(), *v4))
            .collect();
        self
    }
}

impl Resolve for Resolver {
    fn resolve(&self, name: Name) -> Resolving {
        let host = name.as_str().to_ascii_lowercase();
        let fixed = self.hosts.get(&host).cloned();
        let kept = self.family.get(&host).copied();
        let port = self.port;
        let dns = self.dns.clone();
        let limit = self.limit;
        Box::pin(async move {
            let started = std::time::Instant::now();
            let found: Result<Addrs, Box<dyn std::error::Error + Send + Sync>> = async {
                if let Route::Down { label } = &dns.route {
                    return Err(Box::new(DnsError::from(crate::net::NetError::Down {
                        label: label.clone(),
                    }))
                        as Box<dyn std::error::Error + Send + Sync>);
                }
                let by_system = dns.choice.is_system() || local_name(&host);
                let lookup = async {
                    Ok::<_, Box<dyn std::error::Error + Send + Sync>>(match fixed {
                        Some(ips) => ips,
                        None if by_system => tokio::net::lookup_host((host.as_str(), port))
                            .await?
                            .map(|a| a.ip())
                            .collect(),
                        None => {
                            let resolver = dns
                                .resolver
                                .get_or_init(|| build(&dns.choice, &dns.extra_roots, &dns.route))
                                .await
                                .as_ref()
                                .map_err(|e| {
                                    Box::new(e.clone()) as Box<dyn std::error::Error + Send + Sync>
                                })?;
                            ask(resolver, &dns.choice, &host, port).await?
                        }
                    })
                };
                let ips: Vec<IpAddr> = match limit {
                    None => lookup.await?,
                    Some(limit) => tokio::time::timeout(limit, lookup).await.map_err(|_| {
                        DnsError::Unreachable {
                            dns: if by_system {
                                "the system's DNS".into()
                            } else {
                                dns.choice.label.clone()
                            },
                            host: host.clone(),
                            why: format!("no answer in {:.1} s", limit.as_secs_f64()),
                        }
                    })??,
                };
                found().lock().unwrap().insert(host.clone(), ips.clone());
                let ips = of_family(kept, reachable(ips, &dns.route)?);
                let ips = reachable_first(&host, ips, port, &dns.route).await;
                let addrs: Addrs = Box::new(ips.into_iter().map(|ip| SocketAddr::new(ip, 0)));
                Ok(addrs)
            }
            .await;
            crate::server::dns_spent(started.elapsed());
            found
        })
    }
}

fn of_family(kept: Option<bool>, ips: Vec<IpAddr>) -> Vec<IpAddr> {
    match kept {
        Some(v4) if ips.iter().any(|ip| ip.is_ipv4() == v4) => {
            ips.into_iter().filter(|ip| ip.is_ipv4() == v4).collect()
        }
        _ => ips,
    }
}

fn found() -> &'static Mutex<HashMap<String, Vec<IpAddr>>> {
    static FOUND: OnceLock<Mutex<HashMap<String, Vec<IpAddr>>>> = OnceLock::new();
    FOUND.get_or_init(Default::default)
}

#[derive(Debug, PartialEq, Eq)]
pub(crate) enum OtherFamily {
    Has,
    Unreachable(String),
    No,
}

pub(crate) fn other_family(host: &str, by: IpAddr, route: &Route) -> OtherFamily {
    let host = host.to_ascii_lowercase();
    let all = found()
        .lock()
        .unwrap()
        .get(&host)
        .cloned()
        .unwrap_or_default();
    if !all.contains(&by) {
        return OtherFamily::No;
    }
    let others: Vec<IpAddr> = all
        .into_iter()
        .filter(|ip| ip.is_ipv4() != by.is_ipv4())
        .collect();
    match others.is_empty() {
        true => OtherFamily::No,
        false if route.keep(others).is_empty() => {
            OtherFamily::Unreachable(route.label().unwrap_or_default().to_owned())
        }
        false => OtherFamily::Has,
    }
}

fn winners() -> &'static Mutex<HashMap<String, (IpAddr, Instant)>> {
    static WINNERS: OnceLock<Mutex<HashMap<String, (IpAddr, Instant)>>> = OnceLock::new();
    WINNERS.get_or_init(Default::default)
}

async fn reachable_first(
    host: &str,
    mut ips: Vec<IpAddr>,
    port: u16,
    route: &Route,
) -> Vec<IpAddr> {
    if ips.len() < 2 {
        return ips;
    }
    let remembered = winners()
        .lock()
        .unwrap()
        .get(host)
        .filter(|(_, at)| at.elapsed() < REMEMBER)
        .map(|(ip, _)| *ip);
    let first = match remembered.and_then(|ip| ips.iter().position(|x| *x == ip)) {
        Some(i) => Some(i),
        None => race(&ips, port, route).await,
    };
    if let Some(i) = first {
        winners()
            .lock()
            .unwrap()
            .insert(host.to_owned(), (ips[i], Instant::now()));
        let ip = ips.remove(i);
        ips.insert(0, ip);
    }
    ips
}

async fn race(ips: &[IpAddr], port: u16, route: &Route) -> Option<usize> {
    let deadline = tokio::time::Instant::now() + RACE_BUDGET;
    let mut attempts = JoinSet::new();
    let mut next = 0;
    loop {
        if next < ips.len() {
            let addr = SocketAddr::new(ips[next], port);
            let i = next;
            let route = route.clone();
            attempts
                .spawn(async move { crate::net::tcp_connect(&route, addr).await.ok().map(|_| i) });
            next += 1;
        } else if attempts.is_empty() {
            return None;
        }
        let wait = if next < ips.len() {
            STAGGER
        } else {
            deadline.saturating_duration_since(tokio::time::Instant::now())
        };
        match tokio::time::timeout(wait, attempts.join_next()).await {
            Ok(Some(Ok(Some(i)))) => return Some(i),
            Ok(_) => {}
            Err(_) if next < ips.len() => {}
            Err(_) => return None,
        }
        if tokio::time::Instant::now() >= deadline {
            return None;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn a_listening_address_wins_over_a_dead_one() {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let port = listener.local_addr().unwrap().port();
        let dead: IpAddr = "192.0.2.1".parse().unwrap();
        let live: IpAddr = "127.0.0.1".parse().unwrap();
        let started = Instant::now();
        let ips = reachable_first("race.test", vec![dead, live], port, &Route::Any).await;
        assert_eq!(ips, vec![live, dead]);
        assert!(
            started.elapsed() < Duration::from_secs(1),
            "{:?}",
            started.elapsed()
        );
    }

    #[test]
    fn local_names_stay_with_the_system() {
        for n in [
            "localhost",
            "nas",
            "printer.local",
            "a.b.lan",
            "x.home.arpa",
            "svc.internal",
            "app.localhost",
        ] {
            assert!(local_name(n), "{n}");
        }
        for n in [
            "github.com",
            "example.org",
            "local.example.com",
            "internal.net",
        ] {
            assert!(!local_name(n), "{n}");
        }
    }

    #[test]
    fn servers_parse_with_and_without_ports() {
        let s = parse_servers("9.9.9.9, 1.1.1.1:5353; [2620:fe::fe]:853 2620:fe::9", 53).unwrap();
        let want: Vec<SocketAddr> = vec![
            "9.9.9.9:53".parse().unwrap(),
            "1.1.1.1:5353".parse().unwrap(),
            "[2620:fe::fe]:853".parse().unwrap(),
            "[2620:fe::9]:53".parse().unwrap(),
        ];
        assert_eq!(s, want);
        assert_eq!(
            parse_servers("9.9.9.9 dns.google", 53),
            Err("dns.google".into())
        );
        assert_eq!(parse_servers("", 53), Ok(vec![]));
    }

    #[test]
    fn presets_make_their_choices() {
        let n = Preset::by_id("nextdns").unwrap();
        assert!(!n.offers(Mode::Plain) && n.offers(Mode::Https));
        let c = n.choice(Mode::Https, "abc123", false, "NextDNS".into());
        assert_eq!(
            c.dns,
            Dns::Https {
                url: "https://dns.nextdns.io/abc123".into(),
                bootstrap: n.plain.iter().map(|a| a.parse().unwrap()).collect()
            }
        );
        match n.choice(Mode::Tls, "abc123", false, String::new()).dns {
            Dns::Tls { name, servers } => {
                assert_eq!(name, "abc123.dns.nextdns.io");
                assert!(servers.iter().all(|s| s.port() == 853));
            }
            other => panic!("{other:?}"),
        }
        assert!(valid_nextdns_profile("") && valid_nextdns_profile("a1b2c3"));
        assert!(!valid_nextdns_profile("xyz") && !valid_nextdns_profile("a1b2c3d"));
    }

    async fn silent_dns() -> SocketAddr {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        tokio::spawn(async move {
            let mut held = Vec::new();
            while let Ok((stream, _)) = listener.accept().await {
                held.push(stream);
            }
        });
        addr
    }

    #[tokio::test]
    async fn an_unreachable_dns_fails_without_asking_the_system() {
        let choice = DnsChoice {
            dns: Dns::Plain(vec![silent_dns().await]),
            fallback: false,
            label: "Dead DNS".into(),
        };
        let host = "dead-dns-probe.mdm-test";
        let started = Instant::now();
        match lookup(&choice, host, 443, &[], &Route::Any).await {
            Err(DnsError::Unreachable { dns, host: got, .. }) => {
                assert_eq!((dns.as_str(), got.as_str()), ("Dead DNS", host))
            }
            other => panic!("{other:?}"),
        }
        assert!(
            started.elapsed() < DNS_TIMEOUT * 3,
            "{:?}",
            started.elapsed()
        );
        assert!(
            lookup(&choice, "localhost", 80, &[], &Route::Any)
                .await
                .is_ok()
        );
    }

    #[tokio::test]
    #[ignore = "asks the real public DNS services"]
    async fn real_providers_answer_in_every_mode() {
        let mut failed = Vec::new();
        for p in PRESETS {
            for mode in [Mode::Plain, Mode::Tls, Mode::Https] {
                if !p.offers(mode) {
                    continue;
                }
                let label = format!("{} {mode:?}", p.name);
                let choice = p.choice(mode, "", false, label.clone());
                match test(&choice, "github.com", &[], &Route::Any).await {
                    Ok((took, ips)) => eprintln!("{label}: {took:?} {ips:?}"),
                    Err(e) => {
                        eprintln!("{label}: {e}");
                        failed.push(label);
                    }
                }
            }
        }
        let literal = DnsChoice {
            dns: Dns::Https {
                url: "https://1.1.1.1/dns-query".into(),
                bootstrap: vec![],
            },
            fallback: false,
            label: "1.1.1.1 DoH".into(),
        };
        match test(&literal, "github.com", &[], &Route::Any).await {
            Ok((took, ips)) => eprintln!("1.1.1.1 DoH: {took:?} {ips:?}"),
            Err(e) => failed.push(format!("1.1.1.1 DoH: {e}")),
        }
        let q9 = Preset::by_id("quad9")
            .unwrap()
            .choice(Mode::Https, "", false, "Quad9".into());
        assert!(matches!(
            lookup(
                &q9,
                "no-such-name.invalid-test-mdm.example",
                443,
                &[],
                &Route::Any
            )
            .await,
            Err(DnsError::NoSuchName { .. })
        ));
        let dead = DnsChoice {
            dns: Dns::Plain(vec!["192.0.2.1:53".parse().unwrap()]),
            fallback: true,
            label: "Dead DNS".into(),
        };
        assert!(
            lookup(&dead, "github.com", 443, &[], &Route::Any)
                .await
                .is_ok()
        );
        assert!(failed.is_empty(), "failed: {failed:?}");
    }

    #[tokio::test(start_paused = true)]
    async fn one_address_is_not_raced() {
        let ip: IpAddr = "192.0.2.1".parse().unwrap();
        let started = tokio::time::Instant::now();
        assert_eq!(
            reachable_first("single.test", vec![ip], 9, &Route::Any).await,
            vec![ip]
        );
        assert!(started.elapsed() < Duration::from_millis(50));
    }
    #[test]
    fn a_host_kept_to_a_family_gets_only_its_addresses() {
        let ips =
            |list: &[&str]| -> Vec<IpAddr> { list.iter().map(|ip| ip.parse().unwrap()).collect() };
        let both = ips(&["2001:db8::1", "192.0.2.1", "2001:db8::2", "192.0.2.2"]);
        assert_eq!(of_family(None, both.clone()), both);
        assert_eq!(
            of_family(Some(true), both.clone()),
            ips(&["192.0.2.1", "192.0.2.2"])
        );
        assert_eq!(
            of_family(Some(false), both.clone()),
            ips(&["2001:db8::1", "2001:db8::2"])
        );
        assert_eq!(
            of_family(Some(true), ips(&["2001:db8::1"])),
            ips(&["2001:db8::1"])
        );
        let r = Resolver::new(&[], 80, &DnsChoice::default(), &[], &Route::Any, None)
            .kept_to(&[("Kept.MDM.test".into(), true)]);
        assert_eq!(r.family.get("kept.mdm.test"), Some(&true));
        assert_eq!(r.family.get("other.mdm.test"), None);
    }

    #[test]
    fn the_other_family_is_the_refusing_hosts_own_and_reachable() {
        let ips =
            |list: &[&str]| -> Vec<IpAddr> { list.iter().map(|ip| ip.parse().unwrap()).collect() };
        let set = |host: &str, list: &[&str]| {
            found().lock().unwrap().insert(host.to_owned(), ips(list));
        };
        let (v4, v6): (IpAddr, IpAddr) =
            ("192.0.2.1".parse().unwrap(), "2001:db8::1".parse().unwrap());
        set("both.other.test", &["192.0.2.1", "2001:db8::1"]);
        set("one.other.test", &["192.0.2.1", "192.0.2.2"]);
        let any = Route::Any;
        assert_eq!(other_family("Both.other.test", v6, &any), OtherFamily::Has);
        assert_eq!(other_family("both.other.test", v4, &any), OtherFamily::Has);
        assert_eq!(other_family("one.other.test", v4, &any), OtherFamily::No);
        assert_eq!(
            other_family("unknown.other.test", v6, &any),
            OtherFamily::No
        );
        let proxy: IpAddr = "198.51.100.7".parse().unwrap();
        assert_eq!(
            other_family("both.other.test", proxy, &any),
            OtherFamily::No
        );
        let v6_only = Route::Bound(Arc::new(crate::net::Binding {
            label: "Tunnel".into(),
            v6: Some("2001:db8::9".parse().unwrap()),
            ..Default::default()
        }));
        if !cfg!(windows) {
            assert_eq!(
                other_family("both.other.test", v6, &v6_only),
                OtherFamily::Unreachable("Tunnel".into())
            );
        }
    }
}
