#!/bin/sh
# tools/system-root-login.sh installs a PAM stack whose modules are all there, and skips one that names an absent module.
set -eu
HERE="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"
: "${T:?}"
mkdir -p "$T/bin" "$T/cmds/usr/bin" "$T/cmds/private/etc/pam.d" "$T/pam" "$T/sec/pam.d" "$T/root/private"
# install(1) without owners and set-id modes: the test does not run as root
cat > "$T/bin/install" <<'EOF'
#!/bin/sh
d=
while :; do case "$1" in -d) d=1; shift ;; -m|-o|-g) shift 2 ;; *) break ;; esac; done
if [ -n "$d" ]; then exec mkdir -p "$@"; else exec cp "$@"; fi
EOF
chmod 755 "$T/bin/install"
: > "$T/cmds/usr/bin/id"
: > "$T/cmds/usr/bin/su"
: > "$T/pam/pam_rootok.so.2"
echo 'auth sufficient pam_rootok.so' > "$T/cmds/private/etc/pam.d/su"
echo 'auth required pam_absent.so' > "$T/cmds/private/etc/pam.d/login"
echo 'auth required pam_rootok.so' > "$T/sec/pam.d/other"
PATH="$T/bin:$PATH" sh "$HERE/tools/system-root-login.sh" "$T/root" "$T/cmds" "$T/pam" "$T/sec" > "$T/out" || { cat "$T/out"; echo "FAIL: the script"; exit 1; }
[ -f "$T/root/private/etc/pam.d/su" ] && [ -f "$T/root/private/etc/pam.d/other" ] || { echo "FAIL: su or other not installed"; exit 1; }
[ ! -e "$T/root/private/etc/pam.d/login" ] || { echo "FAIL: a stack with an absent module was installed"; exit 1; }
echo "ok: PAM stacks of the system root"
