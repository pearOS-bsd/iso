#!/bin/sh
# The layout of the image has /Applications/Utilities with .localized, as macOS 26.7.2 has it.
set -eu
HERE="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"
python3 "$HERE/tools/macfs.py" skeleton "$T/root" "$HERE/manifest" >/dev/null
[ -d "$T/root/Applications/Utilities" ] || { echo "FAIL: the manifest makes no /Applications/Utilities"; exit 1; }
grep -q ': > "$ROOT/Applications/Utilities/.localized"' "$HERE/build.sh" || { echo "FAIL: build.sh writes no .localized"; exit 1; }
echo "ok: /Applications/Utilities"
