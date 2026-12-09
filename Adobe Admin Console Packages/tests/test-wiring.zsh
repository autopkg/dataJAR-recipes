#!/bin/zsh
# Tests how AdobeCCMassDownloader.sh reacts to the helper's exit status.
# The cleanup functions and the helper section of the script are run in a driver with a stubbed
# swiftc/clicker, stubbed quitDownloaders/ejectVolumes and a dummy PID, so nothing is mounted,
# launched, ejected or killed.
here=${0:A:h}
script="$here/../AdobeCCMassDownloader.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

/usr/bin/awk '/^# --- cleanup functions \(begin\)$/ {on=1} on {print} /^# --- cleanup functions \(end\)$/ {on=0}' "$script" > "$work/functions.zsh"
/usr/bin/awk '/^# --- helper section \(begin\)$/ {on=1} on {print} /^# --- helper section \(end\)$/ {on=0}' "$script" > "$work/section.zsh"
[ -s "$work/functions.zsh" ] && [ -s "$work/section.zsh" ] || { echo "FAIL: could not extract the cleanup functions and helper section (markers missing)"; exit 1; }

# run_case <stub-exit-status|build-fail> <stdin-text>  -> sets out, rc
run_case() {
    local stub=$1 input=$2
    cat > "$work/driver.zsh" <<DRIVER
#!/bin/zsh
helperDir=""
pids=(999999)
volumes=()
$(cat "$work/functions.zsh")
# Stubs replace the real clean-up so the test can see that it was asked for
quitDownloaders() { echo QUIT-CALLED; }
ejectVolumes() { echo EJECT-CALLED; }
# Stub compiler: writes a fake helper that exits with the wanted status
swiftc() {
    [ "$stub" = build-fail ] && { echo "stub compile error" >&2; return 1; }
    local out=""; while [ \$# -gt 0 ]; do [ "\$1" = -o ] && out=\$2; shift; done
    printf '#!/bin/sh\necho "stub helper ran with: \$*"\nexit $stub\n' > "\$out"; chmod +x "\$out"
}
$(cat "$work/section.zsh")
echo REACHED_EJECT
DRIVER
    out=$(printf '%s' "$input" | zsh "$work/driver.zsh" 2>&1); rc=$?
}

failed=0
expect() {  # expect <label> <condition-result>
    if [ "$2" = ok ]; then echo "PASS: $1"; else echo "FAIL: $1"; echo "$out" | sed 's/^/    | /'; echo "    rc=$rc"; failed=1; fi
}
has() { [[ "$out" == *"$1"* ]] && echo ok; }
lacks() { [[ "$out" != *"$1"* ]] && echo ok; }

# Prompts are not printed when stdin is piped, so each path is checked by how much input it
# consumes: a path that reads with no input left hits EOF and the script exits 1 before REACHED_EJECT.
# The monitor waits for the windows to load by itself, so the script must not ask about it
if grep -q "windows loaded" "$script"; then
    echo "FAIL: the script still asks whether the downloader windows have loaded"; failed=1
else
    echo "PASS: no manual 'have the windows loaded' question"
fi

reached() { [ $rc -eq 0 ] && [[ "$out" == *REACHED_EJECT* ]]; }

run_case 0 ""
expect "status 0: finishes by itself, no Return needed" "$(reached && has 'All downloads complete')"

run_case 1 $'y\n'
expect "status 1, answer y: continues, after warning about incomplete packages" "$(reached && has 'incomplete')"

run_case 1 $'n\n\n'
expect "status 1, answer n then Return: continues" "$(reached && echo ok)"

run_case 1 $'n\n'
expect "status 1, answer n: keeps downloaders open and waits for Return" "$([ $rc -eq 1 ] && lacks REACHED_EJECT)"

run_case 130 ""
expect "status 130 (Ctrl-C): quits the downloaders, ejects the disk images, exits 130" "$([ $rc -eq 130 ] && [ -n "$(has QUIT-CALLED)" ] && [ -n "$(has EJECT-CALLED)" ] && [ -n "$(lacks REACHED_EJECT)" ] && [ -n "$(has 'files have been kept')" ] && echo ok)"

run_case 2 $'\n'
expect "status 2 (no Accessibility): explains, then waits for Return" "$(reached && has 'Accessibility')"

run_case 2 ""
expect "status 2: really does wait for Return, no quit-anyway question" "$([ $rc -eq 1 ] && [ -n "$(lacks REACHED_EJECT)" ] && [ -n "$(lacks 'continue anyway')" ] && echo ok)"

run_case 3 $'\n'
expect "unexpected status: warns, then waits for Return" "$(reached && has 'stopped unexpectedly')"

run_case 3 ""
expect "unexpected status: really does wait for Return" "$([ $rc -eq 1 ] && lacks REACHED_EJECT)"

# A real Ctrl-C while the script is waiting at a prompt must cancel the whole run too
cat > "$work/interrupt.py" <<'PYX'
import subprocess, sys, time, signal
p = subprocess.Popen(["zsh", sys.argv[1]], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
time.sleep(2.5)                      # helper stub has exited with status 1 and the script is reading the answer
p.send_signal(signal.SIGINT)
try:
    out, _ = p.communicate(timeout=15)
except subprocess.TimeoutExpired:
    p.kill(); out, _ = p.communicate(); out += "\nTIMED OUT"
print(out); print("RC=%d" % p.returncode)
PYX
run_case 1 ""     # builds the driver; its output is not used
out=$(python3 -I "$work/interrupt.py" "$work/driver.zsh" 2>&1)
expect "Ctrl-C at the quit-anyway prompt: quits the downloaders, ejects, exits 130" "$([[ "$out" == *RC=130* ]] && [[ "$out" == *QUIT-CALLED* ]] && [[ "$out" == *EJECT-CALLED* ]] && [[ "$out" != *REACHED_EJECT* ]] && echo ok)"

run_case build-fail $'\n'
expect "helper build failure: says so, then waits for Return" "$(reached && has 'could not build the click helper')"

run_case build-fail ""
expect "helper build failure: really does wait for Return" "$([ $rc -eq 1 ] && lacks REACHED_EJECT)"

exit $failed
