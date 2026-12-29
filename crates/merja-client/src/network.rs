//! Tailscale des deux côtés, et essai d'une vraie connexion.

use std::net::{IpAddr, Ipv4Addr, SocketAddr};
use std::path::Path;
use std::time::Duration;

use serde::Serialize;

const LIMIT: Duration = Duration::from_secs(4);

#[derive(Debug, Clone, Serialize)]
pub struct Network {
    /// Tailscale installé sur cette machine.
    pub local_installed: bool,
    /// Tailscale connecté sur cette machine.
    pub local_running: bool,
    pub remote_installed: bool,
    pub remote_running: bool,
    /// Le serveur a répondu à son adresse Tailscale.
    pub reachable: bool,
}

/// Adresse attribuée par Tailscale. Un serveur pourrait en annoncer d'autres, comme celle d'une box.
pub(crate) fn is_tailscale(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(ip) => {
            let [first, second, ..] = ip.octets();
            first == 100 && (64..128).contains(&second) && ip != Ipv4Addr::new(100, 100, 100, 100)
        }
        IpAddr::V6(ip) => ip.segments()[..3] == [0xfd7a, 0x115c, 0xa1e0],
    }
}

/// `utun…` sur Mac, `tailscale0` sur Linux, `Tailscale` sur Windows. D'autres réseaux utilisent la
/// même plage d'adresses.
fn is_tailscale_interface(name: &str) -> bool {
    name.starts_with("utun") || name.to_ascii_lowercase().starts_with("tailscale")
}

fn local_running() -> bool {
    let interfaces = if_addrs::get_if_addrs().unwrap_or_default();
    interfaces
        .iter()
        .any(|interface| is_tailscale(interface.ip()) && is_tailscale_interface(&interface.name))
}

fn local_installed() -> bool {
    let places = [
        "/Applications/Tailscale.app",
        "/usr/local/bin/tailscale",
        "/opt/homebrew/bin/tailscale",
        "/usr/bin/tailscale",
        r"C:\Program Files\Tailscale\tailscale.exe",
    ];
    places.iter().any(|place| Path::new(place).exists())
}

/// Essaie d'ouvrir un port sur chacune des adresses. Rend la première qui répond.
pub async fn reach(ips: &[IpAddr], port: u16) -> Option<SocketAddr> {
    for ip in ips {
        let address = SocketAddr::new(*ip, port);
        let connecting = tokio::net::TcpStream::connect(address);
        if matches!(tokio::time::timeout(LIMIT, connecting).await, Ok(Ok(_))) {
            return Some(address);
        }
    }
    None
}

pub async fn check(remote_installed: bool, remote_ips: &[IpAddr], ssh_port: u16) -> Network {
    let local_running = local_running();
    // Avant l'installation de l'agent, le port SSH est le seul dont on sache qu'il répond.
    let reachable = local_running && reach(remote_ips, ssh_port).await.is_some();
    Network {
        local_installed: local_running || local_installed(),
        local_running,
        remote_installed,
        remote_running: !remote_ips.is_empty(),
        reachable,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_interface_is_recognized_on_every_system() {
        for (name, expected) in [
            ("utun4", true),
            ("tailscale0", true),
            ("Tailscale", true),
            ("Ethernet", false),
            ("vEthernet (WSL)", false),
        ] {
            assert_eq!(is_tailscale_interface(name), expected, "{name}");
        }
    }

    #[test]
    fn only_tailscale_addresses_are_recognized() {
        for (ip, expected) in [
            ("100.64.0.1", true),
            ("100.127.255.254", true),
            ("100.128.0.1", false),
            ("100.63.0.1", false),
            ("192.168.1.2", false),
            ("fd7a:115c:a1e0::1", true),
            ("fd00::1", false),
        ] {
            assert_eq!(is_tailscale(ip.parse().unwrap()), expected, "{ip}");
        }
    }
}
