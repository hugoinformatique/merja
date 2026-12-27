//! Reprise d'un agent installé avant que le projet ne s'appelle Merja.
//!
//! L'ancien nom n'est écrit nulle part ici : il se lit dans l'installation, dont la forme n'a pas
//! changé. Les dossiers prennent le nouveau nom et l'ancien chemin devient un lien vers eux : les
//! terminaux ouverts avant la mise à jour, les lanceurs déjà écrits et un retour à la version
//! précédente passent encore par lui.

use std::io;
use std::os::unix::fs::symlink;
use std::path::{Path, PathBuf};

use crate::paths::Paths;
use crate::update::activate;

const BINARY: &str = "merja-agent";

/// Dossiers de l'agent, retirés avec lui.
const FOLDERS: [&str; 3] = [".config", ".local/state", ".local/share"];

/// Nom que portait l'agent installé ici. Tout ce qu'il a créé en découle.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Former(pub String);

impl Former {
    #[must_use]
    pub fn binary(&self) -> String {
        format!("{}-agent", self.0)
    }

    #[must_use]
    pub fn agent_unit(&self) -> String {
        format!("{}-agent.service", self.0)
    }

    #[must_use]
    pub fn tmux_unit(&self) -> String {
        format!("{}-tmux.service", self.0)
    }

    #[must_use]
    pub fn cron_mark(&self) -> String {
        format!("# {}-agent", self.0)
    }

    #[must_use]
    pub fn key_comment(&self) -> String {
        format!("{}-app:", self.0)
    }

    /// Variable posée dans les terminaux ouverts avant la mise à jour.
    #[must_use]
    pub fn session_variable(&self) -> String {
        format!("{}_SESSION", self.0.to_uppercase())
    }

    /// Références des points de retour déjà pris.
    #[must_use]
    pub fn refs(&self) -> String {
        format!("refs/{}/points", self.0)
    }

    /// Marque des branches déjà créées.
    #[must_use]
    pub fn branch_mark(&self) -> String {
        format!("{}copy", self.0)
    }

    fn link(&self, paths: &Paths) -> PathBuf {
        paths.home.join(".local/bin").join(self.binary())
    }

    /// `<nom>-agent` désigne `share/<nom>/versions/<version>/<nom>-agent`, ou l'agent d'aujourd'hui une
    /// fois repris, et `<nom>` a une liste d'appareils : un autre programme n'a pas cette forme.
    fn installed(&self, paths: &Paths) -> bool {
        let Ok(target) = std::fs::read_link(self.link(paths)) else { return false };
        let versions = paths.home.join(".local/share").join(&self.0).join("versions");
        let version = target.strip_prefix(versions).ok().and_then(Path::parent);
        let stored = target.ends_with(self.binary())
            && version.is_some_and(|version| version.components().count() == 1);
        // Une reprise interrompue a pu déplacer la liste sans laisser le lien.
        let devices = [&*self.0, "merja"]
            .iter()
            .any(|name| paths.home.join(".config").join(name).join("devices.json").is_file());
        devices && (stored || target == Path::new(BINARY))
    }
}

/// L'agent a-t-il été installé ici sous un autre nom ?
#[must_use]
pub fn former(paths: &Paths) -> Option<Former> {
    let entries = std::fs::read_dir(paths.home.join(".local/bin")).ok()?;
    entries
        .filter_map(|entry| entry.ok()?.file_name().into_string().ok())
        .filter_map(|file| file.strip_suffix("-agent").map(|name| Former(name.to_owned())))
        .find(|former| former.0 != "merja" && former.installed(paths))
}

/// À appeler avant toute lecture ou écriture de l'agent. Sans effet si tout est déjà fait.
pub fn migrate(paths: &Paths) -> io::Result<()> {
    let Some(former) = former(paths) else { return Ok(()) };
    // Les outils installés pour l'utilisateur restent après une désinstallation, donc leur lien aussi.
    let tools = (format!("{}-tools", former.0), "merja-tools");
    rename(&paths.home.join(".local/share"), (&tools.0, tools.1))?;
    for folder in FOLDERS {
        rename(&paths.home.join(folder), (&former.0, "merja"))?;
    }
    let link = former.link(paths);
    if std::fs::read_link(&link)? == Path::new(BINARY) {
        return Ok(());
    }
    // Le lien désigne la version active, rangée par l'ancien agent sous l'ancien nom.
    if let Some(folder) = std::fs::canonicalize(&link)?.parent() {
        alias(folder, &former)?;
        activate(paths, folder)?;
    }
    let temporary = link.with_file_name(format!(".{}.new", former.binary()));
    let _ = std::fs::remove_file(&temporary);
    symlink(BINARY, &temporary)?;
    std::fs::rename(temporary, link)
}

/// Donne les deux noms au binaire d'une version : l'ancien agent ne connaît que le sien.
pub fn alias(folder: &Path, former: &Former) -> io::Result<()> {
    let old = former.binary();
    for (name, other) in [(BINARY, &*old), (&*old, BINARY)] {
        if !folder.join(name).exists() && folder.join(other).exists() {
            symlink(other, folder.join(name))?;
        }
    }
    Ok(())
}

