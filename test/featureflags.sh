#!/bin/sh
# The feature flag files of the image: written from data/featureflags/flags.tsv by tools/featureflags.py.
# Checks: gen writes the files; reading them back (dump) gives the same table; the flags the desktop depends on are there with their observed states.
H="$(cd "$(dirname "$0")/.." && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
bad=0
python3 "$H/tools/featureflags.py" gen "$H/data/featureflags" "$T/FeatureFlags" || bad=1
n=$(find "$T/FeatureFlags" -type f -name '*.plist' | wc -l | tr -d ' ')
[ "$n" -eq 507 ] || { echo "FAIL: $n files, the Mac has 507 (Global, GlobalDisclosures, 500 Domain, 5 Unified/Domain)"; bad=1; }
python3 "$H/tools/featureflags.py" dump "$T/FeatureFlags" "$T/back" >/dev/null || bad=1
cmp -s "$H/data/featureflags/flags.tsv" "$T/back/flags.tsv" || { echo "FAIL: gen then dump does not give the table back"; diff "$H/data/featureflags/flags.tsv" "$T/back/flags.tsv" | head -5; bad=1; }
python3 "$H/tools/featureflags.py" verify "$H/data/featureflags" "$T/FeatureFlags" || bad=1
# the flags named in STATE.md / the Mac programs we run: (file, flag, key, value)
while IFS='|' read -r f p v; do
	grep -qF "$(printf '%s\t%s\t' "$f" "$p")$v" "$H/data/featureflags/flags.tsv" || { echo "FAIL: $f $p is not $v"; bad=1; }
done <<'LIST'
Domain/CryptoTokenKit.plist|UseTokens/Enabled|bool	true
Domain/CryptoTokenKit.plist|RegisterTokens/Enabled|bool	true
Domain/Security.plist|EnableSecureObjectSync/Enabled|bool	true
Domain/Security.plist|EarlyAnchorExpiration/DevelopmentPhase|str	FeatureComplete
Domain/IconServices.plist|EnhancedGlass/DevelopmentPhase|str	FeatureComplete
Domain/IconServices.plist|SolariumCornerRadius/DevelopmentPhase|str	FeatureComplete
Global.plist|AppKit/Glade/Enabled|bool	true
LIST
[ $bad = 0 ] && echo "feature flags: ok ($n files)"
exit $bad
