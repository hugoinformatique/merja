#!/bin/sh
# Lancé par Xcode Cloud après la compilation : écrit « Quoi tester » pour TestFlight, à partir des notes de
# version. Xcode Cloud lit TestFlight/WhatToTest.<langue>.txt, à côté du projet. Rien ici ne doit faire
# échouer une compilation : sans notes, la version part sans texte.
[ -d "${CI_APP_STORE_SIGNED_APP_PATH:-}" ] || exit 0
cd "$(dirname "$0")/.." || exit 0

write() {
    version="$(sed -n 's/^MARKETING_VERSION = //p' Config/Merja.xcconfig)"
    mkdir -p TestFlight || return 1
    # Python est livré avec les outils d'Apple, Node non.
    python3 - "$version" ../../releases/notes.json TestFlight <<'PY'
import json, sys

version, source, folder = sys.argv[1:]
with open(source, encoding="utf-8") as file:
    release = next((one for one in json.load(file) if one["version"] == version), None)
def write(target, title, items, colon):
    kept = [item for item, source in zip(items, release["items"]) if "iphone" in source["on"]]
    if not kept:
        return
    text = "\n".join([title, ""] + [f"- {item['title']}{colon} {item['body']}" for item in kept])
    with open(target, "w", encoding="utf-8") as file:
        file.write(text[:4000] + "\n")

if release:
    write(f"{folder}/WhatToTest.fr-FR.txt", release["title"], release["items"], " :")
    write(f"{folder}/WhatToTest.en-US.txt", release["en"]["title"], release["en"]["items"], ":")
PY
}
write || echo "Notes de TestFlight non écrites."
exit 0
