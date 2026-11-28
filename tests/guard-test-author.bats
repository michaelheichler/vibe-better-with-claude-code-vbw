#!/usr/bin/env bats
# Issue #8: the file guard refuses test-file writes by VBW agents while a test author is configured.

load helper
load fixture-helper

AUTHOR=adw-light:adw-test-writer

author_project() {
  vbw_setup
  vbw_git_project
  "$VBW" init > /dev/null
  mkdir -p src tests
}

setup_file() { fixture_build author author_project; }
setup() { fixture_copy author; }
teardown() { vbw_teardown; }
teardown_file() { fixture_teardown; }

plan_run() { VBW_SESSION_ID=s1 "$VBW" run start plan > /dev/null; }

lease() {
  jq --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg k "$1" --argjson f "$2" --argjson x "${3:-null}" --argjson pr "${4:-[]}" \
    '{schema: 4, lease: ({run: "r1", kind: $k, session: "s1", started_at: $at, files: $f} + ($x // {})), protected: $pr} + del(.schema, .lease, .protected)' \
    .vbw/record.json > "$TEST_ROOT/l.json"
  cp "$TEST_ROOT/l.json" .vbw/record.json
  mkdir -p .vbw/runtime && : > .vbw/runtime/run-open
}

build_lease() { lease build '["src/pay.js"]' '{"editable": ["tests/c1.test.js"]}' '["tests/c1.test.js"]'; }
fix_lease() { lease fix '["src/pay.js"]' '{"editable": ["tests/c1.test.js"]}' '["tests/c1.test.js", "tests/c2.test.js"]'; }

author_set() { "$VBW" config set test_author "${1:-$AUTHOR}" > /dev/null; }

settings_raw() {
  local f
  f="$(git rev-parse --path-format=absolute --git-common-dir)/vbw/settings.json"
  mkdir -p "${f%/*}"
  printf '%s' "$1" > "$f"
}

call() {
  local d=${4:-$PROJECT}
  jq -nc --arg a "$1" --arg t "$2" --arg p "$3" --arg d "$d" \
    '{hook_event_name: "PreToolUse", session_id: "s1", cwd: $d, tool_name: $t, agent_id: "a1", agent_type: $a,
      tool_input: {file_path: $p, content: "x", old_string: "a", new_string: "b"}}' \
    | HOOK_PROJECT_DIR="$d" vbw_hook PreToolUse "$2"
}

denied() { [ "$(printf '%s' "$output" | jq -r '.hookSpecificOutput.permissionDecision // empty')" = deny ] || { echo "not denied: $output"; false; }; }
reason() { printf '%s' "$output" | jq -r '.hookSpecificOutput.permissionDecisionReason // empty'; }
names() { [[ "$(reason)" == *"$1"* ]] || { echo "the reason does not name $1: $output"; false; }; }
no_answer() { [ -z "$output" ] || { echo "answered: $output"; false; }; }

denied_to_vbw_agent() {
  plan_run
  author_set
  run call "$1" Write tests/x.test.js
  denied
  names tests/x.test.js
  names "$AUTHOR"
}

user_defaults_raw() {
  mkdir -p "$CLAUDE_CONFIG_DIR/vbw"
  printf '%s' "$1" > "$CLAUDE_CONFIG_DIR/vbw/defaults.json"
}

guard_agrees_with_kernel() {
  local raw guard
  raw=$(jq -cn --arg v "$1" '{test_author: $v}')
  run jq -ne -L "$PLUGIN_ROOT/hooks" --arg s "$raw" 'include "common"; test_author_setting(""; $s) != null'
  guard=$status
  [ "$guard" -le 1 ] || { echo "the guard's jq failed for '$1': $output"; false; }
  run "$VBW" config set --user test_author "$1" < /dev/null
  [ $((guard == 0)) -eq $((status == 0)) ] || { echo "for '$1' the guard's jq exits $guard and the kernel exits $status: $output"; false; }
}

homeless_call() {
  (
    export CLAUDE_CONFIG_DIR=
    unset "$@"
    call vbw:lead Write tests/x.test.js
  )
}

homeless_clone_author_denies() {
  plan_run
  author_set
  run homeless_call "$@"
  denied
  names "$AUTHOR"
}

