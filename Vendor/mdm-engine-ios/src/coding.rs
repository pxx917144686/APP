//! Content codings (#2643): an answer whose `Content-Encoding` says gzip, deflate, br or zstd
//! carries the file compressed for the way, and what is saved is the file itself, as browsers
//! save it. An object store keeps such a file compressed and serves it so (S3 or CloudFront with
//! `Content-Encoding: gzip` in its metadata): its bytes as they arrive are not the file.
//!
//! A server's sizes and ranges count the coded bytes (RFC 9110 §8.4.1: a range is of the
//! representation, its coding included), so a download fetches them as they come, on as many
//! connections as any other and resumed the same way, and the finished part file is decoded
//! once, before it takes its name ([`decode_file`]). Its size is then the decoded one.
//!
//! A file that is itself compressed stays as it came when the answer only labels it with its
//! own coding: a `.tar.gz` that a server's `AddEncoding x-gzip .gz` sends as `gzip`, or one sent
//! as `application/gzip` (Chromium's exception for downloads; [`plan`]). A coding MDM doesn't
//! know is left as it came, and the download's log says so.

use std::io::{self, BufRead, BufReader, Read, Write};
use std::path::Path;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};

use reqwest::header::{self, HeaderMap};

/// A content coding MDM decodes.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Coding {
    /// `gzip` (and its old name `x-gzip`): RFC 1952, one member or several.
    Gzip,
    /// `deflate`: zlib's format (RFC 1950), or a raw Deflate stream as some servers send it.
    Deflate,
    /// `br`: Brotli (RFC 7932).
    Brotli,
    /// `zstd`: Zstandard (RFC 8878).
    Zstd,
}

impl Coding {
    /// Its name as `Content-Encoding` says it.
    pub fn name(self) -> &'static str {
        match self {
            Coding::Gzip => "gzip",
            Coding::Deflate => "deflate",
            Coding::Brotli => "br",
            Coding::Zstd => "zstd",
        }
    }

    fn parse(token: &str) -> Option<Coding> {
        match token.to_ascii_lowercase().as_str() {
            "gzip" | "x-gzip" => Some(Coding::Gzip),
            "deflate" => Some(Coding::Deflate),
            "br" => Some(Coding::Brotli),
            "zstd" => Some(Coding::Zstd),
            _ => None,
        }
    }
}

/// What becomes of an answer's content coding when its download has arrived ([`plan`]).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Plan {
    /// None (or `identity`): saved as it came.
    Plain,
    /// Decoded, these codings in the order the server applied them (the last one first).
    Decode(Vec<Coding>),
    /// The file is itself compressed with the coding the answer names (a `.gz` sent as `gzip`):
    /// saved as it came, the coding's name with it.
    Compressed(Coding),
    /// A coding MDM doesn't know (as the header says it): saved as it came.
    Unknown(String),
}

/// The codings `Content-Encoding` lists, in the order they were applied; `identity` and empty
/// entries left out. Err: the header as sent, when it names one MDM doesn't know.
pub fn codings(h: &HeaderMap) -> Result<Vec<Coding>, String> {
    let mut out = Vec::new();
    let mut sent = Vec::new();
    for v in h.get_all(header::CONTENT_ENCODING) {
        let v = String::from_utf8_lossy(v.as_bytes());
        sent.push(v.trim().to_owned());
        for token in v.split(',').map(str::trim) {
            if token.is_empty() || token.eq_ignore_ascii_case("identity") {
                continue;
            }
            match Coding::parse(token) {
                Some(c) => out.push(c),
                None => return Err(sent.join(", ")),
            }
        }
    }
    Ok(out)
}

/// What to do with the coding of an answer with headers `h`, saved as `name` (the file's name,
/// as it is saved). The file itself compressed with its one coding (by its name or its type,
/// Chromium's exception for downloads) is kept as it came; every other known coding is decoded.
pub fn plan(h: &HeaderMap, name: &str) -> Plan {
    let list = match codings(h) {
        Ok(list) => list,
        Err(sent) => return Plan::Unknown(sent),
    };
    match list.as_slice() {
        [] => Plan::Plain,
        [one] if itself_compressed(*one, h, name) => Plan::Compressed(*one),
        _ => Plan::Decode(list),
    }
}

