use std::ffi::{c_char, c_void, CStr, CString};
use std::io;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, OnceLock};
use std::time::Duration;

use futures::FutureExt;

use mdm_engine::download::{Proxy, State};
use mdm_engine::{Destination, Download, Options, Request};
use tokio::sync::mpsc;

type ProgressCb = extern "C" fn(ctx: *mut c_void, downloaded: u64, total: u64, connections: u32);
type DoneCb = extern "C" fn(ctx: *mut c_void, status: i32, error: *const c_char);

const MAX_CONNECTIONS: u32 = 32;
const PROGRESS_INTERVAL: Duration = Duration::from_millis(150);

static RUNTIME: OnceLock<Result<tokio::runtime::Runtime, io::Error>> = OnceLock::new();
static PANIC_HOOK_SET: AtomicBool = AtomicBool::new(false);

#[no_mangle]
pub extern "C" fn mdm_install_panic_hook(path: *const c_char) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        let Some(path_text) = cstr(path) else { return };
        if PANIC_HOOK_SET.swap(true, Ordering::SeqCst) {
            return;
        }
        std::panic::set_hook(Box::new(move |info| {
            let thread = std::thread::current();
            let name = thread.name().unwrap_or("<unnamed>");
            let text = format!("PANIC thread={name} {info}\n");
            if let Ok(mut file) = std::fs::OpenOptions::new().create(true).append(true).open(&path_text) {
                let _ = std::io::Write::write_all(&mut file, text.as_bytes());
            }
        }));
    }));
}

pub struct Engine {
    cmd: mpsc::UnboundedSender<()>,
}

#[derive(Clone)]
struct DoneGuard {
    done: Option<DoneCb>,
    ctx: usize,
    fired: Arc<AtomicBool>,
}

impl DoneGuard {
    fn new(done: Option<DoneCb>, ctx: usize) -> Self {
        Self { done, ctx, fired: Arc::new(AtomicBool::new(false)) }
    }

    fn report(&self, status: i32, message: &str) {
        if self.fired.swap(true, Ordering::SeqCst) {
            return;
        }
        if let Some(cb) = self.done {
            if message.is_empty() {
                cb(self.ctx as *mut c_void, status, std::ptr::null());
            } else if let Ok(text) = CString::new(message) {
                cb(self.ctx as *mut c_void, status, text.as_ptr());
            } else {
                cb(self.ctx as *mut c_void, status, std::ptr::null());
            }
        }
    }
}

fn cstr(p: *const c_char) -> Option<String> {
    if p.is_null() { return None; }
    unsafe { CStr::from_ptr(p).to_str().ok().map(str::to_owned) }
}

fn runtime() -> Option<&'static tokio::runtime::Runtime> {
    RUNTIME
        .get_or_init(|| {
            let workers = std::thread::available_parallelism()
                .map(|n| n.get().clamp(2, 8))
                .unwrap_or(4);
            tokio::runtime::Builder::new_multi_thread()
                .worker_threads(workers)
                .enable_all()
                .build()
        })
        .as_ref()
        .ok()
}

fn spawn_guarded<F>(rt: &tokio::runtime::Runtime, done: DoneGuard, future: F)
where
    F: std::future::Future<Output = ()> + Send + 'static,
{
    rt.spawn(async move {
        if AssertUnwindSafe(future).catch_unwind().await.is_err() {
            done.report(-1, "native bridge panic");
        }
    });
}

fn catch_ffi<T>(done: &DoneGuard, f: impl FnOnce() -> T) -> Option<T> {
    match catch_unwind(AssertUnwindSafe(f)) {
        Ok(value) => Some(value),
        Err(_) => {
            done.report(-1, "native bridge panic");
            None
        }
    }
}

fn base_options(connections: u32) -> Options {
    Options {
        max_connections: connections.clamp(1, MAX_CONNECTIONS),
        connect_timeout: Duration::from_secs(15),
        read_timeout: Duration::from_secs(30),
        max_retries: 3,
        busy_give_up: Duration::from_secs(30),
        ..Default::default()
    }
}

fn resumable_options(connections: u32, expected_size: u64, system_proxy: bool) -> Options {
    Options {
        keep_state: true,
        expected_size: (expected_size > 0).then_some(expected_size),
        proxy: if system_proxy { Proxy::System } else { Proxy::None },
        ..base_options(connections)
    }
}

