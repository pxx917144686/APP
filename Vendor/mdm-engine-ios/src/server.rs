
use std::future::Future;
use std::net::IpAddr;
use std::pin::Pin;
use std::sync::{Arc, Mutex};
use std::task::{Context, Poll};
use std::time::{Duration, Instant};

use crate::download::Head;

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Server {
    pub ip: Option<IpAddr>,
    pub rtt: Option<Duration>,
    pub proxied: bool,
    pub cdn: Option<&'static str>,
}

#[derive(Debug, Default)]
pub struct ServerSeen {
    inner: Mutex<Seen>,
}

#[derive(Debug, Default)]
struct Seen {
    server: Server,
    quickest: Option<Duration>,
    tls: bool,
    answered: bool,
    refused_cert: Option<crate::tls::CertInfo>,
}

impl ServerSeen {
    pub fn get(&self) -> Option<Server> {
        let s = self.inner.lock().unwrap();
        if !s.answered {
            return None;
        }
        let mut server = s.server.clone();
        server.rtt = s.quickest.map(|d| d / if s.tls { 2 } else { 1 });
        (server.ip.is_some() || server.rtt.is_some()).then_some(server)
    }

    pub(crate) fn set_proxied(&self, proxied: bool) {
        self.inner.lock().unwrap().server.proxied = proxied;
    }

    fn connected_in(&self, d: Duration) {
        let mut s = self.inner.lock().unwrap();
        if s.quickest.is_none_or(|q| d < q) {
            s.quickest = Some(d);
        }
    }

    pub(crate) fn answered(&self, head: &Head) {
        self.inner.lock().unwrap().answer(head);
    }

    pub(crate) fn connection_answered(&self, head: &Head) {
        let mut s = self.inner.lock().unwrap();
        if !s.answered {
            s.answer(head);
        }
    }

    pub(crate) fn record_refused_cert(&self, info: crate::tls::CertInfo) {
        self.inner.lock().unwrap().refused_cert = Some(info);
    }

    pub(crate) fn take_refused_cert(&self) -> Option<crate::tls::CertInfo> {
        self.inner.lock().unwrap().refused_cert.take()
    }
}

impl Seen {
    fn answer(&mut self, head: &Head) {
        if let Some(a) = head.from {
            self.server.ip = Some(a.ip());
        }
        self.tls = head.url.scheme() == "https";
        self.answered = true;
        if let Some(cdn) = cdn_of(&head.headers) {
            self.server.cdn = Some(cdn);
        }
    }
}

pub(crate) fn cdn_of(h: &reqwest::header::HeaderMap) -> Option<&'static str> {
    let has = |name: &str| h.contains_key(name);
    let says = |name: &str, what: &str| {
        h.get(name)
            .and_then(|v| v.to_str().ok())
            .is_some_and(|v| v.to_ascii_lowercase().contains(what))
    };
    if has("cf-ray") || says("server", "cloudflare") {
        Some("Cloudflare")
    } else if has("x-amz-cf-id") || says("via", "cloudfront") {
        Some("Amazon CloudFront")
    } else if says("x-served-by", "cache-") || has("x-fastly-request-id") {
        Some("Fastly")
    } else if says("server", "akamai") || has("x-akamai-transformed") || has("akamai-grn") {
        Some("Akamai")
    } else if has("x-azure-ref") || has("x-msedge-ref") {
        Some("Azure Front Door")
    } else if has("x-goog-generation") || says("server", "gws") || says("via", "google") {
        Some("Google")
    } else if has("x-bunny-cache") || says("server", "bunnycdn") || has("cdn-requestid") {
        Some("Bunny CDN")
    } else {
        None
    }
}

tokio::task_local! {
    static DNS_SPENT: std::cell::Cell<Duration>;
}

pub(crate) fn dns_spent(d: Duration) {
    let _ = DNS_SPENT.try_with(|c| c.set(c.get() + d));
}

#[derive(Clone)]
pub(crate) struct Timed(pub Arc<ServerSeen>);

