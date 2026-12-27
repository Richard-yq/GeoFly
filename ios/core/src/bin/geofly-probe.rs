//! Mac command line tool: pairs a phone over USB and checks the core against it.

use std::{net::SocketAddr, os::unix::fs::OpenOptionsExt, io::Write, time::{Duration, Instant}};

use geofly_core::session::{self, Event, HOST, PAIRING_PORT};
use idevice::{
    IdeviceService,
    remote_pairing::{RemotePairingLockdownService, RpPairingFile},
    usbmuxd::{Connection, UsbmuxdAddr, UsbmuxdConnection},
};
use tokio::sync::watch;

type Fail = Box<dyn std::error::Error>;
const USAGE: &str = "geofly-probe pair <udid> <file> | clear <ip> <file>";

#[tokio::main]
async fn main() -> Result<(), Fail> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match args.iter().map(String::as_str).collect::<Vec<_>>()[..] {
        ["pair", udid, file] => pair(udid, file).await,
        ["clear", ip, file] => clear(ip, file).await,
        _ => Err(USAGE.into()),
    }
}

async fn pair(udid: &str, file: &str) -> Result<(), Fail> {
    let mut mux = UsbmuxdConnection::default().await?;
    let device = mux
        .get_devices()
        .await?
        .into_iter()
        .find(|d| d.udid == udid && d.connection_type == Connection::Usb)
        .ok_or("this iPhone is not connected by USB")?;
    let provider = device.to_provider(UsbmuxdAddr::default(), HOST);
    let mut client = RemotePairingLockdownService::connect(&provider).await?.into_client(HOST)?;
    let mut pairing = RpPairingFile::generate(HOST);
    client.connect(&mut pairing, async || "000000".to_string()).await?;
    // The file is a key to the phone: readable by this user only.
    std::fs::OpenOptions::new().write(true).create_new(true).mode(0o600).open(file)?.write_all(&pairing.to_bytes())?;
    println!("paired");
    Ok(())
}

/// Opens the location channel and restores the real location. Never moves the phone.
async fn clear(ip: &str, file: &str) -> Result<(), Fail> {
    let mut pairing = RpPairingFile::from_bytes(&std::fs::read(file)?)?;
    let address = SocketAddr::new(ip.parse()?, PAIRING_PORT);
    let started = Instant::now();
    let (sender, target) = watch::channel(None);
    let report = move |event: Event| println!("{:>5.1}s {event:?}", started.elapsed().as_secs_f32());
    let run = session::run(address, &mut pairing, target, &report);
    let stop = async {
        tokio::time::sleep(Duration::from_secs(12)).await;
        drop(sender);
    };
    let (result, _) = tokio::join!(run, stop);
    result.map_err(|f| format!("failed at {}: {}", f.step, f.detail).into())
}
