#!/usr/bin/env bats

load helper

RUN="$BATS_TEST_DIRNAME/helpers/run-workflow-all.js"
WF="$PLUGIN_ROOT/workflows/investigating.js"

DIAG='{"root_cause":"the cache key ignores the locale","evidence":"trace shows no locale in the key","confidence":"high","rejected":["the template"],"fix":"add the locale to the cache key","unknowns":[],"refused":[]}'
EVID='{"reproduction":"","hypotheses":[],"refused":[]}'
DONE='{"status":"fixed","summary":"s","root_cause":"the cache key ignores the locale","files":["src/cache.js"],"commit":"abc1234","regression_test":"tests/cache.bats","refused":[]}'
TA='{"files":["tests/cache.bats"],"cases":[{"name":"locale in the key","behaviour":"two locales do not share a page","regression":"locale dropped from the key","principle":"R12"}],"not_written":[],"red_run":{"command":"bats tests/cache.bats","exit":1,"tail":"not ok 1"},"blockers":[],"notes":[],"refused":[]}'
WRITER='adw-light:adw-test-writer'

set_args() {
  jq -cn --argjson diag "$DIAG" --arg ta "$WRITER" '{problem: "the page is blank", fix: $diag, test_author: $ta}' | jq -c ". + $1"
}

fix_resp() {
  jq -cn --argjson ta "$1" --argjson done "$DONE" '{"tests regression": $ta, "debugger fix": $done}'
}

run_wf() {
  node "$RUN" "$WF" "$1" "$2"
}

investigate_resp() {
  jq -cn --argjson e "$EVID" --argjson d "$DIAG" '{"debugger reproduce": $e, "debugger trace": $e, "debugger history": $e, "debugger diagnose": $d}'
}

setup_file() {
  command -v node > /dev/null 2>&1 || return 0
  BASE_FIX=$(run_wf "$(jq -cn --argjson diag "$DIAG" '{problem: "the page is blank", fix: $diag}')" "$(fix_resp "$TA")")
  BASE_INV=$(run_wf '{"problem":"the page is blank"}' "$(investigate_resp)")
  export BASE_FIX BASE_INV
}

setup() { command -v node > /dev/null 2>&1 || skip "node is not installed"; }

expect() {
  local out=$1 filter=$2
  shift 2
  printf '%s' "$out" | jq -e "$@" "$filter" > /dev/null || { printf '%s\n' "$out"; false; }
}

fix_run_matches_the_unset_run() {
  local out
  out=$(run_wf "$(jq -cn --argjson diag "$DIAG" --argjson ta "$1" '{problem: "the page is blank", fix: $diag, test_author: $ta}')" "$(fix_resp "$TA")")
  expect "$out" '.calls == $base.calls and .result == $base.result' --argjson base "$BASE_FIX"
}

unusable_result_blocks_the_fix() {
  local out
  out=$(run_wf "$(set_args '{}')" "$(fix_resp "$1")")
  expect "$out" '[.calls[].opts.label] == ["tests regression"]'
  expect "$out" '(.result.blocked.blockers | length) > 0'
  expect "$out" '(.result | has("fixed")) | not'
}

# Principle: Reserve this style for calls that cross the application boundary.
@test "the investigate run keeps its four Debugger calls" {
  expect "$BASE_INV" '[.calls[].opts.label] == ["debugger reproduce","debugger trace","debugger history","debugger diagnose"]'
  expect "$BASE_INV" '([.calls[].opts.agentType] | unique) == ["vbw:debugger"]'
}

# Principle: A test must verify what the code does for its client, never how it does it.
@test "a set test author changes nothing in the investigate run" {
  local out
  out=$(run_wf "$(jq -cn --arg ta "$WRITER" '{problem: "the page is blank", test_author: $ta}')" "$(investigate_resp)")
  expect "$out" '.calls == $base.calls' --argjson base "$BASE_INV"
  expect "$out" '(.result | has("regression")) | not'
}

# Principle: Confirm that no other calls happened.
@test "with no test author the fix run is one Debugger call that returns its fix" {
  expect "$BASE_FIX" '[.calls[].opts.label] == ["debugger fix"]'
  expect "$BASE_FIX" '.result.fixed.commit == "abc1234"'
}

# Principle: Use a parameterized test for several inputs.
@test "a null test author gives the same fix run as none" {
  fix_run_matches_the_unset_run 'null'
}

# Principle: Use a parameterized test for several inputs.
@test "an empty test author gives the same fix run as none" {
  fix_run_matches_the_unset_run '""'
}

# Principle: Use a parameterized test for several inputs.
@test "a numeric test author gives the same fix run as none" {
  fix_run_matches_the_unset_run '7'
}

