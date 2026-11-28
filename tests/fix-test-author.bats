#!/usr/bin/env bats

load helper

RUN="$BATS_TEST_DIRNAME/helpers/run-workflow.js"
WF="$PLUGIN_ROOT/workflows/fixing.js"
T='adw-light:adw-test-writer'
DEV='{"status":"done","summary":"s","notes":[],"refused":[]}'
ALL='{\"open\":false,\"recorded\":{\"F1\":true,\"F2\":true,\"F3\":true}}'
OK='{"fixdone":"ran","closed":["F1","F2","F3"],"open":[],"approval":[],"ended":true,"recorded":true,"report":"all recorded; run ended","state":"'"$ALL"'","refused":[]}'
CASES='[{"name":"wrong password is refused","behaviour":"a wrong password is refused","regression":"any password logs in","principle":"p"}]'
TA='{"files":["tests/a.bats"],"cases":'"$CASES"',"not_written":[],"red_run":{"command":"bats tests/a.bats","exit":1,"tail":"1 failing"},"blockers":[],"notes":[],"refused":[]}'
ONE='[["F1"]]'
NONE='{}'
QA='[{"id":"F1","req":"R1","finding":"login accepted any password","checks":["C1"],"check_files":["tests/a.bats"]}]'

setup() { command -v node > /dev/null 2>&1 || skip "node is not installed"; }
teardown() { vbw_teardown; }

wf() { node "$RUN" "$WF" "$1" "$2"; }

responses() {
  jq -nc --argjson d "$DEV" --argjson ok "$OK" --argjson extra "${1:-$NONE}" '{"F1": $d, "F2": $d, "F3": $d, "F1+F3": $d, "close run": $ok} + $extra'
}

with_author() {
  jq -nc --arg t "$T" --argjson qa "$QA" --argjson g "${1:-$ONE}" '{groups: $g, session: "s", test_author: $t, qa_fixes: $qa}'
}

same_as_unset() {
  local unset_out set_out
  unset_out=$(wf '{"groups":[["F1","F3"],["F2"]],"session":"s"}' "$(responses)")
  set_out=$(wf "$1" "$(responses)")
  jq -en --argjson a "$unset_out" --argjson b "$set_out" '$a == $b' || { echo "$unset_out"; echo "$set_out"; false; }
}

held_without_dev() {
  local ta out
  ta=$(jq -nc --argjson ta "$TA" --argjson red "$1" '$ta + {red_run: $red}')
  out=$(wf "$(with_author)" "$(responses "$(jq -nc --argjson ta "$ta" '{"tests F1": $ta}')")")
  printf '%s' "$out" | jq -e '.result.results[0].status == "blocked" and ([.calls[] | select(.opts.agentType == "vbw:dev")] | length) == 0' || { echo "$out"; false; }
}

# Principle: Resistance to refactoring is not negotiable, because a test that fails on every refactor trains the team to ignore failures.
@test "pin: without a test author, qa_fixes in the args changes nothing in the round" {
  same_as_unset "$(jq -nc --argjson qa "$QA" '{groups: [["F1","F3"],["F2"]], session: "s", qa_fixes: $qa}')"
}

# Principle: Resistance to refactoring is not negotiable, because a test that fails on every refactor trains the team to ignore failures.
@test "pin: a test author with no QA fix in any group runs the round as without one" {
  same_as_unset "$(jq -nc --arg t "$T" '{groups: [["F1","F3"],["F2"]], session: "s", test_author: $t, qa_fixes: [{id: "F9", req: "R9", finding: "x", checks: [], check_files: []}]}')"
}

# Principle: Resistance to refactoring is not negotiable, because a test that fails on every refactor trains the team to ignore failures.
@test "pin: a test author without qa_fixes in the args (an older router) runs the round as without one" {
  same_as_unset "$(jq -nc --arg t "$T" '{groups: [["F1","F3"],["F2"]], session: "s", test_author: $t}')"
}

# Principle: Observable behavior is an operation or a state that helps a client reach one of its goals.
@test "red: a group with a QA fix asks the test author first, then the Dev, then closes the run" {
  run wf "$(with_author)" "$(responses "$(jq -nc --argjson ta "$TA" '{"tests F1": $ta}')")"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --arg t "$T" '[.calls[].opts.label] == ["tests F1","F1","close run"] and [.calls[].opts.agentType] == [$t,"vbw:dev","vbw:lead"]' || { echo "$output"; false; }
}

