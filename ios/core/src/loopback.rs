//! The far end of the WireGuard tunnel, running inside the app.
//!
//! The WireGuard app routes only `PEER_IP` into the tunnel and sends it to us on
//! 127.0.0.1. We swap source and destination and send each packet straight back,
//! so a connection to `PEER_IP` arrives at the iPhone itself, looking as if it
//! came from another computer. No packet ever leaves the phone.

use std::{io, net::SocketAddr, time::{Duration, Instant}};

use base64::{Engine, engine::general_purpose::STANDARD as B64};
use boringtun::noise::{Tunn, TunnResult};
use tokio::net::UdpSocket;
use x25519_dalek::{PublicKey, StaticSecret};

pub const PHONE_IP: &str = "10.7.0.0";
pub const PEER_IP: &str = "10.7.0.1";
pub const PORT: u16 = 51820;
/// WireGuard sends a keepalive every 25 s; two missing ones mean it is off.
const SILENCE: Duration = Duration::from_secs(60);

/// Both key pairs of the tunnel. They are made on the phone and stay there.
#[derive(Clone)]
pub struct Keys {
    phone: StaticSecret,
    peer: StaticSecret,
}

impl Keys {
    pub fn generate() -> Self {
        let mut rng = rand_core::OsRng;
        Self {
            phone: StaticSecret::random_from_rng(&mut rng),
            peer: StaticSecret::random_from_rng(&mut rng),
        }
    }

    pub fn encode(&self) -> String {
        format!("{}:{}", B64.encode(self.phone.to_bytes()), B64.encode(self.peer.to_bytes()))
    }

    pub fn decode(text: &str) -> Option<Self> {
        let (phone, peer) = text.trim().split_once(':')?;
        let key = |s: &str| Some(StaticSecret::from(<[u8; 32]>::try_from(B64.decode(s).ok()?).ok()?));
        Some(Self { phone: key(phone)?, peer: key(peer)? })
    }

    /// The configuration to import into the WireGuard app.
    pub fn wireguard_config(&self, port: u16) -> String {
        format!(
            "[Interface]\nPrivateKey = {}\nAddress = {PHONE_IP}/32\n\n[Peer]\nPublicKey = {}\nAllowedIPs = {PEER_IP}/32\nEndpoint = 127.0.0.1:{port}\nPersistentKeepalive = 25\n",
            B64.encode(self.phone.to_bytes()),
            B64.encode(PublicKey::from(&self.peer).as_bytes()),
        )
    }

    /// The WireGuard app's side of the tunnel; used by tests.
    pub fn phone_side(&self) -> Tunn {
        Tunn::new(self.phone.clone(), PublicKey::from(&self.peer), None, None, 1, None)
    }

    fn peer_side(&self) -> Tunn {
        Tunn::new(self.peer.clone(), PublicKey::from(&self.phone), None, None, 2, None)
    }
}

/// Swaps the addresses of an IPv4 packet. The IP, TCP and UDP checksums are sums
/// over both addresses, so they stay valid.
pub fn reflect(packet: &mut [u8]) -> bool {
    if packet.len() < 20 || packet[0] >> 4 != 4 {
        return false;
    }
    let (src, dst) = packet[12..20].split_at_mut(4);
    src.swap_with_slice(dst);
    true
}

pub async fn bind(port: u16) -> io::Result<UdpSocket> {
    UdpSocket::bind(("127.0.0.1", port)).await
}

/// Serves the tunnel until the socket fails or the task is dropped. `linked` is
/// called when the WireGuard app starts or stops talking to us.
pub async fn serve(socket: UdpSocket, keys: Keys, linked: impl Fn(bool)) -> io::Result<()> {
    let mut tunnel = keys.peer_side();
    let mut client: Option<SocketAddr> = None;
    let mut heard: Option<Instant> = None;
    let mut input = vec![0u8; 65536];
    let mut output = vec![0u8; 65536];
    let mut sealed = vec![0u8; 65536 + 64];
    let mut timer = tokio::time::interval(Duration::from_millis(250));
    timer.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);

    loop {
        tokio::select! {
            received = socket.recv_from(&mut input) => {
                let (length, from) = received?;
                let mut datagram = &input[..length];
                // One datagram can release several queued replies.
                loop {
                    match tunnel.decapsulate(Some(from.ip()), datagram, &mut output) {
                        TunnResult::WriteToNetwork(reply) => {
                            client = Some(from);
                            send(&socket, reply, from).await?;
                            datagram = &[];
                        }
                        TunnResult::WriteToTunnelV4(packet, _) => {
                            client = Some(from);
                            if heard.replace(Instant::now()).is_none() {
                                linked(true);
                            }
                            if reflect(packet)
                                && let TunnResult::WriteToNetwork(reply) = tunnel.encapsulate(packet, &mut sealed)
                            {
                                send(&socket, reply, from).await?;
                            }
                            break;
                        }
                        TunnResult::Err(_) => break,
                        _ => {
                            // Only the holder of the right key gets this far.
                            if heard.replace(Instant::now()).is_none() {
                                linked(true);
                            }
                            break;
                        }
                    }
                }
            }
            _ = timer.tick() => {
                if heard.is_some_and(|at| at.elapsed() > SILENCE) {
                    heard = None;
                    linked(false);
                }
                if let TunnResult::WriteToNetwork(packet) = tunnel.update_timers(&mut output)
                    && let Some(client) = client
                {
                    send(&socket, packet, client).await?;
                }
            }
        }
    }
}

/// A full buffer or a tunnel that is restarting only loses this packet; TCP
/// inside the tunnel sends it again.
async fn send(socket: &UdpSocket, packet: &[u8], to: SocketAddr) -> io::Result<()> {
    match socket.send_to(packet, to).await {
        Err(e) if matches!(e.raw_os_error(), Some(55 | 61)) => Ok(()),
        other => other.map(|_| ()),
    }
}