async fn drive(
    download: Download,
    progress: Option<ProgressCb>,
    done: DoneGuard,
    mut cmd_rx: mpsc::UnboundedReceiver<()>,
) {
    let mut ticker = tokio::time::interval(PROGRESS_INTERVAL);
    let mut cancelled = false;
    loop {
        tokio::select! {
            _ = ticker.tick() => {
                let snap = download.snapshot();
                if let Some(cb) = progress {
                    cb(
                        done.ctx as *mut c_void,
                        snap.downloaded,
                        snap.size.unwrap_or(0),
                        snap.connections.len() as u32,
                    );
                }
                if matches!(snap.state, State::Done | State::Failed | State::Cancelled) {
                    break;
                }
            }
            result = cmd_rx.recv(), if !cancelled => {
                cancelled = true;
                download.cancel();
                if result.is_none() {
                    break;
                }
            }
        }
    }
    let result = download.wait().await;
    match result {
        Ok(_outcome) => done.report(0, ""),
        Err(error) => {
            let text = error.to_string();
            if cancelled || text.to_lowercase().contains("cancel") {
                done.report(2, "");
            } else {
                done.report(-1, &text);
            }
        }
    }
}

#[no_mangle]
pub extern "C" fn mdm_start(
    url: *const c_char,
    dest: *const c_char,
    connections: u32,
    progress: Option<ProgressCb>,
    done: Option<DoneCb>,
    ctx: *mut c_void,
) -> *mut Engine {
    let done = DoneGuard::new(done, ctx as usize);
    let Some(rt) = runtime() else {
        done.report(-1, "runtime unavailable");
        return std::ptr::null_mut();
    };
    let Some((url_text, dest_text)) = catch_ffi(&done, || (cstr(url), cstr(dest))) else {
        return std::ptr::null_mut();
    };
    let (Some(url_text), Some(dest_text)) = (url_text, dest_text) else {
        done.report(-1, "无效的地址或目标路径");
        return std::ptr::null_mut();
    };
    let Ok(parsed) = url::Url::parse(&url_text) else {
        done.report(-1, "无效的下载地址");
        return std::ptr::null_mut();
    };
    let (tx, rx) = mpsc::unbounded_channel::<()>();
    spawn_guarded(rt, done.clone(), async move {
        let request = Request {
            url: parsed,
            headers: Default::default(),
            dest: Destination::File(PathBuf::from(dest_text)),
        };
        let download = Download::start(request, base_options(connections));
        drive(download, progress, done, rx).await;
    });
    Box::into_raw(Box::new(Engine { cmd: tx }))
}

#[no_mangle]
pub extern "C" fn mdm_start_resumable(
    url: *const c_char,
    dest: *const c_char,
    connections: u32,
    expected_size: u64,
    system_proxy: u32,
    progress: Option<ProgressCb>,
    done: Option<DoneCb>,
    ctx: *mut c_void,
) -> *mut Engine {
    let done = DoneGuard::new(done, ctx as usize);
    let Some(rt) = runtime() else {
        done.report(-1, "runtime unavailable");
        return std::ptr::null_mut();
    };
    let Some((url_text, dest_text)) = catch_ffi(&done, || (cstr(url), cstr(dest))) else {
        return std::ptr::null_mut();
    };
    let (Some(url_text), Some(dest_text)) = (url_text, dest_text) else {
        done.report(-1, "无效的地址或目标路径");
        return std::ptr::null_mut();
    };
    let Ok(parsed) = url::Url::parse(&url_text) else {
        done.report(-1, "无效的下载地址");
        return std::ptr::null_mut();
    };
    let dest_path = PathBuf::from(&dest_text);
    let (tx, rx) = mpsc::unbounded_channel::<()>();
    spawn_guarded(rt, done.clone(), async move {
        let opts = resumable_options(connections, expected_size, system_proxy != 0);
        let download = match mdm_engine::Download::resume_with_new_url_from_dest(
            &dest_path, parsed, Default::default(), opts
        ) {
            Ok(dl) => dl,
            Err(error) => {
                done.report(-1, &error.to_string());
                return;
            }
        };
        download.set_connections(connections.clamp(1, MAX_CONNECTIONS));
        drive(download, progress, done, rx).await;
    });
    Box::into_raw(Box::new(Engine { cmd: tx }))
}

