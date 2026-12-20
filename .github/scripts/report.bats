#!/usr/bin/env bats
# report.sh: a check's verdict and the findings of its SARIF, as annotations
# in the log and the job summary. It reports and never fails the step.

# The jq programs are in single quotes on purpose.
# shellcheck disable=SC2016

# A checkout with one source file, and the variables a Report step passes.
setup() {
  load ../../tests/helper
  new_repo
  mkdir -p src
  touch src/app.py
  export GITHUB_WORKSPACE=$PWD TITLE="🐛 code" OUTCOME=failure SARIF="$RUNNER_TEMP/scan.sarif"
  unset DEFAULT_LEVEL
}

# result <level> <rule> <file> <line> <message>: one SARIF result, without a
# level of its own when that is empty.
result() {
  jq -cn --arg level "$1" --arg rule "$2" --arg file "$3" --argjson line "$4" --arg message "$5" '
    { ruleId: $rule, message: { text: $message },
      locations: [{ physicalLocation: { artifactLocation: { uri: $file }, region: { startLine: $line } } }] }
    + (if $level == "" then {} else { level: $level } end)'
}

# sarif <file> <results JSON> [<rules JSON>]: a report of those results.
sarif() {
  mkdir -p "$(dirname "$1")"
  jq -n --argjson results "$2" --argjson rules "${3:-[]}" \
    '{ runs: [{ tool: { driver: { rules: $rules } }, results: $results }] }' > "$1"
}

# many <count>: a report of that many warnings.
many() {
  sarif "$SARIF" "$(jq -cn --argjson n "$1" '[range($n) | { ruleId: "rule-\(.)", level: "warning", message: { text: "m" },
    locations: [{ physicalLocation: { artifactLocation: { uri: "src/app.py" }, region: { startLine: 1 } } }] }]')"
}

report() { run "$BATS_TEST_DIRNAME/report.sh"; }

# ── the verdict ─────────────────────────────────────────────────────────────

@test "a check that passed with no SARIF says no findings" {
  OUTCOME=success SARIF="" report
  assert_success
  assert_output --partial '✓ 🐛 code: passed, no findings'
  assert_equal "$(head -n 1 "$GITHUB_STEP_SUMMARY")" '### ✓ 🐛 code: passed, no findings'
}

@test "a check that failed with no SARIF points at the log, and still exits 0" {
  SARIF="" report
  assert_success
  assert_output --partial '✗ 🐛 code: failed, see the log'
  grep -qxF '### ✗ 🐛 code: failed, see the log' "$GITHUB_STEP_SUMMARY"
}

@test "a SARIF path that does not exist is no findings" {
  OUTCOME=success report
  assert_output --partial 'passed, no findings'
}

@test "a check that failed with a finding counts it, annotates it and tables it" {
  sarif "$SARIF" "[$(result error rule.id src/app.py 3 'eval is dangerous')]"
  report
  assert_success
  assert_output --partial '✗ 🐛 code: failed, 1 finding'
  assert_output --partial '::error file=src/app.py,line=3,title=rule.id::eval is dangerous'
  grep -qxF '### ✗ 🐛 code: failed, 1 finding' "$GITHUB_STEP_SUMMARY"
  grep -qxF '| Severity | Rule | Location | Message |' "$GITHUB_STEP_SUMMARY"
  grep -qxF '| error | `rule.id` | `src/app.py:3` | eval is dangerous |' "$GITHUB_STEP_SUMMARY"
}

@test "a check that was cancelled says it did not run" {
  OUTCOME=cancelled SARIF="" report
  assert_output --partial '✗ 🐛 code: did not run (cancelled), no findings'
}

# ── the findings ────────────────────────────────────────────────────────────

@test "a directory of SARIF files is read whole" {
  sarif "$RUNNER_TEMP/reports/a.sarif" "[$(result warning a src/app.py 1 one)]"
  sarif "$RUNNER_TEMP/reports/b.sarif" "[$(result note b src/app.py 2 two)]"
  SARIF="$RUNNER_TEMP/reports" report
  assert_output --partial 'failed, 2 findings'
  assert_output --partial '::warning file=src/app.py,line=1,title=a::one'
  assert_output --partial '::notice file=src/app.py,line=2,title=b::two'
}

@test "a level comes from the result, then its rule, then DEFAULT_LEVEL" {
  sarif "$SARIF" "[$(result '' ruled src/app.py 1 m), $(result '' bare src/app.py 2 m)]" \
    '[{ "id": "ruled", "defaultConfiguration": { "level": "error" } }]'
  DEFAULT_LEVEL=note report
  assert_output --partial '::error file=src/app.py,line=1,title=ruled::m'
  assert_output --partial '::notice file=src/app.py,line=2,title=bare::m'
}

