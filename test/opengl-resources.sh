#!/bin/sh
# OpenGL.framework/Resources must become a link to Versions/A/Resources (launchd/libexec/wsbsd_macdeps): the paths CGL dlopens its renderers from must resolve to the cache's Versions/A names.
set -e
cd "$(dirname "$0")/.."
T=$(mktemp -d)
u=$T/sl/Frameworks/OpenGL.framework
mkdir -p "$u/Resources/GLEngine.bundle" "$u/Versions/A/Resources/GLRendererFloat.bundle"
echo plist > "$u/Resources/Info.plist"
sed -n '/^	u=\/tmp\/big\/sl\/Frameworks\/OpenGL.framework$/,/^	fi$/p' launchd/libexec/wsbsd_macdeps | sed "s,/tmp/big/sl,$T/sl,g" > "$T/block.sh"
[ -s "$T/block.sh" ] || { echo "FAIL: block not found"; exit 1; }
sh "$T/block.sh"
[ "$(readlink "$u/Resources")" = Versions/A/Resources ] && [ -f "$u/Versions/A/Resources/Info.plist" ] && [ -d "$u/Resources/GLEngine.bundle" ] && [ -d "$u/Resources/GLRendererFloat.bundle" ] || { echo FAIL; ls -lR "$u"; exit 1; }
echo "opengl-resources: ok"
