<!--
Thanks for contributing! Please complete each section below.
Lines in comments (like this one) will not be shown and can be deleted.
Whether you or an AI assistant wrote this PR, please keep this template's headings and fill in every section with real output from a real run.
-->

## Summary

<!-- What does this PR change, and why? Link any related issue, e.g. "Fixes #123". -->

## Recipe(s) changed

<!-- Full recipe filenames, and whether each is new, updated or deprecated. -->

-

## Type of change

- [ ] New recipe(s)
- [ ] Fix for a broken or failing recipe
- [ ] Update to an existing recipe (new URL, architecture support, etc.)
- [ ] Deprecation / removal
- [ ] Other (repo, docs or tooling)

## Testing

- AutoPkg version: <!-- output of `autopkg version` -->
- macOS version and architecture: <!-- e.g. macOS 26.1, Apple silicon -->

### Command used

```shell
autopkg run -v RecipeName.type
```

### Verbose run output

<!-- Required for any recipe change. Paste the full output of a successful run with `-v` (use `-vv` only if needed; never use `-vvv`, as it can expose API keys or tokens). For fixes, please also include the output of the failing run in the section below. Redact credentials, API keys and private URLs. -->

<details>
<summary>Verbose run output</summary>

```shell
PASTE VERBOSE RUN OUTPUT HERE
```

</details>

### Previous error (fixes only)

```shell
PASTE ORIGINAL ERROR OUTPUT HERE, OR DELETE THIS SECTION
```

## Checklist

- [ ] I have run the recipe(s) with `-v` (or `-vv` at most) and included the output above
- [ ] The recipe(s) downloaded and produced the expected output (correct version, architecture, signing, etc.)
- [ ] I have run the AutoPkg Linters via pre-commit (`pre-commit run --files <changed files>`; the linters fix recipes in place, so review what they changed, re-stage and re-run until it passes)
- [ ] I have followed the recipe conventions in [`.claude/skills/autopkg-recipes`](https://github.com/autopkg/dataJAR-recipes/blob/master/.claude/skills/autopkg-recipes/SKILL.md)
- [ ] I have not included credentials, tokens or private URLs
