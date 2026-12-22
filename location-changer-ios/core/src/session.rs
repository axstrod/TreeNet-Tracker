use std::{
    net::{IpAddr, SocketAddr},
    path::{Path, PathBuf},
    sync::LazyLock,
    time::Duration,
};

use idevice::{
    IdeviceError, ReadWrite, RsdService,
    cryptexd::{self, Cryptex1Assets},
    dvt::{location_simulation::LocationSimulationClient, remote_server::RemoteServerClient},
    mobile_image_mounter::ImageMounter,
    remote_pairing::{
        RemotePairingClient, RpPairingFile, RpPairingSocket, connect_tls_psk_tunnel_native,
    },
    rsd::RsdHandshake,
    tcp::{adapter::Adapter, handle::AdapterHandle},
};
use tokio::{
    net::TcpStream,
    runtime::Runtime,
    sync::{mpsc, oneshot},
    time::timeout,
};

const HOST_NAME: &str = "Location Changer";
const CONNECT_TIMEOUT: Duration = Duration::from_secs(4);
const HANDSHAKE_TIMEOUT: Duration = Duration::from_secs(12);
const MOUNT_TIMEOUT: Duration = Duration::from_secs(120);
const COMMAND_TIMEOUT: Duration = Duration::from_secs(8);

static RUNTIME: LazyLock<Runtime> = LazyLock::new(|| {
    tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
        .expect("the async runtime starts")
});

/// Why something didn't work, in terms the app can turn into instructions.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Failure {
    /// The pairing file can't be read, or the phone no longer accepts it.
    Pairing(String),
    /// Nothing answered at the loopback address.
    Unreachable(String),
    /// Apple's developer image isn't mounted and its files haven't been downloaded yet.
    ImageNeeded,
    /// The image is there but the phone or Apple refused it.
    Image(String),
    /// The connection worked and then broke.
    Lost(String),
}

impl Failure {
    fn lost(e: impl std::fmt::Display) -> Self {
        Self::Lost(e.to_string())
    }
}

pub struct Request {
    pub pairing_file: Vec<u8>,
    pub address: IpAddr,
    /// Ports the phone's pairing service may be on, in the order to try them.
    pub ports: Vec<u16>,
    /// Where the app keeps the developer image files.
    pub image_folder: PathBuf,
    /// iOS 27 and later install the image as a cryptex.
    pub cryptex: bool,
}

enum Command {
    Set(f64, f64),
    Clear,
}

type Reply = oneshot::Sender<Result<(), Failure>>;

/// An open connection. Dropping it ends the simulation.
pub struct Session {
    commands: mpsc::Sender<(Command, Reply)>,
}

/// Reads a pairing file without using it.
pub fn check_pairing(bytes: &[u8]) -> Result<(), Failure> {
    RpPairingFile::from_bytes(bytes)
        .map(|_| ())
        .map_err(|e| Failure::Pairing(e.to_string()))
}

impl Session {
    pub fn open(request: Request) -> Result<Self, Failure> {
        let (commands, inbox) = mpsc::channel(4);
        let (ready, opened) = oneshot::channel();
        // A thread of its own, because idevice's futures can't move between threads.
        std::thread::spawn(move || {
            RUNTIME.block_on(async move {
                match prepare(request).await {
                    Ok((adapter, server)) => serve(adapter, server, inbox, ready).await,
                    Err(e) => {
                        let _ = ready.send(Err(e));
                    }
                }
            })
        });
        opened
            .blocking_recv()
            .map_err(|_| Failure::lost("the connection task stopped"))??;
        Ok(Self { commands })
    }

    pub fn set(&self, latitude: f64, longitude: f64) -> Result<(), Failure> {
        self.send(Command::Set(latitude, longitude))
    }

    pub fn clear(&self) -> Result<(), Failure> {
        self.send(Command::Clear)
    }

    fn send(&self, command: Command) -> Result<(), Failure> {
        let closed = || Failure::lost("the connection is closed");
        let (reply, answer) = oneshot::channel();
        self.commands
            .blocking_send((command, reply))
            .map_err(|_| closed())?;
        answer.blocking_recv().map_err(|_| closed())?
    }
}

