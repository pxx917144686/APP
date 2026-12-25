
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};

use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::crypto::CryptoProvider;
use rustls::pki_types::{CertificateDer, ServerName, UnixTime};
use rustls::{DigitallySignedStruct, SignatureScheme};
use sha2::{Digest, Sha256};

pub const NO_ROOTS: &str = "this system has no trusted certificates to check the server with \
                            (install the ca-certificates package)";

pub(crate) fn provider() -> Arc<CryptoProvider> {
    Arc::new(rustls::crypto::aws_lc_rs::default_provider())
}

pub fn system_has_roots() -> bool {
    #[cfg(all(unix, not(target_os = "android"), not(target_vendor = "apple")))]
    {
        !system_roots().is_empty()
    }
    #[cfg(not(all(unix, not(target_os = "android"), not(target_vendor = "apple"))))]
    {
        static FOUND: AtomicBool = AtomicBool::new(false);
        if FOUND.load(Ordering::Relaxed) {
            return true;
        }
        let found = rustls_platform_verifier::Verifier::new(provider()).is_ok();
        if found {
            FOUND.store(true, Ordering::Relaxed);
        }
        found
    }
}

#[cfg(all(unix, not(target_os = "android"), not(target_vendor = "apple")))]
const ROOTS_FRESH: std::time::Duration = std::time::Duration::from_secs(600);

#[cfg(all(unix, not(target_os = "android"), not(target_vendor = "apple")))]
const NO_ROOTS_RECHECK: std::time::Duration = std::time::Duration::from_secs(5);

#[cfg(all(unix, not(target_os = "android"), not(target_vendor = "apple")))]
pub(crate) fn system_roots() -> Arc<Vec<CertificateDer<'static>>> {
    use std::time::Instant;
    struct Kept {
        roots: Arc<Vec<CertificateDer<'static>>>,
        at: Instant,
    }
    static KEPT: Mutex<Option<Kept>> = Mutex::new(None);
    static READING: Mutex<()> = Mutex::new(());
    static REFRESHING: AtomicBool = AtomicBool::new(false);
    fn read() -> Arc<Vec<CertificateDer<'static>>> {
        Arc::new(rustls_native_certs::load_native_certs().certs)
    }
    let kept = |k: &Option<Kept>| k.as_ref().map(|k| (k.roots.clone(), k.at.elapsed()));
    if let Some((roots, age)) = kept(&KEPT.lock().unwrap()) {
        if !roots.is_empty() {
            if age >= ROOTS_FRESH && !REFRESHING.swap(true, Ordering::AcqRel) {
                std::thread::spawn(|| {
                    let roots = read();
                    let mut kept = KEPT.lock().unwrap();
                    match kept.as_mut() {
                        Some(k) if roots.is_empty() => k.at = Instant::now(),
                        _ => {
                            *kept = Some(Kept {
                                roots,
                                at: Instant::now(),
                            })
                        }
                    }
                    REFRESHING.store(false, Ordering::Release);
                });
            }
            return roots;
        }
        if age < NO_ROOTS_RECHECK {
            return roots;
        }
    }
    let _reading = READING.lock().unwrap();
    if let Some((roots, age)) = kept(&KEPT.lock().unwrap())
        && (!roots.is_empty() || age < NO_ROOTS_RECHECK)
    {
        return roots;
    }
    let roots = read();
    *KEPT.lock().unwrap() = Some(Kept {
        roots: roots.clone(),
        at: Instant::now(),
    });
    roots
}

#[cfg(not(any(
    all(unix, not(target_os = "android"), not(target_vendor = "apple")),
    target_os = "android"
)))]
pub(crate) fn system_verifier(
    extra: &[Vec<u8>],
    provider: Arc<CryptoProvider>,
) -> Result<Arc<dyn ServerCertVerifier>, rustls::Error> {
    let more = extra.iter().map(|c| CertificateDer::from(c.clone()));
    let system: Arc<dyn ServerCertVerifier> =
        Arc::new(rustls_platform_verifier::Verifier::new_with_extra_roots(
            mozilla_roots().chain(more),
            provider.clone(),
        )?);
    if cfg!(target_vendor = "win7") {
        return Ok(Arc::new(MozillaFirst::new(extra, system, provider)?));
    }
    Ok(system)
}

#[cfg(all(unix, not(target_os = "android"), not(target_vendor = "apple")))]
pub(crate) fn system_verifier(
    extra: &[Vec<u8>],
    provider: Arc<CryptoProvider>,
) -> Result<Arc<dyn ServerCertVerifier>, rustls::Error> {
    let mut store = rustls::RootCertStore::empty();
    for c in mozilla_roots().chain(extra.iter().map(|c| CertificateDer::from(c.clone()))) {
        store.add(c)?;
    }
    store.add_parsable_certificates(system_roots().iter().cloned());
    rustls::client::WebPkiServerVerifier::builder_with_provider(Arc::new(store), provider)
        .build()
        .map(|v| v as Arc<dyn ServerCertVerifier>)
        .map_err(|e| rustls::Error::General(e.to_string()))
}

pub fn mozilla_roots() -> impl Iterator<Item = CertificateDer<'static>> {
    webpki_root_certs::TLS_SERVER_ROOT_CERTS
        .iter()
        .filter(|c| !name_constrained(c))
        .cloned()
}

fn name_constrained(cert: &[u8]) -> bool {
    let has = |part: &[u8]| !part.is_empty() && cert.windows(part.len()).any(|w| w == part);
    webpki_roots::TLS_SERVER_ROOTS.iter().any(|a| {
        a.name_constraints.is_some()
            && has(a.subject.as_ref())
            && has(a.subject_public_key_info.as_ref())
    })
}

pub fn configure(builder: reqwest::ClientBuilder) -> reqwest::ClientBuilder {
    configure_with(builder, &[])
}

fn configure_with(builder: reqwest::ClientBuilder, extra: &[Vec<u8>]) -> reqwest::ClientBuilder {
    match crate::ftp::client_config(extra) {
        Ok(config) => builder.tls_backend_preconfigured(config),
        Err(_) => builder,
    }
}

#[cfg_attr(not(any(target_vendor = "win7", test)), allow(dead_code))]
#[derive(Debug)]
pub(crate) struct MozillaFirst {
    mozilla: Arc<rustls::client::WebPkiServerVerifier>,
    system: Arc<dyn ServerCertVerifier>,
}

