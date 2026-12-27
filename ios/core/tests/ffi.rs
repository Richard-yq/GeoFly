use std::{ffi::{CStr, CString, c_char, c_void}, ptr::null, sync::mpsc, time::Duration};

use geofly_core::ffi::*;
use idevice::remote_pairing::RpPairingFile;

extern "C" fn forward(context: *mut c_void, text: *const c_char) {
    let sender = unsafe { &*(context as *const mpsc::Sender<String>) };
    let _ = sender.send(unsafe { CStr::from_ptr(text) }.to_str().unwrap().into());
}

fn wait_for(events: &mpsc::Receiver<String>, part: &str) {
    while !events.recv_timeout(Duration::from_secs(5)).unwrap_or_else(|_| panic!("no {part}")).contains(part) {}
}

#[test]
fn engine_reports_failures_and_can_be_tried_again() {
    let (sender, events) = mpsc::channel::<String>();
    let context = &sender as *const _ as *mut c_void;
    // Port 1 on this Mac refuses connections, like a phone whose tunnel is off.
    let address = CString::new("127.0.0.1:1").unwrap();
    let file = RpPairingFile::generate("GeoFly").to_bytes();
    unsafe {
        assert!(gf_engine_new(c"bad".as_ptr(), forward, context).is_null());
        assert!(gf_wireguard_config(null()).is_null());
        let keys = gf_keys_new();
        let engine = gf_engine_new(keys, forward, context);
        assert!(!engine.is_null());
        gf_engine_set(engine, null(), 0, null(), 1.0, 2.0);
        wait_for(&events, r#""step":"file""#);
        for _ in 0..2 {
            gf_engine_set(engine, file.as_ptr(), file.len(), address.as_ptr(), 1.0, 2.0);
            wait_for(&events, r#""event":"failed""#);
        }
        gf_engine_clear(engine);
        gf_engine_free(engine);
        gf_string_free(keys);
    }
}
