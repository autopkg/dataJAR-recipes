# Permissions prerequisite

The skills run a lot of small commands (inspecting packages, linting, running AutoPkg, reading PRs). Without allow rules, Claude Code prompts for each one. Add the rules below once and the routine work runs without interruption. Committing, pushing, creating PRs, Jira writes and production access still prompt.

## Where to put them

- **`.claude/settings.local.json`** in your clone: personal and per-repo.
- **`~/.claude/settings.json`**: applies to every project.

Merge the `allow` entries into an existing `permissions.allow` array rather than replacing the file. Read the list first: you are approving these commands for every session.

## Baseline allow list

```json
{
  "permissions": {
    "allow": [
      "Bash(autopkg run *)",
      "Bash(autopkg search *)",
      "Bash(autopkg info *)",
      "Bash(/usr/local/autopkg/python \"*AutoPkg Linters/autopkg-linter.py\" *)",
      "Bash(plutil -p *)",
      "Bash(plutil -lint *)",
      "Bash(defaults read *)",
      "Bash(codesign -d *)",
      "Bash(codesign --display *)",
      "Bash(pkgutil --expand *)",
      "Bash(pkgutil --pkgs *)",
      "Bash(pkgutil --payload-files *)",
      "Bash(lsbom *)",
      "Bash(hdiutil attach *)",
      "Bash(hdiutil detach *)",
      "Bash(gh pr view *)",
      "Bash(gh pr list *)",
      "Bash(gh pr diff *)",
      "Bash(gh pr checks *)",
      "Bash(gh run list *)",
      "Bash(gh run view *)",
      "Bash(curl -s \"https://raw.githubusercontent.com/autopkg/index/main/v1/index.json\" -o /tmp/autopkg-index.json)",
      "Read(//tmp/autopkg-index.json)",
      "Read(~/Library/AutoPkg/Cache/**)",
      "WebFetch(domain:github.com)",
      "WebFetch(domain:raw.githubusercontent.com)",
      "WebFetch(domain:api.github.com)",
      "WebFetch(domain:support.apple.com)",
      "WebFetch(domain:learn.jamf.com)"
    ]
  }
}
```

What each group is for:

| Rules | Used by |
| --- | --- |
| `autopkg run/search/info` | Running and testing recipes, checking for existing recipes |
| `autopkg-linter.py` | The mandatory lint step. The rule matches the quoted form the skill runs (`python "*AutoPkg Linters/autopkg-linter.py" --all ...`) |
| `plutil -p/-lint`, `defaults read`, `codesign -d`, `pkgutil`, `lsbom`, `hdiutil` | Inspecting downloaded apps and packages (Info.plist, signing requirements, payloads) |
| `gh pr view/list/diff/checks`, `gh run` | Reviewing PRs and CI |
| `curl ... index.json` | The AutoPkg index lookup that gates recipe creation (exact command from the skill) |
| `Read(...)`, `WebFetch(...)` | The downloaded index file, the AutoPkg cache, and vendor/docs lookups. Add `Read(~/Downloads/**)` yourself only if you inspect downloads there |

Bash rules use prefix matching with `*`. Commands must be run as written, from the repo root, to match: absolute paths and worktrees prompt, and only `/usr/local/autopkg/python` is install-specific. The lint step in SKILL.md is `root=$(...)` then `cd` then the linter call; whether that form matches the linter rule has not been tested, so if it prompts, approve it once. Make sure `.claude/settings.local.json` is git-ignored so you don't commit your settings.

## Other commands you may be prompted for

The baseline covers the routine inspection commands. Inspecting a download sometimes needs a few more commands. Add only the ones you are actually prompted for, merged into your existing `allow` array (see "Where to put them").

```json
{
  "permissions": {
    "allow": [
      "Bash(gunzip -c *)",
      "Bash(md5 *)"
    ]
  }
}
```

| Rule | Used for |
| --- | --- |
| `gunzip -c *` | Reading compressed payload data to stdout, leaving the file as it is. Never shorten the rule to `gunzip *` |
| `md5 *` | Checksums of downloads (macOS only) |

These are read-only apart from shell redirects: a rule matches the command, so `gunzip -c a.gz > file` still writes. Read what you are approving.

The commands below are not in that list and prompt every time, because a trailing `*` would also allow their writing forms. Approve each use, and do not add a rule:

- `sips`: options such as `-s`, `-z`, `-r`, `-c` and `-Z` rewrite the image in place, and they can follow `-g`.
- `csreq`: `-b` writes a requirement file. To read an app's requirement use `codesign -d -r-`, which the baseline covers.
- `security cms -D`: `-o` writes the decoded profile to disk. Never widen this to `security *`: that includes `find-generic-password`, which reads your Keychain.
- `cpio -id`: writes files into the current directory, overwriting any that exist. To list a package's payload without extracting it, use `pkgutil --payload-files <file>.pkg` (in the baseline); it takes the `.pkg`, not a loose `Payload` archive.

