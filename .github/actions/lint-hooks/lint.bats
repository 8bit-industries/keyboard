#!/usr/bin/env bats
# lint.sh: the four jobs of every pipeline, and its checks against the hooks
# of .pre-commit-config.yaml.

setup() {
  load ../../../tests/helper
  new_repo
  mkdir -p .github/workflows
  # lint.sh calls git only to ask for main's commit: no network in a test.
  stub git 128
  unset ACTIONS_SHA
}

# pipeline [<scan with>] [<lint with>] [<more jobs>]: a pipeline with the
# four jobs every pipeline has, the scan and lint with those `with:` lines,
# and more jobs after them. Written to pipeline.app.yaml, or $FILE.
pipeline() {
  local scan_with=${1-} lint_with=${2-} more=${3-}
  {
    printf 'name: app\non: push\njobs:\n'
    printf '  detect-changes:\n    uses: 8bit-industries/actions/.github/workflows/job.detect-changes.yaml@main\n'
    printf '  scan:\n    uses: $/.github/workflows/job.scan.yaml\n'
    if [[ -n $scan_with ]]; then printf '    with:\n%s\n' "$scan_with"; fi
    printf '  lint:\n    uses: ./.github/workflows/job.lint.yaml\n'
    if [[ -n $lint_with ]]; then printf '    with:\n%s\n' "$lint_with"; fi
    if [[ -n $more ]]; then printf '%s\n' "$more"; fi
    printf '  security-gate:\n    uses: 8bit-industries/actions/.github/workflows/job.security-gate.yaml@main\n'
  } > ".github/workflows/${FILE:-pipeline.app.yaml}"
}

# hooks <alias>...: a .pre-commit-config.yaml with a hook of each alias,
# set up as the template is, to run before a push only.
hooks() {
  {
    echo 'default_install_hook_types: [pre-push]'
    echo 'default_stages: [pre-push]'
    echo 'repos:'
    echo '  - repo: local'
    echo '    hooks:'
    for alias in "$@"; do
      printf '      - id: tool-%s\n        alias: %s\n        name: %s\n        language: system\n        entry: "true"\n        always_run: true\n        pass_filenames: false\n' "$alias" "$alias" "$alias"
    done
  } > .pre-commit-config.yaml
}

# The checks of job.scan.yaml and job.lint.yaml with their defaults.
DEFAULTS=(scan-secrets scan-workflows scan-dependencies scan-code scan-iac
  lint-workflows lint-shell lint-markdown lint-python lint-agents lint-hooks)

# A test job that switches the given kinds on.
test_job() {
  printf '  test:\n    uses: 8bit-industries/actions/.github/workflows/job.test.yaml@main\n    with:\n'
  for kind in "$@"; do printf '      %s: true\n' "$kind"; done
}

# ── the four jobs ───────────────────────────────────────────────────────────

@test "passes when the hooks are every check of the defaults" {
  pipeline
  hooks "${DEFAULTS[@]}"
  run "$BATS_TEST_DIRNAME/lint.sh"
  assert_success
  assert_output --partial 'Every pipeline has its four jobs'
}

@test "fails on a pipeline without detect-changes, scan, lint or security-gate, naming each" {
  printf 'name: app\non: push\njobs:\n  build:\n    runs-on: ubuntu-latest\n    steps:\n      - run: make\n' \
    > .github/workflows/pipeline.app.yaml
  hooks
  run "$BATS_TEST_DIRNAME/lint.sh"
  assert_failure
  for verb in detect-changes scan lint security-gate; do
    assert_output --partial "::error file=.github/workflows/pipeline.app.yaml::no job calls job.$verb.yaml"
  done
}

@test "fails on a pipeline without its gate" {
  pipeline
  sed -i '/security-gate/,$d' .github/workflows/pipeline.app.yaml
  hooks "${DEFAULTS[@]}"
  run "$BATS_TEST_DIRNAME/lint.sh"
  assert_failure
  assert_output --partial 'no job calls job.security-gate.yaml'
  refute_output --partial 'job.scan.yaml'
}

