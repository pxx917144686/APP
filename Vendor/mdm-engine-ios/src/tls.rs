//! The certificates secure connections (HTTPS, FTPS, DNS over TLS or HTTPS) check servers with:
//! the system's, and Mozilla's ([`mozilla_roots`], the ones Firefox carries) where the system
//! lacks a server's root (#1546). A system without any (a minimal Linux without the
//! `ca-certificates` package, #264) still gives every client: plain HTTP and FTP work, and each
//! secure connection fails with [`NO_ROOTS`], which the engine reports as
//! `Error::NoCertificates`. The torrent session's HTTP clients take the same setup
//! (mdm-torrent), so a session still starts there: DHT, peers and plain HTTP trackers work,
//! HTTPS trackers fail with [`NO_ROOTS`].

use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};

use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::crypto::CryptoProvider;
use rustls::pki_types::{CertificateDer, ServerName, UnixTime};
use rustls::{DigitallySignedStruct, SignatureScheme};
use sha2::{Digest, Sha256};

/// Why a secure connection failed on a system without certificates: the error its handshake
/// gives, in English (the command line and the event log); the interfaces word it themselves.
pub const NO_ROOTS: &str = "this system has no trusted certificates to check the server with \
                            (install the ca-certificates package)";

/// The crypto provider MDM's own TLS configurations use (the one reqwest uses too).
pub(crate) fn provider() -> Arc<CryptoProvider> {
    Arc::new(rustls::crypto::aws_lc_rs::default_provider())
}

/// Whether the system has certificates to check servers with. Windows and macOS always do
/// (their verifiers ask the system at each connection); Linux reads its CA bundle, which can be
/// missing: kept once read ([`system_roots`]), and looked for again a few seconds later while
/// it isn't there, so installing the certificates while MDM runs is seen by a later download.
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

/// How long the system's CA bundle, once read, is used before it is read again, on a thread of
/// its own while the copy kept goes on being used (a certificate a company or an antivirus adds
/// is seen within this long).
#[cfg(all(unix, not(target_os = "android"), not(target_vendor = "apple")))]
const ROOTS_FRESH: std::time::Duration = std::time::Duration::from_secs(600);

/// How long a system found without a CA bundle is taken at its word before it is looked at
/// again (a missing bundle is quick to find missing).
#[cfg(all(unix, not(target_os = "android"), not(target_vendor = "apple")))]
const NO_ROOTS_RECHECK: std::time::Duration = std::time::Duration::from_secs(5);