# Principle: For a text-producing function, assert on a transformation of the input.
@test "red: the test author's task carries the fix id, its finding, requirement, checks and check files" {
  run wf "$(with_author)" "$(responses "$(jq -nc --argjson ta "$TA" '{"tests F1": $ta}')")"
  printf '%s' "$output" | jq -e --arg t "$T" '([.calls[] | select(.opts.agentType == $t)][0].prompt // "")
    | contains("F1") and contains("login accepted any password") and contains("R1") and contains("C1") and contains("tests/a.bats")' || { echo "$output"; false; }
}

# Principle: Observable behavior is an operation or a state that helps a client reach one of its goals.
@test "red: with no tests model or effort, the test author call carries no model and no effort, and asks for the shared result schema" {
  local args
  args=$(jq -nc --argjson a "$(with_author)" '$a + {rigor: {P1: {tier: "deep", models: {dev: "opus"}}}, models: {dev: "opus", lead: "opus"}, effort: {dev: {fix: "high"}, lead: {close: "low"}}}')
  run wf "$args" "$(responses "$(jq -nc --argjson ta "$TA" '{"tests F1": $ta}')")"
  printf '%s' "$output" | jq -e --arg t "$T" '([.calls[] | select(.opts.agentType == $t)][0].opts // {}) as $o
    | ($o | keys) == ["agentType","label","phase","schema"]
    and ($o.schema.required | sort) == (["files","cases","not_written","red_run","blockers","notes","refused"] | sort)
    and $o.schema.properties.cases.items.required == ["name","behaviour","regression","principle"]
    and $o.schema.properties.red_run.required == ["command","exit","tail"]' || { echo "$output"; false; }
}

# Principle: Check the call count and the arguments of each mocked call.
@test "red: a set tests model and effort reach the test author call, and every other call stays as without them" {
  local base unset_out
  base=$(jq -nc --argjson a "$(with_author)" '$a + {rigor: {P1: {tier: "deep", models: {dev: "opus"}}}, models: {dev: "opus", lead: "opus"}, effort: {dev: {fix: "high"}, lead: {close: "low"}}}')
  unset_out=$(wf "$base" "$(responses "$(jq -nc --argjson ta "$TA" '{"tests F1": $ta}')")")
  run wf "$(jq -nc --argjson b "$base" '$b | .models.tests = "sonnet" | .effort.tests = {write: "medium"}')" "$(responses "$(jq -nc --argjson ta "$TA" '{"tests F1": $ta}')")"
  printf '%s' "$output" | jq -e --arg t "$T" '[.calls[] | select(.opts.agentType == $t) | .opts | [.model, .effort]] == [["sonnet", "medium"]]' || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --arg t "$T" --argjson u "$unset_out" '(.calls[] | select(.opts.agentType == $t) | .opts) |= del(.model, .effort) | .calls == $u.calls' || { echo "$output"; false; }
}

# Principle: For a text-producing function, assert on a transformation of the input.
@test "red: after the hand-off the Dev is told the test author's files and cases, and the result names the hand-off" {
  run wf "$(with_author)" "$(responses "$(jq -nc --argjson ta "$TA" '{"tests F1": $ta}')")"
  printf '%s' "$output" | jq -e --arg t "$T" '([.calls[] | select(.opts.agentType == "vbw:dev")][0].prompt // "")
    | contains($t) and contains("tests/a.bats") and contains("wrong password is refused")' || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --arg t "$T" '.result.results[0] | .status == "done" and .test_author.by == $t and .test_author.files == ["tests/a.bats"]' || { echo "$output"; false; }
}

# Principle: Write an integration test for each happy path through a controller, plus each edge case that no unit test reaches.
@test "red: in a round of two groups only the group with a QA fix gets a test author, and the other runs as today" {
  local unset_out
  unset_out=$(wf '{"groups":[["F1"],["F2"]],"session":"s"}' "$(responses)")
  run wf "$(with_author '[["F1"],["F2"]]')" "$(responses "$(jq -nc --argjson ta "$TA" '{"tests F1": $ta}')")"
  printf '%s' "$output" | jq -e --argjson u "$unset_out" '[.calls[].opts.label] as $l | ($l | index("tests F1")) as $ta
    | $ta != null and $ta < ($l | index("F1")) and ($l | index("tests F2")) == null
    and ([.calls[] | select(.opts.label == "F2")][0].prompt == [$u.calls[] | select(.opts.label == "F2")][0].prompt)
    and (.result.results[1] | has("test_author") | not)' || { echo "$output"; false; }
}

