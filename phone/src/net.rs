//! The laptop's address, its certificates, and encrypted connections both ways.

use bytes::Bytes;
use http_body_util::{combinators::BoxBody, BodyExt, Full, Limited};
use hyper::{body::Incoming, service::service_fn, Request, Response};
use hyper_util::rt::{TokioExecutor, TokioIo, TokioTimer};
use sha2::{Digest, Sha256};
use std::future::Future;
use std::io::{self, Write};
use std::net::{IpAddr, Ipv4Addr, SocketAddr};
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
use std::path::Path;
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tokio::net::{TcpListener, TcpStream};
use tokio_rustls::rustls::{self, client::danger, crypto::ring, pki_types::*, DigitallySignedStruct, SignatureScheme};

pub type Body = BoxBody<Bytes, Box<dyn std::error::Error + Send + Sync>>;
pub type Answer = Response<Body>;

pub fn full(b: impl Into<Bytes>) -> Body { Full::new(b.into()).map_err(|e| match e {}).boxed() }
pub fn say(code: u16, kind: &str, b: impl Into<Bytes>) -> Answer {
    Response::builder().status(code).header("content-type", kind).header("cache-control", "no-store").header("x-content-type-options", "nosniff").body(full(b)).unwrap()
}
pub fn json(code: u16, v: serde_json::Value) -> Answer { say(code, "application/json", v.to_string()) }
pub fn code(code: u16) -> Answer { json(code, serde_json::json!({"message": hyper::StatusCode::from_u16(code).ok().and_then(|c| c.canonical_reason()).unwrap_or("")})) }

/// What was sent, as long as it isn't more than `most`.
pub async fn read(body: Incoming, most: usize) -> Option<Bytes> {
    tokio::time::timeout(Duration::from_secs(20), Limited::new(body, most).collect()).await.ok()?.ok().map(|b| b.to_bytes())
}
pub fn asked(q: Option<&str>, key: &str) -> String {
    q.unwrap_or("").split('&').find_map(|p| p.strip_prefix(key)?.strip_prefix('=')).map(plain).unwrap_or_default()
}
/// "%2F" and the like.
fn plain(s: &str) -> String {
    let b = s.as_bytes();
    let (mut out, mut i) = (Vec::with_capacity(b.len()), 0);
    while i < b.len() {
        let two = (b[i] == b'%').then(|| s.get(i + 1..i + 3).and_then(|h| u8::from_str_radix(h, 16).ok())).flatten();
        match two { Some(c) => { out.push(c); i += 3; } None => { out.push(b[i]); i += 1; } }
    }
    String::from_utf8_lossy(&out).into_owned()
}
pub fn quoted(s: &str) -> String { s.bytes().map(|b| if b.is_ascii_alphanumeric() || b"-_.".contains(&b) { (b as char).to_string() } else { format!("%{b:02X}") }).collect() }

// ---- who we are

pub struct Identity { pub cert: CertificateDer<'static>, key: Vec<u8>, pub print: String }

pub fn print(cert: &[u8]) -> String { crate::names::hex(&Sha256::digest(cert)).to_uppercase() }

impl Identity {
    /// Kept between starts, so a phone that said "I know this one" still does. `names` are the addresses it stands for.
    pub fn load(dir: &Path, file: &str, names: &[String], days: i64) -> io::Result<Identity> {
        let bad = |e: &dyn std::fmt::Display| io::Error::other(e.to_string());
        std::fs::DirBuilder::new().recursive(true).mode(0o700).create(dir)?;
        let about = names.join(" ");
        let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_secs() as i64);
        if let Ok(b) = std::fs::read(dir.join(file)) {
            let v: serde_json::Value = serde_json::from_slice(&b).unwrap_or_default();
            let bytes = |k: &str| -> Option<Vec<u8>> { v[k].as_array()?.iter().map(|x| x.as_u64().and_then(|x| u8::try_from(x).ok())).collect() };
            if let (Some(cert), Some(key), true, true) = (bytes("cert"), bytes("key"), v["for"] == about.as_str(), v["until"].as_i64().unwrap_or(0) > now + 86400 * 14) {
                return Ok(Identity { print: print(&cert), cert: cert.into(), key });
            }
        }
        let pair = rcgen::KeyPair::generate().map_err(|e| bad(&e))?;
        let mut p = rcgen::CertificateParams::new(names.to_vec()).map_err(|e| bad(&e))?;
        p.distinguished_name = rcgen::DistinguishedName::new();
        p.distinguished_name.push(rcgen::DnType::CommonName, "bmcOS");
        p.not_before = time::OffsetDateTime::from_unix_timestamp(now - 86400).map_err(|e| bad(&e))?;
        p.not_after = time::OffsetDateTime::from_unix_timestamp(now + 86400 * days).map_err(|e| bad(&e))?;
        p.key_usages = vec![rcgen::KeyUsagePurpose::DigitalSignature];
        p.extended_key_usages = vec![rcgen::ExtendedKeyUsagePurpose::ServerAuth];
        let cert = p.self_signed(&pair).map_err(|e| bad(&e))?.der().clone();
        let key = pair.serialize_der();
        let tmp = dir.join(format!("{file}.new"));
        let _ = std::fs::remove_file(&tmp);
        let mut f = std::fs::OpenOptions::new().write(true).create_new(true).mode(0o600).open(&tmp)?;
        f.write_all(serde_json::json!({"for": about, "until": now + 86400 * days, "cert": cert.as_ref(), "key": key}).to_string().as_bytes())?;
        f.sync_all()?;
        std::fs::rename(tmp, dir.join(file))?;
        Ok(Identity { print: print(&cert), cert, key })
    }
}