@test "holds every pipeline to the four jobs" {
  pipeline
  printf 'on: push\njobs:\n  deploy:\n    runs-on: ubuntu-latest\n' > .github/workflows/pipeline.web.yml
  hooks "${DEFAULTS[@]}"
  run "$BATS_TEST_DIRNAME/lint.sh"
  assert_failure
  assert_output --partial '::error file=.github/workflows/pipeline.web.yml::no job calls job.detect-changes.yaml'
}

@test "passes a repository without a pipeline" {
  run "$BATS_TEST_DIRNAME/lint.sh"
  assert_success
  assert_output --partial 'No pipeline'
}

# ── the hooks ───────────────────────────────────────────────────────────────

@test "leaves out a subject the pipeline switches off, and the image scan" {
  pipeline '      iac: false
      images: true
      image-artifact: images' '      python: false'
  hooks scan-secrets scan-workflows scan-dependencies scan-code \
    lint-workflows lint-shell lint-markdown lint-agents lint-hooks
  run "$BATS_TEST_DIRNAME/lint.sh"
  assert_success
}

@test "takes a test only when it is switched on" {
  pipeline '' '' "$(test_job shell)"
  hooks "${DEFAULTS[@]}" test-shell
  run "$BATS_TEST_DIRNAME/lint.sh"
  assert_success
}

@test "fails on a check without a hook, naming it" {
  pipeline
  hooks scan-secrets scan-workflows scan-dependencies scan-code scan-iac \
    lint-workflows lint-markdown lint-python lint-agents lint-hooks
  run "$BATS_TEST_DIRNAME/lint.sh"
  assert_failure
  assert_output --partial '::error file=.pre-commit-config.yaml::lint-shell: the pipeline runs it, but no hook does'
}

@test "fails on a hook no pipeline runs, and ignores hooks that are no check" {
  pipeline '' '' "$(test_job shell)"
  hooks "${DEFAULTS[@]}" test-shell test-node check-yaml
  run "$BATS_TEST_DIRNAME/lint.sh"
  assert_failure
  assert_output --partial 'test-node: a hook runs it, but no pipeline does'
  refute_output --partial 'check-yaml'
}

@test "takes the checks of every pipeline together" {
  pipeline '' '' "$(test_job shell)"
  FILE=pipeline.web.yml pipeline '' '' "$(test_job node)"
  hooks "${DEFAULTS[@]}" test-shell test-node
  run "$BATS_TEST_DIRNAME/lint.sh"
  assert_success
}

@test "counts a hook by its id when it has no alias" {
  pipeline '      secrets: false
      workflows: false
      dependencies: false
      code: false
      iac: false' '      workflows: false
      shell: false
      markdown: false
      python: false
      agents: false
      hooks: false' "$(test_job shell)"
  printf 'default_install_hook_types: [pre-push]\ndefault_stages: [pre-push]\nrepos:\n  - repo: https://github.com/8bit-industries/actions\n    rev: abc\n    hooks:\n      - id: test-shell\n' > .pre-commit-config.yaml
  ACTIONS_SHA=abc run "$BATS_TEST_DIRNAME/lint.sh"
  assert_success
}

@test "fails when there is a pipeline and no config" {
  pipeline
  run "$BATS_TEST_DIRNAME/lint.sh"
  assert_failure
  assert_output --partial 'no .pre-commit-config.yaml'
}

@test "reads YAML with mikefarah's yq too, as the runners have it" {
  # A yq that says it is mikefarah's, takes only its flags, and reads the
  # file with the yq this machine has.
  real=$(command -v yq)
  stub_script yq <<STUB
if [[ \$1 == --version ]]; then echo "yq (https://github.com/mikefarah/yq/) version v4.47.1"; exit 0; fi
[[ \$1 == -o=json && \$2 == *'tag = "!!str"'* ]] || exit 9
if [[ \$($(printf '%q' "$real") --version 2>&1) == *mikefarah* ]]; then
  exec $(printf '%q' "$real") "\$@"
fi
exec $(printf '%q' "$real") . "\$3"
STUB
  pipeline
  hooks "${DEFAULTS[@]}"
  run "$BATS_TEST_DIRNAME/lint.sh"
  assert_success
  called 'yq -o=json (.. | select(tag == "!!int" or tag == "!!float")) tag = "!!str"'
}

