#!/usr/bin/env bats
# lockfile.sh: fails when osv-scanner wrote no SARIF, as without a lockfile.

setup() {
  load ../../../tests/helper
  export SARIF="$BATS_TEST_TMPDIR/osv-scanner.sarif"
}

@test "passes when osv-scanner wrote its SARIF" {
  echo '{}' > "$SARIF"
  run "$BATS_TEST_DIRNAME/lockfile.sh"
  assert_success
}

@test "fails when it wrote none, as without a lockfile" {
  run "$BATS_TEST_DIRNAME/lockfile.sh"
  assert_failure
  assert_output --partial 'osv-scanner found no lockfile'
}
