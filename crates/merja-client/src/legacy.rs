//! Ce que l'app Mac a rangé quand elle s'appelait Relay. macOS sépare les données de deux apps
//! d'identifiants différents : la première ouverture de Merja les reprend.

use std::path::Path;
use std::sync::Arc;

use crate::failure::Outcome;
use crate::secrets::Secrets;

/// Identifiant de l'app jusqu'à la 0.5.0 : son dossier de données et son service du Trousseau.
pub const IDENTIFIER: &str = "fr.hugoinformatique.relay";

/// Copie les réglages de l'ancienne app dans `data`, une seule fois. Copiés, pas déplacés : si elle
/// est encore installée, elle continue de fonctionner.
pub fn adopt(data: &Path) -> std::io::Result<()> {
    let old = data.with_file_name(IDENTIFIER);
    if data.join("servers.json").exists() || !old.join("servers.json").is_file() {
        return Ok(());
    }
    std::fs::create_dir_all(data)?;
    // Les serveurs en dernier : leur présence dit que tout est repris.
    let mut files: Vec<_> = std::fs::read_dir(old)?.collect::<Result<_, _>>()?;
    files.sort_by_key(|file| file.file_name() == "servers.json");
    for file in files {
        let target = data.join(file.file_name());
        if file.file_type()?.is_file() && !target.exists() {
            std::fs::copy(file.path(), target)?;
        }
    }
    Ok(())
}

/// Le Trousseau de Merja, qui reprend un par un les secrets de l'ancien service.
pub struct Inherited {
    pub current: Arc<dyn Secrets>,
    pub former: Arc<dyn Secrets>,
}

impl Secrets for Inherited {
    fn get(&self, name: &str) -> Outcome<Option<String>> {
        if let Some(value) = self.current.get(name)? {
            return Ok(Some(value));
        }
        let value = self.former.get(name)?;
        if let Some(value) = &value {
            self.current.set(name, value)?;
        }
        Ok(value)
    }

    fn set(&self, name: &str, value: &str) -> Outcome<()> {
        self.current.set(name, value)
    }

    /// Des deux côtés, sinon un serveur oublié reviendrait.
    fn delete(&self, name: &str) -> Outcome<()> {
        self.current.delete(name)?;
        self.former.delete(name)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::secrets::Volatile;

    #[test]
    fn settings_of_the_former_app_are_copied_once() {
        let home = tempfile::tempdir().unwrap();
        let (old, new) = (home.path().join(IDENTIFIER), home.path().join("fr.exemple.merja"));
        adopt(&new).unwrap();
        assert!(!new.exists());

        std::fs::create_dir_all(old.join("dossier")).unwrap();
        std::fs::write(old.join("servers.json"), "anciens").unwrap();
        std::fs::write(old.join("appearance.json"), "sombre").unwrap();
        adopt(&new).unwrap();
        let read = |name: &str| std::fs::read_to_string(new.join(name)).unwrap();
        assert_eq!((&*read("servers.json"), &*read("appearance.json")), ("anciens", "sombre"));
        assert!(old.join("servers.json").exists());

        std::fs::write(new.join("servers.json"), "nouveaux").unwrap();
        adopt(&new).unwrap();
        assert_eq!(read("servers.json"), "nouveaux");
    }

    #[test]
    fn secrets_of_the_former_app_are_taken_over_and_forgotten() {
        let (current, former) = (Arc::new(Volatile::default()), Arc::new(Volatile::default()));
        former.set("serveur", "jeton").unwrap();
        let secrets = Inherited { current: current.clone(), former: former.clone() };
        assert_eq!(secrets.get("autre").unwrap(), None);
        assert_eq!(secrets.get("serveur").unwrap().as_deref(), Some("jeton"));
        assert_eq!(current.get("serveur").unwrap().as_deref(), Some("jeton"));
        secrets.set("serveur", "nouveau").unwrap();
        assert_eq!(secrets.get("serveur").unwrap().as_deref(), Some("nouveau"));
        secrets.delete("serveur").unwrap();
        assert_eq!(secrets.get("serveur").unwrap(), None);
    }
}