# ── each hook, against its action ───────────────────────────────────────────

# fake_actions: lint.sh in a copy of the actions that holds only their
# pins, as $LINT, so the pins a test compares are its own.
fake_actions() {
  local actions=$BATS_TEST_TMPDIR/actions
  mkdir -p "$actions"/{lint-hooks,scan-secrets,scan-workflows,scan-dependencies,scan-iac,lint-workflows,lint-python}
  cp "$BATS_TEST_DIRNAME/lint.sh" "$actions/lint-hooks/"
  printf '      env:\n        GITLEAKS_VERSION: 8.30.1\n' > "$actions/scan-secrets/action.yml"
  printf '      with:\n        version: 1.33.1\n' > "$actions/scan-workflows/action.yml"
  printf '      uses: google/osv-scanner-action/osv-scanner-action@0123 # v2.8.0\n' > "$actions/scan-dependencies/action.yml"
  printf '      with:\n        version: v0.77.0\n' > "$actions/scan-iac/action.yml"
  printf '      uses: docker://rhysd/actionlint:1.7.12@sha256:0123\n' > "$actions/lint-workflows/action.yml"
  printf '      with:\n        version: 0.17.8\n' > "$actions/lint-python/action.yml"
  LINT=$actions/lint-hooks/lint.sh
}

# with_hook <yaml>: the defaults' pipeline and hooks, with one more repo
# entry of .pre-commit-config.yaml, written at its indentation, in place of
# the hook of its alias.
with_hook() {
  local alias others=()
  alias=$(sed -nE 's/^ *alias: *//p' <<< "$1")
  for check in "${DEFAULTS[@]}"; do
    [[ $check == "$alias" ]] || others+=("$check")
  done
  pipeline
  hooks "${others[@]}"
  printf '%s\n' "$1" >> .pre-commit-config.yaml
}

ZIZMOR='  - repo: https://github.com/zizmorcore/zizmor-pre-commit
    rev: v1.33.1
    hooks:
      - id: zizmor
        alias: scan-workflows
        always_run: true
        pass_filenames: false'

TRIVY='  - repo: local
    hooks:
      - id: trivy
        alias: scan-iac
        name: iac
        language: docker_image
        entry: aquasec/trivy:0.77.0 config
        always_run: true
        pass_filenames: false'

@test "passes a tool's hook that checks every file, at its action's version" {
  fake_actions
  with_hook "$ZIZMOR"
  run "$LINT"
  assert_success
}

@test "fails on a hook that checks only the changed files" {
  fake_actions
  with_hook "${ZIZMOR/always_run: true/always_run: false}"
  run "$LINT"
  assert_failure
  assert_output --partial '::error file=.pre-commit-config.yaml::scan-workflows (zizmor): a push checks only the changed files; set always_run: true and pass_filenames: false'
}

@test "fails on a hook that is handed the file names" {
  fake_actions
  with_hook "${ZIZMOR/pass_filenames: false/pass_filenames: true}"
  run "$LINT"
  assert_failure
  assert_output --partial 'scan-workflows (zizmor): a push checks only the changed files'
}

@test "fails on a check hook that runs before a commit" {
  fake_actions
  with_hook "$ZIZMOR
        stages: [pre-commit]"
  run "$LINT"
  assert_failure
  assert_output --partial 'scan-workflows (zizmor): it runs before a pre-commit; checks run before a push only, so remove its stages'
}

@test "takes a check hook whose stages are the push alone" {
  fake_actions
  with_hook "$ZIZMOR
        stages: [pre-push]"
  run "$LINT"
  assert_success
}

