#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load helper
load fixture-helper

AUTHOR=adw-light:adw-test-writer
PROFILES="$PLUGIN_ROOT/lib/profiles.json"
EFFORTS="$PLUGIN_ROOT/lib/efforts.json"

user_projects() {
  vbw_setup
  SECOND="$TEST_ROOT/second project"
  PLAIN="$TEST_ROOT/plain folder"
  mkdir -p "$SECOND" "$PLAIN"
  (cd "$SECOND" && vbw_git_project && "$VBW" init > /dev/null)
  vbw_git_project
  "$VBW" init > /dev/null
}

setup_file() { fixture_build projects user_projects; }
setup() {
  fixture_copy projects
  DEFAULTS="$CLAUDE_CONFIG_DIR/vbw/defaults.json"
  CLONE="$(git rev-parse --path-format=absolute --git-common-dir)/vbw/settings.json"
}
teardown() { vbw_teardown; }
teardown_file() { fixture_teardown; }

user_set() { "$VBW" config set --user "$1" "$2" > /dev/null < /dev/null; }

user_raw() {
  mkdir -p "${DEFAULTS%/*}"
  printf '%s' "$1" > "$DEFAULTS"
}

models_are() {
  run "$VBW" config models < /dev/null
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --slurpfile p "$PROFILES" --slurpfile e "$EFFORTS" "$1" > /dev/null || { echo "$output"; false; }
}

efforts_are() {
  run "$VBW" config effort < /dev/null
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --slurpfile p "$PROFILES" --slurpfile e "$EFFORTS" "$1" > /dev/null || { echo "$output"; false; }
}

next_is() {
  run "$VBW" next --json < /dev/null
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --slurpfile p "$PROFILES" --slurpfile e "$EFFORTS" "$1" > /dev/null || { echo "$output"; false; }
}

config_has_line() {
  vbw_run config
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s\n' "$output" | grep -qxF -- "$1" || { echo "no line '$1' in:"; echo "$output"; false; }
}

refused_keeps_file() {
  user_set "$1" "$2"
  cp "$DEFAULTS" "$TEST_ROOT/before.json"
  run "$VBW" config set --user "$1" "$3" < /dev/null
  [ "$status" -eq 2 ] || { echo "exit $status: $output"; false; }
  cmp "$DEFAULTS" "$TEST_ROOT/before.json"
}

user_accepts() {
  run "$VBW" config set --user "$1" "$2" < /dev/null
  [ "$status" -eq 0 ] || { echo "exit $status: $output"; false; }
  jq -e "$3" "$DEFAULTS"
}

refused_creates_no_folder() {
  run "$VBW" config set --user "$1" "$2" < /dev/null
  [ "$status" -eq 2 ] || { echo "exit $status: $output"; false; }
  [ ! -e "$CLAUDE_CONFIG_DIR/vbw" ] || { find "$CLAUDE_CONFIG_DIR/vbw"; false; }
}

damaged_reads_as_profile() {
  user_raw "$1"
  local models effort
  models=$("$VBW" config models 2>&1 < /dev/null)
  effort=$("$VBW" config effort 2>&1 < /dev/null)
  printf '%s' "$models" | jq -e --slurpfile p "$PROFILES" '. == $p[0].balanced' > /dev/null || { echo "config models: $models"; false; }
  printf '%s' "$effort" | jq -e --slurpfile e "$EFFORTS" '. == $e[0].balanced' > /dev/null || { echo "config effort: $effort"; false; }
  vbw_run next --json
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --slurpfile e "$EFFORTS" '.effort == $e[0].balanced' > /dev/null || { echo "next --json: $output"; false; }
}

damaged_set_refused() {
  user_raw "$1"
  cp "$DEFAULTS" "$TEST_ROOT/before.json"
  run --separate-stderr "$VBW" config set --user model.dev opus < /dev/null
  [ "$status" -ne 0 ] || { echo "exit $status, stdout: $output"; false; }
  [ -z "$output" ] || { echo "stdout: $output"; false; }
  cmp "$DEFAULTS" "$TEST_ROOT/before.json"
}

