#!/usr/bin/env bats
# prepare.sh: osv-scanner's arguments, one per line, in the step's output.

setup() {
  load ../../../tests/helper
  cd "$BATS_TEST_TMPDIR" || return 1
}

# args: the scan-args the step wrote, without the heredoc's markers.
args() {
  local delimiter
  delimiter=$(sed -n 's/^scan-args<<//p' "$GITHUB_OUTPUT")
  sed -n "/^scan-args<<$delimiter\$/,/^$delimiter\$/p" "$GITHUB_OUTPUT" | sed '1d;$d'
}

@test "scans the whole repository with osv-scanner's defaults" {
  EXCLUDE="" run "$BATS_TEST_DIRNAME/prepare.sh"
  assert_success
  run args
  assert_output $'--recursive\n--format=sarif\n--output-file=osv-scanner.sarif\n./'
}

@test "passes the repository's config when it has one" {
  mkdir -p .github/configs
  touch .github/configs/osv-scanner.toml
  EXCLUDE="" run "$BATS_TEST_DIRNAME/prepare.sh"
  run args
  assert_output $'--recursive\n--format=sarif\n--output-file=osv-scanner.sarif\n--config=.github/configs/osv-scanner.toml\n./'
}

@test "leaves out each glob, skipping blank lines, and scans ./ last" {
  EXCLUDE=$'**/examples/**\n\nvendor' run "$BATS_TEST_DIRNAME/prepare.sh"
  run args
  assert_output $'--recursive\n--format=sarif\n--output-file=osv-scanner.sarif\n--x-exclude=g:**/examples/**\n--x-exclude=g:vendor\n./'
}

@test "a glob that reads EOF stays a glob" {
  EXCLUDE=$'EOF\nvendor' run "$BATS_TEST_DIRNAME/prepare.sh"
  run args
  assert_output $'--recursive\n--format=sarif\n--output-file=osv-scanner.sarif\n--x-exclude=g:EOF\n--x-exclude=g:vendor\n./'
}