fn rename(parent: &Path, (old, new): (&str, &str)) -> io::Result<()> {
    let (from, to) = (parent.join(old), parent.join(new));
    if from.is_symlink() || !from.is_dir() {
        return Ok(());
    }
    merge(&from, &to)?;
    // Relatif : le home peut changer de place.
    symlink(new, &from)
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
pub fn remove_links(paths: &Paths, former: &Former) -> Vec<PathBuf> {
    let folders = FOLDERS.iter().map(|folder| paths.home.join(folder).join(&former.0));
    let links = folders.chain([former.link(paths)]).filter(|path| path.is_symlink());
    links.filter(|path| std::fs::remove_file(path).is_ok()).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::update::{active, store};
    use crate::util::{sha256_hex, write_atomic};

    /// Un home tel que la 0.5.0 le laisse, sous un nom que le code ne connaît pas.
    fn before() -> (tempfile::TempDir, Paths, Former) {
        let dir = tempfile::tempdir().unwrap();
        let paths = Paths::at(dir.path().canonicalize().unwrap());
        let write = |path: &str, text: &str| {
            write_atomic(&paths.home.join(path), text.as_bytes()).unwrap();
        };
        write(".config/ancien/devices.json", "appareils");
        write(".local/state/ancien/usage/a.json", "ancien");
        write(".local/state/ancien/usage/b.json", "seul");
        write(".local/share/ancien-tools/npm/demo/bin/demo", "outil");
        write(".local/share/ancien/versions/abc/ancien-agent", "0.5.0");
        std::fs::create_dir_all(paths.home.join(".local/bin")).unwrap();
        let former = Former("ancien".to_owned());
        let version = paths.home.join(".local/share/ancien/versions/abc/ancien-agent");
        symlink(version, former.link(&paths)).unwrap();
        (dir, paths, former)
    }

    #[test]
    fn an_older_installation_is_found_under_both_names() {
        let (_dir, paths, name) = before();
        for _ in 0..2 {
            assert_eq!(former(&paths).as_ref(), Some(&name));
            migrate(&paths).unwrap();
            let read = |path: &str| std::fs::read_to_string(paths.home.join(path)).unwrap();
            for name in ["ancien", "merja"] {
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
        assert_eq!(std::fs::read(name.link(&paths)).unwrap(), b"suivante");
        assert_eq!(std::fs::read(folder.join(name.binary())).unwrap(), b"suivante");

        assert_eq!(remove_links(&paths, &name).len(), 4);
        assert!(former(&paths).is_none() && paths.config().is_dir());
        assert!(paths.home.join(".local/share/ancien-tools").is_symlink());
    }

    #[test]
    fn what_the_new_name_already_wrote_is_kept() {
        let (_dir, paths, _) = before();
        write_atomic(&paths.state().join("usage/a.json"), b"nouveau").unwrap();
        migrate(&paths).unwrap();
        let read = |name: &str| std::fs::read(paths.state().join("usage").join(name)).unwrap();
        assert_eq!((read("a.json"), read("b.json")), (b"nouveau".to_vec(), b"seul".to_vec()));
    }

    /// Un retour à la 0.5.0, fait par son propre superviseur, puis un nouvel essai.
    #[test]
    fn a_rollback_then_another_update_are_followed() {
        let (_dir, paths, name) = before();
        migrate(&paths).unwrap();
        let link = name.link(&paths);
        std::fs::remove_file(&link).unwrap();
        symlink(paths.home.join(".local/share/ancien/versions/abc/ancien-agent"), &link).unwrap();
        migrate(&paths).unwrap();
        assert_eq!(std::fs::read_link(&link).unwrap(), Path::new(BINARY));
        assert_eq!(std::fs::read(paths.binary()).unwrap(), b"0.5.0");
    }

    /// Une reprise coupée entre le déplacement d'un dossier et son lien reprend où elle en était.
    #[test]
    fn an_interrupted_move_is_finished() {
        let (_dir, paths, name) = before();
        std::fs::rename(paths.home.join(".config/ancien"), paths.config()).unwrap();
        migrate(&paths).unwrap();
        assert_eq!(std::fs::read(name.link(&paths)).unwrap(), b"0.5.0");
        assert!(paths.state().join("usage/b.json").exists());
    }

    #[test]
    fn other_programs_are_left_alone() {
        // Sans liste d'appareils, puis avec un binaire rangé autrement.
        for (target, file) in [
            (".local/share/ancien/versions/abc/ancien-agent", ".config/ancien/autre.toml"),
            (".local/share/ancien-agent/versions/abc/ancien-agent", ".config/ancien/devices.json"),
            (".local/share/ancien/ancien-agent", ".config/ancien/devices.json"),
            ("/usr/bin/ancien-agent", ".config/ancien/devices.json"),
        ] {
            let dir = tempfile::tempdir().unwrap();
            let paths = Paths::at(dir.path());
            write_atomic(&paths.home.join(file), b"x").unwrap();
            std::fs::create_dir_all(paths.home.join(".local/bin")).unwrap();
            symlink(paths.home.join(target), paths.home.join(".local/bin/ancien-agent")).unwrap();
            migrate(&paths).unwrap();
            assert!(former(&paths).is_none(), "{target}");
            assert!(paths.home.join(file).exists() && !paths.config().exists(), "{target}");
        }
    }
}
