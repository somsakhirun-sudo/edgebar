#!/bin/bash
# Tests of the Intel HEX reader and of the boot logo diagnostic: no screen, synthetic data only.
# Usage: src/EdgeBar/Tests/Diagnostic/run.sh [touch firmware .hex file]
set -e
ici="$(cd "$(dirname "$0")" && pwd)"
src="$ici/../.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc -O "$src/IntelHex.swift" "$src/DiagnosticLogo.swift" "$src/BootLogo.swift" "$src/LogoGris.swift" "$ici/main.swift" -o "$tmp/tests"
"$tmp/tests" "$@"
