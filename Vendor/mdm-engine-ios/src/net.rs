
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr};
use std::sync::{Arc, OnceLock};
use std::time::Duration;

#[derive(Clone, Debug, Default, PartialEq, Eq, Hash)]
pub enum Route {
    #[default]
    Any,
    Bound(Arc<Binding>),
    Down { label: String },
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Hash)]
pub struct Binding {
    pub label: String,
    pub name: String,
    pub index: u32,
    pub v4: Option<Ipv4Addr>,
    pub v6: Option<Ipv6Addr>,
    #[doc(hidden)]
    pub loopback_too: bool,
}

impl Route {
    pub fn is_any(&self) -> bool {
        matches!(self, Route::Any)
    }

    pub fn label(&self) -> Option<&str> {
        match self {
            Route::Any => None,
            Route::Bound(b) => Some(&b.label),
            Route::Down { label } => Some(label),
        }
    }

    pub fn check(&self, ip: IpAddr) -> Result<(), NetError> {
        match self {
            Route::Any => Ok(()),
            Route::Down { label } => Err(NetError::Down {
                label: label.clone(),
            }),
            Route::Bound(b) if b.allows(ip) => Ok(()),
            Route::Bound(b) => Err(NetError::Family {
                label: b.label.clone(),
                ip,
            }),
        }
    }

    pub fn keep(&self, ips: Vec<IpAddr>) -> Vec<IpAddr> {
        match self {
            Route::Bound(b) => ips.into_iter().filter(|ip| b.allows(*ip)).collect(),
            _ => ips,
        }
    }
}

impl Binding {
    pub fn allows(&self, dst: IpAddr) -> bool {
        if self.exempt(dst) {
            return true;
        }
        if cfg!(windows) {
            return self
                .windows_local()
                .is_some_and(|l| l.is_ipv4() == dst.is_ipv4());
        }
        match dst {
            IpAddr::V4(_) => self.v4.is_some(),
            IpAddr::V6(_) => self.v6.is_some(),
        }
    }

    fn exempt(&self, dst: IpAddr) -> bool {
        dst.is_loopback() && !self.loopback_too
    }

    pub(crate) fn windows_local(&self) -> Option<IpAddr> {
        self.v4.map(IpAddr::V4).or(self.v6.map(IpAddr::V6))
    }

    fn pin(&self, socket: &socket2::Socket, dst: SocketAddr) -> std::io::Result<()> {
        #[cfg(windows)]
        {
            let local = match dst {
                SocketAddr::V4(_) => self.v4.map(IpAddr::V4),
                SocketAddr::V6(_) => self.v6.map(IpAddr::V6),
            }
            .ok_or_else(|| std::io::Error::other("no address of that family"))?;
            socket.bind(&SocketAddr::new(local, 0).into())
        }
        #[cfg(any(target_os = "linux", target_os = "android"))]
        {
            let _ = dst;
            socket.bind_device(Some(self.name.as_bytes()))
        }
        #[cfg(target_os = "macos")]
        {
            let index = std::num::NonZeroU32::new(self.index)
                .ok_or_else(|| std::io::Error::other("no interface index"))?;
            match dst {
                SocketAddr::V4(_) => socket.bind_device_by_index_v4(Some(index)),
                SocketAddr::V6(_) => socket.bind_device_by_index_v6(Some(index)),
            }
        }
        #[cfg(not(any(
            windows,
            target_os = "linux",
            target_os = "android",
            target_os = "macos"
        )))]
        {
            let _ = (socket, dst);
            Err(std::io::Error::other(
                "binding to an adapter isn't supported on this system",
            ))
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, thiserror::Error)]
pub enum NetError {
    #[error("the network adapter {label} is not connected")]
    Down { label: String },
    #[error("{ip} can't be reached through {label}: it has no address of that kind (IPv4 or IPv6)")]
    Family { label: String, ip: IpAddr },
    #[error(
        "a server on this computer sent the download elsewhere, which would not go through {label}"
    )]
    Unbound { label: String },
    #[error("{what} can't go through a chosen network adapter ({label}) yet")]
    NotSupported { label: String, what: String },
}