@test "fails when pre-commit install would set up more than the push hook" {
  fake_actions
  with_hook "$ZIZMOR"
  sed -i 's/^default_install_hook_types: .*/default_install_hook_types: [pre-commit, pre-push]/' .pre-commit-config.yaml
  run "$LINT"
  assert_failure
  assert_output --partial 'default_install_hook_types: set it to [pre-push]'
}

@test "fails when hooks run at every stage by default" {
  fake_actions
  with_hook "$ZIZMOR"
  sed -i '/^default_stages:/d' .pre-commit-config.yaml
  run "$LINT"
  assert_failure
  assert_output --partial 'default_stages: set it to [pre-push]'
}

@test "leaves the settings of a hook that runs one of these scripts alone" {
  fake_actions
  with_hook '  - repo: local
    hooks:
      - id: scan-secrets
        alias: scan-secrets
        language: script
        entry: .github/actions/scan-secrets/hook.sh'
  mkdir -p .github/configs
  touch .github/configs/.gitleaks.toml
  run "$LINT"
  assert_success
}

@test "fails on a rev other than the action's pin" {
  fake_actions
  with_hook "${ZIZMOR/v1.33.1/v1.33.0}"
  run "$LINT"
  assert_failure
  assert_output --partial 'scan-workflows (zizmor): the hook runs v1.33.0, its action pins 1.33.1; set the hook to 1.33.1'
}

@test "fails on an image tag other than the action's pin" {
  fake_actions
  with_hook "${TRIVY/trivy:0.77.0/trivy:0.76.1}"
  run "$LINT"
  assert_failure
  assert_output --partial 'scan-iac (trivy): the hook runs 0.76.1, its action pins v0.77.0'
}

@test "passes an image tag equal to the pin but for its v" {
  fake_actions
  with_hook "$TRIVY"
  run "$LINT"
  assert_success
}

@test "reads an image's tag without its digest" {
  fake_actions
  with_hook "${TRIVY/trivy:0.77.0/trivy:0.77.0@sha256:b1934ee5f1c509618f2508e6eb47ee0d3520686341fec936f3b79331f9315667}"
  run "$LINT"
  assert_success
}

@test "takes no registry port for an image's tag" {
  fake_actions
  with_hook "${TRIVY/aquasec\/trivy:0.77.0/localhost:5000\/trivy}"
  run "$LINT"
  assert_success
}

@test "takes a frozen rev by the release in its comment" {
  fake_actions
  with_hook "${ZIZMOR/rev: v1.33.1/rev: 0123456789abcdef0123456789abcdef01234567  # frozen: v1.33.1}"
  run "$LINT"
  assert_success

  with_hook "${ZIZMOR/rev: v1.33.1/rev: 0123456789abcdef0123456789abcdef01234567  # frozen: v1.33.0}"
  run "$LINT"
  assert_failure
  assert_output --partial 'the hook runs v1.33.0, its action pins 1.33.1'
}

@test "leaves the version of a check without a pin alone" {
  fake_actions
  with_hook '  - repo: https://github.com/koalaman/shellcheck-precommit
    rev: v0.1.0
    hooks:
      - id: shellcheck
        alias: lint-shell
        always_run: true
        pass_filenames: false'
  run "$LINT"
  assert_success
}

@test "fails when the action's pin can't be read" {
  fake_actions
  : > "$BATS_TEST_TMPDIR/actions/scan-workflows/action.yml"
  with_hook "$ZIZMOR"
  run "$LINT"
  assert_failure
  assert_output --partial "scan-workflows (zizmor): can't read the version"
}

@test "fails on a config file the hook doesn't read" {
  fake_actions
  mkdir -p .github/configs
  : > .github/configs/zizmor.yml
  with_hook "$ZIZMOR"
  run "$LINT"
  assert_failure
  assert_output --partial "scan-workflows (zizmor): the repository has .github/configs/zizmor.yml and the hook doesn't read it"
}

@test "fails on a config file the repository doesn't have" {
  fake_actions
  with_hook "$ZIZMOR
        args: [--config, .github/configs/zizmor.yml]"
  run "$LINT"
  assert_failure
  assert_output --partial "scan-workflows (zizmor): the hook reads .github/configs/zizmor.yml, which the repository doesn't have"
}

