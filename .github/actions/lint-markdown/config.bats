#!/usr/bin/env bats
# config.sh: the repository's markdownlint config, put where the tool reads it.

setup() {
  load ../../../tests/helper
  new_repo
}

@test "puts the repository's config at the root" {
  mkdir -p .github/configs
  printf 'config:\n  MD013: false\n' > .github/configs/.markdownlint-cli2.yaml
  run "$BATS_TEST_DIRNAME/config.sh"
  assert_success
  cmp .github/configs/.markdownlint-cli2.yaml .markdownlint-cli2.yaml
}

@test "leaves the style alone without a config of the repository" {
  run "$BATS_TEST_DIRNAME/config.sh"
  assert_success
  assert_output --partial 'the 8bit style alone'
  [ ! -e .markdownlint-cli2.yaml ]
}

@test "fails when the repository has a config at its root too" {
  mkdir -p .github/configs
  printf 'config: {}\n' > .github/configs/.markdownlint-cli2.yaml
  printf 'config: {}\n' > .markdownlint-cli2.yaml
  run "$BATS_TEST_DIRNAME/config.sh"
  assert_failure
  assert_output --partial 'two markdownlint configs'
}