homeless_run() {
  run --separate-stderr env -u HOME CLAUDE_CONFIG_DIR= "$VBW" "$@" < /dev/null
}

homeless_reads_as_profile() {
  homeless_run "$1" "$2"
  [ "$status" -eq 0 ] && [ -z "$stderr" ] || { echo "exit $status, stderr: $stderr"; false; }
  printf '%s' "$output" | jq -e --slurpfile p "$PROFILES" --slurpfile e "$EFFORTS" "$3" > /dev/null || { echo "stdout: $output"; false; }
}

doctor_warning_names_defaults() {
  printf '%s\n' "$output" | awk -v p="$DEFAULTS" 'w && /^    fix: / && index($0, p) { f = 1 } { w = 0 } /^! / { w = 1; if (index($0, p)) f = 1 } END { exit !f }'
}

doctor_warns_about() {
  user_raw "$1"
  vbw_run doctor
  [ "$status" -eq 0 ] || { echo "exit $status: $output"; false; }
  doctor_warning_names_defaults || { echo "no ! line naming $DEFAULTS:"; echo "$output"; false; }
}

# Principle: Feed input, check the return value.
@test "a user default model applies in a project that sets none" {
  user_set model.dev opus
  models_are '. == ($p[0].balanced + {dev: "opus"})'
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "setting a user default leaves the project record byte for byte as it was" {
  cp .vbw/record.json "$TEST_ROOT/record-before.json"
  user_set model.dev opus
  cmp .vbw/record.json "$TEST_ROOT/record-before.json"
  jq -e '.settings | has("models") | not' .vbw/record.json
}

# Principle: Feed input, check the return value.
@test "a project model override wins over the user default" {
  user_set model.dev opus
  "$VBW" config set model.dev haiku > /dev/null
  models_are '.dev == "haiku"'
}

# Principle: Feed input, check the return value.
@test "a project model set back to default shows the user default again" {
  user_set model.dev opus
  "$VBW" config set model.dev haiku > /dev/null
  "$VBW" config set model.dev default > /dev/null
  models_are '.dev == "opus"'
}

# Principle: Observable behavior is an operation or a state that helps a client reach one of its goals.
@test "a user default reaches a second project on the same computer" {
  user_set model.dev opus
  cd "$SECOND"
  models_are '.dev == "opus"'
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "set --user works outside a VBW project and outside git" {
  cd "$PLAIN"
  user_accepts model.dev opus '.models.dev == "opus"'
}

# Principle: A test must verify what the code does for its client, never how it does it.
@test "vbw config --user works outside a VBW project and outside git and names the file" {
  cd "$PLAIN"
  user_set model.dev opus
  vbw_run config --user
  [ "$status" -eq 0 ] || { echo "exit $status: $output"; false; }
  [[ "$output" == *"$DEFAULTS"* ]] || { echo "$output"; false; }
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "--user default removes only that role" {
  user_set model.dev opus
  user_set model.lead sonnet
  user_set model.dev default
  jq -e '.models == {lead: "sonnet"}' "$DEFAULTS"
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "--user default on the last role of a map leaves no key for it and keeps the other map" {
  user_set model.dev opus
  user_set effort.dev high
  user_set model.dev default
  jq -e '(has("models") | not) and .efforts == {dev: "high"}' "$DEFAULTS"
}

# Principle: Use a parameterized test for several inputs.
@test "--user model.qa refuses haiku and leaves the file as it was" {
  refused_keeps_file model.qa sonnet haiku
}

# Principle: Use a parameterized test for several inputs.
@test "--user model.qa refuses HAIKU and leaves the file as it was" {
  refused_keeps_file model.qa sonnet HAIKU
}

# Principle: Use a parameterized test for several inputs.
@test "--user model.qa refuses claude-haiku-4-5 and leaves the file as it was" {
  refused_keeps_file model.qa sonnet claude-haiku-4-5
}

# Principle: Use a parameterized test for several inputs.
@test "--user model.qa accepts sonnet" {
  user_accepts model.qa sonnet '.models.qa == "sonnet"'
}

# Principle: Use a parameterized test for several inputs.
@test "--user model.qa accepts sol" {
  user_accepts model.qa sol '.models.qa == "sol"'
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "--user effort refuses turbo and leaves the file as it was" {
  refused_keeps_file effort.dev high turbo
}

# Principle: Use a parameterized test for several inputs.
@test "--user refuses the project key profile and leaves the file as it was" {
  user_set model.dev opus
  cp "$DEFAULTS" "$TEST_ROOT/before.json"
  run "$VBW" config set --user profile balanced < /dev/null
  [ "$status" -eq 2 ] || { echo "exit $status: $output"; false; }
  cmp "$DEFAULTS" "$TEST_ROOT/before.json"
}

# Principle: Use a parameterized test for several inputs.
@test "--user refuses the retired role planner and leaves the file as it was" {
  user_set model.dev opus
  cp "$DEFAULTS" "$TEST_ROOT/before.json"
  run "$VBW" config set --user model.planner opus < /dev/null
  [ "$status" -eq 2 ] || { echo "exit $status: $output"; false; }
  cmp "$DEFAULTS" "$TEST_ROOT/before.json"
}

# Principle: Feed input, check the return value.
@test "a user effort sets every step of its role in vbw config effort and vbw next --json" {
  user_set effort.dev high
  efforts_are '. == ($e[0].balanced | .dev |= map_values("high"))'
  next_is '.effort == ($e[0].balanced | .dev |= map_values("high"))'
}

# Principle: Feed input, check the return value.
@test "a project effort wins over the user effort" {
  user_set effort.dev high
  "$VBW" config set effort.dev low > /dev/null
  efforts_are '.dev == ($e[0].balanced.dev | map_values("low"))'
}

# Principle: A machine token passes, for example a rule id, a JSON key, an enum value, or an exit code.
@test "vbw config names the source of each model and effort, and has one user defaults line" {
  user_set model.dev opus
  user_set effort.lead medium
  "$VBW" config set model.lead sonnet > /dev/null
  config_has_line "model.dev: opus (user)"
  config_has_line "model.lead: sonnet (project)"
  config_has_line "model.qa: sonnet (profile)"
  config_has_line "effort.lead: medium (user)"
  config_has_line "effort.docs: default (profile)"
  [ "$(printf '%s\n' "$output" | grep -c '^user defaults: ')" -eq 1 ] || { echo "$output"; false; }
}

# Principle: The test stays green when you restructure the code without changing its behavior.
@test "with no defaults file config models equals the profile's map" {
  models_are '. == $p[0].balanced'
}

# Principle: Use a parameterized test for several inputs.
@test "a defaults file that is not JSON breaks no command and leaks nothing into the JSON" {
  damaged_reads_as_profile 'not json'
}

# Principle: Use a parameterized test for several inputs.
@test "a defaults file holding an array breaks no command and leaks nothing into the JSON" {
  damaged_reads_as_profile '[]'
}

# Principle: Use a parameterized test for several inputs.
@test "a defaults file whose models is a number breaks no command and leaks nothing into the JSON" {
  damaged_reads_as_profile '{"models": 3}'
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "the reader drops unknown roles, bad levels, non-text values and a Haiku QA, and the valid entries apply" {
  user_raw '{"models": {"planner": "haiku", "dev": "opus", "qa": "haiku", "lead": 5}, "efforts": {"lead": "turbo", "dev": "high", "critic": "low"}, "extra": true}'
  models_are '. == ($p[0].balanced + {dev: "opus"})'
  efforts_are '. == ($e[0].balanced | .dev |= map_values("high"))'
}

# Principle: Use a parameterized test for several inputs.
@test "vbw doctor warns about a damaged defaults file naming its path and still exits 0" {
  doctor_warns_about 'not json'
}

# Principle: Use a parameterized test for several inputs.
@test "vbw doctor warns about a partly wrong defaults file naming its path and still exits 0" {
  doctor_warns_about '{"models": {"dev": "opus", "planner": "opus"}}'
}

# Principle: The test stays green when you restructure the code without changing its behavior.
@test "vbw doctor prints no warning about the defaults file when there is none" {
  vbw_run doctor
  [ "$status" -eq 0 ] || { echo "exit $status: $output"; false; }
  ! doctor_warning_names_defaults || { echo "$output"; false; }
}

# Principle: Use a parameterized test for several inputs.
@test "a refused --user Haiku QA never creates the folder" {
  refused_creates_no_folder model.qa haiku
}

# Principle: Use a parameterized test for several inputs.
@test "a refused --user effort level never creates the folder" {
  refused_creates_no_folder effort.dev turbo
}

# Principle: Use a parameterized test for several inputs.
@test "a refused --user project key never creates the folder" {
  refused_creates_no_folder profile balanced
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "the reading commands leave the defaults file byte for byte as it was" {
  user_raw '{"models": {"dev": "opus"}, "efforts": {"lead": "high"}, "test_author": "adw-light:adw-test-writer"}'
  cp "$DEFAULTS" "$TEST_ROOT/before.json"
  "$VBW" config > /dev/null
  "$VBW" config models > /dev/null
  "$VBW" config effort > /dev/null
  "$VBW" next --json > /dev/null
  "$VBW" doctor > /dev/null
  cmp "$DEFAULTS" "$TEST_ROOT/before.json"
}

# Principle: Feed input, check the return value.
@test "a user test author applies in a clone that sets none" {
  user_set test_author "$AUTHOR"
  next_is '.test_author == "adw-light:adw-test-writer"'
  config_has_line "test_author: $AUTHOR (user)"
}

# Principle: A machine token passes, for example a rule id, a JSON key, an enum value, or an exit code.
@test "a clone test author wins over the user one" {
  user_set test_author "$AUTHOR"
  "$VBW" config set test_author my.plugin:tests_v2 > /dev/null
  next_is '.test_author == "my.plugin:tests_v2"'
  config_has_line "test_author: my.plugin:tests_v2 (clone)"
}

# Principle: A machine token passes, for example a rule id, a JSON key, an enum value, or an exit code.
@test "a clone test author set back to default shows the user one" {
  user_set test_author "$AUTHOR"
  "$VBW" config set test_author my.plugin:tests_v2 > /dev/null
  "$VBW" config set test_author default > /dev/null
  config_has_line "test_author: $AUTHOR (user)"
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "test_author none in a clone turns the user test author off" {
  user_set test_author "$AUTHOR"
  "$VBW" config set test_author none > /dev/null
  next_is '.test_author == null'
  config_has_line "test_author: none (clone)"
  jq -e '.test_author == false' "$CLONE"
}

# Principle: Use a parameterized test for several inputs.
@test "--user test_author refuses none and leaves the file as it was" {
  refused_keeps_file test_author "$AUTHOR" none
}

# Principle: Use a parameterized test for several inputs.
@test "--user test_author refuses an agent in the vbw namespace and leaves the file as it was" {
  refused_keeps_file test_author "$AUTHOR" vbw:lead
}

# Principle: Use a parameterized test for several inputs.
@test "--user test_author refuses two plugin separators and leaves the file as it was" {
  refused_keeps_file test_author "$AUTHOR" a:b:c
}

# Principle: Use a parameterized test for several inputs.
@test "--user test_author refuses an empty value and leaves the file as it was" {
  refused_keeps_file test_author "$AUTHOR" ""
}

# Principle: Use a parameterized test for several inputs.
@test "--user test_author refuses a value with a space and leaves the file as it was" {
  refused_keeps_file test_author "$AUTHOR" "x y"
}

# Principle: Use a parameterized test for several inputs.
@test "--user test_author accepts a plugin-qualified agent named none" {
  user_accepts test_author plugin:none '.test_author == "plugin:none"'
}

# Principle: Feed input, check the return value.
@test "a user tests model and effort reach config models and the effort table of vbw next --json" {
  user_set model.tests opus
  user_set effort.tests high
  models_are '.tests == "opus"'
  next_is '.effort.tests.write == "high"'
}

# Principle: A machine token passes, for example a rule id, a JSON key, an enum value, or an exit code.
@test "a clone tests model wins over the user one, and each tests line names its source" {
  user_set model.tests opus
  user_set effort.tests high
  "$VBW" config set model.tests sonnet > /dev/null
  models_are '.tests == "sonnet"'
  config_has_line "model.tests: sonnet (clone)"
  config_has_line "effort.tests: high (user)"
}

# Principle: Feed input, check the return value.
@test "a clone tests effort wins over the user one in config effort, next --json and its source" {
  user_set effort.tests high
  "$VBW" config set effort.tests low > /dev/null
  efforts_are '[.tests | .. | strings] | unique == ["low"]'
  next_is '[.effort.tests | .. | strings] | unique == ["low"]'
  config_has_line "effort.tests: low (clone)"
}

# Principle: A machine token passes, for example a rule id, a JSON key, an enum value, or an exit code.
@test "a clone tests effort set back to default shows the user one" {
  user_set effort.tests high
  "$VBW" config set effort.tests low > /dev/null
  "$VBW" config set effort.tests default > /dev/null
  config_has_line "effort.tests: high (user)"
}

# Principle: Use a parameterized test for several inputs.
@test "--user set on an empty defaults file is refused and leaves the file as it was" {
  damaged_set_refused ''
}

# Principle: Use a parameterized test for several inputs.
@test "--user set on a whitespace-only defaults file is refused and leaves the file as it was" {
  damaged_set_refused $' \n\t\n'
}

# Principle: Use a parameterized test for several inputs.
@test "--user set on a defaults file holding two JSON documents is refused and leaves the file as it was" {
  damaged_set_refused '{} {}'
}

# Principle: The test stays green when you restructure the code without changing its behavior.
@test "a damaged defaults file gives no test author and no tests role" {
  user_raw 'not json'
  next_is '.test_author == null and (.effort | has("tests") | not)'
  models_are 'has("tests") | not'
}

# Principle: The test stays green when you restructure the code without changing its behavior.
@test "with a damaged defaults file the clone's test author and tests model still apply" {
  user_raw 'not json'
  "$VBW" config set test_author my.plugin:tests_v2 > /dev/null
  "$VBW" config set model.tests sonnet > /dev/null
  next_is '.test_author == "my.plugin:tests_v2"'
  models_are '.tests == "sonnet"'
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "set --user test_author works outside a VBW project and outside git" {
  cd "$PLAIN"
  user_accepts test_author "$AUTHOR" '.test_author == "adw-light:adw-test-writer"'
}

# Principle: Use a parameterized test for several inputs.
@test "with no home and an empty CLAUDE_CONFIG_DIR, config models exits 0 cleanly and prints the profile's map" {
  homeless_reads_as_profile config models '. == $p[0].balanced'
}

# Principle: Use a parameterized test for several inputs.
@test "with no home and an empty CLAUDE_CONFIG_DIR, next --json exits 0 cleanly with the profile's efforts" {
  homeless_reads_as_profile next --json '.effort == $e[0].balanced'
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "with no home and no CLAUDE_CONFIG_DIR, set --user is refused and writes no defaults file" {
  run --separate-stderr env -u HOME -u CLAUDE_CONFIG_DIR "$VBW" config set --user model.dev opus < /dev/null
  [ "$status" -eq 2 ] && [ -z "$output" ] || { echo "exit $status, stdout: $output, stderr: $stderr"; false; }
  [ -z "$(find "$TEST_ROOT" -name defaults.json)" ] || { find "$TEST_ROOT" -name defaults.json; false; }
}
