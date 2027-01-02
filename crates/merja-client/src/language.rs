//! Langue de l'app : celle du système, ou celle choisie dans les réglages.
//! Un système ni français ni anglais affiche l'anglais.

use serde::{Deserialize, Serialize};

/// Le choix de l'utilisateur.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Language {
    #[default]
    System,
    Fr,
    En,
}

/// La langue réellement affichée.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Spoken {
    Fr,
    En,
}

impl Language {
    /// `locale` est celle du système, telle qu'il la donne : « fr-FR », « fr_CA.UTF-8 », « en ».
    pub fn spoken(self, locale: &str) -> Spoken {
        match self {
            Self::Fr => Spoken::Fr,
            Self::En => Spoken::En,
            Self::System => {
                let tongue = locale.split(['-', '_', '.']).next().unwrap_or_default();
                if tongue.eq_ignore_ascii_case("fr") { Spoken::Fr } else { Spoken::En }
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
        // « fro » (ancien français) ou « fry » (frison) ne sont pas du français.
        for locale in ["en-GB", "de-DE", "fry-NL", "C", ""] {
            assert_eq!(Language::System.spoken(locale), Spoken::En, "{locale}");
        }
        assert_eq!(Language::En.spoken("fr-FR"), Spoken::En);
        assert_eq!(Language::Fr.spoken("en-US"), Spoken::Fr);
    }
}
