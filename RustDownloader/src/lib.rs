
use std::ffi::{c_char, c_void, CStr, CString};
use std::path::PathBuf;
use std::time::Duration;

use mdm_engine::download::State;
use mdm_engine::{Destination, Download, Options, Request};
use tokio::sync::mpsc;

type ProgressCb = extern "C" fn(ctx: *mut c_void, downloaded: u64, total: u64, connections: u32);
type DoneCb = extern "C" fn(ctx: *mut c_void, status: i32, error: *const c_char);

pub struct Engine {
    cmd: mpsc::UnboundedSender<()>,
    thread: Option<std::thread::JoinHandle<()>>,
}

fn cstr(p: *const c_char) -> Option<String> {
    if p.is_null() { return None; }
    unsafe { CStr::from_ptr(p).to_str().ok().map(str::to_owned) }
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
    let (Some(url_text), Some(dest_text)) = (cstr(url), cstr(dest)) else {
        return std::ptr::null_mut();
    };
    let Ok(parsed) = url::Url::parse(&url_text) else {
        report_done(done, ctx as usize, -1, "无效的下载地址");
        return std::ptr::null_mut();
    };
    let ctx = ctx as usize;
    let (tx, rx) = mpsc::unbounded_channel::<()>();

    let thread = std::thread::spawn(move || {
        let runtime = match tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .build()
        {
            Ok(rt) => rt,
            Err(e) => {
                report_done(done, ctx, -1, &format!("runtime: {e}"));
                return;
            }
        };
        runtime.block_on(async move {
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
    });

    Box::into_raw(Box::new(Engine {
        cmd: tx,
        thread: Some(thread),
    }))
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
        let mut boxed = Box::from_raw(engine);
        let _ = boxed.cmd.send(());
        if let Some(handle) = boxed.thread.take() {
            let _ = handle.join();
        }
    }
}