pub fn check_url(route: &Route, url: &url::Url) -> Result<(), NetError> {
    match url.host() {
        Some(url::Host::Ipv4(ip)) => route.check(IpAddr::V4(ip)),
        Some(url::Host::Ipv6(ip)) => route.check(IpAddr::V6(ip)),
        _ => match route {
            Route::Down { label } => Err(NetError::Down {
                label: label.clone(),
            }),
            _ => Ok(()),
        },
    }
}

pub fn system_proxy(url: &url::Url) -> Option<String> {
    let uri: http::Uri = url.as_str().parse().ok()?;
    system_matcher()
        .intercept(&uri)
        .map(|i| i.uri().to_string())
}

#[cfg(not(windows))]
fn system_matcher() -> hyper_util::client::proxy::matcher::Matcher {
    hyper_util::client::proxy::matcher::Matcher::from_system()
}

#[cfg(windows)]
fn system_matcher() -> hyper_util::client::proxy::matcher::Matcher {
    let settings = windows_registry::CURRENT_USER
        .open(r"Software\Microsoft\Windows\CurrentVersion\Internet Settings")
        .ok();
    let get = |name: &str| settings.as_ref()?.get_string(name).ok();
    let on = settings
        .as_ref()
        .and_then(|s| s.get_u32("ProxyEnable").ok())
        .is_some_and(|v| v != 0);
    windows_matcher(
        on.then(|| get("ProxyServer")).flatten().as_deref(),
        get("ProxyOverride").as_deref(),
    )
}

#[cfg(any(windows, test))]
fn windows_matcher(
    server: Option<&str>,
    bypass: Option<&str>,
) -> hyper_util::client::proxy::matcher::Matcher {
    let builder = hyper_util::client::proxy::matcher::Matcher::builder();
    let Some(server) = server.map(str::trim).filter(|s| !s.is_empty()) else {
        return builder.build();
    };
    builder
        .http(server.to_owned())
        .https(server.to_owned())
        .no(bypass.map(windows_bypass).unwrap_or_default())
        .build()
}

#[cfg(any(windows, test))]
fn windows_bypass(value: &str) -> String {
    let cidr = |entry: &str| -> Option<String> {
        let parts: Vec<&str> = entry.split('.').collect();
        let wild = parts.iter().position(|p| *p == "*")?;
        if wild == 0 || wild > 3 || parts[wild..].iter().any(|p| *p != "*") {
            return None;
        }
        let mut octets = [0u8; 4];
        for (i, p) in parts[..wild].iter().enumerate() {
            octets[i] = p.parse().ok()?;
        }
        let [a, b, c, d] = octets;
        Some(format!("{a}.{b}.{c}.{d}/{}", wild * 8))
    };
    value
        .split(';')
        .map(str::trim)
        .filter(|e| !e.is_empty())
        .map(|e| cidr(e).unwrap_or_else(|| e.to_owned()))
        .collect::<Vec<_>>()
        .join(",")
        .replace("*.", "")
}

pub fn with_system_proxy(builder: reqwest::ClientBuilder) -> reqwest::ClientBuilder {
    #[cfg(windows)]
    {
        builder
            .no_proxy()
            .proxy(reqwest::Proxy::custom(system_proxy))
    }
    #[cfg(not(windows))]
    {
        builder
    }
}

pub fn bind_client(
    builder: reqwest::ClientBuilder,
    route: &Route,
    to_this_computer: bool,
) -> Result<reqwest::ClientBuilder, NetError> {
    let builder = crate::tls::configure(builder);
    bind_route(builder, route, to_this_computer)
}

pub(crate) fn bind_route(
    builder: reqwest::ClientBuilder,
    route: &Route,
    to_this_computer: bool,
) -> Result<reqwest::ClientBuilder, NetError> {
    match route {
        Route::Any => Ok(builder),
        Route::Down { label } => Err(NetError::Down {
            label: label.clone(),
        }),
        Route::Bound(_) if to_this_computer => Ok(builder),
        Route::Bound(b) => {
            #[cfg(windows)]
            {
                Ok(builder.local_address(b.windows_local()))
            }
            #[cfg(any(target_os = "linux", target_os = "android", target_os = "macos"))]
            {
                Ok(builder.interface(&b.name))
            }
            #[cfg(not(any(
                windows,
                target_os = "linux",
                target_os = "android",
                target_os = "macos"
            )))]
            {
                let _ = builder;
                Err(NetError::Down {
                    label: b.label.clone(),
                })
            }
        }
    }
}