// ---- letting others in

/// `ring` is small and quick on the Gateway. What it lacks guards against computers that don't exist yet.
#[allow(deprecated)]
fn provider() -> rustls::crypto::CryptoProvider { ring::default_provider() }

/// Answers on a port until the task it returns is stopped.
pub fn serve<F, R>(port: u16, id: &Identity, most: usize, handle: F) -> io::Result<tokio::task::JoinHandle<()>>
where F: Fn(IpAddr, Request<Incoming>) -> R + Clone + Send + Sync + 'static, R: Future<Output = Answer> + Send + 'static {
    let mut tls = rustls::ServerConfig::builder_with_provider(Arc::new(provider())).with_safe_default_protocol_versions().map_err(io::Error::other)?
        .with_no_client_auth().with_single_cert(vec![id.cert.clone()], PrivateKeyDer::Pkcs8(id.key.clone().into())).map_err(io::Error::other)?;
    tls.alpn_protocols = vec![b"h2".to_vec(), b"http/1.1".to_vec()];
    let tls = tokio_rustls::TlsAcceptor::from(Arc::new(tls));
    let s = socket2::Socket::new(socket2::Domain::IPV4, socket2::Type::STREAM, None)?;
    s.set_reuse_address(true)?;
    s.set_nonblocking(true)?;
    s.bind(&SocketAddr::from((Ipv4Addr::UNSPECIFIED, port)).into())?;
    s.listen(64)?;
    let door = TcpListener::from_std(s.into())?;
    let seats = Arc::new(tokio::sync::Semaphore::new(most));
    Ok(tokio::spawn(async move {
        let mut open = tokio::task::JoinSet::new();   // stops with us
        loop {
            while open.try_join_next().is_some() {}
            let Ok(seat) = seats.clone().acquire_owned().await else { return };
            let Ok((tcp, from)) = door.accept().await else { tokio::time::sleep(Duration::from_millis(200)).await; continue };
            let (tls, handle) = (tls.clone(), handle.clone());
            open.spawn(async move {
                let _seat = seat;
                let _ = tcp.set_nodelay(true);
                let Ok(Ok(s)) = tokio::time::timeout(Duration::from_secs(8), tls.accept(tcp)).await else { return };
                let mut b = hyper_util::server::conn::auto::Builder::new(TokioExecutor::new());
                b.http1().timer(TokioTimer::new()).header_read_timeout(Duration::from_secs(30)).max_buf_size(256 << 10);
                b.http2().timer(TokioTimer::new()).keep_alive_interval(Duration::from_secs(20)).max_concurrent_streams(16).initial_stream_window_size(4 << 20).initial_connection_window_size(8 << 20);
                let _ = b.serve_connection(TokioIo::new(s), service_fn(move |r| { let a = handle(from.ip(), r); async move { Ok::<_, std::convert::Infallible>(a.await) } })).await;
            });
        }
    }))
}

// ---- reaching others

