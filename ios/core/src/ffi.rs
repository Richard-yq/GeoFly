//! The C interface used by the Swift app; `geofly_core.h` declares it.
//!
//! Events reach Swift as JSON through one callback, called on a core thread.

use std::{
    ffi::{CStr, CString, c_char, c_void},
    net::SocketAddr,
    sync::{Arc, Mutex},
    time::Duration,
};

use idevice::remote_pairing::RpPairingFile;
use serde_json::{Value, json};
use tokio::{runtime::Runtime, sync::watch};

use crate::{
    loopback::{self, Keys},
    session::{self, Event, Failure, Target},
};

type Callback = extern "C" fn(*mut c_void, *const c_char);

struct Listener {
    callback: Callback,
    context: *mut c_void,
}
// The app keeps `context` alive for as long as the engine and handles its own threading.
unsafe impl Send for Listener {}
unsafe impl Sync for Listener {}

impl Listener {
    fn send(&self, event: Value) {
        if let Ok(text) = CString::new(event.to_string()) {
            (self.callback)(self.context, text.as_ptr());
        }
    }
}

pub struct Engine {
    runtime: Option<Runtime>,
    listener: Arc<Listener>,
    /// Present while a session is wanted. Dropping it restores the real location.
    target: Mutex<Option<watch::Sender<Target>>>,
    session: Mutex<Option<std::thread::JoinHandle<()>>>,
}

unsafe fn text<'a>(pointer: *const c_char) -> Option<&'a str> {
    if pointer.is_null() { None } else { unsafe { CStr::from_ptr(pointer) }.to_str().ok() }
}

fn give(text: String) -> *mut c_char {
    CString::new(text).map_or(std::ptr::null_mut(), CString::into_raw)
}

/// New tunnel keys as text, to be stored by the app. Free with `gf_string_free`.
#[unsafe(no_mangle)]
pub extern "C" fn gf_keys_new() -> *mut c_char {
    give(Keys::generate().encode())
}

/// The WireGuard configuration for `keys`, or null if they are damaged.
/// # Safety
/// `keys` must be null or a C string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gf_wireguard_config(keys: *const c_char) -> *mut c_char {
    match unsafe { text(keys) }.and_then(Keys::decode) {
        Some(keys) => give(keys.wireguard_config(loopback::PORT)),
        None => std::ptr::null_mut(),
    }
}

/// # Safety
/// `string` must be null or come from this library, and be freed only once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gf_string_free(string: *mut c_char) {
    if !string.is_null() {
        drop(unsafe { CString::from_raw(string) });
    }
}

/// Starts the tunnel. Returns null if `keys` are damaged.
/// # Safety
/// `keys` must be null or a C string; `context` must outlive the engine.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gf_engine_new(keys: *const c_char, callback: Callback, context: *mut c_void) -> *mut Engine {
    let Some(keys) = unsafe { text(keys) }.and_then(Keys::decode) else { return std::ptr::null_mut() };
    let Ok(runtime) = tokio::runtime::Builder::new_multi_thread().worker_threads(2).enable_all().build() else {
        return std::ptr::null_mut();
    };
    let listener = Arc::new(Listener { callback, context });
    let events = listener.clone();
    runtime.spawn(async move {
        // iOS can take the socket away while the app is suspended: open it again.
        loop {
            let result = match loopback::bind(loopback::PORT).await {
                Ok(socket) => {
                    events.send(json!({"event": "tunnel", "ok": true}));
                    let link = |on: bool| events.send(json!({"event": "link", "ok": on}));
                    let result = loopback::serve(socket, keys.clone(), link).await;
                    events.send(json!({"event": "link", "ok": false}));
                    result
                }
                Err(e) => Err(e),
            };
            if let Err(e) = result {
                events.send(json!({"event": "tunnel", "ok": false, "detail": e.to_string()}));
            }
            tokio::time::sleep(Duration::from_secs(1)).await;
        }
    });
    Box::into_raw(Box::new(Engine { runtime: Some(runtime), listener, target: Mutex::new(None), session: Mutex::new(None) }))
}

/// Connects to the phone at `address` (null: this phone, through the tunnel) and
/// moves it to the given place. While connected, only changes the place.
/// # Safety
/// `engine` must be live, `pairing` must hold `length` bytes, `address` null or a C string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gf_engine_set(
    engine: *const Engine,
    pairing: *const u8,
    length: usize,
    address: *const c_char,
    latitude: f64,
    longitude: f64,
) {
    let Some(engine) = (unsafe { engine.as_ref() }) else { return };
    let mut target = engine.target.lock().unwrap();
    if let Some(sender) = target.as_ref()
        && sender.send(Some((latitude, longitude))).is_ok()
    {
        return;
    }
    let listener = engine.listener.clone();
    let failed = move |f: Failure| json!({"event": "failed", "step": f.step, "detail": f.detail});
    let data = if pairing.is_null() { &[] } else { unsafe { std::slice::from_raw_parts(pairing, length) } };
    let mut pairing = match RpPairingFile::from_bytes(data) {
        Ok(pairing) => pairing,
        Err(e) => return listener.send(failed(Failure { step: "file", detail: format!("{e:?}") })),
    };
    let address: SocketAddr = unsafe { text(address) }
        .and_then(|a| a.parse().ok())
        .unwrap_or_else(|| SocketAddr::new(loopback::PEER_IP.parse().unwrap(), session::PAIRING_PORT));
    let (sender, receiver) = watch::channel(Some((latitude, longitude)));
    *target = Some(sender);
    // idevice's futures cannot move between threads, so a session gets its own.
    let session = std::thread::spawn(move || {
        let Ok(runtime) = tokio::runtime::Builder::new_current_thread().enable_all().build() else {
            return listener.send(failed(Failure { step: "file", detail: "no runtime".into() }));
        };
        let report = |event: Event| {
            listener.send(match event {
                Event::Step(name) => json!({"event": "step", "step": name}),
                Event::Ready => json!({"event": "ready"}),
                Event::Applied(lat, lon) => json!({"event": "applied", "lat": lat, "lon": lon}),
                Event::Cleared => json!({"event": "cleared"}),
            })
        };
        // `run` owns the receiver, so after a failure the next `send` fails too
        // and `gf_engine_set` starts over.
        let result = runtime.block_on(session::run(address, &mut pairing, receiver, &report));
        listener.send(match result {
            Ok(()) => json!({"event": "ended"}),
            Err(f) => failed(f),
        });
    });
    *engine.session.lock().unwrap() = Some(session);
}

/// Restores the real location and closes the connection.
/// # Safety
/// `engine` must be null or live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gf_engine_clear(engine: *const Engine) {
    if let Some(engine) = unsafe { engine.as_ref() } {
        stop(engine);
    }
}

fn stop(engine: &Engine) {
    if let Some(sender) = engine.target.lock().unwrap().take() {
        // A session that is still connecting must not apply the old place first.
        let _ = sender.send(None);
    }
}

/// Stops everything. No callback runs after this returns.
/// # Safety
/// `engine` must be null or live, and is unusable afterwards. Not from the callback.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gf_engine_free(engine: *mut Engine) {
    if engine.is_null() {
        return;
    }
    let mut engine = unsafe { Box::from_raw(engine) };
    stop(&engine);
    if let Some(session) = engine.session.lock().unwrap().take() {
        let _ = session.join();
    }
    if let Some(runtime) = engine.runtime.take() {
        runtime.shutdown_timeout(Duration::from_secs(2));
    }
}