pub fn client_builder(
    dns: &crate::dns::DnsChoice,
    route: &Route,
    url: &str,
) -> Result<reqwest::ClientBuilder, NetError> {
    let builder = reqwest::Client::builder().dns_resolver(crate::dns::client_resolver(dns, route));
    if route.is_any() {
        return Ok(with_system_proxy(builder));
    }
    let url = url::Url::parse(url).map_err(|_| NetError::Down {
        label: route.label().unwrap_or_default().to_owned(),
    })?;
    check_url(route, &url)?;
    let (builder, local) = match system_proxy(&url) {
        Some(p) => {
            let host = url::Url::parse(&p)
                .ok()
                .and_then(|u| u.host_str().map(str::to_owned))
                .unwrap_or_default();
            if let Ok(ip) = host.trim_matches(['[', ']']).parse() {
                route.check(ip)?;
            }
            match reqwest::Proxy::all(&p) {
                Ok(proxy) => (builder.no_proxy().proxy(proxy), is_this_computer(&host)),
                Err(_) => (builder.no_proxy(), false),
            }
        }
        None => (builder.no_proxy(), false),
    };
    bind_client(
        builder,
        route,
        local || is_this_computer(url.host_str().unwrap_or("")),
    )
}

pub async fn tcp_connect(
    route: &Route,
    addr: SocketAddr,
) -> std::io::Result<tokio::net::TcpStream> {
    let refused = |e: NetError| std::io::Error::new(std::io::ErrorKind::NetworkUnreachable, e);
    route.check(addr.ip()).map_err(refused)?;
    let b = match route {
        Route::Bound(b) if !b.exempt(addr.ip()) => b,
        _ => return tokio::net::TcpStream::connect(addr).await,
    };
    let socket = socket2::Socket::new(
        socket2::Domain::for_address(addr),
        socket2::Type::STREAM,
        Some(socket2::Protocol::TCP),
    )?;
    b.pin(&socket, addr)?;
    socket.set_nonblocking(true)?;
    let socket = tokio::net::TcpSocket::from_std_stream(socket.into());
    socket.connect(addr).await
}

