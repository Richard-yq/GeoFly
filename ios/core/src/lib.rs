//! GeoFly's on-device engine: a WireGuard peer that loops the iPhone back to
//! itself, and a session that drives iOS's own location simulation through it.
pub mod ffi;
pub mod loopback;
pub mod session;
