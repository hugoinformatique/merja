#!/bin/sh
# Essai réel de l'installation par SSH : un vrai sshd et le vrai agent publié sur GitHub, dans un
# conteneur jetable. Rien n'est installé sur la machine qui lance l'essai. Demande le réseau.
set -eu
here="$(cd "$(dirname "$0")/.." && pwd)"
cpus="$(nproc)"
[ "$cpus" -gt 2 ] && cpus=2
exec docker run --rm -i --cpus "$cpus" --memory 4g --cap-add NET_ADMIN -v "$here:/ios:ro" -v merja-kit-build:/build \
  swift:6.3-noble sh -s "$@" <<'INSIDE'
set -eu
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null
apt-get install -qq -y openssh-server curl openssl iproute2 procps >/dev/null 2>&1

# L'adresse Tailscale est posée sur la boucle locale, et un faux `tailscale` la déclare à l'agent.
ip addr add 100.101.102.103/32 dev lo
cat > /usr/local/bin/tailscale <<'FAKE'
#!/bin/sh
case "$1" in
  status) echo '{"BackendState":"Running","TUN":true,"Self":{"TailscaleIPs":["100.101.102.103"]}}' ;;
  ip) echo 100.101.102.103 ;;
esac
FAKE
chmod 755 /usr/local/bin/tailscale

export MERJA_SSH_LIVE="essai-$(od -An -N8 -tx8 /dev/urandom | tr -d ' ')"
for user in alice bob carol dora erin vide; do useradd -m -s /bin/sh "$user"; done
for user in alice bob carol dora erin; do echo "$user:$MERJA_SSH_LIVE" | chpasswd; done
passwd -d vide >/dev/null

mkdir -p /run/sshd
ssh-keygen -A >/dev/null
cat > /etc/ssh/sshd_config <<'CONF'
HostKey /etc/ssh/ssh_host_ed25519_key
HostKey /etc/ssh/ssh_host_rsa_key
PasswordAuthentication yes
KbdInteractiveAuthentication no
UsePAM no
MaxAuthTries 20
MaxStartups 100
LogLevel VERBOSE
Match User bob
  PasswordAuthentication no
Match User vide
  PermitEmptyPasswords yes
CONF
/usr/sbin/sshd -p 22 -E /tmp/sshd.log
/usr/sbin/sshd -p 2222 -o PidFile=/run/sshd-rsa.pid -o HostKey=none -f /dev/null -h /etc/ssh/ssh_host_rsa_key -E /tmp/sshd-rsa.log

mkdir -p /build/kit && rm -rf /build/kit/Sources /build/kit/Tests
cp -rp /ios/MerjaKit/Package.swift /ios/MerjaKit/Sources /ios/MerjaKit/Tests /build/kit/
cd /build/kit
nice -n 10 swift test -j 2 --filter LiveSSHTests "$@"
INSIDE