/// Whether a file named `name`, sent as `h`'s `Content-Type`, is itself compressed with `coding`:
/// a gzip file (`.gz`, `.tgz`, `.svgz`, `application/gzip`), a Zstandard one (`.zst`), a Brotli
/// one (`.br`).
fn itself_compressed(coding: Coding, h: &HeaderMap, name: &str) -> bool {
    let name = name.to_ascii_lowercase();
    let ends = |exts: &[&str]| exts.iter().any(|e| name.ends_with(e));
    let kind = h
        .get(header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.split(';').next())
        .map(|v| v.trim().to_ascii_lowercase())
        .unwrap_or_default();
    match coding {
        Coding::Gzip => {
            ends(&[".gz", ".tgz", ".svgz"])
                || matches!(
                    kind.as_str(),
                    "application/gzip" | "application/x-gzip" | "application/x-gunzip"
                )
        }
        Coding::Zstd => ends(&[".zst", ".tzst"]) || kind == "application/zstd",
        Coding::Brotli => ends(&[".br"]),
        Coding::Deflate => false,
    }
}

/// What [`decode_file`] made.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Decoded {
    /// The decoded file's size.
    pub size: u64,
    /// Bytes after the end of the gzip data that weren't another gzip member, left out as
    /// browsers leave them out.
    pub trailing: u64,
}

/// Why [`decode_file`] failed.
#[derive(Debug)]
pub enum DecodeError {
    /// The data isn't what its coding says (damaged, cut short): the coding's name and why.
    Data(&'static str, String),
    /// The disk: reading the coded file or writing the decoded one.
    Io(io::Error),
}

/// Decode the file at `from`, coded with `codings` in that order, into `to` (created or
/// truncated), counting the coded bytes read in `read`.
pub fn decode_file(
    from: &Path,
    to: &Path,
    codings: &[Coding],
    read: &AtomicU64,
) -> Result<Decoded, DecodeError> {
    let file = std::fs::File::open(from).map_err(DecodeError::Io)?;
    let disk_failed = Arc::new(AtomicBool::new(false));
    let trailing = Arc::new(AtomicU64::new(0));
    let counted = Counted {
        inner: file,
        read,
        failed: disk_failed.clone(),
    };
    // The last coding applied is the first one undone.
    let mut reader: Box<dyn Read + '_> = Box::new(counted);
    for &c in codings.iter().rev() {
        reader = decoder(
            c,
            Box::new(BufReader::with_capacity(1 << 16, reader)),
            &trailing,
        )?;
    }
    let out = std::fs::File::create(to).map_err(DecodeError::Io)?;
    let mut out = io::BufWriter::with_capacity(1 << 20, out);
    let outer = codings.first().map_or("", |c| c.name());
    let mut buf = vec![0u8; 1 << 16];
    let mut size = 0u64;
    loop {
        let n = match reader.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => n,
            Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
            Err(e) if disk_failed.load(Ordering::Relaxed) => return Err(DecodeError::Io(e)),
            Err(e) => return Err(DecodeError::Data(outer, e.to_string())),
        };
        out.write_all(&buf[..n]).map_err(DecodeError::Io)?;
        size += n as u64;
    }
    let out = out
        .into_inner()
        .map_err(|e| DecodeError::Io(e.into_error()))?;
    out.sync_all().map_err(DecodeError::Io)?;
    Ok(Decoded {
        size,
        trailing: trailing.load(Ordering::Relaxed),
    })
}

/// The reader that undoes `coding` on `inner`.
fn decoder<'a>(
    coding: Coding,
    mut inner: Box<dyn BufRead + 'a>,
    trailing: &Arc<AtomicU64>,
) -> Result<Box<dyn Read + 'a>, DecodeError> {
    Ok(match coding {
        Coding::Gzip => Box::new(Gzip {
            member: Some(flate2::bufread::GzDecoder::new(inner)),
            trailing: trailing.clone(),
        }),
        Coding::Deflate => {
            // zlib's two-byte header (RFC 1950: method 8, a multiple of 31), else raw Deflate,
            // as browsers take either.
            let head = inner.fill_buf().map_err(DecodeError::Io)?;
            let zlib = head.len() >= 2
                && head[0] & 0x0f == 8
                && (u16::from(head[0]) << 8 | u16::from(head[1])) % 31 == 0;
            if zlib {
                Box::new(flate2::bufread::ZlibDecoder::new(inner))
            } else {
                Box::new(flate2::bufread::DeflateDecoder::new(inner))
            }
        }
        Coding::Brotli => Box::new(brotli_decompressor::Decompressor::new(inner, 1 << 16)),
        Coding::Zstd => Box::new(
            zstd::stream::read::Decoder::with_buffer(inner)
                .map_err(|e| DecodeError::Data("zstd", e.to_string()))?,
        ),
    })
}

/// gzip, one member after another (RFC 1952 §2.2): each checked against its CRC-32 and length.
/// Bytes after the last member that don't start another are left out and counted, as browsers
/// leave them out.
struct Gzip<'a> {
    member: Option<flate2::bufread::GzDecoder<Box<dyn BufRead + 'a>>>,
    trailing: Arc<AtomicU64>,
}