@test "takes a config file given as --config=" {
  fake_actions
  mkdir -p .github/configs
  : > .github/configs/osv-scanner.toml
  with_hook '  - repo: https://github.com/google/osv-scanner
    rev: v2.8.0
    hooks:
      - id: osv-scanner-docker
        alias: scan-dependencies
        args: [scan, source, --recursive, --config=.github/configs/osv-scanner.toml, .]
        always_run: true
        pass_filenames: false'
  run "$LINT"
  assert_success
}

@test "holds trivy to both its files" {
  fake_actions
  mkdir -p .github/configs
  : > .github/configs/trivy.yaml
  : > .github/configs/.trivyignore
  with_hook "$TRIVY
        args: [--config, .github/configs/trivy.yaml]"
  run "$LINT"
  assert_failure
  assert_output --partial "the repository has .github/configs/.trivyignore and the hook doesn't read it"
  refute_output --partial 'trivy.yaml and'

  with_hook "$TRIVY
        args: [--config, .github/configs/trivy.yaml, --ignorefile, .github/configs/.trivyignore]"
  run "$LINT"
  assert_success
}

ACTIONS='  - repo: https://github.com/8bit-industries/actions
    rev: 1111111111111111111111111111111111111111
    hooks:
      - id: lint-markdown
      - id: lint-shell'

@test "passes the actions pinned at main, and leaves their hooks' settings alone" {
  fake_actions
  with_hook "$ACTIONS"
  ACTIONS_SHA=1111111111111111111111111111111111111111 run "$LINT"
  assert_success
}

@test "fails on the actions pinned behind main" {
  fake_actions
  with_hook "$ACTIONS"
  ACTIONS_SHA=2222222222222222222222222222222222222222 run "$LINT"
  assert_failure
  assert_output --partial 'https://github.com/8bit-industries/actions is pinned at 1111111111111111111111111111111111111111, main is 2222222222222222222222222222222222222222: pre-commit autoupdate --freeze --repo https://github.com/8bit-industries/actions'
}

@test "takes ACTIONS_SHA over git ls-remote" {
  fake_actions
  stub_script git <<< 'printf "2222222222222222222222222222222222222222\trefs/heads/main\n"'
  with_hook "$ACTIONS"
  ACTIONS_SHA=1111111111111111111111111111111111111111 run "$LINT"
  assert_success
  assert_output --partial "main's commit of https://github.com/8bit-industries/actions, from ACTIONS_SHA: 1111111111111111111111111111111111111111"
  run ! called 'git ls-remote'
}

@test "asks git ls-remote for main without ACTIONS_SHA" {
  fake_actions
  stub_script git <<< 'printf "1111111111111111111111111111111111111111\trefs/heads/main\n"'
  with_hook "$ACTIONS"
  run "$LINT"
  assert_success
  assert_output --partial 'from git ls-remote: 1111111111111111111111111111111111111111'
  called 'git ls-remote https://github.com/8bit-industries/actions refs/heads/main'
}

@test "fails when it can't learn main's commit" {
  fake_actions
  with_hook "$ACTIONS"
  run "$LINT"
  assert_failure
  assert_output --partial "can't learn main's commit of https://github.com/8bit-industries/actions"
}

# ── the globs a check leaves out ───────────────────────────────────────────

# The shell lint's own hook, without args.
SHELL_HOOK='  - repo: local
    hooks:
      - id: lint-shell
        name: shell
        language: script
        entry: lint.sh
        always_run: true
        pass_filenames: false'

