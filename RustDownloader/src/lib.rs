use std::ffi::{c_char, c_void, CStr, CString};
use std::io;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::OnceLock;
use std::time::Duration;

use mdm_engine::download::State;
use mdm_engine::{Destination, Download, Options, Request};
use tokio::sync::mpsc;

type ProgressCb = extern "C" fn(ctx: *mut c_void, downloaded: u64, total: u64, connections: u32);
type DoneCb = extern "C" fn(ctx: *mut c_void, status: i32, error: *const c_char);

static RUNTIME: OnceLock<Result<tokio::runtime::Runtime, io::Error>> = OnceLock::new();
static PANIC_HOOK_SET: AtomicBool = AtomicBool::new(false);

#[no_mangle]
pub extern "C" fn mdm_install_panic_hook(path: *const c_char) {
    if PANIC_HOOK_SET.swap(true, Ordering::SeqCst) { return; }
    let Some(path_text) = cstr(path) else { return; };
    std::panic::set_hook(Box::new(move |info| {
        let thread = std::thread::current();
        let name = thread.name().unwrap_or("<unnamed>");
        let text = format!("PANIC thread={name} {info}\n");
        if let Ok(mut file) = std::fs::OpenOptions::new().create(true).append(true).open(&path_text) {
            let _ = std::io::Write::write_all(&mut file, text.as_bytes());
        }
    }));
}

pub struct Engine {
    cmd: mpsc::UnboundedSender<()>,
}

fn cstr(p: *const c_char) -> Option<String> {
    if p.is_null() { return None; }
    unsafe { CStr::from_ptr(p).to_str().ok().map(str::to_owned) }
}

fn runtime() -> Option<&'static tokio::runtime::Runtime> {
    RUNTIME
        .get_or_init(|| {
            tokio::runtime::Builder::new_multi_thread()
                .worker_threads(4)
                .enable_all()
                .build()
        })
        .as_ref()
        .ok()
}

