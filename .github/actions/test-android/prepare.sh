#!/usr/bin/env bash
# test-android: the 'Prepare' step of action.yml.
#
# First: it checks there is a task to run and a wrapper to run it with, so
# a run that cannot test stops here, before a JDK is installed.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
github_output=${GITHUB_OUTPUT:?}     # file the step's outputs are appended to
input_task=${TASK?}                  # input `task`: the Gradle task; empty fails
input_java_version=${JAVA_VERSION?}  # input `java-version`: empty means the default
input_directory=${DIRECTORY?}        # input `directory`: where gradlew is; empty means the checkout

# ── defaults ────────────────────────────────────────────────────────────────
# What an empty input means: the same as its `default:` in action.yml.
default_java_version=17
default_directory=.

# ── helpers ─────────────────────────────────────────────────────────────────
# trim <text>: without leading and trailing whitespace.
trim() {
  local text=$1
  text="${text#"${text%%[![:space:]]*}"}"
  printf '%s' "${text%"${text##*[![:space:]]}"}"
}

# ── inputs ──────────────────────────────────────────────────────────────────
# Trimmed, each empty one at its default; task has none, and an empty one
# fails below. The directory without a trailing slash, so the paths built
# on it read cleanly.
task=$(trim "$input_task")
java_version=$(trim "$input_java_version")
directory=$(trim "$input_directory")
if [ -z "$java_version" ]; then java_version=$default_java_version; fi
if [ -z "$directory" ]; then directory=$default_directory; fi
while [ "$directory" != / ] && [ "${directory%/}" != "$directory" ]; do directory=${directory%/}; done
wrapper="$directory/gradlew"
if [ "$directory" = . ]; then wrapper=gradlew; fi

# ── outputs ─────────────────────────────────────────────────────────────────
# For the later steps: what to set up and run, and where.
{
  echo "task=${task}"
  echo "java-version=${java_version}"
  echo "directory=${directory}"
} >> "$github_output"

# ── checks ──────────────────────────────────────────────────────────────────
# No task is no test: the tests were asked for, so the call is wrong. Nor
# is a project without its wrapper, which the Test step runs the task with.
if [ -z "$task" ]; then
  echo "::error::no Gradle task: name the task that runs the tests, e.g. testDebugUnitTest"
  exit 1
fi
if [ ! -f "$wrapper" ] || [ ! -x "$wrapper" ]; then
  echo "::error::no executable gradlew in ${directory}"
  exit 1
fi