@test "passes a hook that leaves out the globs the pipeline does" {
  with_hook "$SHELL_HOOK
        args: [vendor/**]"
  pipeline '' "      shell-exclude: |
        vendor/**"
  run "$BATS_TEST_DIRNAME/lint.sh"
  assert_success
}

@test "fails on a glob the pipeline leaves out and the hook doesn't" {
  with_hook "$SHELL_HOOK"
  pipeline '' "      shell-exclude: |
        vendor/**"
  run "$BATS_TEST_DIRNAME/lint.sh"
  assert_failure
  assert_output --partial "lint-shell: the pipeline leaves out vendor/** and the hook doesn't; add vendor/** to its args"
}

@test "fails on a glob the hook leaves out and the pipeline doesn't" {
  with_hook "$SHELL_HOOK
        args: [vendor/**]"
  run "$BATS_TEST_DIRNAME/lint.sh"
  assert_failure
  assert_output --partial 'lint-shell: the hook leaves out vendor/**, which the pipeline checks; remove vendor/** from its args'
}

@test "holds the shell tests and the dependency scan to their own excludes" {
  pipeline "      dependencies-exclude: node_modules/**" '' "$(test_job shell)
      shell-exclude: fixtures/**"
  local others=()
  for check in "${DEFAULTS[@]}"; do
    [[ $check == scan-dependencies ]] || others+=("$check")
  done
  hooks "${others[@]}" test-shell
  cat >> .pre-commit-config.yaml <<'YAML'
  - repo: https://github.com/8bit-industries/actions
    rev: 1111111111111111111111111111111111111111
    hooks:
      - id: test-shell
        args: [fixtures/**]
  - repo: local
    hooks:
      - id: osv-scanner
        alias: scan-dependencies
        name: dependencies
        language: system
        entry: osv-scanner
        args: [scan, source, "--x-exclude=g:node_modules/**", .]
        always_run: true
        pass_filenames: false
YAML
  ACTIONS_SHA=1111111111111111111111111111111111111111 run "$BATS_TEST_DIRNAME/lint.sh"
  assert_success
}

@test "holds the Python tests to the pipeline's python-exclude" {
  pipeline '' '' "$(test_job python)
      python-exclude: integration/**"
  hooks "${DEFAULTS[@]}" test-python
  run "$BATS_TEST_DIRNAME/lint.sh"
  assert_failure
  assert_output --partial "test-python: the pipeline leaves out integration/** and the hook doesn't; add integration/** to its args"
}

# ── the template ────────────────────────────────────────────────────────────

@test "the template passes, against the versions the actions really pin" {
  pipeline '' '' "$(test_job shell python node)"
  sed 's/<a commit of main>/1111111111111111111111111111111111111111/' \
    "$BATS_TEST_DIRNAME/template.pre-commit-config.yaml" > .pre-commit-config.yaml
  mkdir -p .github/configs
  touch .github/configs/{trivy.yaml,.trivyignore,zizmor.yml,osv-scanner.toml,actionlint.yaml,ruff.toml}
  ACTIONS_SHA=1111111111111111111111111111111111111111 run "$BATS_TEST_DIRNAME/lint.sh"
  assert_success
}

@test "knows the actions by an SSH URL too, and holds that pin to main" {
  pipeline
  hooks "${DEFAULTS[@]}"
  cat >> .pre-commit-config.yaml <<'YAML'
  - repo: git@github.com:8bit-industries/actions.git
    rev: abcdef0123456789abcdef0123456789abcdef01
    hooks:
      - id: scan-secrets
YAML
  ACTIONS_SHA=fedcba9876543210fedcba9876543210fedcba98 run "$BATS_TEST_DIRNAME/lint.sh"
  assert_failure
  assert_output --partial 'is pinned at abcdef0123456789abcdef0123456789abcdef01, main is fedcba9876543210fedcba9876543210fedcba98'
  refute_output --partial 'a push checks only the changed files'
}

@test "doesn't compare the pins of a pipeline that runs a copy of the actions" {
  pipeline
  hooks "${DEFAULTS[@]}"
  cat >> .pre-commit-config.yaml <<'YAML'
  - repo: https://github.com/8bit-industries/actions
    rev: abcdef0123456789abcdef0123456789abcdef01
    hooks:
      - id: scan-secrets
YAML
  ACTIONS_COPY=true ACTIONS_SHA=fedcba9876543210fedcba9876543210fedcba98 run "$BATS_TEST_DIRNAME/lint.sh"
  assert_success
  assert_output --partial 'runs a copy of the actions'
}