pub fn tcp_connect_blocking(
    route: &Route,
    addr: SocketAddr,
    timeout: Duration,
) -> std::io::Result<std::net::TcpStream> {
    let refused = |e: NetError| std::io::Error::new(std::io::ErrorKind::NetworkUnreachable, e);
    route.check(addr.ip()).map_err(refused)?;
    let socket = socket2::Socket::new(
        socket2::Domain::for_address(addr),
        socket2::Type::STREAM,
        Some(socket2::Protocol::TCP),
    )?;
    if let Route::Bound(b) = route
        && !b.exempt(addr.ip())
    {
        b.pin(&socket, addr)?;
    }
    socket.connect_timeout(&addr.into(), timeout)?;
    Ok(socket.into())
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Adapter {
    pub name: String,
    pub index: u32,
    pub v4: Vec<Ipv4Addr>,
    pub v6: Vec<Ipv6Addr>,
    pub local_only: Vec<IpAddr>,
}

pub fn adapters() -> Vec<Adapter> {
    use network_interface::{Addr, NetworkInterface, NetworkInterfaceConfig};
    let mut out: Vec<Adapter> = Vec::new();
    for nic in NetworkInterface::show().unwrap_or_default() {
        if nic.internal {
            continue;
        }
        let at = match out.iter().position(|a| a.name == nic.name) {
            Some(i) => i,
            None => {
                out.push(Adapter {
                    name: nic.name.clone(),
                    index: nic.index,
                    v4: Vec::new(),
                    v6: Vec::new(),
                    local_only: Vec::new(),
                });
                out.len() - 1
            }
        };
        let a = &mut out[at];
        for addr in &nic.addr {
            match addr {
                Addr::V4(v) if v.ip.is_loopback() || v.ip.is_unspecified() => {}
                Addr::V4(v) if v.ip.is_link_local() => a.local_only.push(IpAddr::V4(v.ip)),
                Addr::V4(v) => a.v4.push(v.ip),
                Addr::V6(v) if v.ip.is_loopback() || v.ip.is_unspecified() => {}
                Addr::V6(v) if v.ip.is_unicast_link_local() => a.local_only.push(IpAddr::V6(v.ip)),
                Addr::V6(v) => a.v6.push(v.ip),
            }
        }
    }
    out
}

pub fn route_for(choice: &str, adapters: &[Adapter]) -> Route {
    let choice = choice.trim();
    if choice.is_empty() {
        return Route::Any;
    }
    let down = || Route::Down {
        label: choice.to_owned(),
    };
    if let Ok(ip) = choice.parse::<IpAddr>() {
        let Some(a) = adapters.iter().find(|a| {
            a.v4.iter().any(|v| IpAddr::V4(*v) == ip)
                || a.v6.iter().any(|v| IpAddr::V6(*v) == ip)
                || a.local_only.contains(&ip)
        }) else {
            return down();
        };
        let (v4, v6) = match ip {
            IpAddr::V4(v) => (Some(v), None),
            IpAddr::V6(v) => (None, Some(v)),
        };
        return Route::Bound(Arc::new(Binding {
            label: format!("{} ({ip})", a.name),
            name: a.name.clone(),
            index: a.index,
            v4,
            v6,
            loopback_too: false,
        }));
    }
    let Some(a) = adapters
        .iter()
        .find(|a| a.name.eq_ignore_ascii_case(choice))
    else {
        return down();
    };
    if a.v4.is_empty() && a.v6.is_empty() {
        return Route::Down {
            label: a.name.clone(),
        };
    }
    Route::Bound(Arc::new(Binding {
        label: a.name.clone(),
        name: a.name.clone(),
        index: a.index,
        v4: a.v4.first().copied(),
        v6: a
            .v6
            .iter()
            .find(|v| !v.is_unique_local())
            .or(a.v6.first())
            .copied(),
        loopback_too: false,
    }))
}

pub fn is_this_computer(host: &str) -> bool {
    let host = host.trim_matches(['[', ']']);
    host.eq_ignore_ascii_case("localhost")
        || host.parse::<IpAddr>().is_ok_and(|ip| ip.is_loopback())
}

static SOURCE: OnceLock<fn(IpAddr) -> Option<IpAddr>> = OnceLock::new();

pub fn set_source_lookup(f: fn(IpAddr) -> Option<IpAddr>) {
    let _ = SOURCE.set(f);
}

pub fn source_address(dst: IpAddr) -> Option<IpAddr> {
    if let Some(f) = SOURCE.get() {
        return f(dst);
    }
    #[cfg(not(windows))]
    {
        let unspecified: SocketAddr = match dst {
            IpAddr::V4(_) => (Ipv4Addr::UNSPECIFIED, 0).into(),
            IpAddr::V6(_) => (Ipv6Addr::UNSPECIFIED, 0).into(),
        };
        if let Ok(ip) = std::net::UdpSocket::bind(unspecified)
            .and_then(|s| s.connect((dst, 9)).map(|_| s))
            .and_then(|s| s.local_addr())
            .map(|a| a.ip())
        {
            return Some(ip);
        }
    }
    adapters().into_iter().find_map(|a| match dst {
        IpAddr::V4(_) => a.v4.first().copied().map(IpAddr::V4),
        IpAddr::V6(_) => a.v6.first().copied().map(IpAddr::V6),
    })
}

pub(crate) const CONNECT: Duration = Duration::from_secs(10);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn windows_proxy_settings_are_read_as_windows_writes_them() {
        let goes = |m: &hyper_util::client::proxy::matcher::Matcher, url: &str| {
            m.intercept(&url.parse().unwrap())
                .map(|i| i.uri().to_string())
        };
        let off = windows_matcher(None, Some("*.example"));
        assert_eq!(goes(&off, "https://files.example.org/a.zip"), None);
        let on = windows_matcher(
            Some("127.0.0.1:7890"),
            Some("*.intranet.example;10.*;192.168.1.*;<local>"),
        );
        assert_eq!(
            goes(&on, "https://files.example.org/a.zip").as_deref(),
            Some("http://127.0.0.1:7890/")
        );
        assert_eq!(
            goes(&on, "http://files.example.org/a.zip").as_deref(),
            Some("http://127.0.0.1:7890/")
        );
        for skipped in [
            "https://wiki.intranet.example/a",
            "http://10.1.2.3/a",
            "http://192.168.1.20/a",
        ] {
            assert_eq!(goes(&on, skipped), None, "{skipped}");
        }
        assert_eq!(
            windows_bypass("*.a.example; 10.*;b.example;"),
            "a.example,10.0.0.0/8,b.example"
        );
    }

    fn nic(name: &str, v4: &[&str], v6: &[&str], local: &[&str]) -> Adapter {
        Adapter {
            name: name.into(),
            index: 7,
            v4: v4.iter().map(|s| s.parse().unwrap()).collect(),
            v6: v6.iter().map(|s| s.parse().unwrap()).collect(),
            local_only: local.iter().map(|s| s.parse().unwrap()).collect(),
        }
    }

    #[test]
    fn a_missing_or_addressless_adapter_is_down_never_any() {
        let list = [
            nic("Ethernet", &["192.168.1.11"], &[], &["fe80::1"]),
            nic("ProtonVPN", &[], &[], &[]),
        ];
        assert_eq!(route_for("", &list), Route::Any);
        assert!(matches!(route_for("WireGuard", &list), Route::Down { .. }));
        assert!(matches!(route_for("ProtonVPN", &list), Route::Down { .. }));
        assert!(matches!(route_for("10.9.9.9", &list), Route::Down { .. }));
        let Route::Bound(b) = route_for("ethernet", &list) else {
            panic!("Ethernet is up");
        };
        assert_eq!(b.v4, Some("192.168.1.11".parse().unwrap()));
        assert_eq!(b.v6, None);
        let Route::Bound(b) = route_for("fe80::1", &list) else {
            panic!("fe80::1 is Ethernet's");
        };
        assert_eq!((b.v4, b.v6), (None, Some("fe80::1".parse().unwrap())));
    }

    #[test]
    fn only_the_bound_family_is_reached_and_this_computer_always() {
        let b = Binding {
            label: "VPN".into(),
            v4: Some("10.8.0.2".parse().unwrap()),
            ..Default::default()
        };
        let route = Route::Bound(Arc::new(b.clone()));
        assert!(b.allows("93.184.216.34".parse().unwrap()));
        assert!(!b.allows("2606:2800::1".parse().unwrap()));
        assert!(b.allows("::1".parse().unwrap()));
        assert!(b.allows("127.0.0.1".parse().unwrap()));
        let kept = route.keep(vec![
            "2606:2800::1".parse().unwrap(),
            "1.2.3.4".parse().unwrap(),
        ]);
        assert_eq!(kept, vec!["1.2.3.4".parse::<IpAddr>().unwrap()]);
        assert!(matches!(
            route.check("2606:2800::1".parse().unwrap()),
            Err(NetError::Family { .. })
        ));
        let down = Route::Down {
            label: "VPN".into(),
        };
        assert!(matches!(
            down.check("127.0.0.1".parse().unwrap()),
            Err(NetError::Down { .. })
        ));
        assert!(is_this_computer("[::1]") && is_this_computer("LOCALHOST"));
        assert!(!is_this_computer("192.168.1.1"));
    }

    #[tokio::test]
    async fn a_bound_connection_leaves_from_the_adapter() {
        if cfg!(target_os = "macos") {
            return;
        }
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let route = Route::Bound(Arc::new(Binding {
            label: "test".into(),
            name: "lo".into(),
            index: 1,
            v4: Some(Ipv4Addr::new(127, 0, 0, 2)),
            v6: None,
            loopback_too: true,
        }));
        let (conn, accepted) = tokio::join!(tcp_connect(&route, addr), listener.accept());
        let conn = conn.unwrap();
        let (_, peer) = accepted.unwrap();
        if cfg!(windows) {
            assert_eq!(peer.ip(), IpAddr::from([127, 0, 0, 2]));
        }
        assert_eq!(conn.peer_addr().unwrap(), addr);
        let down = Route::Down {
            label: "test".into(),
        };
        let err = tcp_connect(&down, addr).await.unwrap_err();
        assert_eq!(err.kind(), std::io::ErrorKind::NetworkUnreachable);
    }
}
