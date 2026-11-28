#!/usr/bin/env bats
load helper

setup_file() {
  export HOME="$BATS_FILE_TMPDIR/home"
  export TEMPLATE="$BATS_FILE_TMPDIR/fork copy"
  mkdir -p "$HOME" "$TEMPLATE/tools" "$TEMPLATE/plugin/.claude-plugin" "$TEMPLATE/.claude-plugin" "$BATS_FILE_TMPDIR/templates"
  cp "$REPO_ROOT/tools/bump-version.sh" "$TEMPLATE/tools/"
  cp "$REPO_ROOT/tools/fork-version.sh" "$TEMPLATE/tools/fork-version.sh"
  cp "$REPO_ROOT/plugin/.claude-plugin/plugin.json" "$BATS_FILE_TMPDIR/templates/plugin.json"
  cp "$REPO_ROOT/.claude-plugin/marketplace.json" "$BATS_FILE_TMPDIR/templates/claude-marketplace.json"
  cp "$REPO_ROOT/marketplace.json" "$BATS_FILE_TMPDIR/templates/marketplace.json"
  export FAILING_MV="$BATS_FILE_TMPDIR/failing-mv"
  mkdir -p "$FAILING_MV"
  printf '%s\n' '#!/bin/bash' 'for last; do :; done' 'case "$last" in */.claude-plugin/marketplace.json) exit 1 ;; esac' 'exec /bin/mv "$@"' > "$FAILING_MV/mv"
  chmod +x "$FAILING_MV/mv"
  export FAILING_RESTORE_MV="$BATS_FILE_TMPDIR/failing-restore-mv"
  mkdir -p "$FAILING_RESTORE_MV"
  printf '%s\n' '#!/bin/bash' 'for arg; do case "$arg" in *.backup.*) exit 1 ;; esac; done' 'for last; do :; done' 'case "$last" in */.claude-plugin/marketplace.json) exit 1 ;; esac' 'exec /bin/mv "$@"' > "$FAILING_RESTORE_MV/mv"
  chmod +x "$FAILING_RESTORE_MV/mv"
}

setup() {
  COPY="$BATS_TEST_TMPDIR/fork copy"
  cp -R "$TEMPLATE" "$COPY"
  cd "$COPY" || return 1
}

seed() {
  local t="$BATS_FILE_TMPDIR/templates"
  printf '%s\n' "$1" > "$COPY/VERSION"
  printf '%s\n' "$1" > "$COPY/plugin/VERSION"
  jq --arg v "$1" '.version = $v' "$t/plugin.json" > "$COPY/plugin/.claude-plugin/plugin.json"
  jq --arg v "$1" '.plugins[0].version = $v' "$t/claude-marketplace.json" > "$COPY/.claude-plugin/marketplace.json"
  jq --arg v "${2:-$1}" '.plugins[0].version = $v' "$t/marketplace.json" > "$COPY/marketplace.json"
}

versions() {
  printf '%s %s %s %s %s' \
    "$(tr -d '[:space:]' < "$COPY/VERSION")" \
    "$(tr -d '[:space:]' < "$COPY/plugin/VERSION")" \
    "$(jq -r '.version' "$COPY/plugin/.claude-plugin/plugin.json")" \
    "$(jq -r '.plugins[0].version' "$COPY/.claude-plugin/marketplace.json")" \
    "$(jq -r '.plugins[0].version' "$COPY/marketplace.json")"
}

snapshot() {
  cat "$COPY/VERSION" "$COPY/plugin/VERSION" "$COPY/plugin/.claude-plugin/plugin.json" "$COPY/.claude-plugin/marketplace.json" "$COPY/marketplace.json"
}

next_from() {
  seed "$1"
  run bash "$COPY/tools/fork-version.sh" --next
  [ "$status" -eq 0 ] || { echo "exit $status: $output"; false; }
  [ "$(versions)" = "$2 $2 $2 $2 $2" ] || { echo "got: $(versions)"; false; }
}

refused_with_version() {
  seed "$1"
  local before
  before=$(snapshot)
  run bash "$COPY/tools/fork-version.sh" --next
  [ "$status" -ne 0 ] || { echo "accepted $1: $output"; false; }
  [ "$before" = "$(snapshot)" ] || { echo "a version file changed"; false; }
}

