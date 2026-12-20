#!/usr/bin/env bats
# install.sh: opengrep through its own install script, at a pinned commit.

setup() {
  load ../../../tests/helper
  export HOME="$BATS_TEST_TMPDIR/home"
  export OPENGREP_COMMIT=0123456789abcdef0123456789abcdef01234567 OPENGREP_VERSION=v9.9.9
  # curl serves a fake install script, which logs how it was run.
  stub_script curl << STUB
while [ "\$#" -gt 0 ]; do
  if [ "\$1" = -o ]; then
    printf '%s\n' 'printf "%s\\n" "install.sh \$*" >> $(printf '%q' "$CALLS")' > "\$2"
  fi
  shift
done
STUB
}

@test "runs the install script of the pinned commit, with signatures checked" {
  run "$BATS_TEST_DIRNAME/install.sh"
  assert_success
  called "curl -fsSL https://raw.githubusercontent.com/opengrep/opengrep/0123456789abcdef0123456789abcdef01234567/install.sh"
  called "install.sh -v v9.9.9 --verify-signatures"
}

@test "puts the pinned release on the PATH, installed under a home of the job's own" {
  stub_script curl << STUB
while [ "\$#" -gt 0 ]; do
  if [ "\$1" = -o ]; then
    printf '%s\n' 'printf "%s\\n" "install.sh HOME=\$HOME" >> $(printf '%q' "$CALLS")' > "\$2"
  fi
  shift
done
STUB
  run "$BATS_TEST_DIRNAME/install.sh"
  called "install.sh HOME=$RUNNER_TEMP/opengrep"
  run cat "$GITHUB_PATH"
  assert_output "$RUNNER_TEMP/opengrep/.opengrep/cli/v9.9.9"
}

@test "fails when the install script fails" {
  stub_script curl << 'STUB'
while [ "$#" -gt 0 ]; do
  if [ "$1" = -o ]; then printf 'exit 3\n' > "$2"; fi
  shift
done
STUB
  run "$BATS_TEST_DIRNAME/install.sh"
  assert_failure
  run cat "$GITHUB_PATH"
  assert_output ''
}
