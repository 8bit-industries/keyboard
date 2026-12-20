#!/usr/bin/env bats
# lint-agents/lint.sh, with match.awk: the root AGENTS.md held to the
# template, and every CLAUDE.md, each finding an error annotation.

# A repository with a template of its own and an AGENTS.md that follows it.
# The fixtures are markdown: backticks in single quotes are meant literally.
# shellcheck disable=SC2016

setup() {
  load ../../../tests/helper
  export GITHUB_ACTION_PATH="$BATS_TEST_DIRNAME" REPOSITORY=acme/widgets
  new_repo
  mkdir -p .github/configs
  cat > .github/configs/agent-linter.md << 'TEMPLATE'
<!--
A comment, left out.
-->
# Local instructions

`{{repository}}` {{what it owns}}

## References

### Issue tracker

Issues on `acme/{{repository}}`. Read the guide.

## Rules {{optional}}

{{rules}}
TEMPLATE
  cat > AGENTS.md << 'FILE'
# Local instructions

`widgets` makes widgets.

## References

### Issue tracker

Issues on `acme/widgets`. Read the guide.
FILE
  git add -A
  git commit -qm files
}

# lint: the lint, over what is staged.
lint() {
  git add -A
  run "$BATS_TEST_DIRNAME/lint.sh"
}

# found <rule> <line> <text>: one annotation of the rule at that line of
# AGENTS.md, its message containing the text.
found() {
  grep -F -- "::error file=AGENTS.md,line=$2,title=$1::" <<< "$output" | grep -qF -- "$3"
}

# results: how many findings the lint annotated.
results() { grep -c '^::error ' <<< "$output" || true; }

@test "passes when AGENTS.md follows the template" {
  lint
  [ "$status" -eq 0 ]
  [ "$(results)" -eq 0 ]
}

@test "reads the repository's own template, and says so" {
  lint
  [[ "$output" == *"Template: .github/configs/agent-linter.md"* ]]
}

@test "reads the org default without a template of its own" {
  rm .github/configs/agent-linter.md
  lint
  [[ "$output" == *"Template: $BATS_TEST_DIRNAME/template.agent-linter.md"* ]]
}

@test "fails without an AGENTS.md at the root" {
  mkdir docs
  git mv AGENTS.md docs/AGENTS.md
  lint
  [ "$status" -eq 1 ]
  found AGENTS001 1 "no AGENTS.md at the root"
}

@test "fails on every CLAUDE.md" {
  mkdir docs
  printf 'x\n' > CLAUDE.md
  printf 'x\n' > docs/CLAUDE.md
  lint
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error file=CLAUDE.md,line=1,title=AGENTS002::"* ]]
  [[ "$output" == *"::error file=docs/CLAUDE.md,line=1,title=AGENTS002::"* ]]
}

@test "leaves a deeper AGENTS.md alone" {
  mkdir docs
  printf '# Anything\n' > docs/AGENTS.md
  lint
  [ "$status" -eq 0 ]
}

@test "leaves out an untracked CLAUDE.md" {
  printf 'x\n' > CLAUDE.md
  run "$BATS_TEST_DIRNAME/lint.sh"
  [ "$status" -eq 0 ]
}

# ── headings ────────────────────────────────────────────────────────────────

@test "fails on a heading the template has another" {
  sed -i 's/^### Issue tracker$/### Issues/' AGENTS.md
  lint
  [ "$status" -eq 1 ]
  found AGENTS003 7 'expected "### Issue tracker", found "### Issues"'
}

@test "fails on a heading the template has at another level" {
  sed -i 's/^### Issue tracker$/## Issue tracker/' AGENTS.md
  lint
  found AGENTS003 7 'expected "### Issue tracker", found "## Issue tracker"'
}

@test "fails on a missing heading" {
  sed -i '/^### Issue tracker$/,$d' AGENTS.md
  lint
  [ "$status" -eq 1 ]
  found AGENTS003 6 'expected "### Issue tracker" after the last section'
}

@test "fails on a heading the template lacks" {
  printf '\n## Notes\n\nmore\n' >> AGENTS.md
  lint
  found AGENTS003 11 '"## Notes" is not in the template'
}

@test "lets an optional section be left out, and takes it when there" {
  lint
  [ "$status" -eq 0 ]
  printf '\n## Rules\n\n- one\n' >> AGENTS.md
  lint
  [ "$status" -eq 0 ]
}

@test "lets a section of one wildcard hold deeper headings" {
  printf '\n## Rules\n\n### One\n\nfirst\n\n### Two\n\nsecond\n' >> AGENTS.md
  lint
  [ "$status" -eq 0 ]
}

