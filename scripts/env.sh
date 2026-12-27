# À sourcer : place l'outillage Rust dans le dossier du projet, sans rien écrire ailleurs dans le home.
MERJA_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)"
export MERJA_ROOT
export RUSTUP_HOME="$MERJA_ROOT/.toolchain/rustup"
export CARGO_HOME="$MERJA_ROOT/.toolchain/cargo"
export PATH="$CARGO_HOME/bin:$MERJA_ROOT/.toolchain/bin:$PATH"

# Bibliothèques du navigateur de test, extraites sans droits administrateur sur cette machine.
if [ -d "$HOME/.local/playwright-libs/usr/lib/x86_64-linux-gnu" ]; then
  export LD_LIBRARY_PATH="$HOME/.local/playwright-libs/usr/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
fi