## These rules are not all read-only

Know what you are approving:

- **`autopkg run *`** executes a recipe's processors and any embedded scripts, and downloads from the recipe's URLs. Only keep this rule if you run recipes you have reviewed. For unreviewed recipes, delete it and approve each run.
- **`pkgutil --expand`** writes the expanded package to the directory you give it; **`hdiutil attach`** mounts a disk image from a download. Both act on untrusted files by design.
- **The linter rule** runs `autopkg-linter.py`, whose linters rewrite and move files. Run it on one recipe folder, never the repo root, and review `git diff` afterwards. The leading `*` in the rule is a wildcard that also absorbs the literal `*` in the `*AutoPkg Linters` folder name, so it matches a linter at any path: only keep it if you trust the repo you open.
- **`codesign -d *` and `codesign --display *`** both also match `--extract-certificates`, which writes files into the current directory, and neither rule prompts for it. The skills only need `-d -r-` and `--display`: avoid the extraction form. If you want a prompt for extraction, narrow your own copies of the two rules to the forms the skills run (for example `codesign -d -r- *`); the baseline keeps the wildcards.
- **`plutil -p/-lint`** are the read-only forms; `plutil -replace/-insert` is deliberately not matched.
- **Git:** read-only `git status`, `diff`, `log` and `show` are normally auto-approved by Claude Code, so there are no rules for them. If you are prompted for them, add your own rule and remember options such as `--output=<file>` write files.
- **Bash index reads:** only the Read tool is covered for `/tmp/autopkg-index.json`. The skill's `python3` step that reads it, and inspecting the expanded package under `/tmp` (for example `/tmp/expanded_pkg`) with the Read tool, still prompt: `python3` is deliberately not allowed.

## When Claude prompts you

- **A one-off command** (a specific file, URL or package): approve it once. Do not choose "always allow".
- **A routine read-only command that keeps prompting:** put the read-only option in the rule's prefix (`gunzip -c *`), never the bare command (`gunzip *`) when it has writing forms. See "Where to put them".
- **Never choose "always allow" for** the commands in "Deliberately not in the list" below (`ssh`, `scp`, `curl`, `python3`, `zsh -c`, `env`, `security`, `gh api`, `git push`, `git commit`, `gh pr create`) or the commands under "Other commands you may be prompted for" that get no rule (`sips`, `csreq`, `security cms -D`, `cpio -id`). "Always allow" can store a broad prefix rule such as `ssh *`, which would then run that command, writes included, without a prompt.
- **Review your rules now and then.** Every "always allow" adds a rule, usually to `.claude/settings.local.json` (or `~/.claude/settings.json` if you chose user-level), and the file grows without anyone noticing. Delete any rule you do not recognise.
- **Tools that build an allow list from your history** (such as the `fewer-permission-prompts` skill) will propose those wildcard rules. Check what they propose against "Deliberately not in the list" and "Other commands you may be prompted for" before accepting. That skill writes to the project `.claude/settings.json`, which is not git-ignored: move accepted rules to `.claude/settings.local.json`, and check `git status` (a new file does not show in `git diff`) so they are not committed.

## Deliberately not in the list

Do not add these, even though they save prompts. Each lets a mistaken or prompt-injected command act without you seeing it:

- `Bash(ssh *)` or `Bash(scp *)`: would auto-approve writes to production.
- `Bash(security *)`, in particular `Bash(security find-generic-password *)` and `Bash(security find-internet-password *)`: reads secrets out of your Keychain.
- `Bash(env)`, `Bash(curl *)`, `Bash(python3 *)`, `Bash(zsh -c *)`, `Bash(sh -c *)`: arbitrary execution or exfiltration.
- `Read(//Users/<you>/**)` or `Read(~/**)`: your whole home folder, including SSH keys and credentials.
- `Bash(gh pr create*)`, `Bash(git push*)`, `Bash(git commit*)`: outward-facing. Approve these each time.
- `Bash(gh api *)`: can send any request, including POST and DELETE, to GitHub. No skill in this repo runs it routinely. Approve each use and do not add a wildcard rule.
- Any rule containing a token or password. If a command needs `SONAR_TOKEN=...`, an API token or similar, keep it in your Keychain or environment: rule text is stored in plain text.

Check your own settings for the last case (a "No such file" error means that file was not scanned): `grep -nE 'squ_|ghp_|password|_TOKEN=|API_TOKEN|SECRET' ~/.claude/settings*.json .claude/settings*.json`.