@test "reads no heading inside a code fence" {
  sed -i 's/^`widgets` makes widgets.$/`widgets` makes widgets:\n\n```bash\n# a comment\n```/' AGENTS.md
  lint
  [ "$status" -eq 0 ]
}

# ── text ────────────────────────────────────────────────────────────────────

@test "fails on text the template has not, and says where it parts" {
  sed -i 's/Read the guide./Read the guide first./' AGENTS.md
  lint
  [ "$status" -eq 1 ]
  found AGENTS004 7 '### Issue tracker: expected "guide.", found "guide first."'
}

@test "fails on a sentence added at the end" {
  sed -i 's/Read the guide./Read the guide.\n\nAnd more./' AGENTS.md
  lint
  found AGENTS004 7 'expected nothing after'
}

@test "fails on text before the first heading" {
  sed -i '1i A preface.\n' AGENTS.md
  lint
  found AGENTS004 1 'before the first heading'
}

@test "counts every run of whitespace as one space" {
  sed -i 's/Read the guide./Read\n  the   guide./' AGENTS.md
  lint
  [ "$status" -eq 0 ]
}

@test "holds {{repository}} to the repository's name" {
  REPOSITORY=acme/gadgets lint
  [ "$status" -eq 1 ]
  found AGENTS004 1 'expected "`gadgets`'
  found AGENTS004 7 'expected "`acme/gadgets`. Read the guide."'
}

@test "takes any name for {{repository}} when the repository is unknown" {
  REPOSITORY="" lint
  [ "$status" -eq 0 ]
}

# ── the org default ─────────────────────────────────────────────────────────

@test "the org default takes an AGENTS.md written from it" {
  rm .github/configs/agent-linter.md
  sed -e '/^<!--/,/^-->/d' \
    -e 's/`{{repository}}` {{what it owns}}/`widgets` makes widgets./' \
    -e 's/`{{project}}` Project{{project detail}}/`widgets` Project./' \
    -e 's/^## Domain docs {{optional}}/## Domain docs/; s/{{domain docs}}/No CONTEXT.md yet./' \
    -e '/^## Board and routing/,$d' \
    "$BATS_TEST_DIRNAME/template.agent-linter.md" > AGENTS.md
  lint
  [ "$status" -eq 0 ]
}

@test "the org default takes the AGENTS.md of a public repository: title, paragraph and rules" {
  rm .github/configs/agent-linter.md
  printf '# Local instructions\n\n`widgets` makes widgets. Part of the `widgets` Project.\n\n## Rules\n\n- One.\n' > AGENTS.md
  lint
  [ "$status" -eq 0 ]
}

@test "the org default refuses an AGENTS.md with the References the global one holds" {
  rm .github/configs/agent-linter.md
  printf '# Local instructions\n\n`widgets` makes widgets. Part of the `widgets` Project.\n\n## References\n\n### Issue tracker\n\nIssues.\n\n## Domain docs\n\nNone.\n' > AGENTS.md
  lint
  [ "$status" -eq 1 ]
}

# ── annotations ─────────────────────────────────────────────────────────────

@test "writes every finding as an error, at its file and line" {
  sed -i 's/^### Issue tracker$/### Issues/' AGENTS.md
  lint
  [[ "$output" == *"::error file=AGENTS.md,line=7,title=AGENTS003::"* ]]
  [[ "$output" == *"1 findings."* ]]
}

@test "a longer fence holds a shorter one, and its headings are text" {
  cp .github/configs/agent-linter.md template.md
  { cat AGENTS.md; printf '\n````markdown\n```\n## Not a heading\n````\n'; } > file.md
  run awk -v template=template.md -v repository=widgets -f "$BATS_TEST_DIRNAME/match.awk" file.md
  [[ "$output" != *"AGENTS003"* ]]
}


# ── on a machine ────────────────────────────────────────────────────────────

@test "as a hook: its own folder, and the repository's name from origin" {
  rm .github/configs/agent-linter.md
  printf '# Local instructions\n\n`widgets` makes widgets. Part of the `widgets` Project.\n' > AGENTS.md
  git remote add origin git@github.com:acme/widgets.git
  git add -A
  run env -u GITHUB_ACTION_PATH -u REPOSITORY "$BATS_TEST_DIRNAME/lint.sh"
  assert_success
  assert_output --partial "Template: $BATS_TEST_DIRNAME/template.agent-linter.md"
}

@test "as a hook: holds {{repository}} to origin's name" {
  rm .github/configs/agent-linter.md
  printf '# Local instructions\n\n`gadgets` makes widgets. Part of the `widgets` Project.\n' > AGENTS.md
  git remote add origin https://github.com/acme/widgets.git
  git add -A
  run env -u GITHUB_ACTION_PATH -u REPOSITORY "$BATS_TEST_DIRNAME/lint.sh"
  assert_failure
}
