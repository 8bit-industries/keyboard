#!/usr/bin/env bats
# hook.sh: the secret scan before a push. docker is a stub.

setup() {
  load ../../../tests/helper
  new_repo
  commit first a.txt
  stub docker
}

@test "scans the commits of the push, with the image at the action's release" {
  PRE_COMMIT_FROM_REF=aaa PRE_COMMIT_TO_REF=bbb run "$BATS_TEST_DIRNAME/hook.sh"
  assert_success
  called "docker run --rm"
  called "docker.io/zricethezav/gitleaks:v8.30.1@sha256:"
  called "git --redact --verbose --log-opts=aaa..bbb"
}

@test "run by hand, scans the commits no remote branch has" {
  run "$BATS_TEST_DIRNAME/hook.sh"
  assert_success
  called "--log-opts=HEAD --not --remotes"
}

@test "reads the repository's config when it has one" {
  mkdir -p .github/configs
  touch .github/configs/.gitleaks.toml
  run "$BATS_TEST_DIRNAME/hook.sh"
  called "--config .github/configs/.gitleaks.toml"
}

@test "mounts the repository and its git folder at their own paths" {
  run "$BATS_TEST_DIRNAME/hook.sh"
  repo=$(pwd -P)
  called "-v $repo:$repo:ro,z -v $repo/.git:$repo/.git:ro,z -w $repo"
}

@test "keeps gitleaks' exit code" {
  stub docker 1
  run "$BATS_TEST_DIRNAME/hook.sh"
  assert_failure
}

@test "fails when git failed in the container, though gitleaks exits 0" {
  stub_script docker <<'STUB'
echo 'ERR [git] fatal: detected dubious ownership in repository'
echo 'ERR failed to scan Git repository error="stderr is not empty"'
echo 'INF 0 commits scanned.'
exit 0
STUB
  run "$BATS_TEST_DIRNAME/hook.sh"
  assert_failure
  assert_output --partial 'git failed in the container, so no commit was scanned'
}

@test "fails without Docker, saying so" {
  rm "$STUBS/docker"
  run env PATH="$STUBS" /bin/bash "$BATS_TEST_DIRNAME/hook.sh"
  assert_failure
  assert_output --partial 'the secret scan needs Docker'
}

@test "the image is the release the action pins" {
  pinned=$(sed -nE 's/.*GITLEAKS_VERSION:[[:space:]]*"?([^"[:space:]]+).*/\1/p' "$BATS_TEST_DIRNAME/action.yml")
  grep -qF "zricethezav/gitleaks:v$pinned@" "$BATS_TEST_DIRNAME/hook.sh"
}
