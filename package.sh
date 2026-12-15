#!/usr/bin/env bash
#
# Baut das Abgabe-ZIP (eine Datei pro Gruppe) aus den committeten Dateien.
#
#   ./package.sh             -> synlet-dbi4-abgabe.zip im Projektordner
#
# Enthält nur Dateien, die in Git versioniert sind (Skripte, SQL, Doku).
# Nicht enthalten: Rohdaten (~1,1 GB, lädt ./install.sh) und alles, was .gitignore ausschließt (.venv, .idea, .env).
# Bricht ab, wenn es nicht committete Änderungen gibt, damit das ZIP genau dem Stand im Repository entspricht.

set -euo pipefail
cd "$(dirname "$0")"

ZIP="synlet-dbi4-abgabe.zip"

command -v git >/dev/null || { echo "Fehler: git fehlt." >&2; exit 1; }
command -v zip >/dev/null || { echo "Fehler: zip fehlt." >&2; exit 1; }

if [[ -n "$(git status --porcelain)" ]]; then
    echo "Fehler: Es gibt nicht committete Änderungen. Erst committen, dann ./package.sh ausführen:" >&2
    git status --short >&2
    exit 1
fi

rm -f "$ZIP"
git ls-files | zip -q "$ZIP" -@
echo "==> $ZIP ($(git rev-parse --short HEAD)): $(unzip -Z1 "$ZIP" | wc -l | tr -d ' ') Dateien, $(du -h "$ZIP" | cut -f1)"