#[cfg_attr(not(any(target_vendor = "win7", test)), allow(dead_code))]
impl MozillaFirst {
    pub(crate) fn new(
        extra: &[Vec<u8>],
        system: Arc<dyn ServerCertVerifier>,
        provider: Arc<CryptoProvider>,
    ) -> Result<Self, rustls::Error> {
        let mut roots = rustls::RootCertStore::empty();
        roots.extend(webpki_roots::TLS_SERVER_ROOTS.iter().cloned());
        for c in extra {
            roots.add(CertificateDer::from(c.clone()))?;
        }
        let mozilla =
            rustls::client::WebPkiServerVerifier::builder_with_provider(Arc::new(roots), provider)
                .build()
                .map_err(|e| rustls::Error::General(e.to_string()))?;
        Ok(Self { mozilla, system })
    }
}

impl ServerCertVerifier for MozillaFirst {
    fn verify_server_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        intermediates: &[CertificateDer<'_>],
        server_name: &ServerName<'_>,
        ocsp_response: &[u8],
        now: UnixTime,
    ) -> Result<ServerCertVerified, rustls::Error> {
        match self.mozilla.verify_server_cert(
            end_entity,
            intermediates,
            server_name,
            ocsp_response,
            now,
        ) {
            Ok(verified) => Ok(verified),
            Err(e) if own_fault(&e, end_entity, now) => Err(e),
            Err(_) => self.system.verify_server_cert(
                end_entity,
                intermediates,
                server_name,
                ocsp_response,
                now,
            ),
        }
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        self.system.verify_tls12_signature(message, cert, dss)
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        self.system.verify_tls13_signature(message, cert, dss)
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.system.supported_verify_schemes()
    }
}

#[cfg_attr(not(any(target_vendor = "win7", test)), allow(dead_code))]
fn own_fault(e: &rustls::Error, end_entity: &CertificateDer<'_>, now: UnixTime) -> bool {
    use rustls::CertificateError as C;
    let rustls::Error::InvalidCertificate(c) = e else {
        return false;
    };
    let dates = || inspect_cert(end_entity.as_ref());
    let today = date_of(now);
    match c {
        C::NotValidForName | C::NotValidForNameContext { .. } => true,
        C::Expired | C::ExpiredContext { .. } => dates().not_after.is_some_and(|end| end < today),
        C::NotValidYet | C::NotValidYetContext { .. } => {
            dates().not_before.is_some_and(|start| start > today)
        }
        _ => false,
    }
}

#[cfg_attr(not(any(target_vendor = "win7", test)), allow(dead_code))]
fn date_of(now: UnixTime) -> String {
    let z = (now.as_secs() / 86_400) as i64 + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = doy - (153 * mp + 2) / 5 + 1;
    let month = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = yoe + era * 400 + i64::from(month <= 2);
    format!("{year:04}-{month:02}-{day:02}")
}

pub(crate) fn no_roots_config() -> rustls::ClientConfig {
    let provider = provider();
    let verifier = Arc::new(NoRoots(provider.clone()));
    rustls::ClientConfig::builder_with_provider(provider)
        .with_safe_default_protocol_versions()
        .expect("the default protocol versions are supported")
        .dangerous()
        .with_custom_certificate_verifier(verifier)
        .with_no_client_auth()
}

pub fn is_no_roots(e: &(dyn std::error::Error + 'static)) -> bool {
    let mut next = Some(e);
    while let Some(e) = next {
        if e.to_string().contains(NO_ROOTS) {
            return true;
        }
        next = e.source();
    }
    false
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CertProblem {
    Expired,
    NotYetValid,
    Untrusted,
    WrongName,
    Revoked,
    NotForWebsites,
    #[default]
    Other,
}

impl CertProblem {
    pub fn can_allow(self) -> bool {
        matches!(
            self,
            CertProblem::Expired
                | CertProblem::NotYetValid
                | CertProblem::Untrusted
                | CertProblem::WrongName
        )
    }
}

impl std::fmt::Display for CertProblem {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(match self {
            CertProblem::Expired => "the server's certificate has expired",
            CertProblem::NotYetValid => "the server's certificate is not valid yet",
            CertProblem::Untrusted => {
                "the server's certificate is not trusted (self-signed or from an unknown issuer)"
            }
            CertProblem::WrongName => "the server's certificate is for another name",
            CertProblem::Revoked => "the server's certificate was revoked",
            CertProblem::NotForWebsites => "the server's certificate isn't made for websites",
            CertProblem::Other => "the server's certificate was refused",
        })
    }
}

#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct AllowedCert {
    pub host: String,
    pub port: u16,
    pub sha256: String,
    #[serde(default)]
    pub problem: CertProblem,
}

