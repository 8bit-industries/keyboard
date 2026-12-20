#!/usr/bin/env bats
# detect-changes.sh: what counts as changed, for each event.

# A repository of two commits: the first under src/ and docs/, the second
# under docs/ only.
setup() {
  load ../../../tests/helper
  new_repo
  commit one src/app.sh docs/readme.md
  first=$(git rev-parse HEAD)
  commit two docs/readme.md
}

# detect <event> <before> <paths>: runs the detection in the repository.
detect() {
  EVENT=$1 BEFORE=$2 PATHS=$3 run "$BATS_TEST_DIRNAME/detect-changes.sh"
}

@test "a push that changed a path is detected, and lists the file" {
  detect push "$first" 'docs/**'
  assert_success
  outputs detected true
  assert_output --partial 'docs/readme.md'
}

@test "a push that changed none of the paths is not" {
  detect push "$first" 'src/**'
  assert_success
  outputs detected false
}

@test "a pull request compares its merge commit with the first parent" {
  detect pull_request "" 'docs/**'
  outputs detected true
  : > "$GITHUB_OUTPUT"
  detect pull_request "" 'src/**'
  outputs detected false
}

@test "a manual run counts as changed" {
  detect workflow_dispatch "" 'nothing/**'
  outputs detected true
  assert_output --partial 'a manual run counts as changed'
}

@test "a new branch, before all zeros, counts as changed" {
  detect push 0000000000000000000000000000000000000000 'src/**'
  outputs detected true
  assert_output --partial 'a new branch has no tip before the push'
}

@test "a scheduled run counts as changed" {
  detect schedule "" 'src/**'
  outputs detected true
  assert_output --partial 'a schedule run counts as changed'
}

@test "a merge queue compares HEAD with its base_sha, as a rebased one needs" {
  MERGE_BASE=$first detect merge_group "" 'src/**'
  outputs detected false
  # Rebased: two commits of the queue's change on its base, src/ in the
  # first, so HEAD^1 alone would miss it.
  base=$(git rev-parse HEAD)
  commit three src/app.sh
  commit four docs/readme.md
  MERGE_BASE=$base detect merge_group "" 'src/**'
  outputs detected true
}

@test "a merge queue whose base the clone lacks counts as changed" {
  MERGE_BASE=deadbeefdeadbeefdeadbeefdeadbeefdeadbeef detect merge_group "" 'src/**'
  outputs detected true
  assert_output --partial "the merge queue's base is not in the clone"
}

@test "a pull_request_target run counts as changed: its HEAD is the base" {
  detect pull_request_target "" 'src/**'
  outputs detected true
  assert_output --partial 'checks out the base, not the change'
}

@test "a tip the clone lacks, as after a force push, counts as changed" {
  detect push deadbeefdeadbeefdeadbeefdeadbeefdeadbeef 'src/**'
  outputs detected true
  assert_output --partial 'not in the clone'
}

@test "a repository's first commit counts as changed" {
  git checkout -q --detach "$first"
  detect pull_request "" 'src/**'
  outputs detected true
  assert_output --partial 'no earlier commit'
}

@test "blank paths are an error" {
  detect push "$first" $'  \n\t'
  assert_failure
  assert_output --partial 'no paths given'
}

@test "a path git rejects fails, and writes no output" {
  detect pull_request "" '/outside/**'
  assert_failure
  run cat "$GITHUB_OUTPUT"
  assert_output ''
}