# Principle: Write an integration test for each happy path through a controller, plus each edge case that no unit test reaches.
@test "red: two QA fixes in one group get one test author call that names both findings and both files" {
  local qa args
  qa=$(jq -nc --argjson qa "$QA" '$qa + [{id: "F3", req: "R3", finding: "refund sent twice", checks: ["C2"], check_files: ["tests/b.bats"]}]')
  args=$(jq -nc --arg t "$T" --argjson qa "$qa" '{groups: [["F1","F3"]], session: "s", test_author: $t, qa_fixes: $qa}')
  run wf "$args" "$(responses "$(jq -nc --argjson ta "$TA" '{"tests F1+F3": $ta}')")"
  printf '%s' "$output" | jq -e --arg t "$T" '[.calls[] | select(.opts.agentType == $t)] as $c
    | ($c | length) == 1 and $c[0].opts.label == "tests F1+F3"
    and ($c[0].prompt | contains("login accepted any password") and contains("refund sent twice") and contains("tests/a.bats") and contains("tests/b.bats"))' || { echo "$output"; false; }
}

# Principle: Write an integration test for each happy path through a controller, plus each edge case that no unit test reaches.
@test "red: a test author that stops before reporting holds its group open, with no Dev call and no fix done" {
  run wf "$(with_author)" "$(responses)"
  printf '%s' "$output" | jq -e --arg t "$T" '[.calls[].opts.label] == ["tests F1","close run"]
    and .result.results[0].status == "blocked" and .result.fixdone.command == null
    and .result.fixdone.left_out == [{"fix":"F1","status":"blocked"}]
    and any(.logs[]; contains("F1") and contains($t))' || { echo "$output"; false; }
}

# Principle: For a text-producing function, assert on a transformation of the input.
@test "red: a test author blocker reaches the result and the log verbatim, and no Dev runs" {
  local ta
  ta=$(jq -nc '{files: [], cases: [], not_written: [], red_run: {command: "", exit: 0, tail: "no case written"}, blockers: ["may not delete tests/old.bats"], notes: [], refused: []}')
  run wf "$(with_author)" "$(responses "$(jq -nc --argjson ta "$ta" '{"tests F1": $ta}')")"
  printf '%s' "$output" | jq -e '.result.results[0].test_author.blockers == ["may not delete tests/old.bats"]
    and any(.logs[]; contains("may not delete tests/old.bats"))
    and ([.calls[] | select(.opts.agentType == "vbw:dev")] | length) == 0' || { echo "$output"; false; }
}

# Principle: Use a parameterized test for several inputs.
@test "red: a red run that exited 0 holds the group with no Dev call" {
  held_without_dev '{"command":"bats tests/a.bats","exit":0,"tail":"1 test, 0 failures"}'
}

# Principle: Use a parameterized test for several inputs.
@test "red: a red run with no command holds the group with no Dev call" {
  held_without_dev '{"command":"","exit":0,"tail":"no run"}'
}

# Principle: Observable behavior is an operation or a state that helps a client reach one of its goals.
@test "red: a refusal the test author saw reaches the result under its label, and the Dev still runs" {
  local ta
  ta=$(jq -nc --argjson ta "$TA" '$ta + {refused: ["VBW guard: tests/shared.sh is shared. Next: use a new file"]}')
  run wf "$(with_author)" "$(responses "$(jq -nc --argjson ta "$ta" '{"tests F1": $ta}')")"
  printf '%s' "$output" | jq -e '.result.refused == [{"by":"tests F1","text":"VBW guard: tests/shared.sh is shared. Next: use a new file"}]
    and any(.calls[]; .opts.label == "F1")' || { echo "$output"; false; }
}

