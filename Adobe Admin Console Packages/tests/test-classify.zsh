#!/bin/zsh
# Builds the embedded Swift helper from AdobeCCMassDownloader.sh and runs its
# self-tests: window-state classification (tests/classify-fixtures.txt),
# dashboard rendering and stall detection.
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

failed=0
# expect_output <label> <expected-file> <helper args...>
expect_output() {
    local label=$1 expected=$2; shift 2
    local rc=0
    "$work/clicker" "$@" > "$work/actual.txt" 2> "$work/err.txt" || rc=$?
    if [ $rc -ne 0 ] || ! diff -u "$expected" "$work/actual.txt"; then
        echo "FAIL: $label (rc=$rc)"; cat "$work/err.txt"; failed=1
    else
        echo "PASS: $label ($(wc -l < "$expected" | tr -d ' ') lines)"
    fi
}

# 1. classify: expected "<name>: <expect>" for every fixture block
/usr/bin/awk '
  /^# expect: / { sub(/^# expect: /, ""); print name ": " $0; name=""; next }
  /^# [a-z][a-z0-9-]*$/ { name=substr($0, 3) }
' "$fixtures" > "$work/classify-expected.txt"
expect_output "classify scenarios" "$work/classify-expected.txt" --selftest "$fixtures"

# 2. render + stall detection (three rows: downloading 63, verifying 96, done)
cat > "$work/render-expected.txt" <<'X'
render-count: true
render-bars: 4
render-bar-63: true
render-escape-notty: false
render-escape-tty: true
stalled-299: false
stalled-301: true
X
expect_output "render and stall detection" "$work/render-expected.txt" --selftest-render

exit $failed
