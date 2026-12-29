#!/bin/sh
# Tests du cœur Swift, sous Linux et sans Xcode. Ce qui demande un système Apple (épinglage,
# descellement, activités) est vérifié par le simulateur : voir .github/workflows/ios.yml.
# Un volume garde la compilation précédente et les dépendances téléchargées (le premier passage a
# besoin du réseau) ; le dépôt n'est lu qu'en lecture seule.
set -eu
here="$(cd "$(dirname "$0")/.." && pwd)"
cpus="$(nproc)"
[ "$cpus" -gt 2 ] && cpus=2
exec docker run --rm --cpus "$cpus" --memory 4g -v "$here:/ios:ro" -v merja-kit-build:/build -e MERJA_DEMO=/ios/Demo \
  -v "$here/../../releases:/releases:ro" -e MERJA_NOTES=/releases/notes.json \
  swift:6.3-noble sh -c 'mkdir -p /build/kit && rm -rf /build/kit/Sources /build/kit/Tests && cp -rp /ios/MerjaKit/Package.swift /ios/MerjaKit/Sources /ios/MerjaKit/Tests /build/kit/ && cd /build/kit && nice -n 10 swift test -j 2 "$@"' sh "$@"
