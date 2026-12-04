# dataJAR-recipes

Guidance for AI coding assistants working in this repository.

## Recipes

When creating, reviewing, or fixing AutoPkg recipes, read and follow the instructions in:
- .claude/skills/autopkg-recipes/SKILL.md

Reference files for specific recipe types and standards:
- .claude/skills/autopkg-recipes/references/download-recipe.md
- .claude/skills/autopkg-recipes/references/munki-recipe.md
- .claude/skills/autopkg-recipes/references/pkg-recipe.md
- .claude/skills/autopkg-recipes/references/processors.md
- .claude/skills/autopkg-recipes/references/architecture.md
- .claude/skills/autopkg-recipes/references/linter-standards.md

## Issues and pull requests

When opening a pull request, use `.github/pull_request_template.md` as the PR body: keep every heading and fill in each section, including the real verbose run output (`-v`, `-vv` at most, never `-vvv`) and the checklist. Do not invent or paraphrase run output. Run the AutoPkg Linters via `pre-commit run --files <changed files>` first.

When raising an issue, follow the fields in `.github/ISSUE_TEMPLATE/recipe_issue.yml` (recipe, what happened, error output and verbose run in code blocks).
