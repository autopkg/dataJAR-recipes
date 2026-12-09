#!/bin/zsh
# Tests how AdobeCCMassDownloader.sh reacts to the helper's exit status.
# The section between "helperDir=$(mktemp -d)" and "#Eject all downloader disk images"
# is run in a driver with a stubbed swiftc/clicker and a dummy PID, so nothing is mounted,
# launched or killed.
here=${0:A:h}
script="$here/../AdobeCCMassDownloader.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

/usr/bin/awk '/^helperDir=\$\(mktemp -d\)$/ {on=1} /^#Eject all downloader disk images$/ {on=0} on' "$script" > "$work/section.zsh"
[ -s "$work/section.zsh" ] || { echo "FAIL: could not extract the helper section"; exit 1; }

# run_case <stub-exit-status|build-fail> <stdin-text>  -> sets out, rc
run_case() {
    local stub=$1 input=$2
    cat > "$work/driver.zsh" <<DRIVER
#!/bin/zsh
helperDir=""
pids=(999999)
volumes=()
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
expect "status 130: exits 130 without ejecting" "$([ $rc -eq 130 ] && lacks REACHED_EJECT)"

run_case 2 $'\n'
expect "status 2 (no Accessibility): explains, then waits for Return" "$(reached && has 'Accessibility')"

run_case 2 ""
expect "status 2: really does wait for Return, no quit-anyway question" "$([ $rc -eq 1 ] && [ -n "$(lacks REACHED_EJECT)" ] && [ -n "$(lacks 'continue anyway')" ] && echo ok)"

run_case 3 $'\n'
expect "unexpected status: warns, then waits for Return" "$(reached && has 'stopped unexpectedly')"

run_case 3 ""
expect "unexpected status: really does wait for Return" "$([ $rc -eq 1 ] && lacks REACHED_EJECT)"

run_case build-fail $'\n'
expect "helper build failure: says so, then waits for Return" "$(reached && has 'could not build the click helper')"

run_case build-fail ""
expect "helper build failure: really does wait for Return" "$([ $rc -eq 1 ] && lacks REACHED_EJECT)"

exit $failed
