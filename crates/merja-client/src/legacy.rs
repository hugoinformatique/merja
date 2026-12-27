//! Ce que l'app Mac a rangé sous un nom précédent. macOS sépare les données de deux apps
//! d'identifiants différents : la première ouverture de Merja les reprend.

use std::path::Path;
use std::sync::Arc;

use crate::failure::Outcome;
use crate::secrets::Secrets;

const SERVERS: &str = "servers.json";

/// Identifiant que portait l'app : son dossier de données et son service du Trousseau. C'est le
/// dossier voisin du même éditeur qui contient une liste de serveurs.
#[must_use]
pub fn former(data: &Path) -> Option<String> {
    let current = data.file_name()?.to_str()?;
    let (editor, _) = current.rsplit_once('.')?;
    let folders = std::fs::read_dir(data.parent()?).ok()?;
    let names = folders.filter_map(|folder| folder.ok()?.file_name().into_string().ok());
    names
        .filter(|name| name != current)
        .filter(|name| name.rsplit_once('.').is_some_and(|(prefix, _)| prefix == editor))
        .find(|name| data.with_file_name(name).join(SERVERS).is_file())
}

/// Copie les réglages de l'ancienne app dans `data`, une seule fois. Copiés, pas déplacés : si elle
/// est encore installée, elle continue de fonctionner.
pub fn adopt(data: &Path, former: &str) -> std::io::Result<()> {
    let old = data.with_file_name(former);
    if data.join(SERVERS).exists() {
        return Ok(());
    }
    std::fs::create_dir_all(data)?;
    // Les serveurs en dernier : leur présence dit que tout est repris.
    let mut files: Vec<_> = std::fs::read_dir(old)?.collect::<Result<_, _>>()?;
    files.sort_by_key(|file| file.file_name() == SERVERS);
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
        let (old, new) =
            (home.path().join("fr.exemple.ancien"), home.path().join("fr.exemple.merja"));
        assert_eq!(former(&new), None);

        std::fs::create_dir_all(old.join("dossier")).unwrap();
        // Une autre app du même éditeur, puis la liste de serveurs d'un autre éditeur.
        std::fs::create_dir_all(home.path().join("fr.exemple.autre")).unwrap();
        std::fs::create_dir_all(home.path().join("com.exemple.app")).unwrap();
        std::fs::write(home.path().join("com.exemple.app/servers.json"), "").unwrap();
        assert_eq!(former(&new), None);

        std::fs::write(old.join("servers.json"), "anciens").unwrap();
        std::fs::write(old.join("appearance.json"), "sombre").unwrap();
        let name = former(&new).unwrap();
        adopt(&new, &name).unwrap();
        let read = |name: &str| std::fs::read_to_string(new.join(name)).unwrap();
        assert_eq!((&*read("servers.json"), &*read("appearance.json")), ("anciens", "sombre"));
        assert!(old.join("servers.json").exists());

        std::fs::write(new.join("servers.json"), "nouveaux").unwrap();
        adopt(&new, &name).unwrap();
        assert_eq!(read("servers.json"), "nouveaux");
        // Les secrets se reprennent un par un : l'ancien service sert encore.
        assert_eq!(former(&new).as_deref(), Some("fr.exemple.ancien"));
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
