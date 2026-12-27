#!/bin/bash
# Tests of the 16-color boot logo (LogoGris.swift): no screen, no Corsair file, every drawing of the gallery.
# Usage: src/EdgeBar/Tests/LogoGris/run.sh
set -e
ici="$(cd "$(dirname "$0")" && pwd)"
src="$ici/../.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc -O "$src/BootLogo.swift" "$src/LogoGris.swift" "$src/LogoDessins.swift" "$ici/main.swift" -o "$tmp/tests"
"$tmp/tests" "$src/../Resources/logo_smiley_672x342.png"