impl AllowedCert {
    pub fn matches(&self, host: &str, port: u16, sha256: &str, problem: CertProblem) -> bool {
        problem.can_allow()
            && self.problem == problem
            && self.port == port
            && self.host.eq_ignore_ascii_case(host)
            && self.sha256.eq_ignore_ascii_case(sha256)
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CertInfo {
    pub host: String,
    pub port: u16,
    pub sha256: String,
    pub problem: CertProblem,
    pub expired_since: Option<String>,
    pub self_signed: bool,
    pub issuer: Option<String>,
    pub subject_cn: Option<String>,
    pub san: Vec<String>,
    pub not_before: Option<String>,
    pub not_after: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CertRefusal {
    pub problem: CertProblem,
    pub info: Option<Box<CertInfo>>,
}

impl From<CertProblem> for CertRefusal {
    fn from(problem: CertProblem) -> Self {
        Self {
            problem,
            info: None,
        }
    }
}

impl std::fmt::Display for CertRefusal {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        if let Some(info) = &self.info {
            match self.problem {
                CertProblem::Expired => {
                    if let Some(date) = &info.expired_since {
                        return write!(f, "the server's certificate expired on {date}");
                    }
                }
                CertProblem::Untrusted if info.self_signed => {
                    return f.write_str("the server's certificate is self-signed");
                }
                _ => {}
            }
        }
        self.problem.fmt(f)
    }
}

pub fn sha256_hex(der: &[u8]) -> String {
    let digest = Sha256::digest(der);
    let mut out = String::with_capacity(64);
    for b in digest {
        use std::fmt::Write;
        let _ = write!(out, "{b:02x}");
    }
    out
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct CertDetails {
    pub self_signed: bool,
    pub issuer: Option<String>,
    pub subject_cn: Option<String>,
    pub san: Vec<String>,
    pub not_before: Option<String>,
    pub not_after: Option<String>,
}

pub fn inspect_cert(der: &[u8]) -> CertDetails {
    fn read_tlv(data: &[u8]) -> Option<(u8, &[u8], &[u8])> {
        let (&tag, rest) = data.split_first()?;
        let (&len_byte, rest) = rest.split_first()?;
        let (len, rest) = if len_byte < 0x80 {
            (len_byte as usize, rest)
        } else {
            let n = (len_byte & 0x7f) as usize;
            if n == 0 || n > 4 || rest.len() < n {
                return None;
            }
            let mut len = 0usize;
            for &b in &rest[..n] {
                len = (len << 8) | (b as usize);
            }
            (len, &rest[n..])
        };
        if rest.len() < len {
            return None;
        }
        let (val, tail) = rest.split_at(len);
        Some((tag, val, tail))
    }

    fn parse_time(tag: u8, val: &[u8]) -> Option<String> {
        let s = std::str::from_utf8(val).ok()?;
        match tag {
            0x17 if s.len() >= 6 && s[..6].bytes().all(|b| b.is_ascii_digit()) => {
                let yy: u16 = s[..2].parse().ok()?;
                let year = if yy >= 50 { 1900 + yy } else { 2000 + yy };
                Some(format!("{year:04}-{}-{}", &s[2..4], &s[4..6]))
            }
            0x18 if s.len() >= 8 && s[..8].bytes().all(|b| b.is_ascii_digit()) => {
                Some(format!("{}-{}-{}", &s[..4], &s[4..6], &s[6..8]))
            }
            _ => None,
        }
    }

    fn decode_dir_string(tag: u8, val: &[u8]) -> Option<String> {
        match tag {
            0x1e if val.len().is_multiple_of(2) => {
                let (chunks, _) = val.as_chunks::<2>();
                let units: Vec<u16> = chunks.iter().map(|c| u16::from_be_bytes(*c)).collect();
                String::from_utf16(&units).ok()
            }
            0x1c if val.len().is_multiple_of(4) => {
                let (chunks, _) = val.as_chunks::<4>();
                chunks
                    .iter()
                    .map(|c| char::from_u32(u32::from_be_bytes(*c)))
                    .collect()
            }
            0x0c | 0x13 | 0x14 | 0x16 | 0x1a => std::str::from_utf8(val).ok().map(str::to_owned),
            _ => std::str::from_utf8(val).ok().map(str::to_owned),
        }
    }

    fn parse_name_attr(name_val: &[u8], target_oid: &[u8]) -> Option<String> {
        let mut rdn_seq = name_val;
        while let Some((tag, set_val, rest)) = read_tlv(rdn_seq) {
            rdn_seq = rest;
            if tag != 0x31 {
                continue;
            }
            let mut set = set_val;
            while let Some((seq_tag, atv_val, set_rest)) = read_tlv(set) {
                set = set_rest;
                if seq_tag != 0x30 {
                    continue;
                }
                let Some((0x06, oid, after_oid)) = read_tlv(atv_val) else {
                    continue;
                };
                if oid == target_oid
                    && let Some((vtag, vbytes, _)) = read_tlv(after_oid)
                    && let Some(s) = decode_dir_string(vtag, vbytes)
                    && !s.is_empty()
                {
                    return Some(s);
                }
            }
        }
        None
    }

    fn parse_san(ext_val: &[u8]) -> Vec<String> {
        let mut out = Vec::new();
        let Some((0x30, mut names, _)) = read_tlv(ext_val) else {
            return out;
        };
        while let Some((tag, val, rest)) = read_tlv(names) {
            names = rest;
            match tag {
                0x82 => {
                    if let Ok(s) = std::str::from_utf8(val)
                        && !s.is_empty()
                    {
                        out.push(s.to_owned());
                    }
                }
                0x87 => {
                    if let Ok(octets) = <[u8; 4]>::try_from(val) {
                        out.push(std::net::Ipv4Addr::from(octets).to_string());
                    } else if let Ok(octets) = <[u8; 16]>::try_from(val) {
                        out.push(std::net::Ipv6Addr::from(octets).to_string());
                    }
                }
                _ => {}
            }
        }
        out
    }

    const OID_CN: &[u8] = &[0x55, 0x04, 0x03];
    const OID_O: &[u8] = &[0x55, 0x04, 0x0a];
    const OID_OU: &[u8] = &[0x55, 0x04, 0x0b];
    const OID_SAN: &[u8] = &[0x55, 0x1d, 0x11];

    let Some((0x30, cert_val, _)) = read_tlv(der) else {
        return CertDetails::default();
    };
    let Some((0x30, mut tbs, _)) = read_tlv(cert_val) else {
        return CertDetails::default();
    };
    if tbs.first() == Some(&0xa0) {
        let Some((_, _, rest)) = read_tlv(tbs) else {
            return CertDetails::default();
        };
        tbs = rest;
    }
    let Some((_, _, tbs)) = read_tlv(tbs) else {
        return CertDetails::default();
    };
    let Some((_, _, tbs)) = read_tlv(tbs) else {
        return CertDetails::default();
    };
    let Some((_, issuer_val, tbs_after_issuer)) = read_tlv(tbs) else {
        return CertDetails::default();
    };
    let issuer = parse_name_attr(issuer_val, OID_CN)
        .or_else(|| parse_name_attr(issuer_val, OID_O))
        .or_else(|| parse_name_attr(issuer_val, OID_OU));

    let Some((0x30, validity_val, tbs_after_validity)) = read_tlv(tbs_after_issuer) else {
        return CertDetails {
            issuer,
            ..Default::default()
        };
    };
    let (not_before, not_after) = match read_tlv(validity_val) {
        Some((tag1, val1, rest)) => {
            let nb = parse_time(tag1, val1);
            let na = read_tlv(rest).and_then(|(tag2, val2, _)| parse_time(tag2, val2));
            (nb, na)
        }
        None => (None, None),
    };

    let Some((_, subject_val, mut tbs_after_subject)) = read_tlv(tbs_after_validity) else {
        return CertDetails {
            issuer,
            not_before,
            not_after,
            ..Default::default()
        };
    };
    let self_signed = !issuer_val.is_empty() && issuer_val == subject_val;
    let subject_cn = parse_name_attr(subject_val, OID_CN);

    let mut san = Vec::new();
    if let Some((_, _, rest)) = read_tlv(tbs_after_subject) {
        tbs_after_subject = rest;
        while let Some((tag, val, rest)) = read_tlv(tbs_after_subject) {
            tbs_after_subject = rest;
            if tag == 0xa3
                && let Some((0x30, mut exts, _)) = read_tlv(val)
            {
                while let Some((ext_tag, ext_seq, ext_rest)) = read_tlv(exts) {
                    exts = ext_rest;
                    if ext_tag != 0x30 {
                        continue;
                    }
                    let Some((0x06, oid, mut after_oid)) = read_tlv(ext_seq) else {
                        continue;
                    };
                    if oid != OID_SAN {
                        continue;
                    }
                    if after_oid.first() == Some(&0x01)
                        && let Some((_, _, next)) = read_tlv(after_oid)
                    {
                        after_oid = next;
                    }
                    if let Some((0x04, octets, _)) = read_tlv(after_oid) {
                        san = parse_san(octets);
                    }
                    break;
                }
                break;
            }
        }
    }

    CertDetails {
        self_signed,
        issuer,
        subject_cn,
        san,
        not_before,
        not_after,
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum HostPort {
    Single(u16),
    Ambiguous { latest: u16 },
}

impl HostPort {
    pub(crate) fn record(map: &mut HashMap<String, HostPort>, host: &str, port: u16) {
        let key = host.to_ascii_lowercase();
        match map.get(&key).copied() {
            None => {
                map.insert(key, HostPort::Single(port));
            }
            Some(HostPort::Single(p)) if p == port => {}
            Some(_) => {
                map.insert(key, HostPort::Ambiguous { latest: port });
            }
        }
    }
}

pub(crate) fn configure_site(
    builder: reqwest::ClientBuilder,
    extra_roots: &[Vec<u8>],
    allowed_certs: &[AllowedCert],
    ports: Arc<Mutex<HashMap<String, HostPort>>>,
    default_port: u16,
    on_refusal: Arc<dyn Fn(CertInfo) + Send + Sync>,
) -> reqwest::ClientBuilder {
    if extra_roots.is_empty() && !system_has_roots() {
        return builder.tls_backend_preconfigured(no_roots_config());
    }
    let provider = provider();
    let Ok(inner) = crate::ftp::verifier(extra_roots, provider.clone()) else {
        return configure(builder);
    };
    let verifier = Arc::new(SiteVerifier {
        inner,
        allowed: allowed_certs.to_vec(),
        ports,
        default_port,
        on_refusal,
    });
    let config = rustls::ClientConfig::builder_with_provider(provider)
        .with_safe_default_protocol_versions()
        .expect("the default protocol versions are supported")
        .dangerous()
        .with_custom_certificate_verifier(verifier)
        .with_no_client_auth();
    builder.tls_backend_preconfigured(config)
}

struct SiteVerifier {
    inner: Arc<dyn ServerCertVerifier>,
    allowed: Vec<AllowedCert>,
    ports: Arc<Mutex<HashMap<String, HostPort>>>,
    default_port: u16,
    on_refusal: Arc<dyn Fn(CertInfo) + Send + Sync>,
}

impl std::fmt::Debug for SiteVerifier {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("SiteVerifier")
            .field("allowed", &self.allowed.len())
            .field("default_port", &self.default_port)
            .finish_non_exhaustive()
    }
}

impl SiteVerifier {
    fn port_for(&self, host: &str) -> (u16, bool) {
        match self
            .ports
            .lock()
            .unwrap()
            .get(&host.to_ascii_lowercase())
            .copied()
        {
            Some(HostPort::Single(p)) => (p, true),
            Some(HostPort::Ambiguous { latest }) => (latest, false),
            None => (self.default_port, false),
        }
    }
}

impl ServerCertVerifier for SiteVerifier {
    fn verify_server_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        intermediates: &[CertificateDer<'_>],
        server_name: &ServerName<'_>,
        ocsp_response: &[u8],
        now: UnixTime,
    ) -> Result<ServerCertVerified, rustls::Error> {
        match self.inner.verify_server_cert(
            end_entity,
            intermediates,
            server_name,
            ocsp_response,
            now,
        ) {
            Ok(v) => Ok(v),
            Err(err) => {
                let host = server_name.to_str().to_string();
                let (port, unambiguous) = self.port_for(&host);
                let sha256 = sha256_hex(end_entity.as_ref());
                let problem = certificate_problem(&err).unwrap_or(CertProblem::Other);
                if unambiguous
                    && problem.can_allow()
                    && self
                        .allowed
                        .iter()
                        .any(|a| a.matches(&host, port, &sha256, problem))
                {
                    return Ok(ServerCertVerified::assertion());
                }
                let details = inspect_cert(end_entity.as_ref());
                let expired_since = (problem == CertProblem::Expired)
                    .then_some(details.not_after.clone())
                    .flatten();
                (self.on_refusal)(CertInfo {
                    host,
                    port,
                    sha256,
                    problem,
                    expired_since,
                    self_signed: details.self_signed,
                    issuer: details.issuer,
                    subject_cn: details.subject_cn,
                    san: details.san,
                    not_before: details.not_before,
                    not_after: details.not_after,
                });
                Err(err)
            }
        }
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        self.inner.verify_tls12_signature(message, cert, dss)
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        self.inner.verify_tls13_signature(message, cert, dss)
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.inner.supported_verify_schemes()
    }
}

pub fn certificate_problem(e: &(dyn std::error::Error + 'static)) -> Option<CertProblem> {
    use rustls::CertificateError as C;
    if let Some(rustls::Error::InvalidCertificate(c)) = e.downcast_ref::<rustls::Error>() {
        return Some(match c {
            C::Expired | C::ExpiredContext { .. } => CertProblem::Expired,
            C::NotValidYet | C::NotValidYetContext { .. } => CertProblem::NotYetValid,
            C::UnknownIssuer => CertProblem::Untrusted,
            C::NotValidForName | C::NotValidForNameContext { .. } => CertProblem::WrongName,
            C::Revoked => CertProblem::Revoked,
            C::InvalidPurpose | C::InvalidPurposeContext { .. } => CertProblem::NotForWebsites,
            C::Other(other) => of_platform(&other.to_string()),
            _ => CertProblem::Other,
        });
    }
    let wrapped = e
        .downcast_ref::<std::io::Error>()
        .and_then(|io| io.get_ref())
        .and_then(|inner| certificate_problem(inner));
    wrapped.or_else(|| e.source().and_then(certificate_problem))
}

fn of_platform(said: &str) -> CertProblem {
    if said == "certificate had invalid extensions" {
        return CertProblem::NotForWebsites;
    }
    let code = said
        .rsplit_once(": ")
        .and_then(|(_, code)| code.trim().parse::<i64>().ok());
    match code {
        Some(-67818 | -2147409654) => CertProblem::Expired,
        Some(-67819 | -2147409653) => CertProblem::NotYetValid,
        Some(-67843 | -25318) => CertProblem::Untrusted,
        Some(-67602) => CertProblem::WrongName,
        Some(-67609) => CertProblem::NotForWebsites,
        Some(-67820) => CertProblem::Revoked,
        _ => CertProblem::Other,
    }
}

#[derive(Debug)]
struct NoRoots(Arc<CryptoProvider>);

fn refused() -> rustls::Error {
    rustls::Error::General(NO_ROOTS.to_owned())
}

impl ServerCertVerifier for NoRoots {
    fn verify_server_cert(
        &self,
        _end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &ServerName<'_>,
        _ocsp_response: &[u8],
        _now: UnixTime,
    ) -> Result<ServerCertVerified, rustls::Error> {
        Err(refused())
    }

    fn verify_tls12_signature(
        &self,
        _message: &[u8],
        _cert: &CertificateDer<'_>,
        _dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        Err(refused())
    }

    fn verify_tls13_signature(
        &self,
        _message: &[u8],
        _cert: &CertificateDer<'_>,
        _dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, rustls::Error> {
        Err(refused())
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.0.signature_verification_algorithms.supported_schemes()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use mdm_labserver::{Config, LabServer, ftp};

    fn without_roots() -> reqwest::Client {
        reqwest::Client::builder()
            .tls_backend_preconfigured(no_roots_config())
            .build()
            .expect("a client builds without certificates")
    }

    #[tokio::test]
    async fn without_certificates_plain_http_still_downloads() {
        let lab = LabServer::start(Config::default()).await.unwrap();
        let body = without_roots()
            .get(lab.url("/gen/16K?seed=3"))
            .send()
            .await
            .unwrap()
            .bytes()
            .await
            .unwrap();
        assert_eq!(body.len(), 16 * 1024);
    }

    #[tokio::test]
    async fn without_certificates_https_says_why() {
        let server = ftp::FtpServer::start(
            "127.0.0.1:0".parse().unwrap(),
            ftp::FtpConfig {
                tls: ftp::FtpTls::Implicit,
                ..Default::default()
            },
        )
        .await
        .unwrap();
        let e = without_roots()
            .get(format!("https://{}/", server.addr()))
            .send()
            .await
            .unwrap_err();
        assert!(is_no_roots(&e), "{e:?}");
        let e = crate::Error::from(e);
        assert!(matches!(e, crate::Error::NoCertificates), "{e:?}");
        assert_eq!(e.to_string(), NO_ROOTS);
    }

    fn trusting(ca: Vec<u8>) -> reqwest::Client {
        let config = crate::ftp::client_config(&[ca]).unwrap();
        reqwest::Client::builder()
            .tls_backend_preconfigured(config)
            .build()
            .unwrap()
    }

    #[tokio::test]
    async fn a_refused_certificate_says_why() {
        use mdm_labserver::Cert;
        for (cert, want) in [
            (Cert::Expired, CertProblem::Expired),
            (Cert::SelfSigned, CertProblem::Untrusted),
            (Cert::WrongName, CertProblem::WrongName),
        ] {
            let lab = LabServer::start(Config {
                tls: true,
                cert,
                ..Config::default()
            })
            .await
            .unwrap();
            let url = format!("https://localhost:{}/gen/16K", lab.addr().port());
            let e = trusting(lab.ca_der().unwrap())
                .get(&url)
                .send()
                .await
                .unwrap_err();
            assert_eq!(certificate_problem(&e), Some(want), "{cert:?}: {e:?}");
            let e = crate::Error::from(e);
            assert!(
                matches!(e, crate::Error::Certificate(ref r) if r.problem == want),
                "{cert:?}: {e:?}"
            );
        }
        let lab = LabServer::start(Config {
            tls: true,
            ..Config::default()
        })
        .await
        .unwrap();
        let url = format!("https://localhost:{}/gen/16K", lab.addr().port());
        let body = trusting(lab.ca_der().unwrap())
            .get(&url)
            .send()
            .await
            .unwrap()
            .bytes()
            .await
            .unwrap();
        assert_eq!(body.len(), 16 * 1024);
    }

    fn configured_with(extra: Vec<Vec<u8>>) -> reqwest::Client {
        configure_with(reqwest::Client::builder(), &extra)
            .build()
            .unwrap()
    }

    #[tokio::test]
    async fn a_root_only_mozilla_has_is_trusted_and_bad_certificates_still_refused() {
        use mdm_labserver::Cert;
        let good = LabServer::start(Config {
            tls: true,
            ..Config::default()
        })
        .await
        .unwrap();
        let url = format!("https://localhost:{}/gen/16K", good.addr().port());
        let ca = good.ca_der().unwrap();

        let e = configured_with(Vec::new())
            .get(&url)
            .send()
            .await
            .unwrap_err();
        assert_eq!(
            certificate_problem(&e),
            Some(CertProblem::Untrusted),
            "{e:?}"
        );

        let body = configured_with(vec![ca])
            .get(&url)
            .send()
            .await
            .unwrap()
            .bytes()
            .await
            .unwrap();
        assert_eq!(body.len(), 16 * 1024);

        for (cert, want) in [
            (Cert::Expired, CertProblem::Expired),
            (Cert::SelfSigned, CertProblem::Untrusted),
            (Cert::WrongName, CertProblem::WrongName),
        ] {
            let lab = LabServer::start(Config {
                tls: true,
                cert,
                ..Config::default()
            })
            .await
            .unwrap();
            let url = format!("https://localhost:{}/gen/16K", lab.addr().port());
            let e = configured_with(vec![lab.ca_der().unwrap()])
                .get(&url)
                .send()
                .await
                .unwrap_err();
            assert_eq!(certificate_problem(&e), Some(want), "{cert:?}: {e:?}");
        }
    }

    #[derive(Debug)]
    struct Counted {
        inner: Arc<dyn ServerCertVerifier>,
        asked: Arc<std::sync::atomic::AtomicUsize>,
    }

    impl ServerCertVerifier for Counted {
        fn verify_server_cert(
            &self,
            end_entity: &CertificateDer<'_>,
            intermediates: &[CertificateDer<'_>],
            server_name: &ServerName<'_>,
            ocsp_response: &[u8],
            now: UnixTime,
        ) -> Result<ServerCertVerified, rustls::Error> {
            self.asked.fetch_add(1, Ordering::SeqCst);
            self.inner.verify_server_cert(
                end_entity,
                intermediates,
                server_name,
                ocsp_response,
                now,
            )
        }

        fn verify_tls12_signature(
            &self,
            message: &[u8],
            cert: &CertificateDer<'_>,
            dss: &DigitallySignedStruct,
        ) -> Result<HandshakeSignatureValid, rustls::Error> {
            self.inner.verify_tls12_signature(message, cert, dss)
        }

        fn verify_tls13_signature(
            &self,
            message: &[u8],
            cert: &CertificateDer<'_>,
            dss: &DigitallySignedStruct,
        ) -> Result<HandshakeSignatureValid, rustls::Error> {
            self.inner.verify_tls13_signature(message, cert, dss)
        }

        fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
            self.inner.supported_verify_schemes()
        }
    }

    fn mozilla_first(
        mozilla: &[Vec<u8>],
        system: &[Vec<u8>],
        asked: &Arc<std::sync::atomic::AtomicUsize>,
    ) -> reqwest::Client {
        let system = Arc::new(Counted {
            inner: Arc::new(
                rustls_platform_verifier::Verifier::new_with_extra_roots(
                    mozilla_roots().chain(system.iter().map(|c| CertificateDer::from(c.clone()))),
                    provider(),
                )
                .unwrap(),
            ),
            asked: asked.clone(),
        });
        let verifier = Arc::new(MozillaFirst::new(mozilla, system, provider()).unwrap());
        let config = rustls::ClientConfig::builder_with_provider(provider())
            .with_safe_default_protocol_versions()
            .unwrap()
            .dangerous()
            .with_custom_certificate_verifier(verifier)
            .with_no_client_auth();
        reqwest::Client::builder()
            .tls_backend_preconfigured(config)
            .build()
            .unwrap()
    }

    #[tokio::test]
    async fn mozilla_first_asks_the_system_only_what_mozilla_cant_vouch_for() {
        use mdm_labserver::Cert;
        use std::sync::atomic::AtomicUsize;
        let good = LabServer::start(Config {
            tls: true,
            ..Config::default()
        })
        .await
        .unwrap();
        let url = format!("https://localhost:{}/gen/16K", good.addr().port());
        let ca = good.ca_der().unwrap();
        let get = |client: reqwest::Client, url: String| async move {
            client.get(&url).send().await?.bytes().await
        };

        let asked = Arc::new(AtomicUsize::new(0));
        let body = get(
            mozilla_first(std::slice::from_ref(&ca), &[], &asked),
            url.clone(),
        )
        .await
        .unwrap();
        assert_eq!(body.len(), 16 * 1024);
        assert_eq!(asked.load(Ordering::SeqCst), 0);

        let asked = Arc::new(AtomicUsize::new(0));
        let body = get(
            mozilla_first(&[], std::slice::from_ref(&ca), &asked),
            url.clone(),
        )
        .await
        .unwrap();
        assert_eq!(body.len(), 16 * 1024);
        assert_eq!(asked.load(Ordering::SeqCst), 1);

        let asked = Arc::new(AtomicUsize::new(0));
        let e = get(mozilla_first(&[], &[], &asked), url.clone())
            .await
            .unwrap_err();
        assert_eq!(
            certificate_problem(&e),
            Some(CertProblem::Untrusted),
            "{e:?}"
        );
        assert_eq!(asked.load(Ordering::SeqCst), 1);

        for (cert, want, system_asked) in [
            (Cert::Expired, CertProblem::Expired, 0),
            (Cert::SelfSigned, CertProblem::Untrusted, 1),
            (Cert::WrongName, CertProblem::WrongName, 0),
        ] {
            let lab = LabServer::start(Config {
                tls: true,
                cert,
                ..Config::default()
            })
            .await
            .unwrap();
            let url = format!("https://localhost:{}/gen/16K", lab.addr().port());
            let ca = lab.ca_der().unwrap();
            let asked = Arc::new(AtomicUsize::new(0));
            let e = get(
                mozilla_first(std::slice::from_ref(&ca), std::slice::from_ref(&ca), &asked),
                url,
            )
            .await
            .unwrap_err();
            assert_eq!(certificate_problem(&e), Some(want), "{cert:?}: {e:?}");
            assert_eq!(asked.load(Ordering::SeqCst), system_asked, "{cert:?}");
        }
    }

    #[test]
    fn dates_are_written_as_certificates_dates() {
        assert_eq!(
            date_of(UnixTime::since_unix_epoch(std::time::Duration::ZERO)),
            "1970-01-01"
        );
        let at = |secs: u64| {
            date_of(UnixTime::since_unix_epoch(std::time::Duration::from_secs(
                secs,
            )))
        };
        assert_eq!(at(951_782_400), "2000-02-29");
        assert_eq!(at(1_609_459_199), "2020-12-31");
        assert_eq!(at(1_609_459_200), "2021-01-01");
        assert_eq!(at(1_796_515_200), "2026-12-06");
        assert_eq!(at(4_107_542_400), "2100-03-01");
    }

    #[test]
    fn the_fallback_is_mozillas_list_and_the_system_takes_it() {
        let all = webpki_root_certs::TLS_SERVER_ROOT_CERTS.len();
        assert!(all > 100, "{all}");
        assert_eq!(webpki_roots::TLS_SERVER_ROOTS.len(), all);
        let constrained = webpki_roots::TLS_SERVER_ROOTS
            .iter()
            .filter(|a| a.name_constraints.is_some())
            .count();
        assert_eq!(mozilla_roots().count(), all - constrained);
        for name in [&b"ISRG Root X1"[..], b"ISRG Root X2"] {
            assert!(
                mozilla_roots().any(|c| c.windows(name.len()).any(|w| w == name)),
                "{}",
                String::from_utf8_lossy(name)
            );
        }
        configure(reqwest::Client::builder())
            .build()
            .expect("the system's verifier takes Mozilla's roots");
        crate::ftp::client_config(&[]).expect("so does MDM's own TLS configuration");
    }

    #[cfg(all(unix, not(target_os = "android"), not(target_vendor = "apple")))]
    #[test]
    fn the_system_bundle_is_read_once_for_every_client() {
        let first = system_roots();
        for _ in 0..3 {
            configure(reqwest::Client::builder()).build().unwrap();
            crate::ftp::client_config(&[]).unwrap();
        }
        assert!(system_has_roots() == !first.is_empty());
        assert!(Arc::ptr_eq(&first, &system_roots()), "read again");
    }

    #[test]
    fn name_constrained_roots_are_left_out() {
        let tubitak = &b"TUBITAK Kamu SM SSL Kok Sertifikasi - Surum 1"[..];
        let has = |c: &[u8], s: &[u8]| c.windows(s.len()).any(|w| w == s);
        let constrained: Vec<_> = webpki_roots::TLS_SERVER_ROOTS
            .iter()
            .filter(|a| a.name_constraints.is_some())
            .collect();
        assert!(!constrained.is_empty());
        assert!(constrained.iter().any(|a| has(a.subject.as_ref(), tubitak)));
        assert!(
            webpki_root_certs::TLS_SERVER_ROOT_CERTS
                .iter()
                .any(|c| has(c, tubitak)),
            "the plain list has it"
        );
        assert!(
            mozilla_roots().all(|c| !has(&c, tubitak)),
            "the fallback doesn't"
        );
        for a in &constrained {
            let matching = webpki_root_certs::TLS_SERVER_ROOT_CERTS
                .iter()
                .filter(|c| {
                    has(c, a.subject.as_ref()) && has(c, a.subject_public_key_info.as_ref())
                })
                .count();
            assert_eq!(matching, 1);
        }
        assert!(mozilla_roots().any(|c| has(&c, b"ISRG Root X1")));
    }

    #[test]
    fn a_wrapped_certificate_error_is_found() {
        let e = std::io::Error::other(rustls::Error::InvalidCertificate(
            rustls::CertificateError::Expired,
        ));
        assert_eq!(certificate_problem(&e), Some(CertProblem::Expired));
        let other =
            |s: &str| {
                std::io::Error::other(rustls::Error::InvalidCertificate(
                    rustls::CertificateError::Other(rustls::OtherError(std::sync::Arc::from(
                        Box::<dyn std::error::Error + Send + Sync>::from(s.to_owned()),
                    ))),
                ))
            };
        for (said, want) in [
            (
                "“localhost” certificate is expired: -67818",
                CertProblem::Expired,
            ),
            (
                "“localhost” certificate is not yet valid: -67819",
                CertProblem::NotYetValid,
            ),
            (
                "“localhost” certificate is not trusted: -67843",
                CertProblem::Untrusted,
            ),
            (
                "certificate had invalid extensions",
                CertProblem::NotForWebsites,
            ),
            ("something new: -1", CertProblem::Other),
            ("no code at all", CertProblem::Other),
        ] {
            assert_eq!(certificate_problem(&other(said)), Some(want), "{said}");
        }
        let e = std::io::Error::other(rustls::Error::InvalidCertificate(
            rustls::CertificateError::InvalidPurpose,
        ));
        assert_eq!(certificate_problem(&e), Some(CertProblem::NotForWebsites));
        let e = std::io::Error::other(rustls::Error::General("handshake".into()));
        assert_eq!(certificate_problem(&e), None);
        assert_eq!(certificate_problem(&std::io::Error::other(refused())), None);
    }

    #[test]
    fn other_tls_failures_are_not_mistaken_for_it() {
        let e = std::io::Error::other(rustls::Error::InvalidCertificate(
            rustls::CertificateError::UnknownIssuer,
        ));
        assert!(!is_no_roots(&e));
        assert!(is_no_roots(&std::io::Error::other(refused())));
    }

    #[tokio::test]
    async fn allowed_cert_pins_site_port_and_fingerprint() {
        use mdm_labserver::Cert;
        for (server, want_problem, want_self_signed, want_expired) in [
            (Cert::SelfSigned, CertProblem::Untrusted, true, false),
            (Cert::Expired, CertProblem::Expired, false, true),
            (Cert::WrongName, CertProblem::WrongName, false, false),
        ] {
            let lab = LabServer::start(Config {
                tls: true,
                cert: server,
                ..Config::default()
            })
            .await
            .unwrap();
            let port = lab.addr().port();
            let url = url::Url::parse(&format!("https://localhost:{port}/gen/16K")).unwrap();
            let base_opts = crate::Options {
                extra_roots: vec![lab.ca_der().unwrap()],
                ..Default::default()
            };

            let err = crate::probe(url.clone(), reqwest::header::HeaderMap::new(), &base_opts)
                .await
                .unwrap_err();
            let crate::Error::Certificate(refusal) = err else {
                panic!("{server:?}: expected Error::Certificate, got {err:?}");
            };
            assert_eq!(refusal.problem, want_problem, "{server:?}");
            let info = refusal.info.expect("refused cert info must be recorded");
            assert_eq!(info.host, "localhost");
            assert_eq!(info.port, port);
            assert_eq!(info.sha256.len(), 64);
            assert_eq!(info.self_signed, want_self_signed, "{server:?}");
            assert_eq!(info.expired_since.is_some(), want_expired, "{server:?}");

            let mut wrong_port = base_opts.clone();
            wrong_port.allowed_certs.push(AllowedCert {
                host: info.host.clone(),
                port: port + 1,
                sha256: info.sha256.clone(),
                problem: info.problem,
            });
            assert!(
                matches!(
                    crate::probe(url.clone(), reqwest::header::HeaderMap::new(), &wrong_port).await,
                    Err(crate::Error::Certificate(_))
                ),
                "{server:?}: wrong port must still fail"
            );

            let mut wrong_fp = base_opts.clone();
            wrong_fp.allowed_certs.push(AllowedCert {
                host: info.host.clone(),
                port,
                sha256: "0".repeat(64),
                problem: info.problem,
            });
            assert!(
                matches!(
                    crate::probe(url.clone(), reqwest::header::HeaderMap::new(), &wrong_fp).await,
                    Err(crate::Error::Certificate(_))
                ),
                "{server:?}: wrong fingerprint must still fail"
            );

            let other_problem = if info.problem == CertProblem::Expired {
                CertProblem::Untrusted
            } else {
                CertProblem::Expired
            };
            let mut wrong_reason = base_opts.clone();
            wrong_reason.allowed_certs.push(AllowedCert {
                host: info.host.clone(),
                port,
                sha256: info.sha256.clone(),
                problem: other_problem,
            });
            assert!(
                matches!(
                    crate::probe(
                        url.clone(),
                        reqwest::header::HeaderMap::new(),
                        &wrong_reason
                    )
                    .await,
                    Err(crate::Error::Certificate(_))
                ),
                "{server:?}: different problem must still fail"
            );

            let mut allowed = base_opts.clone();
            allowed.allowed_certs.push(AllowedCert {
                host: info.host,
                port,
                sha256: info.sha256,
                problem: info.problem,
            });
            let probed = crate::probe(url, reqwest::header::HeaderMap::new(), &allowed)
                .await
                .unwrap();
            assert_eq!(probed.size, Some(16 * 1024));
        }
    }

    #[test]
    fn only_allowable_problems_can_be_bypassed() {
        for p in [
            CertProblem::Expired,
            CertProblem::NotYetValid,
            CertProblem::Untrusted,
            CertProblem::WrongName,
        ] {
            assert!(p.can_allow(), "{p:?}");
            let a = AllowedCert {
                host: "example.com".into(),
                port: 443,
                sha256: "aa".repeat(32),
                problem: p,
            };
            assert!(a.matches("example.com", 443, &"aa".repeat(32), p));
        }
        for p in [
            CertProblem::Revoked,
            CertProblem::NotForWebsites,
            CertProblem::Other,
        ] {
            assert!(!p.can_allow(), "{p:?}");
            let a = AllowedCert {
                host: "example.com".into(),
                port: 443,
                sha256: "aa".repeat(32),
                problem: p,
            };
            assert!(!a.matches("example.com", 443, &"aa".repeat(32), p));
        }
    }

    #[tokio::test]
    async fn pin_does_not_cross_hosts_or_redirects() {
        use mdm_labserver::Cert;
        let lab1 = LabServer::start(Config {
            tls: true,
            cert: Cert::SelfSigned,
            ..Config::default()
        })
        .await
        .unwrap();
        let lab2 = LabServer::start(Config {
            tls: true,
            cert: Cert::SelfSigned,
            ..Config::default()
        })
        .await
        .unwrap();
        let p1 = lab1.addr().port();
        let p2 = lab2.addr().port();

        let err = crate::probe(
            url::Url::parse(&format!("https://localhost:{p1}/gen/16K")).unwrap(),
            reqwest::header::HeaderMap::new(),
            &crate::Options::default(),
        )
        .await
        .unwrap_err();
        let crate::Error::Certificate(refusal) = err else {
            panic!("expected certificate error, got {err:?}");
        };
        let info1 = refusal.info.unwrap();

        let opts = crate::Options {
            allowed_certs: vec![AllowedCert {
                host: "localhost".into(),
                port: p1,
                sha256: info1.sha256,
                problem: info1.problem,
            }],
            ..Default::default()
        };

        let ip_err = crate::probe(
            url::Url::parse(&format!("https://127.0.0.1:{p1}/gen/16K")).unwrap(),
            reqwest::header::HeaderMap::new(),
            &opts,
        )
        .await
        .unwrap_err();
        let crate::Error::Certificate(ip_refusal) = ip_err else {
            panic!("expected certificate error for 127.0.0.1, got {ip_err:?}");
        };
        assert_eq!(ip_refusal.info.unwrap().host, "127.0.0.1");

        let target = format!("https://127.0.0.1:{p2}/gen/16K");
        let redir_url = url::Url::parse(&format!(
            "https://localhost:{p1}/redirect?to={}",
            url::form_urlencoded::byte_serialize(target.as_bytes()).collect::<String>()
        ))
        .unwrap();
        let redir_err = crate::probe(redir_url, reqwest::header::HeaderMap::new(), &opts)
            .await
            .unwrap_err();
        let crate::Error::Certificate(redir_refusal) = redir_err else {
            panic!("expected certificate error after redirect, got {redir_err:?}");
        };
        let redir_info = redir_refusal.info.unwrap();
        assert_eq!(redir_info.host, "127.0.0.1");
        assert_eq!(redir_info.port, p2);
    }

    #[tokio::test]
    async fn redirect_to_same_host_on_another_port_tracks_port_per_connection() {
        use mdm_labserver::Cert;
        let lab1 = LabServer::start(Config {
            tls: true,
            cert: Cert::SelfSigned,
            ..Config::default()
        })
        .await
        .unwrap();
        let lab2 = LabServer::start(Config {
            tls: true,
            cert: Cert::SelfSigned,
            ..Config::default()
        })
        .await
        .unwrap();
        let p1 = lab1.addr().port();
        let p2 = lab2.addr().port();

        let err = crate::probe(
            url::Url::parse(&format!("https://localhost:{p1}/gen/16K")).unwrap(),
            reqwest::header::HeaderMap::new(),
            &crate::Options::default(),
        )
        .await
        .unwrap_err();
        let crate::Error::Certificate(r1) = err else {
            panic!("expected certificate error, got {err:?}");
        };
        let info1 = r1.info.unwrap();

        let opts = crate::Options {
            allowed_certs: vec![AllowedCert {
                host: "localhost".into(),
                port: p1,
                sha256: info1.sha256,
                problem: info1.problem,
            }],
            ..Default::default()
        };

        let target = format!("https://localhost:{p2}/gen/16K");
        let redir_url = url::Url::parse(&format!(
            "https://localhost:{p1}/redirect?to={}",
            url::form_urlencoded::byte_serialize(target.as_bytes()).collect::<String>()
        ))
        .unwrap();
        let redir_err = crate::probe(redir_url, reqwest::header::HeaderMap::new(), &opts)
            .await
            .unwrap_err();
        let crate::Error::Certificate(redir_refusal) = redir_err else {
            panic!("expected certificate error on second port, got {redir_err:?}");
        };
        let redir_info = redir_refusal.info.unwrap();
        assert_eq!(redir_info.host, "localhost");
        assert_eq!(redir_info.port, p2);

        let ok = crate::probe(
            url::Url::parse(&format!("https://localhost:{p1}/gen/16K")).unwrap(),
            reqwest::header::HeaderMap::new(),
            &opts,
        )
        .await
        .unwrap();
        assert_eq!(ok.size, Some(16 * 1024));
    }

    #[test]
    fn inspect_cert_extracts_issuer_cn_san_and_validity() {
        let mut params = rcgen::CertificateParams::new(vec![
            "app.internal.corp".to_owned(),
            "10.0.0.5".to_owned(),
        ])
        .unwrap();
        params
            .distinguished_name
            .push(rcgen::DnType::CommonName, "app.internal.corp");
        params
            .distinguished_name
            .push(rcgen::DnType::OrganizationName, "Internal Corp");
        params.not_before = rcgen::date_time_ymd(2025, 1, 15);
        params.not_after = rcgen::date_time_ymd(2026, 6, 30);

        let key = rcgen::KeyPair::generate().unwrap();
        let cert = params.self_signed(&key).unwrap();
        let details = inspect_cert(cert.der().as_ref());

        assert!(details.self_signed);
        assert_eq!(details.issuer.as_deref(), Some("app.internal.corp"));
        assert_eq!(details.subject_cn.as_deref(), Some("app.internal.corp"));
        assert_eq!(
            details.san,
            vec!["app.internal.corp".to_owned(), "10.0.0.5".to_owned()]
        );
        assert_eq!(details.not_before.as_deref(), Some("2025-01-15"));
        assert_eq!(details.not_after.as_deref(), Some("2026-06-30"));
    }

    #[test]
    fn inspect_cert_ca_signed_extracts_ca_issuer() {
        let mut ca_params = rcgen::CertificateParams::new(Vec::new()).unwrap();
        ca_params.is_ca = rcgen::IsCa::Ca(rcgen::BasicConstraints::Unconstrained);
        ca_params
            .distinguished_name
            .push(rcgen::DnType::CommonName, "Corp AD CS Root");
        let ca_key = rcgen::KeyPair::generate().unwrap();
        let issuer = rcgen::Issuer::new(ca_params, &ca_key);

        let mut leaf_params =
            rcgen::CertificateParams::new(vec!["files.corp.local".to_owned()]).unwrap();
        leaf_params
            .distinguished_name
            .push(rcgen::DnType::CommonName, "files.corp.local");
        leaf_params.not_before = rcgen::date_time_ymd(2026, 1, 1);
        leaf_params.not_after = rcgen::date_time_ymd(2027, 1, 1);
        let leaf_key = rcgen::KeyPair::generate().unwrap();
        let leaf = leaf_params.signed_by(&leaf_key, &issuer).unwrap();

        let details = inspect_cert(leaf.der().as_ref());
        assert!(!details.self_signed);
        assert_eq!(details.issuer.as_deref(), Some("Corp AD CS Root"));
        assert_eq!(details.subject_cn.as_deref(), Some("files.corp.local"));
        assert_eq!(details.san, vec!["files.corp.local".to_owned()]);
        assert_eq!(details.not_before.as_deref(), Some("2026-01-01"));
        assert_eq!(details.not_after.as_deref(), Some("2027-01-01"));
    }
}
