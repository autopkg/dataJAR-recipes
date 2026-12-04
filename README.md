# dataJAR-recipes

Elegant and powerful Apple services for education and business. https://www.datajar.co.uk

> [!NOTE]
> **Maintenance notice**
>
> We no longer run these recipes as-is, so we may not have visibility of recipes that are broken or no longer functioning, particularly downloads. This repo is still maintained, but our visibility is reduced.
>
> If you notice a problem, please [raise an issue](../../issues/new/choose). A pull request with a fix is preferred and will usually be the quickest route to a resolution. The recipe issue and pull request templates ask for error output and a verbose run (`autopkg run -v`) so we can act on reports quickly.

## Creating Recipes with Claude Code

This repository includes a [Claude Code skill](.claude/skills/autopkg-recipes/SKILL.md) that provides structured guidance for creating AutoPkg recipes. When you ask Claude Code to create a download, munki, or pkg recipe, it automatically follows dataJAR conventions and linting standards.

### Prerequisites

- **Claude Code** (CLI, desktop app or IDE extension)
- **AutoPkg** installed and configured
- **pre-commit** installed (`brew install pre-commit` then `pre-commit install`)
- Basic understanding of AutoPkg recipe structure

### Usage

1. Open this repository in Claude Code
2. Start a session (the skill loads from `.claude/skills/` automatically)
3. Ask Claude to create a recipe, for example:
   - *"Create a download and munki recipe for AppName"*
   - *"Create a download recipe for AppName that uses Sparkle"*
   - *"Create a pkg recipe for AppName"*
4. Claude will use the skill to generate recipes following repository conventions
5. Test with `autopkg run -v RecipeName.download`
6. Verify with `pre-commit run --files <recipe files>`

### What the Skill Covers

- **Download recipes** — Direct URL, Sparkle, GitHub Releases, web scraping, architecture-specific downloads
- **Munki recipes** — Complete pkginfo, installs array generation, version detection, pkg unpacking
- **Pkg recipes** — PkgCopier, AppPkgCreator, PkgRootCreator patterns
- **Linting standards** — Formatting, key ordering, naming conventions
- **Processor reference** — Core processors with MinimumVersion requirements

### Skill Reference Files

| File | Contents |
|------|----------|
| [SKILL.md](.claude/skills/autopkg-recipes/SKILL.md) | Main entry point and recipe creation workflow |
| [download-recipe.md](.claude/skills/autopkg-recipes/references/download-recipe.md) | Download recipe templates and patterns |
| [munki-recipe.md](.claude/skills/autopkg-recipes/references/munki-recipe.md) | Munki recipe approaches and pkginfo keys |
| [pkg-recipe.md](.claude/skills/autopkg-recipes/references/pkg-recipe.md) | Pkg recipe patterns |
| [processors.md](.claude/skills/autopkg-recipes/references/processors.md) | Processor reference with version requirements |
| [architecture.md](.claude/skills/autopkg-recipes/references/architecture.md) | Architecture-specific download patterns |
| [linter-standards.md](.claude/skills/autopkg-recipes/references/linter-standards.md) | Formatting and linting rules |

## Related Resources

### AutoPkg Documentation
- [AutoPkg GitHub](https://github.com/autopkg/autopkg)
- [AutoPkg Wiki](https://github.com/autopkg/autopkg/wiki)
- [Processor Documentation](https://github.com/autopkg/autopkg/wiki/Processor-Locations)

### dataJAR Repositories
- [dataJAR-recipes](https://github.com/autopkg/dataJAR-recipes)
- [Shared Processors](https://github.com/autopkg/dataJAR-recipes/tree/master/Shared%20Processors)

### Community Resources
- [AutoPkg Google Group](https://groups.google.com/forum/#!forum/autopkg-discuss)
- [MacAdmins Slack #autopkg](https://macadmins.slack.com)
- [Noteworthy Processors](https://github.com/autopkg/autopkg/wiki/Noteworthy-Processors)