impl Read for Gzip<'_> {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        if buf.is_empty() {
            return Ok(0);
        }
        loop {
            let Some(member) = self.member.as_mut() else {
                return Ok(0);
            };
            let n = member.read(buf)?;
            if n > 0 {
                return Ok(n);
            }
            let Some(member) = self.member.take() else {
                return Ok(0);
            };
            let mut rest = member.into_inner();
            let mut magic = [0u8; 2];
            let mut got = 0;
            while got < 2 {
                match rest.read(&mut magic[got..]) {
                    Ok(0) => break,
                    Ok(k) => got += k,
                    Err(e) if e.kind() == io::ErrorKind::Interrupted => {}
                    Err(e) => return Err(e),
                }
            }
            if got == 2 && magic == [0x1f, 0x8b] {
                let next: Box<dyn BufRead + '_> = Box::new(io::Cursor::new(magic).chain(rest));
                self.member = Some(flate2::bufread::GzDecoder::new(next));
            } else {
                let more = io::copy(&mut rest, &mut io::sink())?;
                self.trailing
                    .fetch_add(got as u64 + more, Ordering::Relaxed);
            }
        }
    }
}

/// The coded file as it is read: its bytes counted, and whether reading it failed (the disk's
/// fault, not the data's).
struct Counted<'a> {
    inner: std::fs::File,
    read: &'a AtomicU64,
    failed: Arc<AtomicBool>,
}

