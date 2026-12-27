//! One connection to iOS's developer services, and the location it holds.

use std::{net::SocketAddr, time::Duration};

use idevice::{
    IdeviceError, RsdService,
    dvt::{location_simulation::LocationSimulationClient, remote_server::RemoteServerClient},
    remote_pairing::{RemotePairingClient, RpPairingFile, RpPairingSocket, connect_tls_psk_tunnel_native},
    rsd::RsdHandshake,
    tcp::{adapter::Adapter, handle::AdapterHandle},
};
use tokio::{net::TcpStream, sync::watch, time::timeout};

/// The name GeoFly pairs under. It must be the same when pairing and connecting.
pub const HOST: &str = "GeoFly";
pub const PAIRING_PORT: u16 = 49152;
const STEP: Duration = Duration::from_secs(10);
/// The phone answers itself at once, unless the tunnel is off.
const REACH: Duration = Duration::from_secs(4);
/// Sending the location again keeps it in place and shows when the link is gone.
const REPEAT: Duration = Duration::from_secs(3);

#[derive(Debug)]
pub struct Failure {
    pub step: &'static str,
    pub detail: String,
}

pub type Target = Option<(f64, f64)>;

#[derive(Debug, Clone, PartialEq)]
pub enum Event {
    Step(&'static str),
    Ready,
    Applied(f64, f64),
    Cleared,
}

/// Runs one step with a time limit and names it in the error.
async fn step<T, E: std::fmt::Debug>(
    name: &'static str,
    report: &(dyn Fn(Event) + Send + Sync),
    work: impl Future<Output = Result<T, E>>,
) -> Result<T, Failure> {
    report(Event::Step(name));
    match timeout(if name == "reach" { REACH } else { STEP }, work).await {
        Ok(Ok(value)) => Ok(value),
        Ok(Err(e)) => Err(Failure { step: name, detail: format!("{e:?}") }),
        Err(_) => Err(Failure { step: name, detail: "timeout".into() }),
    }
}

/// Opens Apple's developer tunnel to the device at `address`.
pub async fn open_tunnel(
    address: SocketAddr,
    pairing: &mut RpPairingFile,
    report: &(dyn Fn(Event) + Send + Sync),
) -> Result<(AdapterHandle, RsdHandshake), Failure> {
    let socket = step("reach", report, TcpStream::connect(address)).await?;
    let mut client = RemotePairingClient::new(RpPairingSocket::new(socket), HOST);
    // Only verify. `connect` would silently start a new pairing instead.
    step("pairing", report, async {
        client.attempt_pair_verify().await?;
        client.validate_pairing(pairing).await
    })
    .await?;
    step("tunnel", report, async {
        let port = client.create_tcp_listener().await?;
        let socket = TcpStream::connect(SocketAddr::new(address.ip(), port))
            .await
            .map_err(|e| IdeviceError::InternalError(e.to_string()))?;
        let tunnel = connect_tls_psk_tunnel_native(socket, client.encryption_key()).await?;
        let info = &tunnel.info;
        let parse = |s: &str| s.parse().map_err(|_| IdeviceError::InternalError("bad tunnel address".into()));
        let (local, remote) = (parse(&info.client_address)?, parse(&info.server_address)?);
        let (mtu, port) = (info.mtu as usize, info.server_rsd_port);
        let mut adapter = Adapter::new(Box::new(tunnel.into_inner()), local, remote);
        adapter.set_mss(mtu.min(8192) - 60);
        let mut adapter = adapter.to_async_handle();
        let stream = adapter
            .connect(port)
            .await
            .map_err(|e| IdeviceError::InternalError(e.to_string()))?;
        let services = RsdHandshake::new(stream).await?;
        Ok::<_, IdeviceError>((adapter, services))
    })
    .await
}

/// Holds the location in `target` until the sender is dropped, then restores it.
pub async fn run(
    address: SocketAddr,
    pairing: &mut RpPairingFile,
    mut target: watch::Receiver<Target>,
    report: &(dyn Fn(Event) + Send + Sync),
) -> Result<(), Failure> {
    let (mut adapter, mut services) = open_tunnel(address, pairing, report).await?;
    let mut server = step("developer", report, async {
        let mut server = RemoteServerClient::connect_rsd(&mut adapter, &mut services).await?;
        server.read_message(0).await?;
        Ok::<_, IdeviceError>(server)
    })
    .await?;
    let mut location = step("location", report, LocationSimulationClient::new(&mut server)).await?;
    report(Event::Ready);

    let lost = |e: String| Failure { step: "connection", detail: e };
    let mut holding = false;
    loop {
        let wanted = *target.borrow_and_update();
        let sent = timeout(STEP, async {
            match wanted {
                Some((latitude, longitude)) => location.set(latitude, longitude).await,
                None if holding => location.clear().await,
                None => Ok(()),
            }
        })
        .await;
        sent.map_err(|_| lost("timeout".into()))?.map_err(|e| lost(format!("{e:?}")))?;
        match wanted {
            Some((latitude, longitude)) => {
                holding = true;
                report(Event::Applied(latitude, longitude));
            }
            None if holding => {
                holding = false;
                report(Event::Cleared);
            }
            None => {}
        }
        let changed = if holding {
            match timeout(REPEAT, target.changed()).await {
                Ok(changed) => changed,
                Err(_) => continue,
            }
        } else {
            target.changed().await
        };
        if changed.is_err() {
            if holding {
                let _ = timeout(STEP, location.clear()).await;
                report(Event::Cleared);
            }
            return Ok(());
        }
    }
}
