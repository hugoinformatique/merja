//! Passage de Relay, nom du projet jusqu'à la 0.5.0, à Merja.
//!
//! Les dossiers prennent le nouveau nom et l'ancien chemin devient un lien vers eux : les terminaux
//! ouverts avant la mise à jour, les lanceurs déjà écrits et un retour à la version précédente
//! passent encore par lui.

use std::io;
use std::os::unix::fs::symlink;
use std::path::{Path, PathBuf};

use crate::paths::Paths;
use crate::update::activate;

pub const BINARY: &str = "relay-agent";
pub const AGENT_UNIT: &str = "relay-agent.service";
pub const TMUX_UNIT: &str = "relay-tmux.service";
pub const CRON_MARK: &str = "# relay-agent";
pub const KEY_COMMENT: &str = "relay-app:";
pub const SESSION_VARIABLE: &str = "RELAY_SESSION";
/// Références des points de retour créés sous l'ancien nom.
pub const REFS: &str = "refs/relay/points";
/// Marque des branches créées sous l'ancien nom.
pub const BRANCH_MARK: &str = "relaycopy";

/// Dossiers de l'agent, retirés avec lui.
const FOLDERS: [(&str, &str); 3] = [
    (".config/relay", ".config/merja"),
    (".local/state/relay", ".local/state/merja"),
    (".local/share/relay", ".local/share/merja"),
];
/// Outils installés pour l'utilisateur. Ils restent après une désinstallation, donc leur lien aussi.
const TOOLS: (&str, &str) = (".local/share/relay-tools", ".local/share/merja-tools");

fn link(paths: &Paths) -> PathBuf {
    paths.home.join(".local/bin").join(BINARY)
}

/// L'agent a-t-il été installé ici sous l'ancien nom ?
#[must_use]
pub fn installed(paths: &Paths) -> bool {
    link(paths).is_symlink()
}

/// À appeler avant toute lecture ou écriture de l'agent. Sans effet si tout est déjà fait.
pub fn migrate(paths: &Paths) -> io::Result<()> {
    rename(&paths.home, TOOLS)?;
    if !installed(paths) {
        return Ok(());
    }
    for folder in FOLDERS {
        rename(&paths.home, folder)?;
    }
    let link = link(paths);
    if std::fs::read_link(&link)? == Path::new("merja-agent") {
        return Ok(());
    }
    // Le lien désigne la version active, rangée par l'ancien agent sous l'ancien nom.
    if let Some(folder) = std::fs::canonicalize(&link)?.parent() {
        alias(folder)?;
        activate(paths, folder)?;
    }
    let temporary = link.with_file_name(".relay-agent.new");
    let _ = std::fs::remove_file(&temporary);
    symlink("merja-agent", &temporary)?;
    std::fs::rename(temporary, link)
}

/// Donne les deux noms au binaire d'une version : l'ancien agent ne connaît que le sien.
pub fn alias(folder: &Path) -> io::Result<()> {
    for (name, other) in [("merja-agent", BINARY), (BINARY, "merja-agent")] {
        if !folder.join(name).exists() && folder.join(other).exists() {
            symlink(other, folder.join(name))?;
        }
    }
    Ok(())
}

fn rename(home: &Path, (old, new): (&str, &str)) -> io::Result<()> {
    let (old, new) = (home.join(old), home.join(new));
    if old.is_symlink() || !old.is_dir() {
        return Ok(());
    }
    merge(&old, &new)?;
    // Relatif : le home peut changer de place.
    symlink(new.file_name().unwrap_or_default(), &old)
}

/// Le nouveau dossier existe parfois déjà, avec le binaire que l'app vient d'y déposer. Ce qu'il
/// contient est plus récent : il garde ses fichiers et reçoit ceux qui lui manquent.
fn merge(old: &Path, new: &Path) -> io::Result<()> {
    if !new.exists() {
        return std::fs::rename(old, new);
    }
    for entry in std::fs::read_dir(old)? {
        let entry = entry?;
        let target = new.join(entry.file_name());
        if entry.file_type()?.is_dir() && target.is_dir() {
            merge(&entry.path(), &target)?;
        } else if target.symlink_metadata().is_err() {
            std::fs::rename(entry.path(), target)?;
        }
    }
    std::fs::remove_dir_all(old)
}

