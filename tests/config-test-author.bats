#!/usr/bin/env bats

load helper

setup() {
  vbw_setup
  vbw_git_project
  "$VBW" init > /dev/null
  SETTINGS="$(git rev-parse --path-format=absolute --git-common-dir)/vbw/settings.json"
}

teardown() { vbw_teardown; }

stores_test_author() {
  vbw_run config set test_author "$1"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  jq -e --arg v "$1" '.test_author == $v' "$SETTINGS"
}

refuses_test_author_and_keeps_the_stored_one() {
  "$VBW" config set test_author adw-light:adw-test-writer > /dev/null
  cp "$SETTINGS" "$TEST_ROOT/before.json"
  vbw_run config set test_author "$1"
  [ "$status" -ne 0 ]
  cmp "$SETTINGS" "$TEST_ROOT/before.json"
}

config_lists_test_author() {
  vbw_run config
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s\n' "$output" | grep -qx "test_author: $1" || { echo "$output"; false; }
}

next_json() {
  vbw_run next --json
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e "$1" || { echo "$output"; false; }
}

config_models_holds() {
  vbw_run config models
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e "$@" > /dev/null || { echo "$output"; false; }
}

config_lists_line() {
  vbw_run config
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s\n' "$output" | grep -qxF "$1" || { echo "$output"; false; }
}

store_raw_settings() {
  mkdir -p "${SETTINGS%/*}"
  printf '%s' "$1" > "$SETTINGS"
}

# Principle: Use a parameterized test for several inputs.
@test "a plugin-qualified test_author is stored in this clone's settings file" {
  stores_test_author adw-light:adw-test-writer
}

# Principle: Use a parameterized test for several inputs.
@test "a bare test_author is stored in this clone's settings file" {
  stores_test_author adw-test-writer
}

# Principle: Use a parameterized test for several inputs.
@test "a test_author with dots and underscores is stored in this clone's settings file" {
  stores_test_author my.plugin:tests_v2
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "setting test_author leaves the shared record byte for byte unchanged" {
  cp .vbw/record.json "$TEST_ROOT/record-before.json"
  "$VBW" config set test_author adw-light:adw-test-writer > /dev/null
  cmp .vbw/record.json "$TEST_ROOT/record-before.json"
}

# Principle: Use a parameterized test for several inputs.
@test "test_author refuses an empty value and keeps the stored value" {
  refuses_test_author_and_keeps_the_stored_one ""
}

# Principle: Use a parameterized test for several inputs.
@test "test_author refuses a value with a space and keeps the stored value" {
  refuses_test_author_and_keeps_the_stored_one "a b"
}

# Principle: Use a parameterized test for several inputs.
@test "test_author refuses a path and keeps the stored value" {
  refuses_test_author_and_keeps_the_stored_one "../x"
}

# Principle: Use a parameterized test for several inputs.
@test "test_author refuses two plugin separators and keeps the stored value" {
  refuses_test_author_and_keeps_the_stored_one "a:b:c"
}

# Principle: Use a parameterized test for several inputs.
@test "test_author refuses an empty plugin and keeps the stored value" {
  refuses_test_author_and_keeps_the_stored_one ":x"
}

# Principle: Use a parameterized test for several inputs.
@test "test_author refuses an empty name and keeps the stored value" {
  refuses_test_author_and_keeps_the_stored_one "x:"
}

# Principle: Use a parameterized test for several inputs.
@test "test_author refuses a slash and keeps the stored value" {
  refuses_test_author_and_keeps_the_stored_one "x/y"
}

# Principle: Use a parameterized test for several inputs.
@test "test_author refuses a command substitution and keeps the stored value" {
  refuses_test_author_and_keeps_the_stored_one '$(id)'
}

# Principle: Use a parameterized test for several inputs.
@test "test_author refuses an agent in the vbw namespace and keeps the stored value" {
  refuses_test_author_and_keeps_the_stored_one vbw:lead
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "test_author default removes the key and keeps check_jobs" {
  "$VBW" config set check_jobs 2 > /dev/null
  "$VBW" config set test_author adw-test-writer > /dev/null
  vbw_run config set test_author default
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  jq -e '(has("test_author") | not) and .check_jobs == 2' "$SETTINGS"
}

# Principle: A test must verify what the code does for its client, never how it does it.
@test "vbw config lists test_author as none when unset" {
  config_lists_test_author none
}

# Principle: A test must verify what the code does for its client, never how it does it.
@test "vbw config lists the stored test_author" {
  "$VBW" config set test_author my.plugin:tests_v2 > /dev/null
  config_lists_test_author my.plugin:tests_v2
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "vbw config lists a stored test_author that is not an agent type as none" {
  store_raw_settings '{"test_author": "../x"}'
  config_lists_test_author none
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "vbw config lists test_author as none when the settings file is not JSON" {
  store_raw_settings 'not json'
  config_lists_test_author none
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "model.tests set to a model id reaches vbw config models" {
  vbw_run config set model.tests claude-opus-5-5
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  config_models_holds '.tests == "claude-opus-5-5"'
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "model.tests default removes the override, so a profile without a tests model lists none" {
  "$VBW" config set profile quality > /dev/null
  "$VBW" config set model.tests claude-opus-5-5 > /dev/null
  vbw_run config set model.tests default
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  config_models_holds 'has("tests") | not'
}

# Principle: Feed input, check the return value.
@test "vbw config models in the balanced profile carries the tests model the profile defines" {
  "$VBW" config set profile balanced > /dev/null
  config_models_holds --slurpfile p "$PLUGIN_ROOT/lib/profiles.json" '(.tests | type == "string") and .tests == $p[0].balanced.tests'
}

# Principle: A test must verify what the code does for its client, never how it does it.
@test "vbw config lists the balanced profile's tests model" {
  "$VBW" config set profile balanced > /dev/null
  config_lists_line "model.tests: $(jq -r '.balanced.tests' "$PLUGIN_ROOT/lib/profiles.json")"
}

# Principle: A test must verify what the code does for its client, never how it does it.
@test "vbw config lists a model.tests override in a profile without a tests model" {
  "$VBW" config set profile quality > /dev/null
  "$VBW" config set model.tests claude-opus-5-5 > /dev/null
  config_lists_line "model.tests: claude-opus-5-5"
}

# Principle: Feed input, check the return value.
@test "vbw next --json carries test_author null when unset" {
  next_json 'has("test_author") and .test_author == null'
}

# Principle: Feed input, check the return value.
@test "vbw next --json carries the stored test_author" {
  "$VBW" config set test_author adw-light:adw-test-writer > /dev/null
  next_json '.test_author == "adw-light:adw-test-writer"'
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "vbw next --json carries test_author null when the stored value is not an agent type" {
  store_raw_settings '{"test_author": "a:b:c"}'
  next_json 'has("test_author") and .test_author == null'
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "vbw next --json carries test_author null when the settings file is not JSON" {
  store_raw_settings 'not json'
  next_json 'has("test_author") and .test_author == null'
}