unset_author_answers_nothing() {
  plan_run
  settings_raw "$1"
  run call vbw:lead Write tests/x.test.js
  no_answer
}

# Principle: Use a parameterized test for several inputs.
@test "with a test author set, the Lead is refused a test-file write under a plan run, naming the file and the author" {
  denied_to_vbw_agent vbw:lead
}

# Principle: Use a parameterized test for several inputs.
@test "with a test author set, the Dev is refused a test-file write under a plan run, naming the file and the author" {
  denied_to_vbw_agent vbw:dev
}

# Principle: Use a parameterized test for several inputs.
@test "with a test author set, the Debugger is refused a test-file write under a plan run, naming the file and the author" {
  denied_to_vbw_agent vbw:debugger
}

# Principle: Use a parameterized test for several inputs.
@test "with a test author set, the Docs agent is refused a test-file write under a plan run, naming the file and the author" {
  denied_to_vbw_agent vbw:docs
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "with a test author set, the Dev is refused an Edit of a test file its build run covers, naming the author" {
  lease build '["src/", "tests/"]'
  author_set
  run call vbw:dev Edit tests/x.test.js
  denied
  names "$AUTHOR"
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "with a test author set, the Dev is refused the build run's editable check file, naming the author" {
  build_lease
  author_set
  run call vbw:dev Write tests/c1.test.js
  denied
  names "$AUTHOR"
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "in a linked worktree the guard reads the test author from the common git dir, not the worktree's own git dir" {
  git add -A
  git commit -q -m "chore(test): vbw init"
  git worktree add -q "$TEST_ROOT/wt"
  cd "$TEST_ROOT/wt"
  plan_run
  author_set
  mkdir -p "$(git rev-parse --absolute-git-dir)/vbw"
  printf '{"test_author": "decoy-writer"}' > "$(git rev-parse --absolute-git-dir)/vbw/settings.json"
  run call vbw:lead Write tests/x.test.js "$TEST_ROOT/wt"
  denied
  names "$AUTHOR"
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "in a submodule at the path worktrees/sub the guard reads the test author from the submodule's own git dir" {
  vbw_submodule worktrees/sub
  cd worktrees/sub
  "$VBW" init > /dev/null
  plan_run
  author_set
  run call vbw:lead Write tests/x.test.js "$PROJECT/worktrees/sub"
  denied
  names "$AUTHOR"
}

# Principle: The test stays green when you restructure the code without changing its behavior.
@test "with no test author set, the Lead writes a test file under a plan run unanswered" {
  plan_run
  run call vbw:lead Write tests/x.test.js
  no_answer
}

# Principle: The test stays green when you restructure the code without changing its behavior.
@test "with no test author set, the Dev writes the build run's editable check file unanswered" {
  build_lease
  run call vbw:dev Write tests/c1.test.js
  no_answer
}

# Principle: A test must verify what the code does for its client, never how it does it.
@test "the test author writes a test file under a plan run unanswered" {
  plan_run
  author_set
  run call "$AUTHOR" Write tests/x.test.js
  no_answer
}

# Principle: A test must verify what the code does for its client, never how it does it.
@test "with a test author set, the Lead still writes .vbw/map.md under a plan run unanswered" {
  plan_run
  author_set
  run call vbw:lead Write .vbw/map.md
  no_answer
}

# Principle: A test must verify what the code does for its client, never how it does it.
@test "with a test author set, the Lead's product-file write under a plan run gets the planning refusal, not the hand-off" {
  plan_run
  author_set
  run call vbw:lead Write src/app.js
  denied
  [[ "$(reason)" != *"$AUTHOR"* ]] || { echo "the planning refusal names the author: $output"; false; }
}

# Principle: A test must verify what the code does for its client, never how it does it.
@test "the test author writes the build run's editable check file unanswered" {
  build_lease
  author_set
  run call "$AUTHOR" Write tests/c1.test.js
  no_answer
}

# Principle: A test must verify what the code does for its client, never how it does it.
@test "the test author writes the fix run's editable check file unanswered" {
  fix_lease
  author_set
  run call "$AUTHOR" Write tests/c1.test.js
  no_answer
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "the test author is refused a protected check file of another requirement under a fix run" {
  fix_lease
  author_set
  run call "$AUTHOR" Write tests/c2.test.js
  denied
  names tests/c2.test.js
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "the test author is refused a test file outside the fix run's files" {
  fix_lease
  author_set
  run call "$AUTHOR" Write tests/c3.test.js
  denied
  names tests/c3.test.js
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "the test author is refused a write under a run whose agents only read" {
  lease qa '[]'
  author_set
  run call "$AUTHOR" Write tests/x.test.js
  denied
}

# Principle: The test stays green when you restructure the code without changing its behavior.
@test "with a test author set, a workflow subagent writes a test file under a plan run unanswered" {
  plan_run
  author_set
  run call workflow-subagent Write tests/x.test.js
  no_answer
}

# Principle: Use a parameterized test for several inputs.
@test "a settings file that is not JSON reads as no test author" {
  unset_author_answers_nothing '{'
}

# Principle: Use a parameterized test for several inputs.
@test "an empty stored test author reads as no test author" {
  unset_author_answers_nothing '{"test_author":""}'
}

# Principle: Use a parameterized test for several inputs.
@test "a stored test author that is not a string reads as no test author" {
  unset_author_answers_nothing '{"test_author":5}'
}

# Principle: Use a parameterized test for several inputs.
@test "a stored test author with two plugin separators reads as no test author" {
  unset_author_answers_nothing '{"test_author":"a:b:c"}'
}

# Principle: Use a parameterized test for several inputs.
@test "a stored test author in the vbw namespace reads as no test author" {
  unset_author_answers_nothing '{"test_author":"vbw:lead"}'
}

# Principle: Use a parameterized test for several inputs.
@test "a settings file without a test author reads as no test author" {
  unset_author_answers_nothing '{"check_jobs":2}'
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "with only a user test author, the Lead is refused a test-file write under a plan run, naming the file and the author" {
  plan_run
  user_defaults_raw "{\"test_author\": \"$AUTHOR\"}"
  run call vbw:lead Write tests/x.test.js
  denied
  names tests/x.test.js
  names "$AUTHOR"
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "a clone test author set to none turns a user test author off in the guard" {
  plan_run
  user_defaults_raw "{\"test_author\": \"$AUTHOR\"}"
  "$VBW" config set test_author none > /dev/null
  run call vbw:lead Write tests/x.test.js
  no_answer
}

# Principle: The test stays green when you restructure the code without changing its behavior.
@test "a user defaults file that is not JSON reads as no test author" {
  plan_run
  user_defaults_raw 'not json'
  run call vbw:lead Write tests/x.test.js
  no_answer
}

# Principle: Use a parameterized test for several inputs.
@test "the guard and the kernel agree on a valid plugin-qualified test author" {
  guard_agrees_with_kernel "$AUTHOR"
}

# Principle: Use a parameterized test for several inputs.
@test "the guard and the kernel agree on an agent in the vbw namespace" {
  guard_agrees_with_kernel vbw:x
}

# Principle: Use a parameterized test for several inputs.
@test "the guard and the kernel agree on a bare none" {
  guard_agrees_with_kernel none
}

# Principle: Use a parameterized test for several inputs.
@test "the guard and the kernel agree on a plugin-qualified agent named none" {
  guard_agrees_with_kernel plugin:none
}

# Principle: Use a parameterized test for several inputs.
@test "the guard and the kernel agree on two plugin separators" {
  guard_agrees_with_kernel a:b:c
}

# Principle: Use a parameterized test for several inputs.
@test "the guard and the kernel agree on a name made of digits" {
  guard_agrees_with_kernel 5
}

# Principle: Use a parameterized test for several inputs.
@test "the guard and the kernel agree on an empty value" {
  guard_agrees_with_kernel ""
}

# Principle: Use a parameterized test for several inputs.
@test "with no home and an empty CLAUDE_CONFIG_DIR, a clone test author still refuses the Lead a test-file write under a plan run" {
  homeless_clone_author_denies HOME
}

# Principle: Use a parameterized test for several inputs.
@test "with no home and no CLAUDE_CONFIG_DIR, a clone test author still refuses the Lead a test-file write under a plan run" {
  homeless_clone_author_denies HOME CLAUDE_CONFIG_DIR
}