type Server = RemoteServerClient<Box<dyn ReadWrite>>;

async fn prepare(request: Request) -> Result<(AdapterHandle, Server), Failure> {
    let mut pairing = RpPairingFile::from_bytes(&request.pairing_file)
        .map_err(|e| Failure::Pairing(e.to_string()))?;
    let (mut adapter, mut handshake) =
        open_tunnel(&mut pairing, request.address, &request.ports).await?;
    ensure_image(
        &mut adapter,
        &mut handshake,
        &request.image_folder,
        request.cryptex,
    )
    .await?;
    let mut server: Server = within(
        HANDSHAKE_TIMEOUT,
        RemoteServerClient::connect_rsd(&mut adapter, &mut handshake),
    )
    .await?;
    // The service introduces itself first, and nothing else is answered until that is read.
    within(HANDSHAKE_TIMEOUT, server.read_message(0)).await?;
    Ok((adapter, server))
}

async fn within<T>(
    limit: Duration,
    work: impl Future<Output = Result<T, IdeviceError>>,
) -> Result<T, Failure> {
    match timeout(limit, work).await {
        Ok(result) => result.map_err(Failure::lost),
        Err(_) => Err(Failure::lost("the phone stopped answering")),
    }
}

/// Answers commands until the app lets go of the session or the connection breaks.
async fn serve(
    adapter: AdapterHandle,
    mut server: Server,
    mut inbox: mpsc::Receiver<(Command, Reply)>,
    ready: oneshot::Sender<Result<(), Failure>>,
) {
    let _adapter = adapter;
    let mut simulation = match within(
        HANDSHAKE_TIMEOUT,
        LocationSimulationClient::new(&mut server),
    )
    .await
    {
        Ok(simulation) => simulation,
        Err(e) => {
            let _ = ready.send(Err(e));
            return;
        }
    };
    if ready.send(Ok(())).is_err() {
        return;
    }
    while let Some((command, reply)) = inbox.recv().await {
        let result = match command {
            Command::Set(latitude, longitude) => {
                within(COMMAND_TIMEOUT, simulation.set(latitude, longitude)).await
            }
            Command::Clear => within(COMMAND_TIMEOUT, simulation.clear()).await,
        };
        let broken = result.is_err();
        let _ = reply.send(result);
        if broken {
            return;
        }
    }
}

async fn open_tunnel(
    pairing: &mut RpPairingFile,
    address: IpAddr,
    ports: &[u16],
) -> Result<(AdapterHandle, RsdHandshake), Failure> {
    let mut failure = Failure::Unreachable("no port to try".into());
    for port in ports {
        match open_tunnel_on(pairing, SocketAddr::new(address, *port)).await {
            Ok(tunnel) => return Ok(tunnel),
            // Another device's port can be in the list, so keep going, but remember the most telling failure.
            Err(e) => {
                if matches!(failure, Failure::Unreachable(_)) {
                    failure = e;
                }
            }
        }
    }
    Err(failure)
}

async fn connect_tcp(address: SocketAddr) -> Result<TcpStream, Failure> {
    match timeout(CONNECT_TIMEOUT, TcpStream::connect(address)).await {
        Ok(Ok(stream)) => Ok(stream),
        Ok(Err(e)) => Err(Failure::Unreachable(format!("{address}: {e}"))),
        Err(_) => Err(Failure::Unreachable(format!("{address}: no answer"))),
    }
}

