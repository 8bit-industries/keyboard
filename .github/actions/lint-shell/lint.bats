#!/usr/bin/env bats
# lint.sh: which files shellcheck is given, and with which config.

setup() {
  load ../../../tests/helper
  stub shellcheck
  new_repo
  commit one a.sh b.bash c.bats notes.txt
  printf '#!/usr/bin/env bash\necho hi\n' > tool
  printf '#!/usr/bin/env python3\nprint()\n' > script.py
  git add tool script.py
  git commit -qm two
}

@test "lints *.sh, *.bash, *.bats and files with a shell shebang, nothing else" {
  EXCLUDE="" run "$BATS_TEST_DIRNAME/lint.sh"
  assert_success
  called 'shellcheck --severity warning a.sh b.bash c.bats tool'
  run cat "$CALLS"
  refute_output --partial 'notes.txt'
  refute_output --partial 'script.py'
}

@test "leaves out each exclude glob" {
  EXCLUDE=$'b.bash\n\n' run "$BATS_TEST_DIRNAME/lint.sh"
  called 'shellcheck --severity warning a.sh c.bats tool'
}

@test "leaves out each glob given as an argument, as the hook passes them" {
  EXCLUDE="" run "$BATS_TEST_DIRNAME/lint.sh" b.bash
  called 'shellcheck --severity warning a.sh c.bats tool'
}

@test "uses .github/configs/.shellcheckrc only when it exists" {
  EXCLUDE="" run "$BATS_TEST_DIRNAME/lint.sh"
  run cat "$CALLS"
  refute_output --partial '--rcfile'
  : > "$CALLS"
  mkdir -p .github/configs
  touch .github/configs/.shellcheckrc
  EXCLUDE="" run "$BATS_TEST_DIRNAME/lint.sh"
  called 'shellcheck --severity warning --rcfile .github/configs/.shellcheckrc a.sh'
}

@test "passes without shell scripts, and runs no shellcheck" {
  EXCLUDE=$'*.sh\n*.bash\n*.bats\ntool' run "$BATS_TEST_DIRNAME/lint.sh"
  assert_success
  assert_output --partial 'No shell scripts to lint.'
  run cat "$CALLS"
  assert_output ''
}

@test "fails when shellcheck finds something" {
  stub shellcheck 1
  EXCLUDE="" run "$BATS_TEST_DIRNAME/lint.sh"
  assert_failure
}

@test "without SARIF runs shellcheck once" {
  EXCLUDE="" run "$BATS_TEST_DIRNAME/lint.sh"
  assert_equal "$(wc -l < "$CALLS")" 1
}

# A shellcheck that finds one warning, in its own output and as json1.
finds_one() {
  stub_script shellcheck <<'STUB'
if [[ " $* " == *" --format json1 "* ]]; then
  echo '{"comments":[{"file":"a.sh","line":2,"column":1,"endLine":2,"endColumn":5,"level":"style","code":2086,"message":"Double quote"}]}'
fi
exit 1
STUB
}

@test "with SARIF writes the findings as SARIF too, and still fails" {
  finds_one
  EXCLUDE="" SARIF="$BATS_TEST_TMPDIR/shell.sarif" run "$BATS_TEST_DIRNAME/lint.sh"
  assert_failure 1
  called 'shellcheck --severity warning --format json1 a.sh'
  run jq -c '.runs[0].results[0] | [.ruleId, .level, .message.text, .locations[0].physicalLocation.artifactLocation.uri, .locations[0].physicalLocation.region.startLine]' "$BATS_TEST_TMPDIR/shell.sarif"
  assert_output '["SC2086","note","Double quote","a.sh",2]'
}

@test "with SARIF writes none when shellcheck itself fails" {
  stub shellcheck 3
  EXCLUDE="" SARIF="$BATS_TEST_TMPDIR/shell.sarif" run "$BATS_TEST_DIRNAME/lint.sh"
  assert_failure 3
  [ ! -e "$BATS_TEST_TMPDIR/shell.sarif" ]
}
