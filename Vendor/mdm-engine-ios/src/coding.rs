
use std::io::{self, BufRead, BufReader, Read, Write};
use std::path::Path;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};

use reqwest::header::{self, HeaderMap};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Coding {
    Gzip,
    Deflate,
    Brotli,
    Zstd,
}

impl Coding {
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

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Plan {
    Plain,
    Decode(Vec<Coding>),
    Compressed(Coding),
    Unknown(String),
}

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

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Decoded {
    pub size: u64,
    pub trailing: u64,
}

#[derive(Debug)]
pub enum DecodeError {
    Data(&'static str, String),
    Io(io::Error),
}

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
        assert!(matches!(
            decode(b"MZ plain bytes", &[Coding::Gzip]),
            Err(DecodeError::Data(..))
        ));
    }
}
