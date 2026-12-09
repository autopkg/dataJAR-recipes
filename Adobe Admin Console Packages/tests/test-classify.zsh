#!/bin/zsh
# Builds the embedded Swift helper from AdobeCCMassDownloader.sh and runs its
# --selftest checks against tests/classify-fixtures.txt.
setopt err_exit pipe_fail

here=${0:A:h}
script="$here/../AdobeCCMassDownloader.sh"
fixtures="$here/classify-fixtures.txt"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Pull the Swift source out of the heredoc
/usr/bin/awk '/<<.SWIFT.$/ {on=1; next} /^SWIFT$/ {on=0} on' "$script" > "$work/clicker.swift"
[ -s "$work/clicker.swift" ] || { echo "FAIL: could not extract Swift from $script"; exit 1; }

swiftc -O "$work/clicker.swift" -o "$work/clicker" 2> "$work/swiftc.log" || { echo "FAIL: swiftc"; cat "$work/swiftc.log"; exit 1; }

# Expected: "<name>: <expect>" for every block
/usr/bin/awk '
  /^# expect: / { sub(/^# expect: /, ""); print name ": " $0; name=""; next }
  /^# [a-z][a-z0-9-]*$/ { name=substr($0, 3) }
' "$fixtures" > "$work/expected.txt"

set +o err_exit
"$work/clicker" --selftest "$fixtures" > "$work/actual.txt" 2> "$work/selftest.err"
rc=$?
set -o err_exit

if [ $rc -ne 0 ] || ! diff -u "$work/expected.txt" "$work/actual.txt"; then
    echo "FAIL: classify selftest (rc=$rc)"; cat "$work/selftest.err"; exit 1
fi
echo "PASS: $(wc -l < "$work/expected.txt" | tr -d ' ') classify scenarios"
