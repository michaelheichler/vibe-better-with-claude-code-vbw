#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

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

tests_levels() { jq -c '[.tests // empty | .. | strings]'; }

set_tests_role() {
  "$VBW" config set model.tests opus > /dev/null
  "$VBW" config set effort.tests high > /dev/null
}

store_raw_settings() {
  mkdir -p "${SETTINGS%/*}"
  printf '%s' "$1" > "$SETTINGS"
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "test_author set on an empty clone settings file is refused and leaves the file as it was" {
  store_raw_settings ''
  cp "$SETTINGS" "$TEST_ROOT/before.json"
  run --separate-stderr "$VBW" config set test_author adw-light:adw-test-writer < /dev/null
  [ "$status" -ne 0 ] || { echo "exit $status, stdout: $output"; false; }
  [ -z "$output" ] || { echo "stdout: $output"; false; }
  cmp "$SETTINGS" "$TEST_ROOT/before.json"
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
  config_lists_test_author "my.plugin:tests_v2 (clone)"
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

# Principle: Feed input, check the return value.
@test "a set tests model and effort reach the models and the effort table the router passes to the workflows" {
  set_tests_role
  "$VBW" config models | jq -e '.tests == "opus"' > /dev/null || { "$VBW" config models; false; }
  next_json '.effort | [.tests // empty | .. | strings] == ["high"]'
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "default removes the tests model and effort from what the router passes" {
  set_tests_role
  "$VBW" config set model.tests default > /dev/null
  "$VBW" config set effort.tests default > /dev/null
  "$VBW" config models | jq -e 'has("tests") | not' > /dev/null || { "$VBW" config models; false; }
  next_json '.effort | has("tests") | not'
}

# Principle: A test must verify what the code does for its client, never how it does it.
@test "vbw config lists the tests model and effort once they are set" {
  set_tests_role
  vbw_run config
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s\n' "$output" | grep -qx "model.tests: opus (clone)" || { echo "$output"; false; }
  printf '%s\n' "$output" | grep -qx "effort.tests: high (clone)" || { echo "$output"; false; }
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "no profile gives the tests role a model or an effort, so nothing lists or passes one while it is unset" {
  vbw_run config
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s\n' "$output" | grep -Eq '^(model|effort)\.tests:' && { echo "$output"; false; }
  "$VBW" config models | jq -e 'has("tests") | not' > /dev/null
  "$VBW" config effort | jq -e 'has("tests") | not' > /dev/null
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "effort.tests refuses a level Claude Code does not accept and keeps the stored one" {
  "$VBW" config set effort.tests high > /dev/null
  vbw_run config set effort.tests extreme
  [ "$status" -ne 0 ]
  [ "$("$VBW" config effort | tests_levels)" = '["high"]' ]
}