async fn open_tunnel_on(
    pairing: &mut RpPairingFile,
    address: SocketAddr,
) -> Result<(AdapterHandle, RsdHandshake), Failure> {
    let control = connect_tcp(address).await?;
    let mut client = RemotePairingClient::new(RpPairingSocket::new(control), HOST_NAME);
    within(HANDSHAKE_TIMEOUT, client.attempt_pair_verify()).await?;
    // Only verify. Pairing from here would put a prompt on the phone that this app couldn't explain.
    match timeout(HANDSHAKE_TIMEOUT, client.validate_pairing(pairing)).await {
        Ok(Ok(())) => {}
        Ok(Err(e)) => return Err(Failure::Pairing(e.to_string())),
        Err(_) => return Err(Failure::lost("the phone stopped answering")),
    }

    let port = within(HANDSHAKE_TIMEOUT, client.create_tcp_listener()).await?;
    let stream = connect_tcp(SocketAddr::new(address.ip(), port)).await?;
    let tunnel = within(
        HANDSHAKE_TIMEOUT,
        connect_tls_psk_tunnel_native(stream, client.encryption_key()),
    )
    .await?;

    let info = &tunnel.info;
    let ours: IpAddr = info.client_address.parse().map_err(Failure::lost)?;
    let theirs: IpAddr = info.server_address.parse().map_err(Failure::lost)?;
    let segment = (info.mtu as usize).clamp(1280, 8192) - 60;
    let service_port = info.server_rsd_port;
    let mut adapter = Adapter::new(Box::new(tunnel.into_inner()), ours, theirs);
    adapter.set_mss(segment);
    let mut adapter = adapter.to_async_handle();

    let stream = timeout(HANDSHAKE_TIMEOUT, adapter.connect(service_port))
        .await
        .map_err(|_| Failure::lost("the phone stopped answering"))?
        .map_err(Failure::lost)?;
    let handshake = within(HANDSHAKE_TIMEOUT, RsdHandshake::new(stream)).await?;
    Ok((adapter, handshake))
}

async fn image_mounted(adapter: &mut AdapterHandle, handshake: &mut RsdHandshake) -> bool {
    let check = async {
        // A cryptex install shows up here on iOS 26.4 and later; earlier versions don't have the service.
        if let Ok(Some(_)) = cryptexd::installed_ddi(adapter, handshake).await {
            return true;
        }
        let Ok(mut mounter) = ImageMounter::connect_rsd(adapter, handshake).await else {
            return false;
        };
        matches!(mounter.copy_devices().await, Ok(images) if !images.is_empty())
    };
    timeout(HANDSHAKE_TIMEOUT, check).await.unwrap_or(false)
}

async fn ensure_image(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    folder: &Path,
    cryptex: bool,
) -> Result<(), Failure> {
    if image_mounted(adapter, handshake).await {
        return Ok(());
    }
    let mount = async {
        if cryptex {
            mount_cryptex(adapter, handshake, folder).await
        } else {
            mount_personalized(adapter, handshake, folder).await
        }
    };
    timeout(MOUNT_TIMEOUT, mount)
        .await
        .map_err(|_| Failure::Image("it took too long".into()))?
}

async fn mount_cryptex(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    folder: &Path,
) -> Result<(), Failure> {
    if !folder.join("Image.dmg.root_hash").is_file() {
        return Err(Failure::ImageNeeded);
    }
    let refused = |e: IdeviceError| Failure::Image(e.to_string());
    let assets = Cryptex1Assets::load(folder).await.map_err(refused)?;
    cryptexd::install_ddi(adapter, handshake, &assets)
        .await
        .map_err(refused)?;
    Ok(())
}

async fn mount_personalized(
    adapter: &mut AdapterHandle,
    handshake: &mut RsdHandshake,
    folder: &Path,
) -> Result<(), Failure> {
    let refused = |e: IdeviceError| Failure::Image(e.to_string());
    let read = |name: &str| std::fs::read(folder.join(name)).map_err(|_| Failure::ImageNeeded);
    let image = read("Image.dmg")?;
    let trust_cache = read("Image.dmg.trustcache")?;
    let manifest = read("BuildManifest.plist")?;
    let chip = handshake
        .properties
        .get("UniqueChipID")
        .and_then(|v| v.as_unsigned_integer())
        .ok_or_else(|| Failure::Image("the phone didn't give its chip ID".into()))?;
    let mut mounter = ImageMounter::connect_rsd(adapter, handshake)
        .await
        .map_err(refused)?;
    mounter
        .mount_personalized_rsd(
            adapter,
            handshake,
            image,
            trust_cache,
            &manifest,
            None,
            chip,
        )
        .await
        .map_err(refused)
}
