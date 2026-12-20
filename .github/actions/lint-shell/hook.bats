#!/usr/bin/env bats
# hook.sh: the shell lint as a pre-commit hook, with shellcheck's image.
# docker is a stub.

setup() {
  load ../../../tests/helper
  new_repo
  stub docker
}

@test "runs lint.sh's shellcheck in the image, over the repository" {
  commit init a.sh
  mkdir -p .github/configs
  : > .github/configs/.shellcheckrc
  run "$BATS_TEST_DIRNAME/hook.sh"
  assert_success
  called "docker run --rm -v $PWD:/mnt:ro,z -w /mnt docker.io/koalaman/shellcheck:v0.12.0@sha256:58f379f5dc85dd049c9795f66706745f7cf9c8638f5149f4a5b87c0d42de4149 --severity warning --rcfile .github/configs/.shellcheckrc a.sh"
}

@test "leaves out the globs given as its args" {
  commit init a.sh vendor/b.sh
  run "$BATS_TEST_DIRNAME/hook.sh" 'vendor/**'
  assert_success
  called 'shellcheck:v0.12.0@sha256:58f379f5dc85dd049c9795f66706745f7cf9c8638f5149f4a5b87c0d42de4149 --severity warning a.sh'
  run ! called 'vendor/b.sh'
}

@test "keeps the lint's exit code" {
  commit init a.sh
  stub docker 1
  run "$BATS_TEST_DIRNAME/hook.sh"
  assert_failure 1
}

@test "pins the image at the release the action installs" {
  version=$(sed -nE 's/^[[:space:]]*SHELLCHECK_VERSION:[[:space:]]*([^[:space:]]+).*/\1/p' "$BATS_TEST_DIRNAME/action.yml")
  [ -n "$version" ]
  commit init a.sh
  run "$BATS_TEST_DIRNAME/hook.sh"
  assert_success
  called "docker.io/koalaman/shellcheck:$version@sha256:"
}
