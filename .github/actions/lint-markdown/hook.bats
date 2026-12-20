#!/usr/bin/env bats
# hook.sh: the markdown lint as a pre-commit hook. npx is a stub.

setup() {
  load ../../../tests/helper
  new_repo
  stub npx
}

@test "runs markdownlint-cli2 at the action's version, on top of the 8bit style" {
  run "$BATS_TEST_DIRNAME/hook.sh"
  assert_success
  called "npx --yes markdownlint-cli2@0.24.2 --config $BATS_TEST_DIRNAME/../../configs/markdownlint/8bit.markdownlint-cli2.yaml **/*.{md,markdown}"
}

@test "reads the repository's config, and leaves no copy behind" {
  mkdir -p .github/configs
  printf 'config: {}\n' > .github/configs/.markdownlint-cli2.yaml
  stub_script npx <<< "cp .markdownlint-cli2.yaml $(printf '%q' "$BATS_TEST_TMPDIR/seen")"
  run "$BATS_TEST_DIRNAME/hook.sh"
  assert_success
  [ -f "$BATS_TEST_TMPDIR/seen" ]
  [ ! -e .markdownlint-cli2.yaml ]
}

@test "keeps the lint's exit code" {
  stub npx 1
  run "$BATS_TEST_DIRNAME/hook.sh"
  assert_failure
}

@test "runs the markdownlint-cli2 of the action's pinned release" {
  release=$(sed -nE 's/^version=.*# markdownlint-cli2-action (v[0-9.]+).*/\1/p' "$BATS_TEST_DIRNAME/hook.sh")
  [ -n "$release" ]
  grep -qE "DavidAnson/markdownlint-cli2-action@[0-9a-f]+ # $release\$" "$BATS_TEST_DIRNAME/action.yml"
}