qa_fix_next() {
  vbw_setup
  vbw_git_project
  "$VBW" init > /dev/null
  jq '.requirements = [
        {id:"R1", text:"Pay", proof:"auto", status:"failing", milestone:"M1"},
        {id:"R2", text:"Trustworthy", proof:"human", status:"accepted", milestone:"M1"},
        {id:"R3", text:"Refund", proof:"auto", status:"proven", milestone:"M1"}]
      | .checks = [{id:"C1", req:"R1", run:["true"], files:["tests/pay.sh"]},
                   {id:"C2", req:"R3", run:["true"], files:["tests/shared.sh"]},
                   {id:"C3", req:"R1", run:["true"], files:["tests/shared.sh"]}]
      | .phases = [{id:"P1", title:"Pay", reqs:["R1","R2","R3"], milestone:"M1"}]
      | .plans = [{id:"P1.1", phase:"P1", title:"Form", reqs:["R1"], files:["a.js"], after:[], status:"done"},
                  {id:"P1.2", phase:"P1", title:"Refund", reqs:["R3"], files:["r.js"], after:[], status:"done"}]
      | .fixes = [{id:"F1", req:"R1", attempts:0, status:"open", source:"qa", note:"login accepted any password"},
                  {id:"F2", req:"R1", attempts:0, status:"open", note:"C1"}]
      | .protected = ["tests/pay.sh","tests/shared.sh"]' .vbw/record.json > "$TEST_ROOT/r.json"
  cp "$TEST_ROOT/r.json" .vbw/record.json
  printf '# Shop\n\n## Requirements\n\n- R1 [auto] Pay\n- R2 [human] Trustworthy\n- R3 [auto] Refund\n' > .vbw/spec.md
  local hash tree digest
  hash=$(vbw_contract_hash)
  tree=$(vbw_code_tree)
  # shellcheck disable=SC2016 # because vbw_kernel expands these variables, not this shell
  digest=$(vbw_kernel '. "$VBW_LIB/cmd-next.sh"; qa_combined "$(cat "$VBW_RECORD")" | jq -r .P1')
  jq --arg h "$hash" --arg t "$tree" --arg d "$digest" '.evidence = {at: "2026-10-01T09:00:00Z", contract: $h, tree: $t, passed: true, checks: {}, commands: {}, scope: []}
    | .phases |= map(.qa = {result: "pass", tier: "standard", tree: $d, at: "2026-10-01T09:00:00Z"})' .vbw/record.json > "$TEST_ROOT/n.json"
  cp "$TEST_ROOT/n.json" .vbw/record.json
  vbw_consent_contract
  # shellcheck disable=SC2016 # because vbw_kernel expands these variables, not this shell
  vbw_kernel '. "$VBW_LIB/cmd-approve.sh"; approve_commands "$(cat "$VBW_RECORD")" > /dev/null'
  "$VBW" next --json < /dev/null
}

# Principle: Feed input, check the return value.
@test "red: vbw next --json lists each open QA fix with its finding, its requirement's checks and the check files no other requirement uses" {
  run qa_fix_next
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e '.action == "fix" and .detail.groups == [["F1","F2"]]' || { echo "$output"; false; }
  printf '%s' "$output" | jq -e '.detail.qa_fixes == [{"id":"F1","req":"R1","finding":"login accepted any password","checks":["C1","C3"],"check_files":["tests/pay.sh"]}]' || { echo "$output"; false; }
}

# Principle: Check the call count and the arguments of each mocked call.
@test "red: the test author schema requires notes and red_run and says what a blocker is" {
  run wf "$(with_author)" "$(responses "$(jq -nc --argjson ta "$TA" '{"tests F1": $ta}')")"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --arg t "$T" '[.calls[] | select(.opts.agentType == $t)][0].opts.schema
    | (.required | index("notes") != null and index("red_run") != null)
      and (.properties.blockers.description | type == "string" and (gsub("\\s"; "") | length > 0))' || { echo "$output"; false; }
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "red: test author notes leave the Dev running, and the result's hand-off and the log hold them" {
  local n='helper lint finding'
  run wf "$(with_author)" "$(responses "$(jq -nc --argjson ta "$TA" --arg n "$n" '{"tests F1": ($ta + {notes: [$n]})}')")"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --arg n "$n" '[.calls[].opts.label] == ["tests F1","F1","close run"]
    and .result.results[0].status == "done"
    and .result.results[0].test_author.notes == [$n]
    and any(.logs[]; contains($n))' || { echo "$output"; false; }
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "red: a Dev that stops before reporting after the hand-off leaves the result holding the test author's hand-off and notes" {
  local n='helper lint finding'
  run wf "$(with_author)" "$(responses "$(jq -nc --argjson ta "$TA" --arg n "$n" '{"tests F1": ($ta + {notes: [$n]}), "F1": null}')")"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --arg n "$n" --arg t "$T" '.result.results[0]
    | .status == "interrupted" and .test_author.by == $t and .test_author.notes == [$n]' || { echo "$output"; false; }
}