impl Read for Counted<'_> {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        match self.inner.read(buf) {
            Ok(n) => {
                self.read.fetch_add(n as u64, Ordering::Relaxed);
                Ok(n)
            }
            Err(e) => {
                if e.kind() != io::ErrorKind::Interrupted {
                    self.failed.store(true, Ordering::Relaxed);
                }
                Err(e)
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use reqwest::header::HeaderValue;

    fn headers(pairs: &[(&'static str, &str)]) -> HeaderMap {
        let mut h = HeaderMap::new();
        for (k, v) in pairs {
            h.append(*k, HeaderValue::from_str(v).unwrap());
        }
        h
    }

    /// Bytes that compress (text) followed by some that don't, so a coding has work to do.
    fn sample() -> Vec<u8> {
        let mut v = b"MZ".to_vec();
        for i in 0..20_000u32 {
            v.extend_from_slice(format!("line {i} of the sample file\n").as_bytes());
        }
        let mut x = 0x2545_f491_4f6c_dd1du64;
        for _ in 0..100_000 {
            x ^= x << 13;
            x ^= x >> 7;
            x ^= x << 17;
            v.push(x as u8);
        }
        v
    }

    fn gzip(data: &[u8]) -> Vec<u8> {
        let mut e = flate2::write::GzEncoder::new(Vec::new(), flate2::Compression::default());
        e.write_all(data).unwrap();
        e.finish().unwrap()
    }

    fn decode(coded: &[u8], codings: &[Coding]) -> Result<(Vec<u8>, Decoded), DecodeError> {
        let dir = tempfile::tempdir().unwrap();
        let (from, to) = (dir.path().join("in"), dir.path().join("out"));
        std::fs::write(&from, coded).unwrap();
        let read = AtomicU64::new(0);
        let d = decode_file(&from, &to, codings, &read)?;
        assert_eq!(read.load(Ordering::Relaxed), coded.len() as u64);
        Ok((std::fs::read(&to).unwrap(), d))
    }

    #[test]
    fn content_encoding_is_read_in_the_order_applied() {
        assert_eq!(codings(&HeaderMap::new()), Ok(vec![]));
        assert_eq!(
            codings(&headers(&[("content-encoding", "identity")])),
            Ok(vec![])
        );
        assert_eq!(
            codings(&headers(&[("content-encoding", "GZIP")])),
            Ok(vec![Coding::Gzip])
        );
        assert_eq!(
            codings(&headers(&[
                ("content-encoding", "deflate, x-gzip"),
                ("content-encoding", "br")
            ])),
            Ok(vec![Coding::Deflate, Coding::Gzip, Coding::Brotli])
        );
        assert_eq!(
            codings(&headers(&[("content-encoding", "gzip, compress")])),
            Err("gzip, compress".to_owned())
        );
    }

    #[test]
    fn a_compressed_file_labelled_with_its_own_coding_is_kept() {
        let gz = headers(&[
            ("content-encoding", "gzip"),
            ("content-type", "application/octet-stream"),
        ]);
        // The issue's case: an installer stored compressed.
        assert_eq!(
            plan(&gz, "Firestone - Installer.exe"),
            Plan::Decode(vec![Coding::Gzip])
        );
        for name in ["linux-6.1.tar.gz", "a.TGZ", "icon.svgz"] {
            assert_eq!(plan(&gz, name), Plan::Compressed(Coding::Gzip), "{name}");
        }
        let typed = headers(&[
            ("content-encoding", "gzip"),
            ("content-type", "application/x-gzip; charset=binary"),
        ]);
        assert_eq!(plan(&typed, "download"), Plan::Compressed(Coding::Gzip));
        let zst = headers(&[("content-encoding", "zstd")]);
        assert_eq!(plan(&zst, "a.tar.zst"), Plan::Compressed(Coding::Zstd));
        assert_eq!(plan(&zst, "a.tar"), Plan::Decode(vec![Coding::Zstd]));
        // Two codings are both the server's: decoded, whatever the name.
        let twice = headers(&[("content-encoding", "gzip, gzip")]);
        assert_eq!(
            plan(&twice, "a.gz"),
            Plan::Decode(vec![Coding::Gzip, Coding::Gzip])
        );
        assert_eq!(plan(&HeaderMap::new(), "a.exe"), Plan::Plain);
        assert_eq!(
            plan(&headers(&[("content-encoding", "x-bogus")]), "a.exe"),
            Plan::Unknown("x-bogus".to_owned())
        );
    }

    #[test]
    fn each_coding_decodes_to_the_file() {
        let data = sample();
        let (out, d) = decode(&gzip(&data), &[Coding::Gzip]).unwrap();
        assert_eq!(
            (out == data, d.size, d.trailing),
            (true, data.len() as u64, 0)
        );

        let mut z = flate2::write::ZlibEncoder::new(Vec::new(), flate2::Compression::default());
        z.write_all(&data).unwrap();
        assert_eq!(
            decode(&z.finish().unwrap(), &[Coding::Deflate]).unwrap().0,
            data
        );
        let mut raw =
            flate2::write::DeflateEncoder::new(Vec::new(), flate2::Compression::default());
        raw.write_all(&data).unwrap();
        assert_eq!(
            decode(&raw.finish().unwrap(), &[Coding::Deflate])
                .unwrap()
                .0,
            data
        );

        let mut br = Vec::new();
        brotli::BrotliCompress(
            &mut &data[..],
            &mut br,
            &brotli::enc::BrotliEncoderParams::default(),
        )
        .unwrap();
        assert_eq!(decode(&br, &[Coding::Brotli]).unwrap().0, data);

        let zst = zstd::encode_all(&data[..], 3).unwrap();
        assert_eq!(decode(&zst, &[Coding::Zstd]).unwrap().0, data);

        // Two codings, the last applied undone first.
        let both = zstd::encode_all(&gzip(&data)[..], 3).unwrap();
        assert_eq!(
            decode(&both, &[Coding::Gzip, Coding::Zstd]).unwrap().0,
            data
        );
    }

    #[test]
    fn gzip_members_follow_each_other_and_trailing_bytes_are_left_out() {
        let data = sample();
        let (a, b) = data.split_at(1000);
        let mut two = gzip(a);
        two.extend(gzip(b));
        assert_eq!(decode(&two, &[Coding::Gzip]).unwrap().0, data);

        let mut padded = gzip(&data);
        padded.extend([0u8; 7]);
        let (out, d) = decode(&padded, &[Coding::Gzip]).unwrap();
        assert_eq!((out == data, d.trailing), (true, 7));
    }

    #[test]
    fn damaged_or_cut_data_is_an_error() {
        let data = sample();
        let good = gzip(&data);
        let mut flipped = good.clone();
        let mid = flipped.len() / 2;
        flipped[mid] ^= 0x55;
        assert!(matches!(
            decode(&flipped, &[Coding::Gzip]),
            Err(DecodeError::Data("gzip", _))
        ));
        // Its CRC-32 is wrong: the data decoded, but isn't the file.
        let mut crc = good.clone();
        let at = crc.len() - 8;
        crc[at] ^= 1;
        assert!(matches!(
            decode(&crc, &[Coding::Gzip]),
            Err(DecodeError::Data(..))
        ));
        let cut = &good[..good.len() - 100];
        assert!(matches!(
            decode(cut, &[Coding::Gzip]),
            Err(DecodeError::Data(..))
        ));
        let zst = zstd::encode_all(&data[..], 3).unwrap();
        assert!(matches!(
            decode(&zst[..zst.len() / 2], &[Coding::Zstd]),
            Err(DecodeError::Data(..))
        ));
        let mut br = Vec::new();
        brotli::BrotliCompress(
            &mut &data[..],
            &mut br,
            &brotli::enc::BrotliEncoderParams::default(),
        )
        .unwrap();
        assert!(matches!(
            decode(&br[..br.len() / 2], &[Coding::Brotli]),
            Err(DecodeError::Data(..))
        ));
        // Not gzip at all.
        assert!(matches!(
            decode(b"MZ plain bytes", &[Coding::Gzip]),
            Err(DecodeError::Data(..))
        ));
    }
}
