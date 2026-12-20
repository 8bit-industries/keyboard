#!/usr/bin/env bats
# scan.sh: which rules opengrep runs with, for the languages the repository holds.

setup() {
  load ../../../tests/helper
  export RULES_COMMIT=0123456789abcdef0123456789abcdef01234567
  # The rules repository as codeload serves it: one top folder, then a pack
  # per language, with rules, their test files and non-security rules.
  rules="$BATS_TEST_TMPDIR/rules/opengrep-rules-$RULES_COMMIT"
  mkdir -p "$rules/bash/lang/security" "$rules/bash/lang/best-practice" "$rules/python/lang/security"
  touch "$rules/bash/lang/security/eval.yaml" "$rules/bash/lang/security/eval.bash" \
    "$rules/bash/lang/security/pipe.yml" "$rules/bash/lang/security/pipe.test.yml" \
    "$rules/bash/lang/security/case.test.yaml" "$rules/bash/lang/best-practice/cat.yaml" \
    "$rules/python/lang/security/exec.yaml"
  mkdir -p "$rules/yaml/github-actions/security"
  touch "$rules/yaml/github-actions/security/third-party-action-not-pinned-to-commit-sha.yml" \
    "$rules/yaml/github-actions/security/run-shell-injection.yaml"
  tar -czf "$BATS_TEST_TMPDIR/rules.tar.gz" -C "$BATS_TEST_TMPDIR/rules" "opengrep-rules-$RULES_COMMIT"
  stub_script curl <<< "cat $(printf '%q' "$BATS_TEST_TMPDIR/rules.tar.gz")"
  stub opengrep
  new_repo
}

selected() { (cd "$RUNNER_TEMP/opengrep-security" && find . -type f | sort); }

@test "runs the security rules of the packs the repository's languages need" {
  commit one run.sh
  run "$BATS_TEST_DIRNAME/scan.sh"
  assert_success
  assert_output --partial 'Rule packs: bash'
  called "opengrep scan --error --config $RUNNER_TEMP/opengrep-security ."
  run selected
  assert_output $'./bash/lang/security/eval.yaml\n./bash/lang/security/pipe.yml'
}

@test "a script without an extension counts by its shebang" {
  mkdir bin
  printf '#!/usr/bin/env bash\necho hi\n' > bin/deploy
  git add bin/deploy
  git commit -qm deploy
  run "$BATS_TEST_DIRNAME/scan.sh"
  assert_output --partial 'Rule packs: bash'
}

@test "a .github/configs/opengrep/ without rules is left out" {
  commit one run.sh .github/configs/opengrep/README.md
  run "$BATS_TEST_DIRNAME/scan.sh"
  assert_success
  run cat "$CALLS"
  refute_output --partial '--config .github/configs/opengrep'
}

@test "adds the repository's own rules from .github/configs/opengrep/" {
  commit one run.sh .github/configs/opengrep/own.yaml
  run "$BATS_TEST_DIRNAME/scan.sh"
  called "--config $RUNNER_TEMP/opengrep-security --config .github/configs/opengrep ."
}

@test "a pack per language, and yaml for the repository's YAML" {
  commit one run.sh app.py ci.yml
  run "$BATS_TEST_DIRNAME/scan.sh"
  assert_output --partial 'Rule packs: bash python yaml'
}

@test "passes without running opengrep when no language has rules" {
  commit one notes.txt
  run "$BATS_TEST_DIRNAME/scan.sh"
  assert_success
  assert_output --partial 'No rules apply'
  refute called 'opengrep scan'
}

@test "fails when opengrep finds something" {
  stub opengrep 1
  commit one run.sh
  run "$BATS_TEST_DIRNAME/scan.sh"
  assert_failure
}

@test "leaves out the pinning rule, which the workflow scan checks" {
  commit one ci.yml
  run "$BATS_TEST_DIRNAME/scan.sh"
  assert_success
  run selected
  assert_output './yaml/github-actions/security/run-shell-injection.yaml'
}

@test "on a machine, without RUNNER_TEMP, works in a folder of its own and removes it" {
  commit one run.sh
  run env -u RUNNER_TEMP "$BATS_TEST_DIRNAME/scan.sh"
  assert_success
  called "opengrep scan --error --config /tmp"
  refute called "$RUNNER_TEMP"
}

@test "fails, saying so, when opengrep is not installed" {
  commit one run.sh
  rm "$STUBS/opengrep"
  run env PATH="$STUBS:/usr/bin:/bin" "$BATS_TEST_DIRNAME/scan.sh"
  assert_failure
  assert_output --partial 'opengrep is not installed'
}

@test "writes a copy of the findings as SARIF when SARIF names a file" {
  commit one run.sh
  SARIF="$RUNNER_TEMP/code.sarif" run "$BATS_TEST_DIRNAME/scan.sh"
  assert_success
  called "opengrep scan --error --sarif-output=$RUNNER_TEMP/code.sarif --config $RUNNER_TEMP/opengrep-security ."
}

@test "cuts the rules' folder off the ids in the SARIF, and keeps opengrep's exit status" {
  commit one run.sh
  # An opengrep that finds one rule of the selected packs and one of the
  # repository's own, and writes them where --sarif-output says.
  stub_script opengrep <<'STUB'
for arg; do [[ $arg == --sarif-output=* ]] && out=${arg#--sarif-output=}; done
cat > "$out" << 'JSON'
{"runs":[{"tool":{"driver":{"rules":[{"id":"opt.actions-runner._work._temp.opengrep-security.bash.lang.security.eval"},{"id":"github.configs.opengrep.no-curl"}]}},
 "results":[{"ruleId":"opt.actions-runner._work._temp.opengrep-security.bash.lang.security.eval"},{"ruleId":"github.configs.opengrep.no-curl"}]}]}
JSON
exit 1
STUB
  SARIF="$RUNNER_TEMP/code.sarif" run "$BATS_TEST_DIRNAME/scan.sh"
  assert_failure 1
  run jq -c '[.runs[0].results[].ruleId, .runs[0].tool.driver.rules[].id]' "$RUNNER_TEMP/code.sarif"
  assert_output '["bash.lang.security.eval","no-curl","bash.lang.security.eval","no-curl"]'
}

@test "a .ts file loads the javascript rules too, a .tfvars the terraform ones, and generic always" {
  mkdir -p "$rules/javascript/lang/security" "$rules/terraform/lang/security" "$rules/generic/secrets/security"
  touch "$rules/javascript/lang/security/child.yaml" "$rules/terraform/lang/security/s3.yaml" \
    "$rules/generic/secrets/security/key.yaml"
  tar -czf "$BATS_TEST_TMPDIR/rules.tar.gz" -C "$BATS_TEST_TMPDIR/rules" "opengrep-rules-$RULES_COMMIT"
  commit one src/app.ts prod.tfvars
  run "$BATS_TEST_DIRNAME/scan.sh"
  assert_output --partial 'Rule packs: javascript terraform typescript generic'
  run selected
  assert_output $'./generic/secrets/security/key.yaml\n./javascript/lang/security/child.yaml\n./terraform/lang/security/s3.yaml'
}
