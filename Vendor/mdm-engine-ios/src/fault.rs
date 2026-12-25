
use std::error::Error as StdError;
use std::io;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Fault {
    NoSuchHost,
    Refused,
    Reset,
    Unreachable,
    TimedOut,
    Secure,
    Status(u16),
    CutShort,
    Other,
}

pub fn of_engine(e: &crate::Error) -> Option<Fault> {
    use crate::{Error as E, NetKind};
    Some(match e {
        E::Http(h) => of_http(h),
        E::Status(s) | E::Throttled(s, _) => Fault::Status(s.as_u16()),
        E::ShortBody => Fault::CutShort,
        E::Net { kind, .. } => match kind {
            NetKind::Connect => Fault::Unreachable,
            NetKind::Timeout => Fault::TimedOut,
            NetKind::Lost => Fault::CutShort,
            NetKind::Tls => Fault::Secure,
        },
        E::Certificate(_) => Fault::Secure,
        _ => return None,
    })
}

pub fn of_http(e: &reqwest::Error) -> Fault {
    if let Some(s) = e.status() {
        return Fault::Status(s.as_u16());
    }
    let from_causes = of_causes(e);
    if from_causes != Fault::Other {
        return from_causes;
    }
    if e.is_timeout() {
        Fault::TimedOut
    } else if e.is_body() || e.is_decode() {
        Fault::CutShort
    } else if e.is_connect() {
        Fault::Unreachable
    } else {
        Fault::Other
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct HttpFailure {
    pub what: HttpWhat,
    pub host: Option<String>,
    pub cause: Option<String>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum HttpWhat {
    TimedOut,
    NoSuchHost,
    Refused,
    Reset,
    Unreachable,
    Lost,
    Secure,
    CannotConnect,
    Redirects,
    Other,
}

pub fn http_failure(e: &reqwest::Error) -> HttpFailure {
    let what = if e.is_redirect() {
        HttpWhat::Redirects
    } else if e.is_timeout() {
        HttpWhat::TimedOut
    } else if e.is_body() || e.is_decode() {
        HttpWhat::Lost
    } else {
        match of_causes(e) {
            Fault::NoSuchHost => HttpWhat::NoSuchHost,
            Fault::Refused => HttpWhat::Refused,
            Fault::Reset => HttpWhat::Reset,
            Fault::Unreachable => HttpWhat::Unreachable,
            Fault::TimedOut => HttpWhat::TimedOut,
            Fault::Secure => HttpWhat::Secure,
            Fault::CutShort => HttpWhat::Lost,
            _ if e.is_connect() => HttpWhat::CannotConnect,
            _ => HttpWhat::Other,
        }
    };
    let host = e.url().and_then(|u| {
        let host = u.host_str()?;
        Some(match u.port() {
            Some(port) => format!("{host}:{port}"),
            None => host.to_owned(),
        })
    });
    let mut cause = None;
    let mut source = StdError::source(e);
    while let Some(s) = source {
        cause = Some(s.to_string());
        source = s.source();
    }
    let cause = cause
        .map(|c| crate::download::strip_os_error_code(&c))
        .filter(|c| !c.is_empty() && !c.contains("://"));
    HttpFailure { what, host, cause }
}

pub fn of_causes(e: &(dyn StdError + 'static)) -> Fault {
    let mut found = Fault::Other;
    let mut next = Some(e);
    while let Some(e) = next {
        let here = one(e);
        if here == Fault::Secure {
            return here;
        }
        if found == Fault::Other {
            found = here;
        }
        next = e.source();
    }
    found
}

fn one(e: &(dyn StdError + 'static)) -> Fault {
    if e.downcast_ref::<rustls::Error>().is_some() || crate::tls::is_no_roots(e) {
        return Fault::Secure;
    }
    if let Some(d) = e.downcast_ref::<crate::DnsError>() {
        return match d {
            crate::DnsError::Adapter(_) => Fault::Unreachable,
            _ => Fault::NoSuchHost,
        };
    }
    if let Some(io) = e.downcast_ref::<io::Error>() {
        if let Some(inner) = io.get_ref() {
            let inner = one(inner);
            if inner != Fault::Other {
                return inner;
            }
        }
        return match io.kind() {
            io::ErrorKind::ConnectionRefused => Fault::Refused,
            io::ErrorKind::ConnectionReset | io::ErrorKind::ConnectionAborted => Fault::Reset,
            io::ErrorKind::TimedOut => Fault::TimedOut,
            io::ErrorKind::HostUnreachable
            | io::ErrorKind::NetworkUnreachable
            | io::ErrorKind::NetworkDown
            | io::ErrorKind::AddrNotAvailable => Fault::Unreachable,
            io::ErrorKind::UnexpectedEof => Fault::CutShort,
            _ => Fault::Other,
        };
    }
    if e.to_string().starts_with("dns error") {
        return Fault::NoSuchHost;
    }
    Fault::Other
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn io_kinds() {
        let refused = io::Error::from(io::ErrorKind::ConnectionRefused);
        assert_eq!(of_causes(&refused), Fault::Refused);
        let wrapped = io::Error::new(io::ErrorKind::InvalidData, rustls::Error::DecryptError);
        assert_eq!(of_causes(&wrapped), Fault::Secure);
        let no_name = crate::DnsError::NoSuchName {
            dns: "1.1.1.1".into(),
            host: "x.invalid".into(),
        };
        assert_eq!(of_causes(&no_name), Fault::NoSuchHost);
        assert_eq!(of_causes(&io::Error::other("what")), Fault::Other);
    }
}
