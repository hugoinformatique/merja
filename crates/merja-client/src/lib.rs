//! Cœur de l'app Merja, indépendant de l'interface et du système : connexion SSH, installation de
//! l'agent, liaison avec lui et terminaux. La coque Mac et le pont de développement passent tous deux
//! par `core::Core`.

pub mod appearance;
pub mod core;
pub mod facts;
pub mod failure;
pub mod forward;
pub mod glyph;
pub mod install;
pub mod keys;
pub mod language;
pub mod legacy;
pub mod link;
pub mod network;
pub mod offers;
pub mod panel;
pub mod phone;
pub mod preference;
pub mod pulse;
pub mod secrets;
pub mod services;
pub mod sound;
pub mod ssh;
pub mod store;
pub mod terminal;
pub mod tls;
pub mod verify;
pub mod web;
