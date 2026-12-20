#!/usr/bin/env bats
# security-gate.sh: the verdict on the needs context of the gate.

setup() {
  load ../../../tests/helper
}

# gate <detected> <job>=<result>...: runs the gate on those results.
gate() {
  local detected=$1 needs='{}' pair
  shift
  for pair in "$@"; do
    needs=$(jq -c --arg j "${pair%%=*}" --arg r "${pair#*=}" '. + {($j): {result: $r, outputs: {}}}' <<< "$needs")
  done
  NEEDS=$needs DETECTED=$detected run "$BATS_TEST_DIRNAME/security-gate.sh"
}

@test "passes when every job succeeded" {
  gate true detect-changes=success scan=success lint=success
  assert_success
  assert_output --partial 'every check of the change succeeded'
}

@test "passes skipped checks when nothing changed" {
  gate false detect-changes=success scan=skipped lint=skipped
  assert_success
  assert_output --partial 'nothing under the paths changed'
}

@test "fails a check skipped although the paths changed" {
  gate true detect-changes=success scan=skipped lint=success
  assert_failure
  assert_output --partial '::error::scan: skipped although the paths changed'
}

@test "fails a failed or cancelled job, and does not blame a job skipped after it" {
  gate true detect-changes=success scan=failure lint=cancelled test=skipped
  assert_failure
  assert_output --partial '::error::scan: failure'
  assert_output --partial '::error::lint: cancelled'
  refute_output --partial '::error::test'
}

@test "fails when detect-changes failed, was skipped, or gave no output" {
  gate "" detect-changes=failure scan=skipped
  assert_failure
  gate "" detect-changes=skipped scan=skipped
  assert_failure
  gate "" detect-changes=success scan=skipped
  assert_failure
  assert_output --partial 'no detected output'
}

@test "fails when it does not need detect-changes" {
  gate true scan=success
  assert_failure
  assert_output --partial 'must need the detect-changes job'
}
