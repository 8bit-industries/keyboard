#!/usr/bin/env bats
# install.sh: shellcheck's release in the tool cache, once per version,
# refused unless its sha256 matches.

setup() {
  load ../../../tests/helper
  export RUNNER_TOOL_CACHE="$BATS_TEST_TMPDIR/tool-cache"
  export SHELLCHECK_VERSION=v9.9.9
  dir="$RUNNER_TOOL_CACHE/shellcheck/v9.9.9"
  # The release as a tarball holds it: shellcheck-<version>/shellcheck.
  release="$BATS_TEST_TMPDIR/release"
  mkdir -p "$release/shellcheck-$SHELLCHECK_VERSION"
  printf '#!/bin/sh\necho fake\n' > "$release/shellcheck-$SHELLCHECK_VERSION/shellcheck"
  chmod +x "$release/shellcheck-$SHELLCHECK_VERSION/shellcheck"
  tar -cJf "$BATS_TEST_TMPDIR/release.tar.xz" -C "$release" "shellcheck-$SHELLCHECK_VERSION"
  SHELLCHECK_SHA256=$(sha256sum "$BATS_TEST_TMPDIR/release.tar.xz" | cut -d' ' -f1)
  export SHELLCHECK_SHA256
  # curl writes the fixture where -o says.
  stub_script curl << STUB
while [ "\$#" -gt 0 ]; do
  if [ "\$1" = -o ]; then cp $(printf '%q' "$BATS_TEST_TMPDIR/release.tar.xz") "\$2"; fi
  shift
done
STUB
}

@test "downloads the pinned release and puts it on the PATH" {
  run "$BATS_TEST_DIRNAME/install.sh"
  assert_success
  called "curl -fsSL https://github.com/koalaman/shellcheck/releases/download/v9.9.9/shellcheck-v9.9.9.linux.x86_64.tar.xz"
  run cat "$GITHUB_PATH"
  assert_output "$dir"
  [ -x "$dir/shellcheck" ]
}

@test "downloads nothing when the tool cache holds this version" {
  run "$BATS_TEST_DIRNAME/install.sh"
  : > "$CALLS"
  run "$BATS_TEST_DIRNAME/install.sh"
  assert_success
  assert_output --partial 'shellcheck v9.9.9: installed already.'
  run cat "$CALLS"
  assert_output ''
}

@test "refuses a download whose sha256 differs, before unpacking it" {
  SHELLCHECK_SHA256=0000000000000000000000000000000000000000000000000000000000000000 \
    run "$BATS_TEST_DIRNAME/install.sh"
  assert_failure
  [ ! -e "$dir" ]
  run cat "$GITHUB_PATH"
  assert_output ''
}
