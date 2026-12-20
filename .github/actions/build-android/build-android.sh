#!/usr/bin/env bash
# build-android: the 'Prepare' step of action.yml.
#
# First: of each keystore input it is told only whether it was given, never
# its value. A signed build without all four stops here, before the JDK and
# Gradle are fetched. Fails when one is missing.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:.
sign=${SIGN?}                                        # input `sign`: 'true' or 'false'
keystore_base64_given=${KEYSTORE_BASE64_GIVEN:?}     # input `keystore-base64`, never its value: 'true' when given
keystore_password_given=${KEYSTORE_PASSWORD_GIVEN:?} # input `keystore-password`, never its value: 'true' when given
key_alias_given=${KEY_ALIAS_GIVEN:?}                 # input `key-alias`, never its value: 'true' when given
key_password_given=${KEY_PASSWORD_GIVEN:?}           # input `key-password`, never its value: 'true' when given

# ── signing ─────────────────────────────────────────────────────────────────
# Empty is how a missing secret arrives. Checked here, before the build,
# rather than by the signing step after it.
if [ "$sign" = true ]; then
  missing=()
  if [ "$keystore_base64_given" != true ]; then missing+=(keystore-base64); fi
  if [ "$keystore_password_given" != true ]; then missing+=(keystore-password); fi
  if [ "$key_alias_given" != true ]; then missing+=(key-alias); fi
  if [ "$key_password_given" != true ]; then missing+=(key-password); fi
  if [ "${#missing[@]}" -gt 0 ]; then
    echo "::error::sign is on, but ${missing[*]} is empty: is the secret that holds it missing?"
    exit 1
  fi
fi
