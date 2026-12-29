//! Secrets dans le Trousseau de session du Mac, ou dans le Gestionnaire d'identification de Windows : un
//! élément par serveur.

use merja_client::failure::{Failure, Outcome};
use merja_client::secrets::Secrets;

pub struct Keychain(pub String);

#[cfg(target_os = "macos")]
impl Secrets for Keychain {
    fn get(&self, name: &str) -> Outcome<Option<String>> {
        use security_framework::passwords::get_generic_password;
        match get_generic_password(&self.0, name) {
            Ok(value) => {
                String::from_utf8(value).map(Some).map_err(|_| Failure::new("secrets_damaged"))
            }
            Err(error) if error.code() == NOT_FOUND => Ok(None),
            Err(error) => Err(failed(error)),
        }
    }

    fn set(&self, name: &str, value: &str) -> Outcome<()> {
        use security_framework::passwords::set_generic_password;
        set_generic_password(&self.0, name, value.as_bytes()).map_err(failed)
    }

    fn delete(&self, name: &str) -> Outcome<()> {
        use security_framework::passwords::delete_generic_password;
        match delete_generic_password(&self.0, name) {
            Err(error) if error.code() != NOT_FOUND => Err(failed(error)),
            _ => Ok(()),
        }
    }
}

/// `errSecItemNotFound`
#[cfg(target_os = "macos")]
const NOT_FOUND: i32 = -25300;

#[cfg(target_os = "macos")]
fn failed(error: security_framework::base::Error) -> Failure {
    Failure::with("secrets_failed", error)
}

#[cfg(windows)]
impl Keychain {
    fn entry(&self, name: &str) -> Outcome<keyring_core::Entry> {
        use keyring_core::api::CredentialStoreApi;
        let store = windows_native_keyring_store::Store::new().map_err(failed)?;
        let target = format!("{}/{name}", self.0);
        // `Local` : sans lui, Windows recopie le secret sur les autres machines d'un domaine.
        let options = [("target", target.as_str()), ("persistence", "Local")].into();
        store.build(&self.0, name, Some(&options)).map_err(failed)
    }
}

#[cfg(windows)]
impl Secrets for Keychain {
    fn get(&self, name: &str) -> Outcome<Option<String>> {
        match self.entry(name)?.get_secret() {
            Ok(value) => {
                String::from_utf8(value).map(Some).map_err(|_| Failure::new("secrets_damaged"))
            }
            Err(keyring_core::Error::NoEntry) => Ok(None),
            Err(error) => Err(failed(error)),
        }
    }

    /// Des octets, pas un « mot de passe » : Windows les compterait double, et n'en garde que 2560.
    fn set(&self, name: &str, value: &str) -> Outcome<()> {
        self.entry(name)?.set_secret(value.as_bytes()).map_err(failed)
    }

    fn delete(&self, name: &str) -> Outcome<()> {
        match self.entry(name)?.delete_credential() {
            Ok(()) | Err(keyring_core::Error::NoEntry) => Ok(()),
            Err(error) => Err(failed(error)),
        }
    }
}

#[cfg(windows)]
fn failed(error: keyring_core::Error) -> Failure {
    use keyring_core::Error;
    match error {
        // Ces deux erreurs transportent le secret lui-même : rien n'en est repris.
        Error::BadEncoding(_) | Error::BadDataFormat(..) => Failure::new("secrets_damaged"),
        error => Failure::with("secrets_failed", error),
    }
}

#[cfg(all(test, windows))]
mod tests {
    use super::*;

    #[test]
    fn a_secret_is_kept_replaced_and_forgotten() {
        let keychain = Keychain(format!("merja-essai-{}", std::process::id()));
        assert_eq!(keychain.get("server:a").unwrap(), None);
        // Le plus long que Windows accepte, accents compris.
        let long = "é".repeat(1280);
        for value in ["court", &long] {
            keychain.set("server:a", value).unwrap();
            assert_eq!(keychain.get("server:a").unwrap().as_deref(), Some(value));
        }
        assert_eq!(keychain.get("server:b").unwrap(), None);
        keychain.delete("server:a").unwrap();
        assert_eq!(keychain.get("server:a").unwrap(), None);
        keychain.delete("server:a").unwrap();
    }
}

#[cfg(not(any(target_os = "macos", windows)))]
compile_error!("la coque de Merja n'existe que pour macOS et Windows");
