use std::{net::SocketAddr, time::Duration};

use boringtun::noise::{Tunn, TunnResult};
use geofly_core::loopback::{self, Keys, reflect};
use tokio::{net::UdpSocket, time::timeout};

fn packet(payload: &[u8]) -> Vec<u8> {
    let mut p = vec![0u8; 20];
    p[0] = 0x45;
    p[2..4].copy_from_slice(&((20 + payload.len()) as u16).to_be_bytes());
    p[9] = 6;
    p[12..16].copy_from_slice(&[10, 7, 0, 0]);
    p[16..20].copy_from_slice(&[10, 7, 0, 1]);
    p.extend_from_slice(payload);
    p
}

/// Plays the WireGuard app: sends `out` and waits for one packet to come back.
async fn round_trip(tunnel: &mut Tunn, socket: &UdpSocket, server: SocketAddr, out: &[u8]) -> Vec<u8> {
    let (mut a, mut b) = (vec![0u8; 65536], vec![0u8; 65536]);
    if let TunnResult::WriteToNetwork(d) = tunnel.encapsulate(out, &mut a) {
        socket.send_to(d, server).await.unwrap();
    }
    loop {
        let (n, _) = timeout(Duration::from_secs(3), socket.recv_from(&mut b)).await.expect("no reply").unwrap();
        let mut datagram = &b[..n];
        loop {
            match tunnel.decapsulate(None, datagram, &mut a) {
                TunnResult::WriteToNetwork(d) => {
                    socket.send_to(d, server).await.unwrap();
                    datagram = &[];
                }
                TunnResult::WriteToTunnelV4(p, _) => return p.to_vec(),
                _ => break,
            }
        }
    }
}

async fn server(keys: &Keys) -> SocketAddr {
    let socket = loopback::bind(0).await.unwrap();
    let address = socket.local_addr().unwrap();
    let keys = keys.clone();
    tokio::spawn(loopback::serve(socket, keys, |_| ()));
    address
}

#[tokio::test]
async fn link_is_reported_once_and_not_for_strangers() {
    let keys = Keys::generate();
    let server = loopback::bind(0).await.unwrap();
    let address = server.local_addr().unwrap();
    let (sender, mut links) = tokio::sync::mpsc::unbounded_channel();
    tokio::spawn(loopback::serve(server, keys.clone(), move |on| sender.send(on).unwrap()));
    let socket = UdpSocket::bind("127.0.0.1:0").await.unwrap();
    let mut buffer = [0u8; 2048];
    if let TunnResult::WriteToNetwork(d) = Keys::generate().phone_side().encapsulate(&packet(b"x"), &mut buffer) {
        socket.send_to(d, address).await.unwrap();
    }
    assert!(timeout(Duration::from_millis(300), links.recv()).await.is_err());
    let mut tunnel = keys.phone_side();
    for _ in 0..3 {
        round_trip(&mut tunnel, &socket, address, &packet(b"hi")).await;
    }
    assert_eq!(links.recv().await, Some(true));
    assert!(links.try_recv().is_err());
}

#[tokio::test]
async fn packets_come_back_with_addresses_swapped() {
    let keys = Keys::generate();
    let server = server(&keys).await;
    let socket = UdpSocket::bind("127.0.0.1:0").await.unwrap();
    let mut tunnel = keys.phone_side();
    for size in [1, 100, 1360] {
        let sent = packet(&vec![7u8; size]);
        let got = round_trip(&mut tunnel, &socket, server, &sent).await;
        assert_eq!(&got[12..16], &[10, 7, 0, 1]);
        assert_eq!(&got[16..20], &[10, 7, 0, 0]);
        assert_eq!(got[20..], sent[20..]);
    }
}

#[tokio::test]
async fn tunnel_works_again_after_wireguard_restarts() {
    let keys = Keys::generate();
    let server = server(&keys).await;
    for _ in 0..2 {
        // Same keys, new port and new handshake. WireGuard rejects two handshakes
        // with the same timestamp, so leave a gap as a real restart would.
        let socket = UdpSocket::bind("127.0.0.1:0").await.unwrap();
        round_trip(&mut keys.phone_side(), &socket, server, &packet(b"hi")).await;
        tokio::time::sleep(Duration::from_millis(1100)).await;
    }
}

#[tokio::test]
async fn strangers_get_no_answer() {
    let server = server(&Keys::generate()).await;
    let socket = UdpSocket::bind("127.0.0.1:0").await.unwrap();
    let mut buffer = [0u8; 2048];
    let mut stranger = Keys::generate().phone_side();
    let TunnResult::WriteToNetwork(d) = stranger.encapsulate(&packet(b"x"), &mut buffer) else { panic!() };
    socket.send_to(d, server).await.unwrap();
    let mut reply = [0u8; 2048];
    assert!(timeout(Duration::from_millis(500), socket.recv_from(&mut reply)).await.is_err());
}

#[test]
fn keys_survive_saving_and_config_is_split_tunnel() {
    let keys = Keys::generate();
    let again = Keys::decode(&keys.encode()).unwrap();
    assert_eq!(keys.wireguard_config(51820), again.wireguard_config(51820));
    assert!(keys.wireguard_config(51820).contains("AllowedIPs = 10.7.0.1/32\n"));
    assert!(Keys::decode("nonsense").is_none());
}

#[test]
fn only_ipv4_is_reflected() {
    assert!(!reflect(&mut [0x60; 40]));
    assert!(!reflect(&mut [0x45; 10]));
}
