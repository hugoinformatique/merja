#!/bin/bash
# Essaie l'app compilée dans un simulateur, captures comprises. Après : bash apps/ios/scripts/build.sh simulateur
# Usage : try.sh [light|dark] [test à lancer…]
#         try.sh montre   captures de l'app de la montre, après : build.sh montre
set -euo pipefail
cd "$(dirname "$0")/.."
look="${1:-light}"
shift || true
mkdir -p build/logs "build/captures/$look"

# La montre n'a pas de parcours : chaque écran se demande à l'ouverture, avec des données inventées.
if [ "$look" = montre ]; then
  app=build/derived/Build/Products/Debug-watchsimulator/MerjaWatch.app
  bundle="$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Info.plist")"
  # La plus petite et la plus grande montre du Mac : ce qui tient sur la première tient partout.
  sizes="$(xcrun simctl list devices available | sed -nE 's/^ +Apple Watch.*\(([0-9]+)mm\) \(([0-9A-F-]{36})\).*/\1 \2/p' | sort -n)"
  [ -n "$sizes" ] || { echo "Aucune montre simulée" >&2; xcrun simctl list devices available >&2; exit 1; }
  for size in "$(head -1 <<< "$sizes")" "$(tail -1 <<< "$sizes")"; do
    read -r mm device <<< "$size"
    xcrun simctl bootstatus "$device" -b > /dev/null
    xcrun simctl install "$device" "$app"
    # Tout en français, et deux écrans dans chacune des autres langues.
    for shown in accueil autres session question demande envoi attente injoignable accueil-en question-en accueil-ar question-ar; do
      screen=${shown%-??} tongue=fr region=fr_FR
      case "$shown" in *-en) tongue=en region=en_GB ;; *-ar) tongue=ar region=ar_EG ;; esac
      xcrun simctl terminate "$device" "$bundle" > /dev/null 2>&1 || true
      xcrun simctl launch "$device" "$bundle" -merjaDemo "$screen" -AppleLanguages "($tongue)" -AppleLocale "$region" > /dev/null
      # Le premier lancement d'une montre simulée neuve est lent.
      sleep "$([ "$shown" = accueil ] && echo 20 || echo 6)"
      xcrun simctl io "$device" screenshot "build/captures/$look/${mm}mm-$shown.png" > /dev/null
    done
    xcrun simctl spawn "$device" log show --last 4m --style compact --predicate 'process == "MerjaWatch"' 2>/dev/null \
      | grep -iE " (E|F) |crash|fault" | tail -50 > "build/logs/montre-$mm.log" || true
    xcrun simctl shutdown "$device"
  done
  ls "build/captures/$look"
  exit