/// The root certificates of the system's CA bundle (Linux and the BSDs, where
/// rustls-native-certs finds it: `/etc/ssl/certs`, `SSL_CERT_FILE`...), read once and kept
/// (#2640). rustls-platform-verifier reads the whole bundle again for every verifier it makes,
/// so every client MDM built read it from the disk, and a slow disk held whatever thread built
/// one (the window's, for 8 s). Read again every [`ROOTS_FRESH`] in the background; while there
/// is none, looked for again after [`NO_ROOTS_RECHECK`]. The first read waits for the disk, once
/// for every thread that asks meanwhile. Empty: the system has none.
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
    // A file of the bundle that can't be read is left out, as rustls-platform-verifier does.
    fn read() -> Arc<Vec<CertificateDer<'static>>> {
        Arc::new(rustls_native_certs::load_native_certs().certs)
    }
    let kept = |k: &Option<Kept>| k.as_ref().map(|k| (k.roots.clone(), k.at.elapsed()));
    if let Some((roots, age)) = kept(&KEPT.lock().unwrap()) {
        if !roots.is_empty() {
            if age >= ROOTS_FRESH && !REFRESHING.swap(true, Ordering::AcqRel) {
                std::thread::spawn(|| {
                    let roots = read();
                    // A bundle that can't be read now (being replaced) leaves the one kept.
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
    // One read for every thread that asks while it reads.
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

/// The system's verifier, with Mozilla's roots and `extra` also trusted (not on Android:
/// `ftp::verifier`): Windows' and macOS' own (rustls-platform-verifier), which ask the system at
/// each connection; in Windows 7's build, after Mozilla's roots ([`MozillaFirst`]).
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
    // Windows 7's build: Mozilla's roots first, Windows second (#2659).
    if cfg!(target_vendor = "win7") {
        return Ok(Arc::new(MozillaFirst::new(extra, system, provider)?));
    }
    Ok(system)
}

/// The system's verifier, with Mozilla's roots and `extra` also trusted: on Linux and the BSDs
/// the one rustls-platform-verifier makes there (webpki, with the CA bundle's roots, Mozilla's and
/// `extra` in one store), its CA bundle the one [`system_roots`] keeps rather than read again
/// for every client (#2640). Like it, a certificate of the bundle that can't be read is left
/// out, and one of `extra` that can't fails.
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

/// Mozilla's trusted root certificates (CCADB's list for websites, as Firefox carries it:
/// webpki-root-certs), which MDM's verifier trusts besides the system's (#1546). A Windows that
/// hasn't fetched a root yet (Windows downloads the roots it trusts from Windows Update the first
/// time a site needs one, and behind a proxy that often fails: Let's Encrypt's ISRG Root X1 and
/// X2 on an old Windows 10) refused such sites with "unknown issuer" while Firefox opened them.
///
/// How the system's verifier (rustls-platform-verifier) takes them: on Windows they are asked
/// only when Windows' own chain ends in a root it doesn't have or doesn't trust, and that chain
/// is then built and checked by Windows again with them (its policy, the same revocation check);
/// on macOS they are anchors beside the system's, in the same trust evaluation; on Linux they join
/// the system's CA bundle (usually Mozilla's list too) in one store. So the system's own roots
/// stay trusted (an antivirus's or a company's HTTPS inspection keeps working), and a root Mozilla
/// has is trusted even where the system's store lacks it or was told not to trust it.
///
/// A root Mozilla trusts only for some names (its name constraints: webpki-roots carries them,
/// the plain certificates here don't) is left out, so it is never trusted for more than Mozilla
/// trusts it ([`name_constrained`]).
pub fn mozilla_roots() -> impl Iterator<Item = CertificateDer<'static>> {
    webpki_root_certs::TLS_SERVER_ROOT_CERTS
        .iter()
        .filter(|c| !name_constrained(c))
        .cloned()
}

/// Whether Mozilla's list limits the root certificate `cert` to some names: a webpki-roots
/// anchor with name constraints whose subject and public key are both `cert`'s.
fn name_constrained(cert: &[u8]) -> bool {
    let has = |part: &[u8]| !part.is_empty() && cert.windows(part.len()).any(|w| w == part);
    webpki_roots::TLS_SERVER_ROOTS.iter().any(|a| {
        a.name_constraints.is_some()
            && has(a.subject.as_ref())
            && has(a.subject_public_key_info.as_ref())
    })
}

/// `builder` with the TLS it can have here: MDM's own configuration (the system's verifier, with
/// [`mozilla_roots`] besides: `ftp::client_config`, as downloads, FTPS and DNS over TLS have it)
/// when the system has certificates, else one whose every secure connection fails with
/// [`NO_ROOTS`] (reqwest's would refuse to build the client at all, plain HTTP included). Not
/// reqwest's own: it made the system's verifier again for every client, which on Linux reads
/// the whole CA bundle from the disk (#2640). MDM's own clients get it through
/// `net::bind_client`; the torrent session's (trackers, UPnP) through librqbit's
/// `SessionOptions::configure_http_client` (mdm-torrent).
pub fn configure(builder: reqwest::ClientBuilder) -> reqwest::ClientBuilder {
    configure_with(builder, &[])
}

/// `extra`: roots trusted besides the system's and Mozilla's (the tests' own CA, a root no
/// system has).
fn configure_with(builder: reqwest::ClientBuilder, extra: &[Vec<u8>]) -> reqwest::ClientBuilder {
    match crate::ftp::client_config(extra) {
        Ok(config) => builder.tls_backend_preconfigured(config),
        // Only a certificate of `extra` can be refused (the system's unreadable ones are left
        // out): reqwest's own, as before.
        Err(_) => builder,
    }
}

/// Windows 7's build (#2659): a server is checked with Mozilla's roots first, by rustls' own
/// verifier (Mozilla's name constraints kept), and only one they can't vouch for goes to Windows
/// (`system`: the system's verifier, with Mozilla's roots besides, as everywhere else): a root of
/// the person's own (a company's, an antivirus's HTTPS inspection) or a chain whose intermediate
/// the server didn't send, which Windows fetches.
///
/// Windows 7 checks each chain against the root list Windows Update publishes, downloaded again
/// for every chain (`authrootstl.cab`, ten seconds at most), with the root of the list's signer
/// (Microsoft Root Certificate Authority 2010, fifteen at most). A Windows 7 without that root
/// (one that never had its root updates; the VM's: no update at all) never accepts the list, so
/// nothing is kept and the downloads start again at the next chain, the next connection and the
/// next start: 54 s before the first byte of GitHub's API on such a VM, 75 s for a second
/// process, so Check for updates failed. Firefox checks with its own roots on Windows 7 for the
/// same reason; Linux's verifier does as this does (rustls' own, with the system's roots).
/// What Windows adds and this path doesn't: asking the certificate authority whether the
/// server's certificate was revoked, and Windows' list of distrusted certificates, which on
/// such a Windows 7 is as old as its root list; Mozilla removes the roots it distrusts.
#[cfg_attr(not(any(target_vendor = "win7", test)), allow(dead_code))]
#[derive(Debug)]
pub(crate) struct MozillaFirst {
    mozilla: Arc<rustls::client::WebPkiServerVerifier>,
    system: Arc<dyn ServerCertVerifier>,
}

#[cfg_attr(not(any(target_vendor = "win7", test)), allow(dead_code))]
impl MozillaFirst {
    /// Mozilla's roots and `extra` (the tests' own CA) first, then `system`.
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
            // What Windows would say too, without asking it (which takes as long as an accepted
            // chain did before).
            Err(e) if own_fault(&e, end_entity, now) => Err(e),
            // A chain Mozilla's roots can't vouch for: Windows' answer, and its reason, as before.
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

/// Whether `e`, rustls' own verifier's refusal ([`MozillaFirst`]), is about the server's own
/// certificate, which Windows would refuse for the same reason: for another name (checked only
/// once a chain to a trusted root was built), or expired or not valid yet by its own dates (an
/// expired intermediate the server sent is another matter: Windows may find a newer one).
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
        // The dates are days: a certificate that ends or starts today goes to Windows.
        C::Expired | C::ExpiredContext { .. } => dates().not_after.is_some_and(|end| end < today),
        C::NotValidYet | C::NotValidYetContext { .. } => {
            dates().not_before.is_some_and(|start| start > today)
        }
        _ => false,
    }
}

/// `now`'s date (UTC), as [`inspect_cert`] writes a certificate's: `YYYY-MM-DD`.
#[cfg_attr(not(any(target_vendor = "win7", test)), allow(dead_code))]
fn date_of(now: UnixTime) -> String {
    // Days since 1970-01-01 to the civil date (Howard Hinnant's `civil_from_days`).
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

/// A client configuration for a system without certificates: every server is refused.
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

/// Whether `e` (or one of its causes) is a secure connection refused for want of certificates.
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

/// Why a server's certificate was refused (`Error::Certificate`): what a browser warns about
/// too. MDM has no way around it: the user is told what is wrong with it.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CertProblem {
    /// Its validity ended.
    Expired,
    /// Its validity hasn't begun (or this computer's clock is wrong).
    NotYetValid,
    /// No certificate the system trusts vouches for it: signed by itself, or by an issuer the
    /// system doesn't know.
    Untrusted,
    /// It is for other names than the server's.
    WrongName,
    /// Its issuer took it back.
    Revoked,
    /// It isn't made for a website (its extended key usage leaves out TLS servers).
    NotForWebsites,
    /// Refused for another reason (a bad signature, an encoding).
    #[default]
    Other,
}

impl CertProblem {
    /// Whether the user may continue past this refusal (#1964): only untrusted/self-signed,
    /// expired/not-yet-valid, and wrong-name certificates may be allowed. Revoked, non-website,
    /// and other failures always stay refused.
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

/// A certificate the user chose to trust for one site (`host` and `port`, pinned to its
/// SHA-256 fingerprint and the accepted `problem`, #1964). If the server later presents another
/// certificate or fails for a different reason, MDM asks again.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct AllowedCert {
    pub host: String,
    pub port: u16,
    /// Lowercase 64-character hex SHA-256 of the leaf certificate's DER bytes.
    pub sha256: String,
    /// The specific refusal reason the user accepted; if the certificate later fails for a
    /// different reason (e.g. a self-signed certificate subsequently expires), it is asked again.
    #[serde(default)]
    pub problem: CertProblem,
}

impl AllowedCert {
    /// Whether this entry matches `(host, port, sha256, problem)` (host and hex compared
    /// case-insensitively), and the problem is one that may be allowed.
    pub fn matches(&self, host: &str, port: u16, sha256: &str, problem: CertProblem) -> bool {
        problem.can_allow()
            && self.problem == problem
            && self.port == port
            && self.host.eq_ignore_ascii_case(host)
            && self.sha256.eq_ignore_ascii_case(sha256)
    }
}

/// Details of the leaf certificate a server presented when it was refused (#1964).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CertInfo {
    pub host: String,
    pub port: u16,
    /// Lowercase 64-character hex SHA-256 of the leaf certificate's DER bytes.
    pub sha256: String,
    pub problem: CertProblem,
    /// The certificate's `notAfter` date (`YYYY-MM-DD`) when it has expired.
    pub expired_since: Option<String>,
    /// Whether the certificate's issuer equals its subject.
    pub self_signed: bool,
    /// The certificate's issuer (CN, or O/OU if CN is absent).
    pub issuer: Option<String>,
    /// The certificate's subject Common Name (CN).
    pub subject_cn: Option<String>,
    /// Subject Alternative Names (DNS names and IP addresses).
    pub san: Vec<String>,
    /// The certificate's `notBefore` date (`YYYY-MM-DD`).
    pub not_before: Option<String>,
    /// The certificate's `notAfter` date (`YYYY-MM-DD`).
    pub not_after: Option<String>,
}

/// A refused server certificate (`Error::Certificate`): why it was refused and, when a TLS
/// handshake's leaf certificate was seen, the site and certificate details for prompting (#1964).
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

/// Lowercase 64-character hex SHA-256 fingerprint of a DER-encoded certificate.
pub fn sha256_hex(der: &[u8]) -> String {
    let digest = Sha256::digest(der);
    let mut out = String::with_capacity(64);
    for b in digest {
        use std::fmt::Write;
        let _ = write!(out, "{b:02x}");
    }
    out
}

/// Parsed X.509 leaf certificate fields from [`inspect_cert`].
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct CertDetails {
    pub self_signed: bool,
    pub issuer: Option<String>,
    pub subject_cn: Option<String>,
    pub san: Vec<String>,
    pub not_before: Option<String>,
    pub not_after: Option<String>,
}

/// Inspect a DER-encoded X.509 certificate for its issuer, subject CN, SANs, validity dates,
/// and whether it is self-signed. Pure-Rust minimal ASN.1 DER walk over `Certificate.tbsCertificate`.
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
            // UTCTime: YYMMDD...
            0x17 if s.len() >= 6 && s[..6].bytes().all(|b| b.is_ascii_digit()) => {
                let yy: u16 = s[..2].parse().ok()?;
                let year = if yy >= 50 { 1900 + yy } else { 2000 + yy };
                Some(format!("{year:04}-{}-{}", &s[2..4], &s[4..6]))
            }
            // GeneralizedTime: YYYYMMDD...
            0x18 if s.len() >= 8 && s[..8].bytes().all(|b| b.is_ascii_digit()) => {
                Some(format!("{}-{}-{}", &s[..4], &s[4..6], &s[6..8]))
            }
            _ => None,
        }
    }

    fn decode_dir_string(tag: u8, val: &[u8]) -> Option<String> {
        match tag {
            // BMPString (UTF-16BE)
            0x1e if val.len().is_multiple_of(2) => {
                let (chunks, _) = val.as_chunks::<2>();
                let units: Vec<u16> = chunks.iter().map(|c| u16::from_be_bytes(*c)).collect();
                String::from_utf16(&units).ok()
            }
            // UniversalString (UTF-32BE)
            0x1c if val.len().is_multiple_of(4) => {
                let (chunks, _) = val.as_chunks::<4>();
                chunks
                    .iter()
                    .map(|c| char::from_u32(u32::from_be_bytes(*c)))
                    .collect()
            }
            // UTF8String, TeletexString, PrintableString, IA5String, VisibleString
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
                // [2] dNSName (IA5String)
                0x82 => {
                    if let Ok(s) = std::str::from_utf8(val)
                        && !s.is_empty()
                    {
                        out.push(s.to_owned());
                    }
                }
                // [7] iPAddress (4 bytes IPv4 or 16 bytes IPv6)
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

    // OID 2.5.4.3 (CN), 2.5.4.10 (O), 2.5.4.11 (OU), 2.5.29.17 (subjectAltName)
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
    // Optional explicit [0] version.
    if tbs.first() == Some(&0xa0) {
        let Some((_, _, rest)) = read_tlv(tbs) else {
            return CertDetails::default();
        };
        tbs = rest;
    }
    // serialNumber, signature
    let Some((_, _, tbs)) = read_tlv(tbs) else {
        return CertDetails::default();
    };
    let Some((_, _, tbs)) = read_tlv(tbs) else {
        return CertDetails::default();
    };
    // issuer (raw TLV slice)
    let Some((_, issuer_val, tbs_after_issuer)) = read_tlv(tbs) else {
        return CertDetails::default();
    };
    let issuer = parse_name_attr(issuer_val, OID_CN)
        .or_else(|| parse_name_attr(issuer_val, OID_O))
        .or_else(|| parse_name_attr(issuer_val, OID_OU));

    // validity SEQUENCE { notBefore, notAfter }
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

    // subject (raw TLV slice)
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

    // subjectPublicKeyInfo, optional issuerUniqueID [1], subjectUniqueID [2], extensions [3]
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
                    // Optional critical BOOLEAN (0x01)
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

/// Configure `builder` for a download or probe, using the system verifier + Mozilla roots +
/// `extra_roots`, while allowing `allowed_certs` for their pinned `(host, port, sha256)` and
/// recording any refused certificate into `on_refusal`.
/// Port(s) seen for a host on one `Client` (#1964): `Single(p)` when every request to that host
/// on this client used `p`, or `Ambiguous { latest }` if a redirect hit the same host on a
/// different port (in which case pins are never matched so a wrong port never slips through).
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
    /// Returns `(reported_port, unambiguous)` for `host`.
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

/// Whether `e` (or one of its causes) is a server's certificate refused by the verifier, and
/// why. An `io::Error` hides the error it wraps from `source()` (it gives that error's own
/// source): it is looked into as well.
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
    // What an io::Error wraps (hyper's connector wraps one io::Error in another).
    let wrapped = e
        .downcast_ref::<std::io::Error>()
        .and_then(|io| io.get_ref())
        .and_then(|inner| certificate_problem(inner));
    wrapped.or_else(|| e.source().and_then(certificate_problem))
}

/// The platform verifier's own words for what rustls has no variant for (`CertificateError::Other`).
/// On macOS (and iOS) it names only a few of the system's reasons and gives the others as
/// "<the system's description>: <its OSStatus code>", an expired certificate among them. On
/// macOS and Android a certificate not for TLS servers is its `EkuError`, by its words.
fn of_platform(said: &str) -> CertProblem {
    if said == "certificate had invalid extensions" {
        return CertProblem::NotForWebsites;
    }
    let code = said
        .rsplit_once(": ")
        .and_then(|(_, code)| code.trim().parse::<i64>().ok());
    match code {
        // errSecCertificateExpired, CSSMERR_TP_CERT_EXPIRED
        Some(-67818 | -2147409654) => CertProblem::Expired,
        // errSecCertificateNotValidYet, CSSMERR_TP_CERT_NOT_VALID_YET
        Some(-67819 | -2147409653) => CertProblem::NotYetValid,
        // errSecNotTrusted, errSecCreateChainFailed
        Some(-67843 | -25318) => CertProblem::Untrusted,
        // errSecHostNameMismatch
        Some(-67602) => CertProblem::WrongName,
        // errSecInvalidExtendedKeyUsage
        Some(-67609) => CertProblem::NotForWebsites,
        // errSecCertificateRevoked
        Some(-67820) => CertProblem::Revoked,
        _ => CertProblem::Other,
    }
}

/// The verifier of a system without certificates: no server can be checked, so none is trusted.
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

    /// A client of a system without certificates.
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
        // An implicit-FTPS server opens with a TLS handshake, as an HTTPS server does: the
        // client sees its certificate and refuses it before any HTTP.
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

    /// A client of this system (its verifier, as MDM's downloads have it), trusting the lab's
    /// test CA besides.
    fn trusting(ca: Vec<u8>) -> reqwest::Client {
        let config = crate::ftp::client_config(&[ca]).unwrap();
        reqwest::Client::builder()
            .tls_backend_preconfigured(config)
            .build()
            .unwrap()
    }

    /// A refused certificate says why (#762): expired, self-signed, for another name; the
    /// system's own verifier decides (Windows', macOS's, or the CA bundle's on Linux).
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
        // The good one downloads.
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

    /// A client as `configure` makes it, trusting `extra` besides (a root no system has, as
    /// one only Mozilla has would be).
    fn configured_with(extra: Vec<Vec<u8>>) -> reqwest::Client {
        configure_with(reqwest::Client::builder(), &extra)
            .build()
            .unwrap()
    }

    /// #1546: a server whose chain ends in a root the system doesn't have, but Mozilla's list
    /// does (the lab's test CA stands for it: it is in no system's store). Without the fallback
    /// the system refuses it as from an unknown issuer, as an old Windows 10 refused Let's
    /// Encrypt's; with it, the chain is accepted, and a bad certificate is still refused for
    /// what is wrong with it, by the system's own verifier (Windows' chain engine checks the
    /// chain again with the extra roots, macOS's trust evaluation, webpki on Linux).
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

        // The system alone: unknown issuer.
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

        // With the fallback's roots: it downloads.
        let body = configured_with(vec![ca])
            .get(&url)
            .send()
            .await
            .unwrap()
            .bytes()
            .await
            .unwrap();
        assert_eq!(body.len(), 16 * 1024);

        // Still refused, each for its own reason, with the fallback trusting the lab's CA.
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

    /// A verifier that counts the certificates it is asked about, then asks `inner`.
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

    /// A client whose servers [`MozillaFirst`] checks: `mozilla` added to Mozilla's roots, then
    /// the system's verifier trusting `system` besides, counted in `asked`.
    fn mozilla_first(
        mozilla: &[Vec<u8>],
        system: &[Vec<u8>],
        asked: &Arc<std::sync::atomic::AtomicUsize>,
    ) -> reqwest::Client {
        let system = Arc::new(Counted {
            // The system's verifier as everywhere but in Windows 7's build (where it is this
            // test's subject): rustls-platform-verifier with Mozilla's roots and `system` besides.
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

    /// #2659: Windows 7's build checks with Mozilla's roots first (the lab's test CA stands for
    /// one of them) and doesn't ask Windows about a chain they vouch for, which on a Windows 7
    /// without its root updates cost 20-75 s a connection. A chain only the system trusts (a
    /// company's root) still goes through, from the system. A bad certificate is still refused
    /// for its own reason: expired or for another name without asking Windows, which would say
    /// the same; self-signed (a root nobody here has) by Windows.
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

        // A root Mozilla's list has: the system is never asked.
        let asked = Arc::new(AtomicUsize::new(0));
        let body = get(
            mozilla_first(std::slice::from_ref(&ca), &[], &asked),
            url.clone(),
        )
        .await
        .unwrap();
        assert_eq!(body.len(), 16 * 1024);
        assert_eq!(asked.load(Ordering::SeqCst), 0);

        // A root only the system has: asked, and it trusts it.
        let asked = Arc::new(AtomicUsize::new(0));
        let body = get(
            mozilla_first(&[], std::slice::from_ref(&ca), &asked),
            url.clone(),
        )
        .await
        .unwrap();
        assert_eq!(body.len(), 16 * 1024);
        assert_eq!(asked.load(Ordering::SeqCst), 1);

        // Neither has it: the system's refusal.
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

        // Bad certificates under a root both trust: refused, each for its own reason, the
        // system asked only about the one Mozilla's roots can't vouch for.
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

    /// A certificate's dates are compared with today's as [`inspect_cert`] writes them.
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

    /// The fallback is Mozilla's whole list, every certificate of which this system's verifier
    /// takes: one it refused would leave every client unbuilt. It holds the roots of the chain
    /// #1546's server sends (Let's Encrypt's YE1, Root YE, cross-signed by ISRG Root X2, itself
    /// by ISRG Root X1).
    #[test]
    fn the_fallback_is_mozillas_list_and_the_system_takes_it() {
        let all = webpki_root_certs::TLS_SERVER_ROOT_CERTS.len();
        assert!(all > 100, "{all}");
        // The two crates are the same list (their versions go together).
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

    /// #2640: the system's CA bundle is read once, not for every client: clients made one
    /// after another (the window's, the downloads') share what was read, and still check servers
    /// with it.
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

    /// A root Mozilla trusts only for some names is left out of the fallback: its plain
    /// certificate would be trusted for every name. Mozilla's list has one today, TUBITAK's,
    /// limited to `.tr`.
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
        // Each constrained anchor is exactly one certificate of the plain list, left out.
        for a in &constrained {
            let matching = webpki_root_certs::TLS_SERVER_ROOT_CERTS
                .iter()
                .filter(|c| {
                    has(c, a.subject.as_ref()) && has(c, a.subject_public_key_info.as_ref())
                })
                .count();
            assert_eq!(matching, 1);
        }
        // An unconstrained root stays.
        assert!(mozilla_roots().any(|c| has(&c, b"ISRG Root X1")));
    }

    #[test]
    fn a_wrapped_certificate_error_is_found() {
        let e = std::io::Error::other(rustls::Error::InvalidCertificate(
            rustls::CertificateError::Expired,
        ));
        assert_eq!(certificate_problem(&e), Some(CertProblem::Expired));
        // As macOS's verifier gives what rustls has no variant for, and an EKU it refused.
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

    /// #1964: a refused certificate carries its site, SHA-256 fingerprint, self-signed flag, and
    /// expiry date; pinning `(host, port, sha256)` lets that site's certificate through while a
    /// different port or different certificate is still refused.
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

            // Wrong port is still refused.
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

            // Wrong fingerprint is still refused.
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

            // Different problem for the same cert is still refused.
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

            // Matching (host, port, sha256, problem) succeeds.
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

    /// #1964: only Untrusted, Expired, NotYetValid, and WrongName may be allowed; Revoked,
    /// NotForWebsites, and Other always stay refused.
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

    /// #1964: a pin for `localhost` must not allow `127.0.0.1`, and an allowed site redirecting
    /// to another host with a bad certificate must still be refused, naming the second host.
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

        // Pin for `localhost` must not let `127.0.0.1` through.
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

        // Allowed `localhost:<p1>` redirecting to `127.0.0.1:<p2>` must still be refused,
        // naming the second host and port.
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

    /// #1964: redirecting to the same host on a different port tracks the port per connection,
    /// so the second port is refused with its own port and the first port stays allowed.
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

        // First port still succeeds.
        let ok = crate::probe(
            url::Url::parse(&format!("https://localhost:{p1}/gen/16K")).unwrap(),
            reqwest::header::HeaderMap::new(),
            &opts,
        )
        .await
        .unwrap();
        assert_eq!(ok.size, Some(16 * 1024));
    }

    /// #1964: `inspect_cert` extracts issuer, subject CN, SANs (DNS and IP), validity dates,
    /// and self-signed status from a DER-encoded X.509 certificate.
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

    /// #1964: `inspect_cert` distinguishes CA-signed certificates (issuer != subject) and
    /// extracts the CA's CN as issuer.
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
