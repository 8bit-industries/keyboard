#!/usr/bin/env bats
# release.sh: the gh calls that check the tag and create the release.

# A stub's script is given in single quotes: it expands when the stub runs.
# shellcheck disable=SC2016

setup() {
  load ../../../tests/helper
  export GITHUB_SHA=abc123 TAG=v1.2.0 GH_REPO=acme/widgets
  mkdir -p "$BATS_TEST_TMPDIR/dist"
  export DIRECTORY="$BATS_TEST_TMPDIR/dist"
  # The tag does not exist yet; creating the release succeeds.
  stub_script gh <<< '[[ $1 == api ]] && { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }; exit 0'
}

@test "releases every file of the directory, with generated notes" {
  touch "$DIRECTORY/app.apk" "$DIRECTORY/app.sha256"
  run "$BATS_TEST_DIRNAME/release.sh"
  assert_success
  called "gh api repos/acme/widgets/git/ref/tags/v1.2.0"
  called "gh release create v1.2.0 $DIRECTORY/app.apk $DIRECTORY/app.sha256 --target abc123 --title v1.2.0 --generate-notes"
}

@test "marks a prerelease and takes a title" {
  touch "$DIRECTORY/app.apk"
  PRERELEASE=true RELEASE_TITLE="App 1.2.0" run "$BATS_TEST_DIRNAME/release.sh"
  assert_success
  called "--title App 1.2.0 --generate-notes --prerelease"
}

@test "leaves a subdirectory out" {
  touch "$DIRECTORY/app.apk"
  mkdir "$DIRECTORY/logs"
  run "$BATS_TEST_DIRNAME/release.sh"
  refute called "$DIRECTORY/logs"
}

@test "fails on a directory without files" {
  mkdir "$DIRECTORY/logs"
  run "$BATS_TEST_DIRNAME/release.sh"
  assert_failure
  assert_output --partial 'holds no files to release'
}

@test "fails when the tag exists, before creating anything" {
  touch "$DIRECTORY/app.apk"
  stub gh
  run "$BATS_TEST_DIRNAME/release.sh"
  assert_failure
  assert_output --partial 'The tag v1.2.0 exists already'
  refute called "gh release create"
}

@test "fails when GitHub cannot say whether the tag exists" {
  touch "$DIRECTORY/app.apk"
  stub_script gh <<< 'echo "gh: Bad credentials (HTTP 401)" >&2; exit 1'
  run "$BATS_TEST_DIRNAME/release.sh"
  assert_failure
  assert_output --partial 'Could not check whether the tag v1.2.0 exists'
}

@test "fails when gh release create does" {
  touch "$DIRECTORY/app.apk"
  stub_script gh <<< '[[ $1 == api ]] && { echo "HTTP 404" >&2; exit 1; }; exit 1'
  run "$BATS_TEST_DIRNAME/release.sh"
  assert_failure
}