refused_with_argument() {
  seed 2.1.32
  local before
  before=$(snapshot)
  run bash "$COPY/tools/fork-version.sh" "$@"
  [ "$status" -ne 0 ] || { echo "accepted $*: $output"; false; }
  [ "$before" = "$(snapshot)" ] || { echo "a version file changed"; false; }
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "fork: --next on an upstream version starts the fork count at 1 in all 5 files" {
  next_from 2.1.32 2.1.32-fork.1
}

# Principle: Use a parameterized test for several inputs.
@test "fork: --next on a fork version raises the fork count by 1 in all 5 files" {
  next_from 2.1.32-fork.1 2.1.32-fork.2
}

# Principle: Use a parameterized test for several inputs.
@test "fork: --next counts the fork number as a number, not a digit, past 9" {
  next_from 2.1.32-fork.9 2.1.32-fork.10
}

# Principle: Use a parameterized test for several inputs.
@test "fork: --next after an upstream sync restarts the fork count at 1 on the new base" {
  next_from 2.1.33 2.1.33-fork.1
}

# Principle: A test must verify what the code does for its client, never how it does it.
@test "fork: after --next the upstream bump-version.sh --verify finds the 5 files in sync" {
  seed 2.1.32-fork.3
  bash "$COPY/tools/fork-version.sh" --next
  run bash "$COPY/tools/bump-version.sh" --verify
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "fork: --next refuses and changes nothing when the 5 version files disagree" {
  seed 2.1.32 2.1.31
  local before
  before=$(snapshot)
  run bash "$COPY/tools/fork-version.sh" --next
  [ "$status" -ne 0 ] || { echo "accepted disagreeing files: $output"; false; }
  [ "$before" = "$(snapshot)" ] || { echo "a version file changed"; false; }
}

# Principle: Use a parameterized test for several inputs.
@test "fork: --next refuses and changes nothing on a version with only two parts" {
  refused_with_version 2.1
}

# Principle: Use a parameterized test for several inputs.
@test "fork: --next refuses and changes nothing on a pre-release suffix that is not -fork.N" {
  refused_with_version 2.1.32-rc.1
}

# Principle: Use a parameterized test for several inputs.
@test "fork: --next refuses and changes nothing on a fork suffix without a number" {
  refused_with_version 2.1.32-fork.
}

# Principle: Use a parameterized test for several inputs.
@test "fork: --next refuses and changes nothing on a version with a leading v" {
  refused_with_version v2.1.32
}

# Principle: Use a parameterized test for several inputs.
@test "fork: an unknown flag is refused and changes nothing" {
  refused_with_argument --bogus
}

# Principle: Use a parameterized test for several inputs.
@test "fork: a bare word argument is refused and changes nothing" {
  refused_with_argument next
}

# Principle: Use a parameterized test for several inputs.
@test "fork: an extra argument after --next is refused and changes nothing" {
  refused_with_argument --next 2.1.40
}

# Principle: Observable behavior is an operation or a state that helps a client reach one of its goals.
@test "fork: --help exits 0, prints its usage and changes nothing" {
  seed 2.1.32
  local before
  before=$(snapshot)
  run bash "$COPY/tools/fork-version.sh" --help
  [ "$status" -eq 0 ] || { echo "exit $status: $output"; false; }
  [ -n "$output" ] || { echo "no usage printed"; false; }
  [ "$before" = "$(snapshot)" ] || { echo "a version file changed"; false; }
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "fork: --next that fails on a later file write leaves all 5 version files unchanged" {
  seed 2.1.32-fork.1
  local before
  before=$(snapshot)
  run env PATH="$FAILING_MV:$PATH" bash "$COPY/tools/fork-version.sh" --next
  [ "$status" -ne 0 ] || { echo "accepted a failed write: $output"; false; }
  [ "$before" = "$(snapshot)" ] || { echo "got: $(versions)"; false; }
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "fork: --next whose restore also fails keeps the backup of a replaced file, holding the old version" {
  local old=2.1.32-fork.1
  seed "$old"
  run env PATH="$FAILING_RESTORE_MV:$PATH" bash "$COPY/tools/fork-version.sh" --next
  [ "$status" -ne 0 ] || { echo "accepted a failed write: $output"; false; }
  [ "$(cat "$COPY"/VERSION.backup.*)" = "$old" ] || { echo "no backup of VERSION holding $old: $output"; false; }
}