@test "a suppressed result is left out" {
  sarif "$SARIF" "[$(result error kept src/app.py 1 m), $(result error gone src/app.py 2 m | jq -c '. + {suppressions: [{kind: "inSource"}]}')]"
  report
  assert_output --partial 'failed, 1 finding'
  refute_output --partial 'title=gone'
}

@test "a uriBaseId resolves through originalUriBaseIds" {
  jq -n --argjson r "$(result error r app.py 4 m | jq -c '.locations[0].physicalLocation.artifactLocation.uriBaseId = "SRC"')" \
    '{ runs: [{ originalUriBaseIds: { SRC: { uri: "src/" } }, results: [$r] }] }' > "$SARIF"
  report
  assert_output --partial '::error file=src/app.py,line=4,title=r::m'
}

@test "a file outside the checkout is annotated without a file" {
  sarif "$SARIF" "[$(result error cve usr/lib/libssl.so 0 'CVE-1')]"
  report
  assert_output --partial '::error title=cve::CVE-1'
  grep -qF '| error | `cve` | `usr/lib/libssl.so` | CVE-1 |' "$GITHUB_STEP_SUMMARY"
}

@test "a message is escaped for a workflow command, and only its first line kept" {
  sarif "$SARIF" "[$(result error 'a:b,c' src/app.py 1 $'100% sure\nsecond line')]"
  report
  assert_output --partial '::error file=src/app.py,line=1,title=a%3Ab%2Cc::100%25 sure'
  refute_output --partial 'second line'
}

@test "a pipe in a message does not break the summary table" {
  sarif "$SARIF" "[$(result error r src/app.py 1 'a | b')]"
  report
  grep -qF '| a \| b |' "$GITHUB_STEP_SUMMARY"
}

# ── the limits ──────────────────────────────────────────────────────────────

@test "past 10 findings of a level the rest are plain lines, under a plain note" {
  many 12
  report
  assert_equal "$(grep -c '^::warning file=' <<< "$output")" 10
  assert_output --partial '🐛 code: 2 findings past the 10 of each level GitHub annotates'
  assert_equal "$(grep -c '^  warning rule-1[01] src/app.py:1: m$' <<< "$output")" 2
  refute_output --partial '::warning::'
}

@test "a finding without message text reports, and doesn't fail" {
  sarif "$SARIF" "[$(result error r src/app.py 1 ''), $(result error s src/app.py 2 x | jq -c 'del(.message.text) | .message.id = "default"')]"
  report
  assert_success
  assert_output --partial '::error file=src/app.py,line=1,title=r::'
  grep -qxF '### ✗ 🐛 code: failed, 2 findings' "$GITHUB_STEP_SUMMARY"
}

@test "a finding without a location keeps its rule and message in place" {
  sarif "$SARIF" "[$(result error CVE-1 src/app.py 1 'bad thing' | jq -c 'del(.locations)')]"
  report
  assert_output --partial '::error title=CVE-1::bad thing'
}

@test "a backslash in a message stays one" {
  sarif "$SARIF" "[$(result note SC1012 src/app.py 1 'use printf \t')]"
  report
  assert_output --partial "::notice file=src/app.py,line=1,title=SC1012::use printf \t"
}

@test "a file with a comma in its name keeps its location" {
  touch 'src/a,b.py'
  sarif "$SARIF" "[$(result error r 'src/a,b.py' 3 m)]"
  report
  assert_output --partial '::error file=src/a%2Cb.py,line=3,title=r::m'
}

@test "past 200 findings the summary table says how many more" {
  many 203
  report
  assert_equal "$(grep -c '^| warning ' "$GITHUB_STEP_SUMMARY")" 200
  grep -qxF '…and 3 more, in the log of this step.' "$GITHUB_STEP_SUMMARY"
}

@test "a SARIF that is no JSON is warned about and counts as none" {
  echo '{ not json' > "$SARIF"
  report
  assert_success
  assert_output --partial "::warning::🐛 code: could not read $SARIF as SARIF"
  assert_output --partial 'failed, see the log'
}

@test "a message takes the line after 'Message: ' where it has one, as trivy writes" {
  sarif "$SARIF" "[$(result warning DS-0001 src/app.py 1 $'Artifact: Dockerfile\nType: dockerfile\nMessage: Specify a tag\nLink: x')]"
  report
  assert_output --partial '::warning file=src/app.py,line=1,title=DS-0001::Specify a tag'
}