#[no_mangle]
pub extern "C" fn mdm_cancel(engine: *mut Engine) {
    if engine.is_null() { return; }
    let _ = catch_unwind(AssertUnwindSafe(|| unsafe {
        let _ = (*engine).cmd.send(());
    }));
}

#[no_mangle]
pub extern "C" fn mdm_free(engine: *mut Engine) {
    if engine.is_null() { return; }
    let _ = catch_unwind(AssertUnwindSafe(|| unsafe {
        let boxed = Box::from_raw(engine);
        let _ = boxed.cmd.send(());
    }));
}

#[no_mangle]
pub extern "C" fn mdm_discard_state(dest: *const c_char) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(dest_text) = cstr(dest) {
            mdm_engine::Download::discard_state_for_dest(Path::new(&dest_text));
        }
    }));
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicI32, AtomicU64, AtomicUsize};
    use std::sync::Mutex;

    static TEST_LOCK: Mutex<()> = Mutex::new(());
    static CALLS: AtomicUsize = AtomicUsize::new(0);
    static STATUS: AtomicI32 = AtomicI32::new(0);
    static MESSAGE: Mutex<String> = Mutex::new(String::new());

    extern "C" fn record_done(ctx: *mut c_void, status: i32, error: *const c_char) {
        assert_eq!(ctx as usize, 0x1234);
        CALLS.fetch_add(1, Ordering::SeqCst);
        STATUS.store(status, Ordering::SeqCst);
        let text = if error.is_null() {
            String::new()
        } else {
            unsafe { CStr::from_ptr(error).to_string_lossy().into_owned() }
        };
        *MESSAGE.lock().unwrap() = text;
    }

    fn reset() {
        CALLS.store(0, Ordering::SeqCst);
        STATUS.store(0, Ordering::SeqCst);
        *MESSAGE.lock().unwrap() = String::new();
    }

    #[test]
    fn done_guard_fires_once() {
        let _lock = TEST_LOCK.lock().unwrap();
        reset();
        let guard = DoneGuard::new(Some(record_done), 0x1234);
        let clone = guard.clone();
        guard.report(-1, "first");
        clone.report(2, "second");
        assert_eq!(CALLS.load(Ordering::SeqCst), 1);
        assert_eq!(STATUS.load(Ordering::SeqCst), -1);
        assert_eq!(*MESSAGE.lock().unwrap(), "first");
    }

    #[test]
    fn done_guard_reports_empty_message_as_null() {
        let _lock = TEST_LOCK.lock().unwrap();
        reset();
        let guard = DoneGuard::new(Some(record_done), 0x1234);
        guard.report(0, "");
        assert_eq!(CALLS.load(Ordering::SeqCst), 1);
        assert_eq!(STATUS.load(Ordering::SeqCst), 0);
        assert!(MESSAGE.lock().unwrap().is_empty());
    }

    #[test]
    fn cstr_rejects_null_and_invalid_utf8() {
        assert!(cstr(std::ptr::null()).is_none());
        let invalid = [0xffu8, 0xfe, 0];
        assert!(cstr(invalid.as_ptr() as *const c_char).is_none());
        let valid = b"ok\0";
        assert_eq!(cstr(valid.as_ptr() as *const c_char).as_deref(), Some("ok"));
    }

    #[test]
    fn options_clamp_connections() {
        assert_eq!(base_options(0).max_connections, 1);
        assert_eq!(base_options(100).max_connections, MAX_CONNECTIONS);
        assert_eq!(base_options(12).max_connections, 12);
        assert_eq!(resumable_options(0, 0, false).max_connections, 1);
        assert_eq!(resumable_options(99, 1024, true).max_connections, MAX_CONNECTIONS);
        assert_eq!(resumable_options(8, 1024, true).expected_size, Some(1024));
        assert_eq!(resumable_options(8, 0, false).expected_size, None);
        assert_eq!(resumable_options(8, 0, true).proxy, Proxy::System);
        assert_eq!(resumable_options(8, 0, false).proxy, Proxy::None);
    }

    #[test]
    fn ffi_contract() {
        let _lock = TEST_LOCK.lock().unwrap();
        reset();
        mdm_cancel(std::ptr::null_mut());
        mdm_free(std::ptr::null_mut());
        mdm_discard_state(std::ptr::null());

        let dest = b"/tmp/a.ipa\0";
        let handle = mdm_start(
            std::ptr::null(),
            dest.as_ptr() as *const c_char,
            8,
            None,
            Some(record_done),
            0x1234 as *mut c_void,
        );
        assert!(handle.is_null());
        assert_eq!(CALLS.load(Ordering::SeqCst), 1);
        assert_eq!(STATUS.load(Ordering::SeqCst), -1);
        assert!(!MESSAGE.lock().unwrap().is_empty());

        reset();
        let bad_url = b"not a url\0";
        let handle = mdm_start_resumable(
            bad_url.as_ptr() as *const c_char,
            dest.as_ptr() as *const c_char,
            8,
            0,
            0,
            None,
            Some(record_done),
            0x1234 as *mut c_void,
        );
        assert!(handle.is_null());
        assert_eq!(CALLS.load(Ordering::SeqCst), 1);
        assert_eq!(STATUS.load(Ordering::SeqCst), -1);
        assert_eq!(*MESSAGE.lock().unwrap(), "无效的下载地址");
    }

    fn start_http_server(body: Vec<u8>, delay: Duration, etag_variants: bool) -> (String, Arc<AtomicBool>, std::thread::JoinHandle<()>) {
        use std::io::{Read, Write};
        use std::net::TcpListener;

        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let stop = Arc::new(AtomicBool::new(false));
        let flag = stop.clone();
        let counter = Arc::new(AtomicUsize::new(0));
        listener.set_nonblocking(true).unwrap();
        let thread = std::thread::spawn(move || {
            while !flag.load(Ordering::SeqCst) {
                match listener.accept() {
                    Ok((mut stream, _)) => {
                        let body = body.clone();
                        let counter = counter.clone();
                        std::thread::spawn(move || {
                            std::thread::sleep(delay);
                            let _ = stream.set_read_timeout(Some(Duration::from_secs(5)));
                            let mut buf = Vec::new();
                            let mut tmp = [0u8; 1024];
                            loop {
                                match stream.read(&mut tmp) {
                                    Ok(0) => break,
                                    Ok(n) => {
                                        buf.extend_from_slice(&tmp[..n]);
                                        if buf.windows(4).any(|w| w == b"\r\n\r\n") { break; }
                                    }
                                    Err(_) => break,
                                }
                            }
                            let head = String::from_utf8_lossy(&buf);
                            let range = head.lines().find_map(|l| {
                                l.to_ascii_lowercase()
                                    .strip_prefix("range: bytes=")
                                    .map(|v| v.trim().to_string())
                            });
                            let (status, slice, content_range) = match range {
                                Some(r) => {
                                    let (a, b) = r.split_once('-').unwrap();
                                    let from: usize = a.parse().unwrap_or(0);
                                    let to: usize = b.parse().unwrap_or(body.len() - 1).min(body.len() - 1);
                                    if from < body.len() && from <= to {
                                        (206, body[from..=to].to_vec(), Some(format!("bytes {from}-{}/{}", to, body.len())))
                                    } else {
                                        (416, Vec::new(), None)
                                    }
                                }
                                None => (200, body.clone(), None),
                            };
                            let etag = if etag_variants {
                                let n = counter.fetch_add(1, Ordering::SeqCst);
                                if head.to_ascii_lowercase().contains("if-range: \"v2\"") {
                                    "\"v2\""
                                } else if head.to_ascii_lowercase().contains("if-range: \"v1\"") {
                                    "\"v1\""
                                } else if n % 2 == 0 {
                                    "\"v1\""
                                } else {
                                    "\"v2\""
                                }
                            } else {
                                "\"v1\""
                            };
                            let mut resp = format!(
                                "HTTP/1.1 {status} OK\r\nContent-Length: {}\r\nAccept-Ranges: bytes\r\nETag: {etag}\r\nLast-Modified: Wed, 21 Oct 2015 07:28:00 GMT\r\n",
                                slice.len()
                            );
                            if let Some(cr) = content_range {
                                resp.push_str(&format!("Content-Range: {cr}\r\n"));
                            }
                            resp.push_str("Connection: close\r\n\r\n");
                            let _ = stream.write_all(resp.as_bytes());
                            let _ = stream.write_all(&slice);
                            let _ = stream.flush();
                        });
                    }
                    Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                        std::thread::sleep(Duration::from_millis(5));
                    }
                    Err(_) => break,
                }
            }
        });
        (format!("http://127.0.0.1:{}/test.bin", addr.port()), stop, thread)
    }

    fn wait_done(timeout: Duration) -> i32 {
        let started = std::time::Instant::now();
        while CALLS.load(Ordering::SeqCst) == 0 && started.elapsed() < timeout {
            std::thread::sleep(Duration::from_millis(20));
        }
        STATUS.load(Ordering::SeqCst)
    }

    #[test]
    fn mdm_start_downloads_range_file() {
        let _lock = TEST_LOCK.lock().unwrap();
        reset();
        let body: Vec<u8> = (0..(256 * 1024)).map(|i| (i % 251) as u8).collect();
        let (url, stop, server) = start_http_server(body.clone(), Duration::ZERO, false);
        let dest = std::env::temp_dir().join(format!("mdm_bridge_test_{}.bin", std::process::id()));
        let _ = std::fs::remove_file(&dest);
        let url_c = std::ffi::CString::new(url).unwrap();
        let dest_c = std::ffi::CString::new(dest.to_string_lossy().as_ref()).unwrap();
        let handle = mdm_start(
            url_c.as_ptr(),
            dest_c.as_ptr(),
            4,
            None,
            Some(record_done),
            0x1234 as *mut c_void,
        );
        assert!(!handle.is_null());
        let status = wait_done(Duration::from_secs(20));
        mdm_free(handle);
        stop.store(true, Ordering::SeqCst);
        let _ = server.join();
        assert_eq!(status, 0, "message: {}", MESSAGE.lock().unwrap());
        assert_eq!(std::fs::read(&dest).unwrap(), body);
        let _ = std::fs::remove_file(&dest);
    }

    #[test]
    fn mdm_start_resumable_downloads_range_file() {
        let _lock = TEST_LOCK.lock().unwrap();
        reset();
        let body: Vec<u8> = (0..(128 * 1024)).map(|i| (i % 241) as u8).collect();
        let (url, stop, server) = start_http_server(body.clone(), Duration::ZERO, false);
        let dest = std::env::temp_dir().join(format!("mdm_bridge_resume_{}.bin", std::process::id()));
        let _ = std::fs::remove_file(&dest);
        let url_c = std::ffi::CString::new(url).unwrap();
        let dest_c = std::ffi::CString::new(dest.to_string_lossy().as_ref()).unwrap();
        let handle = mdm_start_resumable(
            url_c.as_ptr(),
            dest_c.as_ptr(),
            4,
            body.len() as u64,
            0,
            None,
            Some(record_done),
            0x1234 as *mut c_void,
        );
        assert!(!handle.is_null());
        let status = wait_done(Duration::from_secs(20));
        mdm_free(handle);
        stop.store(true, Ordering::SeqCst);
        let _ = server.join();
        assert_eq!(status, 0, "message: {}", MESSAGE.lock().unwrap());
        assert_eq!(std::fs::read(&dest).unwrap(), body);
        let _ = std::fs::remove_file(&dest);
    }

    #[test]
    fn mdm_cancel_reports_cancelled() {
        let _lock = TEST_LOCK.lock().unwrap();
        reset();
        let body: Vec<u8> = (0..(64 * 1024)).map(|i| (i % 233) as u8).collect();
        let (url, stop, server) = start_http_server(body, Duration::from_secs(2), false);
        let dest = std::env::temp_dir().join(format!("mdm_bridge_cancel_{}.bin", std::process::id()));
        let _ = std::fs::remove_file(&dest);
        let url_c = std::ffi::CString::new(url).unwrap();
        let dest_c = std::ffi::CString::new(dest.to_string_lossy().as_ref()).unwrap();
        let handle = mdm_start(
            url_c.as_ptr(),
            dest_c.as_ptr(),
            4,
            None,
            Some(record_done),
            0x1234 as *mut c_void,
        );
        assert!(!handle.is_null());
        std::thread::sleep(Duration::from_millis(150));
        mdm_cancel(handle);
        let status = wait_done(Duration::from_secs(15));
        mdm_free(handle);
        stop.store(true, Ordering::SeqCst);
        let _ = server.join();
        let _ = std::fs::remove_file(&dest);
        assert_eq!(status, 2, "message: {}", MESSAGE.lock().unwrap());
    }

    static PROGRESS_CALLS: AtomicUsize = AtomicUsize::new(0);
    static PROGRESS_LAST: AtomicU64 = AtomicU64::new(0);
    static PROGRESS_TOTAL: AtomicU64 = AtomicU64::new(0);
    static PROGRESS_MONOTONIC: AtomicBool = AtomicBool::new(true);
    static PROGRESS_CTX: AtomicUsize = AtomicUsize::new(0);

    extern "C" fn record_progress(ctx: *mut c_void, downloaded: u64, total: u64, _connections: u32) {
        PROGRESS_CTX.store(ctx as usize, Ordering::SeqCst);
        let last = PROGRESS_LAST.swap(downloaded, Ordering::SeqCst);
        if downloaded < last {
            PROGRESS_MONOTONIC.store(false, Ordering::SeqCst);
        }
        PROGRESS_TOTAL.store(total, Ordering::SeqCst);
        PROGRESS_CALLS.fetch_add(1, Ordering::SeqCst);
    }

    fn reset_progress() {
        PROGRESS_CALLS.store(0, Ordering::SeqCst);
        PROGRESS_LAST.store(0, Ordering::SeqCst);
        PROGRESS_TOTAL.store(0, Ordering::SeqCst);
        PROGRESS_MONOTONIC.store(true, Ordering::SeqCst);
        PROGRESS_CTX.store(0, Ordering::SeqCst);
    }

    #[test]
    fn mdm_start_reports_progress() {
        let _lock = TEST_LOCK.lock().unwrap();
        reset();
        reset_progress();
        let body: Vec<u8> = (0..(256 * 1024)).map(|i| (i % 251) as u8).collect();
        let (url, stop, server) = start_http_server(body.clone(), Duration::ZERO, false);
        let dest = std::env::temp_dir().join(format!("mdm_bridge_progress_{}.bin", std::process::id()));
        let _ = std::fs::remove_file(&dest);
        let url_c = std::ffi::CString::new(url).unwrap();
        let dest_c = std::ffi::CString::new(dest.to_string_lossy().as_ref()).unwrap();
        let handle = mdm_start(
            url_c.as_ptr(),
            dest_c.as_ptr(),
            4,
            Some(record_progress),
            Some(record_done),
            0x1234 as *mut c_void,
        );
        assert!(!handle.is_null());
        let status = wait_done(Duration::from_secs(20));
        mdm_free(handle);
        stop.store(true, Ordering::SeqCst);
        let _ = server.join();
        assert_eq!(status, 0, "message: {}", MESSAGE.lock().unwrap());
        assert_eq!(std::fs::read(&dest).unwrap(), body);
        assert!(PROGRESS_CALLS.load(Ordering::SeqCst) >= 1);
        assert_eq!(PROGRESS_CTX.load(Ordering::SeqCst), 0x1234);
        assert_eq!(PROGRESS_TOTAL.load(Ordering::SeqCst), body.len() as u64);
        assert!(PROGRESS_LAST.load(Ordering::SeqCst) <= body.len() as u64);
        assert!(PROGRESS_MONOTONIC.load(Ordering::SeqCst));
        let _ = std::fs::remove_file(&dest);
    }

    #[test]
    fn cdn_etag_variants_do_not_fail() {
        let _lock = TEST_LOCK.lock().unwrap();
        reset();
        let body: Vec<u8> = (0..(192 * 1024)).map(|i| (i % 239) as u8).collect();
        let (url, stop, server) = start_http_server(body.clone(), Duration::ZERO, true);
        let dest = std::env::temp_dir().join(format!("mdm_bridge_cdn_{}.bin", std::process::id()));
        let _ = std::fs::remove_file(&dest);
        let url_c = std::ffi::CString::new(url).unwrap();
        let dest_c = std::ffi::CString::new(dest.to_string_lossy().as_ref()).unwrap();
        let handle = mdm_start(
            url_c.as_ptr(),
            dest_c.as_ptr(),
            4,
            None,
            Some(record_done),
            0x1234 as *mut c_void,
        );
        assert!(!handle.is_null());
        let status = wait_done(Duration::from_secs(25));
        mdm_free(handle);
        stop.store(true, Ordering::SeqCst);
        let _ = server.join();
        assert_eq!(status, 0, "message: {}", MESSAGE.lock().unwrap());
        assert_eq!(std::fs::read(&dest).unwrap(), body);
        let _ = std::fs::remove_file(&dest);
    }
}
