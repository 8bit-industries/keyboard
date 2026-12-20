#!/usr/bin/env bats
# gitleaks-license.sh: the walkthrough run with --yes, which asks nothing.
# The key comes from the exported GITLEAKS_LICENSE and goes to the
# organisation secret through gh, on its stdin. gh is a stub.

# A stub's script is given in single quotes: it expands when the stub runs.
# shellcheck disable=SC2016

setup() {
  load ../../../tests/helper
  export GH_SECRETS="$BATS_TEST_TMPDIR/secrets" GH_SCOPES="'repo', 'admin:org'" GH_OWNER=acme
  export STDIN_FILE="$BATS_TEST_TMPDIR/stdin"
  : > "$GH_SECRETS"
  # gh: signed in with GH_SCOPES, an organisation holding the secrets listed
  # in GH_SECRETS, and a set that keeps what it reads from stdin.
  stub_script gh <<'STUB'
case "$1 $2" in
  "auth status") echo "Token scopes: $GH_SCOPES" ;;
  "repo view") echo "$GH_OWNER" ;;
  "secret list") [[ " $* " == *" --json "* ]] && cat "$GH_SECRETS"; exit 0 ;;
  "secret set") cat > "$STDIN_FILE" ;;
esac
STUB
  export GITLEAKS_LICENSE=key-123
}

walkthrough() { run "$BATS_TEST_DIRNAME/gitleaks-license.sh" --yes "$@" < /dev/null; }

@test "stores the exported key as the organisation secret, on gh's stdin" {
  walkthrough --org=acme
  assert_success
  called 'gh secret set GITLEAKS_LICENSE --org acme --visibility all'
  assert_equal "$(cat "$STDIN_FILE")" key-123
  refute grep -qF key-123 "$CALLS"
}

@test "leaves out the spaces copied around the key" {
  GITLEAKS_LICENSE=$'  key-123 \n' walkthrough --org=acme
  assert_success
  assert_equal "$(cat "$STDIN_FILE")" key-123
}

@test "takes the organisation that owns the repository it runs in" {
  walkthrough
  assert_success
  called 'gh secret set GITLEAKS_LICENSE --org acme --visibility all'
}

@test "fails without an organisation" {
  GH_OWNER="" walkthrough
  assert_failure
  assert_output --partial 'no organisation'
  refute called 'secret set'
}

@test "fails without a key, and stores nothing" {
  GITLEAKS_LICENSE="" walkthrough --org=acme
  assert_failure
  assert_output --partial 'no licence key'
  refute called 'secret set'
}

@test "keeps an existing secret unless --replace says otherwise" {
  echo GITLEAKS_LICENSE > "$GH_SECRETS"
  walkthrough --org=acme
  assert_success
  refute called 'secret set'
  assert_output --partial 'run this again with --replace'
}

@test "replaces an existing secret with --replace" {
  echo GITLEAKS_LICENSE > "$GH_SECRETS"
  walkthrough --org=acme --replace
  assert_success
  called 'gh secret set GITLEAKS_LICENSE --org acme --visibility all'
}

@test "stores nothing when gh may not set the organisation's secrets" {
  stub_script gh <<'STUB'
case "$1 $2" in
  "auth status") echo "Token scopes: 'repo'" ;;
  "secret list") exit 1 ;;
esac
STUB
  walkthrough --org=acme
  assert_failure
  assert_output --partial 'gh auth refresh -h github.com -s admin:org'
  refute called 'secret set'
}

@test "fails when gh could not set the secret" {
  stub_script gh <<'STUB'
case "$1 $2" in
  "auth status") echo "Token scopes: 'repo', 'admin:org'" ;;
  "secret list") exit 0 ;;
  "secret set") echo "HTTP 403: SSO required" >&2; exit 1 ;;
esac
STUB
  walkthrough --org=acme
  assert_failure
  assert_output --partial 'HTTP 403: SSO required'
  assert_output --partial 'gh could not set GITLEAKS_LICENSE'
}

@test "refuses a flag it does not know" {
  walkthrough --nope
  assert_failure 2
  assert_output --partial 'unknown flag --nope'
}
