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
render-width-fits: true
render-compact-lines: 23
render-compact-hides-done: true
render-compact-note: true
render-eta-fits-80: true
render-titles-keep-version: true
render-duplicate-titles: true
render-tiny-height: 2
render-ascii: true
clock-minutes: 02:05
clock-hours: 1:02:05
art-shown-with-room: true
art-hidden-when-tight: true
art-hidden-not-tty: true
art-two-poses: true
art-done-pose: true
art-ascii: true
art-width-fits: true
X
expect_output "render and stall detection" "$work/render-expected.txt" --selftest-render

# 3. per-row monitor step, stop rule and trust check (pure functions behind --selftest-step)
cat > "$work/step-expected.txt" <<'X'
step-complete: kill=true done=true
step-verifying: kill=false done=false
step-waiting: kill=false done=false
step-gone: kill=false exited=true done=false
step-done-row-complete-again: kill=false
step-stall-same-key-301s: stalled=true
step-stall-progress-resets: stalled=false
step-stall-eta-change-resets: stalled=false
step-title-kept: Photoshop(27.1)
step-empty-read: phase=downloading key-kept=true stalled=true
title-ignores-screen-headers: Dreamweaver(21.8.3)
continue-first: true
continue-too-soon: false
continue-after-10s: true
continue-not-showing: false
continue-same-screen: true
continue-changed-screen: false
log-first: [00:00] PID 1: loading 0%
log-title-appears: [00:03] Photoshop(27.1): loading 0%
log-unchanged: none
log-continue-showing: [00:04] Photoshop(27.1): ready 0%
log-phase-change: [00:05] Photoshop(27.1): downloading 10%
log-duplicate-titles: [00:01] Audition(26.5.4) #11: downloading 5%
step-failed: kill=false done=false
failed-message: We are unable to reach Adobe servers… (Error Code: 107)
failed-label: true
gap-after-sleep: stalled=false
gap-normal-tick: stalled=true
gap-skips-done-rows: done=true
stop-all-done: true
stop-done-and-stalled: true
stop-done-and-downloading: false
stop-waiting-not-stalled: false
stop-exited-only: true
stop-done-and-failed: true
stop-failed-and-downloading: false
stop-empty: true
trust-untrusted: 2
trust-trusted: none
X
expect_output "monitor step, stop rule, trust check" "$work/step-expected.txt" --selftest-step

# 4. real processes: a vanished PID is EXITED (exit 1); Ctrl-C returns 130 and leaves other PIDs alone
sleep 2 & gone=$!
rc=0; "$work/clicker" $gone > "$work/gone.txt" 2>&1 < /dev/null || rc=$?
if [ $rc -eq 2 ]; then
    echo "SKIP: real-process tests need Accessibility permission for this terminal (System Settings > Privacy & Security > Accessibility)"
    kill $gone 2>/dev/null
    exit $failed
fi
if [ $rc -eq 1 ] && grep -q "^EXITED PID $gone\$" "$work/gone.txt" && ! grep -q "^SAVED" "$work/gone.txt"; then
    echo "PASS: vanished PID is reported EXITED with status 1"
else
    echo "FAIL: vanished PID (rc=$rc)"; cat "$work/gone.txt"; failed=1
fi
sleep 60 & alive=$!
"$work/clicker" $alive > "$work/int.txt" 2>&1 < /dev/null & mon=$!
sleep 2; kill -INT $mon
rc=0; wait $mon || rc=$?
if [ $rc -eq 130 ] && kill -0 $alive 2>/dev/null; then
    echo "PASS: Ctrl-C returns 130 and leaves the watched process running"
else
    echo "FAIL: Ctrl-C handling (rc=$rc)"; cat "$work/int.txt"; failed=1
fi
kill $alive 2>/dev/null

exit $failed