/// Retire les liens laissés aux anciens emplacements. Rend ceux qui ont été retirés.
pub fn remove_links(paths: &Paths) -> Vec<PathBuf> {
    let folders = FOLDERS.iter().map(|(old, _)| paths.home.join(old));
    let links = folders.chain([link(paths)]).filter(|path| path.is_symlink());
    links.filter(|path| std::fs::remove_file(path).is_ok()).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::update::{active, store};
    use crate::util::{sha256_hex, write_atomic};

    /// Un home tel que la 0.5.0 le laisse.
    fn before() -> (tempfile::TempDir, Paths) {
        let dir = tempfile::tempdir().unwrap();
        let paths = Paths::at(dir.path().canonicalize().unwrap());
        let write = |path: &str, text: &str| {
            write_atomic(&paths.home.join(path), text.as_bytes()).unwrap();
        };
        write(".config/relay/devices.json", "appareils");
        write(".local/state/relay/usage/a.json", "ancien");
        write(".local/state/relay/usage/b.json", "seul");
        write(".local/share/relay-tools/npm/demo/bin/demo", "outil");
        write(".local/share/relay/versions/abc/relay-agent", "0.5.0");
        std::fs::create_dir_all(paths.home.join(".local/bin")).unwrap();
        let version = paths.home.join(".local/share/relay/versions/abc/relay-agent");
        symlink(version, link(&paths)).unwrap();
        (dir, paths)
    }

    #[test]
    fn an_older_installation_is_found_under_both_names() {
        let (_dir, paths) = before();
        for _ in 0..2 {
            migrate(&paths).unwrap();
            let read = |path: &str| std::fs::read_to_string(paths.home.join(path)).unwrap();
            for name in ["relay", "merja"] {
                assert_eq!(read(&format!(".config/{name}/devices.json")), "appareils");
                assert_eq!(read(&format!(".local/share/{name}-tools/npm/demo/bin/demo")), "outil");
                assert_eq!(read(&format!(".local/bin/{name}-agent")), "0.5.0");
            }
            assert!(!paths.config().is_symlink());
            assert_eq!(active(&paths).unwrap(), paths.versions().join("abc"));
        }

        // Une version rangée ensuite sert sous les deux noms, et l'ancien lien la suit.
        let folder = store(&paths, b"suivante", &sha256_hex(b"suivante")).unwrap();
        activate(&paths, &folder).unwrap();
        assert_eq!(std::fs::read(link(&paths)).unwrap(), b"suivante");
        assert_eq!(std::fs::read(folder.join(BINARY)).unwrap(), b"suivante");

        assert_eq!(remove_links(&paths).len(), 4);
        assert!(!installed(&paths) && paths.config().is_dir());
        assert!(paths.home.join(".local/share/relay-tools").is_symlink());
    }

    #[test]
    fn what_the_new_name_already_wrote_is_kept() {
        let (_dir, paths) = before();
        write_atomic(&paths.state().join("usage/a.json"), b"nouveau").unwrap();
        migrate(&paths).unwrap();
        let read = |name: &str| std::fs::read(paths.state().join("usage").join(name)).unwrap();
        assert_eq!((read("a.json"), read("b.json")), (b"nouveau".to_vec(), b"seul".to_vec()));
    }

    /// Un retour à la 0.5.0, fait par son propre superviseur, puis un nouvel essai.
    #[test]
    fn a_rollback_then_another_update_are_followed() {
        let (_dir, paths) = before();
        migrate(&paths).unwrap();
        let link = link(&paths);
        std::fs::remove_file(&link).unwrap();
        symlink(paths.home.join(".local/share/relay/versions/abc/relay-agent"), &link).unwrap();
        migrate(&paths).unwrap();
        assert_eq!(std::fs::read_link(&link).unwrap(), Path::new("merja-agent"));
        assert_eq!(std::fs::read(paths.binary()).unwrap(), b"0.5.0");
    }

    #[test]
    fn folders_of_another_program_are_left_alone() {
        let dir = tempfile::tempdir().unwrap();
        let paths = Paths::at(dir.path());
        write_atomic(&paths.home.join(".config/relay/autre.toml"), b"x").unwrap();
        migrate(&paths).unwrap();
        assert!(paths.home.join(".config/relay/autre.toml").exists() && !paths.config().exists());
    }
}