fi
device="$(xcrun simctl list devices available | grep -E "^ +iPhone 17 Pro \(" | tail -1 | grep -oE "[0-9A-F-]{36}")"
xcrun simctl bootstatus "$device" -b > /dev/null
xcrun simctl ui "$device" appearance "$look"
# Le clavier d'un simulateur neuf s'ouvre sur une présentation qui masque les touches.
xcrun simctl spawn "$device" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool YES || true
xcrun simctl status_bar "$device" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
# Une adresse comme celles de Tailscale : c'est elle que les règles réseau d'iOS doivent accepter.
sudo ifconfig lo0 alias 100.101.102.103 || true
rm -f build/link /tmp/merja-fil-principal.log
node scripts/fake-agent.mjs 100.101.102.103 7410 build/link > "build/logs/faux-agent-$look.log" 2>&1 &
# Un essai qui échoue sur un Mac débordé se reconnaît ici : charge du Mac et programmes qui l'occupent.
while true; do
  echo "== $(date -u +%H:%M:%S) $(sysctl -n vm.loadavg)"
  top -l 2 -n 8 -o cpu -s 1 -stats command,cpu,mem 2>/dev/null | tail -8
  sleep 15
done > "build/logs/charge-$look.log" &
trap 'kill $(jobs -p) 2>/dev/null || true; [ ! -f build/sshd/pid ] || sudo kill "$(cat build/sshd/pid)" 2>/dev/null || true' EXIT
# Un vrai sshd pour essayer le SSH de l'app (test94), sur la même adresse que le faux agent. Sur les Mac de
# GitHub seulement : ailleurs, personne n'ouvre un serveur SSH sans l'avoir demandé.
rm -rf build/sshd
if [ -n "${CI:-}" ]; then
  keys="$PWD/build/sshd"
  mkdir -p "$keys"
  ssh-keygen -q -t ed25519 -N '' -f "$keys/host"
  # Sans pénalités : l'app se présente plusieurs fois de suite, et le parcours se rejoue.
  printf '%s\n' "Port 2222" "ListenAddress 100.101.102.103" "HostKey $keys/host" "PidFile $keys/pid" "UsePAM no" \
    "PasswordAuthentication yes" "KbdInteractiveAuthentication no" "AuthorizedKeysFile $keys/personne" "PerSourcePenalties no" > "$keys/config"
  sudo /usr/sbin/sshd -D -e -f "$keys/config" > "build/logs/sshd-$look.log" 2>&1 &
  for _ in $(seq 100); do nc -z 100.101.102.103 2222 2>/dev/null && break; sleep 0.1; done
  nc -z 100.101.102.103 2222 || { echo "sshd n'a pas démarré"; cat "build/logs/sshd-$look.log"; exit 1; }
  export TEST_RUNNER_MERJA_SSH=1
fi
# Sur un Mac débordé, Node peut mettre plus de cinq secondes à démarrer.
for _ in $(seq 300); do [ -s build/link ] && break; sleep 0.1; done
[ -s build/link ] || { echo "le faux agent n'a pas démarré"; cat "build/logs/faux-agent-$look.log"; exit 1; }
[ -z "${CI:-}" ] || export TEST_RUNNER_MERJA_PATIENCE=4
export TEST_RUNNER_MERJA_LINK
TEST_RUNNER_MERJA_LINK="$(cat build/link)"
essayer() { # résultat, puis les noms
  local result="$1" only=()
  shift
  for name in "$@"; do only+=("-only-testing:MerjaUITests/MerjaUITests/$name"); done
  rm -rf "$result"
  xcodebuild test-without-building -xctestrun "$(ls build/derived/Build/Products/*.xctestrun | head -1)" -destination "id=$device" \
    -resultBundlePath "$result" ${only[@]+"${only[@]}"} >> "build/logs/essai-$look.log" 2>&1
}
status=0
: > "build/logs/essai-$look.log"
essayer "build/$look.xcresult" "$@" || status=$?
# Le simulateur lui-même en panne : l'essai n'a rien vérifié, il repasse une fois, et c'est dit. Un parcours qui
# échoue sur ce que montre l'app ne repasse jamais.
if [ "$status" -ne 0 ]; then
  panne='Failed to (get launch progress|terminate|launch|get background assertion|initialize for UI testing)|Timed out while (requesting screenshot|enabling automation mode)'
  failed="$(sed -nE "s/^Test Case .*MerjaUITests (test[A-Za-z0-9]+)\]' failed.*/\1/p" "build/logs/essai-$look.log" | sort -u || true)"
  broken="$(grep -E "error: -\[" "build/logs/essai-$look.log" | grep -E "$panne" | sed -nE "s/.*MerjaUITests (test[A-Za-z0-9]+)\] : .*/\1/p" | sort -u || true)"
  if [ -n "$failed" ] && [ "$failed" = "$broken" ]; then
    echo "REJOUÉ, simulateur en panne : $(tr '\n' ' ' <<< "$broken")" | tee -a "build/logs/essai-$look.log"
    status=0
    # shellcheck disable=SC2086
    essayer "build/$look-rejoue.xcresult" $broken || status=$?
  fi
fi
grep -E "^Test Case .*(passed|failed|skipped)|error: |^(LENT|APPUI PERDU|REJOUÉ)" "build/logs/essai-$look.log" | cut -c1-400 | sort -u | head -40 || true
cp /tmp/merja-fil-principal.log "build/logs/blocages-$look.log" 2>/dev/null || true
xcrun xcresulttool export attachments --path "build/$look.xcresult" --output-path "build/captures/$look" > /dev/null || true
xcrun simctl spawn "$device" log show --last 8m --style compact --predicate 'process IN {"Merja", "MerjaIsland", "MerjaNotice"}' 2>/dev/null \
  | grep -iE " (E|F) |error|denied|ATS|Transport Security|crash" | grep -v "CoreHaptics\|hapticpatternlibrary" | tail -200 > "build/logs/app-$look.log" || true
# Un bouton de l'île ou d'un widget que iOS refuse d'exécuter ne laisse rien dans l'app : seuls ses journaux le disent.
xcrun simctl spawn "$device" log show --last 30m --style compact --predicate 'process IN {"chronod", "linkd"} AND (eventMessage CONTAINS "Failed to execute LNAction" OR eventMessage CONTAINS "is missing")' 2>/dev/null \
  | cut -c1-500 | tail -50 > "build/logs/boutons-$look.log" || true
exit "$status"
