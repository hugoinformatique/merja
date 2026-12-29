#!/usr/bin/env bash
# Prépare, dans un Ubuntu jetable de WSL, le serveur que les parcours de `apps/desktop/windows` configurent
# depuis l'app Windows. En root, sur une machine de GitHub seulement. Mot de passe des comptes : ESSAI_MDP.
set -euo pipefail
if [ "${GITHUB_ACTIONS:-}" != true ] || [ -z "${WSL_DISTRO_NAME:-}" ]; then
    echo "Réservé à un WSL jetable de GitHub." >&2
    exit 1
fi
here="$(cd "$(dirname "$0")/.." && pwd)"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq openssh-server nodejs git tmux curl file putty-tools >/dev/null
printf 'Port 2222\nPasswordAuthentication yes\n' >/etc/ssh/sshd_config.d/00-essai.conf
systemctl daemon-reload
systemctl restart ssh.socket
# `essai` se configure par mot de passe, les deux autres n'ont que la clé d'un agent SSH de Windows.
uid=2000
for name in essai openssh pageant; do
    uid=$((uid + 1))
    useradd --create-home --home-dir "/home/demo-home-$name" --shell /bin/bash --uid "$uid" "$name"
    echo "$name:$ESSAI_MDP" | chpasswd
done
su - essai -c "sh '$here/crates/merja-client/dev/demo.sh'"
ss -ltn | grep -q ':2222 ' && echo "serveur prêt, node $(node --version), systemd $(systemctl is-system-running || true)"