impl<S> tower_layer::Layer<S> for Timed {
    type Service = TimedService<S>;
    fn layer(&self, inner: S) -> Self::Service {
        TimedService {
            inner,
            seen: self.0.clone(),
        }
    }
}

#[derive(Clone)]
pub(crate) struct TimedService<S> {
    inner: S,
    seen: Arc<ServerSeen>,
}

impl<S, R> tower_service::Service<R> for TimedService<S>
where
    S: tower_service::Service<R>,
    S::Future: Send + 'static,
    S::Response: Send + 'static,
    S::Error: Send + 'static,
{
    type Response = S::Response;
    type Error = S::Error;
    type Future = Pin<Box<dyn Future<Output = Result<S::Response, S::Error>> + Send>>;

    fn poll_ready(&mut self, cx: &mut Context<'_>) -> Poll<Result<(), S::Error>> {
        self.inner.poll_ready(cx)
    }

    fn call(&mut self, req: R) -> Self::Future {
        let seen = self.seen.clone();
        let fut = self.inner.call(req);
        Box::pin(async move {
            let started = Instant::now();
            let dns = std::cell::Cell::new(Duration::ZERO);
            let (res, dns) = DNS_SPENT
                .scope(dns, async move {
                    let res = fut.await;
                    (res, DNS_SPENT.with(|c| c.get()))
                })
                .await;
            if res.is_ok() {
                seen.connected_in(started.elapsed().saturating_sub(dns));
            }
            res
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cdns_are_named_by_their_headers() {
        let h = |pairs: &[(&'static str, &'static str)]| {
            let mut m = reqwest::header::HeaderMap::new();
            for (k, v) in pairs {
                m.insert(*k, v.parse().unwrap());
            }
            cdn_of(&m)
        };
        assert_eq!(h(&[("cf-ray", "8a1-FRA")]), Some("Cloudflare"));
        assert_eq!(h(&[("server", "cloudflare")]), Some("Cloudflare"));
        assert_eq!(h(&[("x-amz-cf-id", "abc")]), Some("Amazon CloudFront"));
        assert_eq!(h(&[("x-served-by", "cache-fra-123-FRA")]), Some("Fastly"));
        assert_eq!(h(&[("server", "AkamaiGHost")]), Some("Akamai"));
        assert_eq!(h(&[("server", "nginx")]), None);
        assert_eq!(h(&[]), None);
    }

    #[test]
    fn the_round_trip_is_the_quickest_connection_over_its_round_trips() {
        let seen = ServerSeen::default();
        assert_eq!(seen.get(), None);
        seen.connected_in(Duration::from_millis(80));
        assert_eq!(seen.get(), None);
        seen.inner.lock().unwrap().answered = true;
        seen.connected_in(Duration::from_millis(60));
        seen.connected_in(Duration::from_millis(90));
        assert_eq!(seen.get().unwrap().rtt, Some(Duration::from_millis(60)));
        seen.inner.lock().unwrap().tls = true;
        assert_eq!(seen.get().unwrap().rtt, Some(Duration::from_millis(30)));
    }

    #[test]
    fn a_connections_answer_is_told_when_none_was() {
        let head = |ip: [u8; 4], url: &str| Head {
            status: reqwest::StatusCode::PARTIAL_CONTENT,
            headers: Default::default(),
            url: url.parse().unwrap(),
            len: None,
            from: Some((ip, 443).into()),
        };
        let seen = ServerSeen::default();
        seen.connected_in(Duration::from_millis(80));
        seen.connection_answered(&head([192, 0, 2, 1], "https://a.test/f"));
        let told = seen.get().unwrap();
        assert_eq!(told.ip, Some(IpAddr::from([192, 0, 2, 1])));
        assert_eq!(told.rtt, Some(Duration::from_millis(40)));
        seen.connection_answered(&head([192, 0, 2, 2], "http://a.test/f"));
        assert_eq!(seen.get(), Some(told));
    }
}
