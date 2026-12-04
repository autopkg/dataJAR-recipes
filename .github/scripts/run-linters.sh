#!/bin/zsh --no-rcs
# Runs the AutoPkg Linters suite on the recipes given as arguments.
# Called by pre-commit. The linters fix recipes in place, so if anything
# changes pre-commit will report the files as modified: review and re-stage.
# Only the files passed in are linted, other recipes in the same folder are
# left alone.

AUTOPKG_PYTHON="/usr/local/autopkg/python"
REPO_ROOT="${0:A:h:h:h}"
SUITE="$REPO_ROOT/*AutoPkg Linters/autopkg-linter.py"
# All linters except 7 (DeprecatedRecipeMover), which moves files.
# These are the suite's menu numbers: if linters are added or renumbered in
# autopkg-linter.py (see --list), update this list to match.
LINTERS="1,2,3,4,5,6,8,9,10,11,12,13,14,15,16,17"

if [[ ! -x "$AUTOPKG_PYTHON" ]]; then
    echo "AutoPkg's Python was not found at $AUTOPKG_PYTHON, so the recipe linters were skipped."
    echo "Install AutoPkg to run them: https://github.com/autopkg/autopkg"
    exit 0
fi

[[ $# -eq 0 ]] && exit 0

# Quiet on a clean run: show the suite's output only if it failed or changed
# a recipe, so the one-line summary is all that appears otherwise.
output=$("$AUTOPKG_PYTHON" "$SUITE" --linters "$LINTERS" --files "$@" </dev/null 2>&1)
rc=$?
if [[ $rc -ne 0 ]] || grep -q "Recipes modified: [1-9]" <<< "$output"; then
    echo "$output"
else
    echo "AutoPkg Linters ran on $# recipe(s): no changes needed."
fi
exit $rc