/// Devices sign their own certificates, so what counts is that it's the one they announced. We only note it here.
#[derive(Debug)]
struct Note(Mutex<String>, rustls::crypto::WebPkiSupportedAlgorithms);
impl danger::ServerCertVerifier for Note {
    fn verify_server_cert(&self, c: &CertificateDer<'_>, _: &[CertificateDer<'_>], _: &ServerName<'_>, _: &[u8], _: UnixTime) -> Result<danger::ServerCertVerified, rustls::Error> {
        *self.0.lock().unwrap() = print(c);
        Ok(danger::ServerCertVerified::assertion())
    }
    fn verify_tls12_signature(&self, m: &[u8], c: &CertificateDer<'_>, d: &DigitallySignedStruct) -> Result<danger::HandshakeSignatureValid, rustls::Error> { rustls::crypto::verify_tls12_signature(m, c, d, &self.1) }
    fn verify_tls13_signature(&self, m: &[u8], c: &CertificateDer<'_>, d: &DigitallySignedStruct) -> Result<danger::HandshakeSignatureValid, rustls::Error> { rustls::crypto::verify_tls13_signature(m, c, d, &self.1) }
    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> { self.1.supported_schemes() }
}

/// One encrypted connection, used for one request after another.
pub struct Line { send: hyper::client::conn::http1::SendRequest<Body>, pub print: String, host: String, hold: tokio::task::JoinHandle<()> }
impl Drop for Line { fn drop(&mut self) { self.hold.abort(); } }

impl Line {
    pub async fn open(to: SocketAddr, wait: Duration) -> io::Result<Line> {
        tokio::time::timeout(wait, async {
            let p = provider();
            let note = Arc::new(Note(Mutex::default(), p.signature_verification_algorithms));
            let tls = rustls::ClientConfig::builder_with_provider(Arc::new(p)).with_safe_default_protocol_versions().map_err(io::Error::other)?
                .dangerous().with_custom_certificate_verifier(note.clone()).with_no_client_auth();
            let tcp = TcpStream::connect(to).await?;
            let _ = tcp.set_nodelay(true);
            let s = tokio_rustls::TlsConnector::from(Arc::new(tls)).connect(ServerName::IpAddress(to.ip().into()), tcp).await?;
            let (send, conn) = hyper::client::conn::http1::handshake(TokioIo::new(s)).await.map_err(io::Error::other)?;
            let print = note.0.lock().unwrap().clone();
            Ok(Line { send, print, host: to.to_string(), hold: tokio::spawn(async move { let _ = conn.await; }) })
        }).await.map_err(|_| io::Error::from(io::ErrorKind::TimedOut))?
    }
    pub async fn post(&mut self, path: &str, kind: &str, size: u64, body: Body) -> io::Result<(u16, Bytes)> {
        self.send.ready().await.map_err(io::Error::other)?;
        let r = Request::post(path).header("host", &self.host).header("content-type", kind).header("content-length", size).body(body).map_err(io::Error::other)?;
        let a = self.send.send_request(r).await.map_err(io::Error::other)?;
        let code = a.status().as_u16();
        Ok((code, Limited::new(a.into_body(), 1 << 20).collect().await.map_err(io::Error::other)?.to_bytes()))
    }
    pub async fn tell(&mut self, path: &str, v: &serde_json::Value) -> io::Result<(u16, Bytes)> {
        let b = v.to_string();
        self.post(path, "application/json", b.len() as u64, full(b)).await
    }
}

// ---- where we are

/// This laptop's addresses on real networks, the one that leads to the internet first.
pub fn addresses() -> Vec<(Ipv4Addr, u32)> {
    let mut out = vec![];
    let mut all: *mut libc::ifaddrs = std::ptr::null_mut();
    if unsafe { libc::getifaddrs(&mut all) } != 0 { return out; }
    let mut p = all;
    while let Some(i) = unsafe { p.as_ref() } {
        p = i.ifa_next;
        let up = libc::IFF_UP | libc::IFF_RUNNING;
        if i.ifa_addr.is_null() || i.ifa_flags as i32 & up != up || i.ifa_flags as i32 & (libc::IFF_LOOPBACK | libc::IFF_POINTOPOINT) != 0 || unsafe { (*i.ifa_addr).sa_family } as i32 != libc::AF_INET { continue; }
        let name = unsafe { std::ffi::CStr::from_ptr(i.ifa_name) }.to_string_lossy();
        if ["docker", "veth", "virbr", "br-"].iter().any(|v| name.starts_with(v)) { continue; }
        let read = |a: *mut libc::sockaddr| u32::from_be(unsafe { (*a.cast::<libc::sockaddr_in>()).sin_addr.s_addr });
        out.push((Ipv4Addr::from(read(i.ifa_addr)), if i.ifa_netmask.is_null() { !0 } else { read(i.ifa_netmask) }));
    }
    unsafe { libc::freeifaddrs(all) };
    // Nothing is sent: this only asks which way out the system would take.
    let main = std::net::UdpSocket::bind("0.0.0.0:0").and_then(|s| { s.connect("192.0.2.1:9")?; s.local_addr() }).map(|a| a.ip());
    out.sort_by_key(|(a, _)| main.as_ref().ok() != Some(&IpAddr::V4(*a)));
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn reads_questions() {
        assert_eq!(asked(Some("a=1&token=x%2Fy%20%zz&b"), "token"), "x/y %zz");
        assert_eq!(asked(Some("tokens=1"), "token"), "");
        assert_eq!(asked(Some("a=%é"), "a"), "%é");
        assert_eq!(quoted("a b/é"), "a%20b%2F%C3%A9");
    }
    #[test]
    fn stays_the_same_until_the_address_changes() {
        let d = std::env::temp_dir().join(format!("bmcphone{}", crate::names::random(4)));
        let at = |n: &str| Identity::load(&d, "x", &[n.to_string()], 300).unwrap().print;
        let a = at("10.0.0.1");
        assert_eq!((a.len(), at("10.0.0.1") == a, at("10.0.0.2") == a), (64, true, false));
        assert_eq!(std::os::unix::fs::MetadataExt::mode(&std::fs::metadata(d.join("x")).unwrap()) & 0o777, 0o600);
        std::fs::remove_dir_all(d).unwrap();
    }
}