fn report_done(done: Option<DoneCb>, ctx: usize, status: i32, message: &str) {
    if let Some(cb) = done {
        if message.is_empty() {
            cb(ctx as *mut c_void, status, std::ptr::null());
        } else if let Ok(text) = CString::new(message) {
            cb(ctx as *mut c_void, status, text.as_ptr());
        } else {
            cb(ctx as *mut c_void, status, std::ptr::null());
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
    let ctx = ctx as usize;
    let Some(rt) = runtime() else {
        report_done(done, ctx, -1, "runtime unavailable");
        return std::ptr::null_mut();
    };
    let url_text = cstr(url);
    let dest_text = cstr(dest);
    let (tx, rx) = mpsc::unbounded_channel::<()>();

    rt.spawn(async move {
        let (Some(url_text), Some(dest_text)) = (url_text, dest_text) else {
            report_done(done, ctx, -1, "无效的下载地址");
            return;
        };
        let Ok(parsed) = url::Url::parse(&url_text) else {
            report_done(done, ctx, -1, "无效的下载地址");
            return;
        };
        let request = Request {
            url: parsed,
            headers: Default::default(),
            dest: Destination::File(PathBuf::from(dest_text)),
        };
        let options = Options {
            max_connections: connections.clamp(1, 32),
            connect_timeout: Duration::from_secs(15),
            read_timeout: Duration::from_secs(30),
            max_retries: 3,
            busy_give_up: Duration::from_secs(30),
            ..Default::default()
        };
        let download = Download::start(request, options);
        let mut ticker = tokio::time::interval(Duration::from_millis(150));
        let mut cmd_rx = rx;
        let mut cancelled = false;

        loop {
            tokio::select! {
                _ = ticker.tick() => {
                    let snap = download.snapshot();
                    if let Some(cb) = progress {
                        cb(
                            ctx as *mut c_void,
                            snap.downloaded,
                            snap.size.unwrap_or(0),
                            snap.connections.len() as u32,
                        );
                    }
                    if matches!(snap.state, State::Done | State::Failed | State::Cancelled) {
                        break;
                    }
                }
                _ = cmd_rx.recv() => {
                    cancelled = true;
                    download.cancel();
                }
            }
        }

        let result = download.wait().await;
        match result {
            Ok(_outcome) => report_done(done, ctx, 0, ""),
            Err(error) => {
                let text = error.to_string();
                if cancelled || text.to_lowercase().contains("cancel") {
                    report_done(done, ctx, 2, "");
                } else {
                    report_done(done, ctx, -1, &text);
                }
            }
        }
    });

    Box::into_raw(Box::new(Engine { cmd: tx }))
}

#[no_mangle]
pub extern "C" fn mdm_cancel(engine: *mut Engine) {
    if engine.is_null() { return; }
    unsafe { let _ = (*engine).cmd.send(()); }
}

#[no_mangle]
pub extern "C" fn mdm_free(engine: *mut Engine) {
    if engine.is_null() { return; }
    unsafe {
        let boxed = Box::from_raw(engine);
        let _ = boxed.cmd.send(());
    }
}

fn tf_opts(connections: u32, expected_size: u64, system_proxy: bool) -> mdm_engine::Options {
    mdm_engine::Options {
        max_connections: connections.clamp(1, 32),
        connect_timeout: Duration::from_secs(15),
        read_timeout: Duration::from_secs(30),
        max_retries: 3,
        busy_give_up: Duration::from_secs(30),
        keep_state: true,
        expected_size: if expected_size > 0 { Some(expected_size) } else { None },
        proxy: if system_proxy { mdm_engine::download::Proxy::System } else { mdm_engine::download::Proxy::None },
        ..Default::default()
    }
}

async fn drive(
    download: mdm_engine::Download,
    progress: Option<ProgressCb>,
    done: Option<DoneCb>,
    ctx: usize,
    mut cmd_rx: mpsc::UnboundedReceiver<()>,
) {
    let mut ticker = tokio::time::interval(Duration::from_millis(150));
    let mut cancelled = false;
    loop {
        tokio::select! {
            _ = ticker.tick() => {
                let snap = download.snapshot();
                if let Some(cb) = progress {
                    cb(
                        ctx as *mut c_void,
                        snap.downloaded,
                        snap.size.unwrap_or(0),
                        snap.connections.len() as u32,
                    );
                }
                if matches!(snap.state, State::Done | State::Failed | State::Cancelled) {
                    break;
                }
            }
            _ = cmd_rx.recv() => {
                cancelled = true;
                download.cancel();
            }
        }
    }
    let result = download.wait().await;
    match result {
        Ok(_outcome) => report_done(done, ctx, 0, ""),
        Err(error) => {
            let text = error.to_string();
            if cancelled || text.to_lowercase().contains("cancel") {
                report_done(done, ctx, 2, "");
            } else {
                report_done(done, ctx, -1, &text);
            }
        }
    }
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
    let ctx = ctx as usize;
    let Some(url_text) = cstr(url) else {
        report_done(done, ctx, -1, "无效的下载地址");
        return std::ptr::null_mut();
    };
    let Some(dest_text) = cstr(dest) else {
        report_done(done, ctx, -1, "无效的下载地址");
        return std::ptr::null_mut();
    };
    let Ok(parsed) = url::Url::parse(&url_text) else {
        report_done(done, ctx, -1, "无效的下载地址");
        return std::ptr::null_mut();
    };
    let dest_path = PathBuf::from(&dest_text);
    let opts = tf_opts(connections, expected_size, system_proxy != 0);
    let Some(rt) = runtime() else {
        report_done(done, ctx, -1, "runtime unavailable");
        return std::ptr::null_mut();
    };
    let (tx, rx) = mpsc::unbounded_channel::<()>();
    rt.spawn(async move {
        let download = match mdm_engine::Download::resume_with_new_url_from_dest(
            &dest_path,
            parsed,
            Default::default(),
            opts,
        ) {
            Ok(dl) => dl,
            Err(error) => {
                report_done(done, ctx, -1, &error.to_string());
                return;
            }
        };
        download.set_connections(connections.clamp(1, 32));
        drive(download, progress, done, ctx, rx).await;
    });
    Box::into_raw(Box::new(Engine { cmd: tx }))
}

#[no_mangle]
pub extern "C" fn mdm_discard_state(dest: *const c_char) {
    if let Some(dest_text) = cstr(dest) {
        mdm_engine::Download::discard_state_for_dest(std::path::Path::new(&dest_text));
    }
}