# Principle: Check the call count and the arguments of each mocked call.
@test "a set test author writes the regression test from the diagnosis before the Debugger fixes against it" {
  local out
  out=$(run_wf "$(set_args '{"root":"/r/Proj"}')" "$(fix_resp "$TA")")
  expect "$out" '[.calls[].opts.label] == ["tests regression","debugger fix"]'
  expect "$out" '.calls[0].opts.agentType == $ta and .calls[1].opts.agentType == "vbw:debugger"' --arg ta "$WRITER"
  expect "$out" '.calls[0].opts.phase == "Fix"'
  expect "$out" '(.calls[0].opts.schema.required | sort) == ["blockers","cases","files","not_written","notes","red_run","refused"]'
  expect "$out" '(.calls[0].opts.schema.properties.cases.items.required | sort) == ["behaviour","name","principle","regression"]'
  expect "$out" '(.calls[0].opts.schema.properties.red_run.required | sort) == ["command","exit","tail"]'
  expect "$out" '(.calls[0].opts.schema.properties.not_written.items.required | sort) == ["name","reason"]'
  expect "$out" '.calls[0].prompt | contains($d.root_cause) and contains("/r/Proj")' --argjson d "$DIAG"
  expect "$out" '(.calls[1].prompt // "") | contains($ta.files[0]) and contains($ta.red_run.command)' --argjson ta "$TA"
  expect "$out" '.result.fixed.status == "fixed" and .result.regression.files == $ta.files' --argjson ta "$TA"
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "the Debugger is told the file and command the test author reported, not fixed ones" {
  local ta out
  ta=$(printf '%s' "$TA" | jq -c '.files = ["tests/warm.bats"] | .red_run.command = "bats -f warm tests/warm.bats"')
  out=$(run_wf "$(set_args '{}')" "$(fix_resp "$ta")")
  expect "$out" '(.calls[1].prompt // "") | contains("tests/warm.bats") and contains("bats -f warm tests/warm.bats") and (contains("tests/cache.bats") | not)'
}

# Principle: Feed input, check the return value.
@test "a test author blocker stops the run before the fix and is returned as given" {
  local ta out
  ta=$(printf '%s' "$TA" | jq -c '.files = [] | .blockers = ["cannot write tests/new.bats: the folder is missing"]')
  out=$(run_wf "$(set_args '{}')" "$(fix_resp "$ta")")
  expect "$out" '[.calls[].opts.label] == ["tests regression"]'
  expect "$out" '.result.blocked.by == "tests regression"'
  expect "$out" '.result.blocked.blockers == $ta.blockers' --argjson ta "$ta"
  expect "$out" '(.result | has("fixed")) | not'
}

# Principle: Use a parameterized test for several inputs.
@test "no result from the test author stops the run before the fix" {
  unusable_result_blocks_the_fix 'null'
}

# Principle: Use a parameterized test for several inputs.
@test "a test author result with no test file stops the run before the fix" {
  unusable_result_blocks_the_fix "$(printf '%s' "$TA" | jq -c '.files = [] | .blockers = []')"
}

# Principle: Use a parameterized test for several inputs.
@test "a regression test that did not fail before the fix stops the run" {
  unusable_result_blocks_the_fix "$(printf '%s' "$TA" | jq -c '.red_run.exit = 0')"
}

# Principle: Feed input, check the return value.
@test "a refusal the test author saw is returned under its label and the fix still runs" {
  local ta out
  ta=$(printf '%s' "$TA" | jq -c '.refused = ["vbw: config refused: not a clone setting\nNext: run vbw config set test_author <agent-type>"]')
  out=$(run_wf "$(set_args '{}')" "$(fix_resp "$ta")")
  expect "$out" '[.calls[].opts.label] == ["tests regression","debugger fix"]'
  expect "$out" '.result.refused[0].by == "tests regression" and .result.refused[0].text == $ta.refused[0]' --argjson ta "$ta"
}

# Principle: Check the call count and the arguments of each mocked call.
@test "with no tests model or effort, the test author call carries no model or effort while the Debugger keeps its own" {
  local out
  out=$(run_wf "$(set_args '{"models":{"debugger":"sonnet"},"effort":{"debugger":{"fix":"high"}}}')" "$(fix_resp "$TA")")
  expect "$out" '.calls[0].opts.agentType == $ta and (.calls[0].opts | (has("model") or has("effort")) | not)' --arg ta "$WRITER"
  expect "$out" '.calls[1].opts.model == "sonnet" and .calls[1].opts.effort == "high"'
}

# Principle: Check the call count and the arguments of each mocked call.
@test "a set tests model and effort reach the test author call, and every other call stays as without them" {
  local unset_out out
  unset_out=$(run_wf "$(set_args '{"models":{"debugger":"sonnet"},"effort":{"debugger":{"fix":"high"}}}')" "$(fix_resp "$TA")")
  out=$(run_wf "$(set_args '{"models":{"debugger":"sonnet","tests":"opus"},"effort":{"debugger":{"fix":"high"},"tests":{"write":"low"}}}')" "$(fix_resp "$TA")")
  expect "$out" '[.calls[] | select(.opts.agentType == $ta) | .opts | [.model, .effort]] == [["opus", "low"]]' --arg ta "$WRITER"
  expect "$out" '(.calls[] | select(.opts.agentType == $ta) | .opts) |= del(.model, .effort) | .calls == $u.calls' --arg ta "$WRITER" --argjson u "$unset_out"
}

# Principle: Check the call count and the arguments of each mocked call.
@test "the test author schema requires notes and red_run and says what a blocker is" {
  local out
  out=$(run_wf "$(set_args '{}')" "$(fix_resp "$TA")")
  expect "$out" '[.calls[] | select(.opts.agentType == $ta)][0].opts.schema
    | (.required | index("notes") != null and index("red_run") != null)
      and (.properties.blockers.description | type == "string" and (gsub("\\s"; "") | length > 0))' --arg ta "$WRITER"
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "test author notes leave the Debugger fix running, and the result and the log hold them" {
  local ta out
  ta=$(printf '%s' "$TA" | jq -c '.notes = ["helper lint finding"]')
  out=$(run_wf "$(set_args '{}')" "$(fix_resp "$ta")")
  expect "$out" '[.calls[].opts.label] == ["tests regression","debugger fix"]
    and .result.fixed.status == "fixed"
    and .result.regression.notes == $ta.notes
    and any(.logs[]; contains($ta.notes[0]))' --argjson ta "$ta"
}
