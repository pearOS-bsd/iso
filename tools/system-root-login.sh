#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# su and the PAM of the Mac in the system root (/usr/share/pearos/system-root; docs development/CMDS-IN-BIN.md):
#   sh tools/system-root-login.sh SYSROOT CMDS PAM SECURITY
# CMDS: the tree of pearOS-bsd/cmds (tools/stage.py), PAM: the modules of Security/build-pam.sh NOFOUNDATION=1, SECURITY: that repository.
# A stack of /etc/pam.d is installed only when every module it names is there (OpenPAM refuses a stack with one missing), so login, which names
# pam_krb5, pam_ntlm and pam_mount, stays out and answers as "other" does (deny).  OpenPAM reads root's files only: run as root.
set -e
R=$1; C=$2; P=$3; S=$4; [ $# = 4 ] || { sed -n 3,7p "$0"; exit 1; }
install -d "$R/usr/bin" "$R/usr/lib/pam" "$R/private/etc/pam.d"
[ -e "$R/etc" ] || ln -s private/etc "$R/etc"
for m in "$P"/pam_*.so.2; do install -m 444 "$m" "$R/usr/lib/pam/"; done
install -m 755 "$C/usr/bin/id" "$R/usr/bin/id"
install -m 4555 -o root -g wheel "$C/usr/bin/su" "$R/usr/bin/su"
done_=
for f in "$C"/private/etc/pam.d/* "$S/pam.d/checkpw" "$S/pam.d/other"; do
	[ -f "$f" ] || continue
	missing=
	for m in $(awk '!/^#/ && NF > 2 { print $3 }' "$f"); do [ -f "$R/usr/lib/pam/$m.2" ] || missing="$missing $m"; done
	[ -z "$missing" ] || missing=$(echo $missing | tr ' ' '\n' | sort -u | tr '\n' ' ')	# of nothing this makes a blank, which counts as a missing module
	if [ -n "$missing" ]; then echo "system root: /etc/pam.d/${f##*/} not installed, no $missing"; continue; fi
	install -m 644 "$f" "$R/private/etc/pam.d/${f##*/}"; done_="$done_ ${f##*/}"
done
for f in su other; do [ -f "$R/private/etc/pam.d/$f" ] || { echo "system root: /etc/pam.d/$f missing"; exit 1; }; done
echo "system root: su and PAM installed (stacks:$done_)"
