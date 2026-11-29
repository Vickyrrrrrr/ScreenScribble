#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
cp "$repo"/verification/history/AnnotationHistory.{tla,cfg} "$scratch/"
jar="$scratch/tla2tools.jar"
if [[ -n "${TLA2TOOLS:-}" ]]; then
    cp "$TLA2TOOLS" "$jar"
else
    curl -fsSL https://github.com/tlaplus/tlaplus/releases/download/v1.7.4/tla2tools.jar -o "$jar"
fi
printf '%s  %s\n' 936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88 "$jar" | shasum -a 256 -c -
cd "$scratch"
java -XX:+UseParallelGC -cp "$jar" tlc2.TLC -workers 1 -config AnnotationHistory.cfg AnnotationHistory.tla
