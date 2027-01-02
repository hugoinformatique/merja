//! Langue de l'app : celle du système, ou celle choisie dans les réglages.
//! Un système qui parle une autre langue que celles de Merja affiche l'anglais.

use std::sync::{Arc, Mutex, PoisonError};

use serde::{Deserialize, Serialize};

/// Le choix de l'utilisateur.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Language {
    #[default]
    System,
    Fr,
    En,
    Ar,
}

/// La langue réellement affichée.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Spoken {
    Fr,
    En,
    Ar,
}

impl Spoken {
    /// Tel qu'il s'écrit dans `Accept-Language`.
    pub const fn code(self) -> &'static str {
        match self {
            Self::Fr => "fr",
            Self::En => "en",
            Self::Ar => "ar",
        }
    }
}

/// La langue affichée, partagée avec ce qui parle au serveur : un changement y vaut aussitôt.
#[derive(Debug, Clone)]
pub struct Tongue(Arc<Mutex<Spoken>>);

impl Tongue {
    pub fn new(spoken: Spoken) -> Self {
        Self(Arc::new(Mutex::new(spoken)))
    }

    pub fn get(&self) -> Spoken {
        *self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Vrai si la langue a changé.
    pub fn set(&self, spoken: Spoken) -> bool {
        let mut held = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        std::mem::replace(&mut *held, spoken) != spoken
    }
}

impl Language {
    /// `locale` est celle du système, telle qu'il la donne : « fr-FR », « fr_CA.UTF-8 », « en ».
    pub fn spoken(self, locale: &str) -> Spoken {
        match self {
            Self::Fr => Spoken::Fr,
            Self::En => Spoken::En,
            Self::Ar => Spoken::Ar,
            Self::System => {
                let tongue = locale.split(['-', '_', '.']).next().unwrap_or_default();
                match tongue.to_ascii_lowercase().as_str() {
                    "fr" => Spoken::Fr,
                    "ar" => Spoken::Ar,
                    _ => Spoken::En,
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn follows_the_system_until_a_language_is_chosen() {
        for locale in ["fr", "fr-FR", "fr_CA.UTF-8", "FR-be"] {
            assert_eq!(Language::System.spoken(locale), Spoken::Fr, "{locale}");
        }
        for locale in ["ar", "ar-EG", "ar_MA.UTF-8"] {
            assert_eq!(Language::System.spoken(locale), Spoken::Ar, "{locale}");
        }
        // « fro » (ancien français) ou « fry » (frison) ne sont pas du français.
        for locale in ["en-GB", "de-DE", "fry-NL", "arn-CL", "C", ""] {
            assert_eq!(Language::System.spoken(locale), Spoken::En, "{locale}");
        }
        assert_eq!(Language::En.spoken("fr-FR"), Spoken::En);
        assert_eq!(Language::Fr.spoken("en-US"), Spoken::Fr);
    }
}
