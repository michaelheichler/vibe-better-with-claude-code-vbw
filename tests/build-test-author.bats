#!/usr/bin/env bats

load helper

RUN="$BATS_TEST_DIRNAME/helpers/run-workflow.js"
BUILDING="$PLUGIN_ROOT/workflows/building.js"
TA='adw-light:adw-test-writer'
BASE='{"plans":["P1.1"],"rigor":{"P1":{"tier":"standard"}},"session":"s"}'
S1='[{"rule":"R1.1","break":"return true always","files":["src/pay.sh"],"check_file":"tests/c1.sh"}]'
TAOK='{"files":["tests/c1.sh"],"cases":[{"name":"pays","behaviour":"b","regression":"r","principle":"p"}],"not_written":[],"red_run":{"command":"sh tests/c1.sh","exit":0,"tail":"ok"},"blockers":[],"notes":[],"refused":[]}'
CLOSE='{"ended":true,"recorded":true,"report":"all recorded; run ended","state":"{\"open\":false,\"recorded\":{\"P1.1\":true,\"P1.2\":true}}","refused":[]}'

dev_says() { jq -nc --argjson s "$1" --arg n "$2" '{status: "done", summary: "s", notes: [$n], refused: [], survivors: $s}'; }

build() {
  node "$RUN" "$BUILDING" "$(jq -nc --argjson b "$BASE" --argjson x "$1" '$b + $x')" \
    "$(jq -nc --argjson c "$CLOSE" --argjson r "$2" '{"close run": $c} + $r')"
}

set_args() { jq -nc --arg t "$TA" --argjson x "$1" '{test_author: $t} + $x'; }

# Principle: A test must verify what the code does for its client, never how it does it.
@test "unset: a Dev answer with survivors keeps the calls and result of today" {
  run build '{}' "$(jq -nc --argjson d "$(dev_says "$S1" first)" '{"dev P1.1": $d}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --argjson s "$S1" '([.calls[].opts.label] == ["dev P1.1", "close run"])
    and ([.calls[].opts.agentType] == ["vbw:dev", "vbw:lead"])
    and (.calls[0].opts.schema.properties | keys == ["notes", "refused", "status", "summary"])
    and (.result.results[0].status == "done") and (.result.results[0].survivors == $s)' || { echo "$output"; false; }
}

# Principle: Use a parameterized test for several inputs.
@test "unset: an absent, empty, null or blank test_author gives the same calls" {
  local r
  r=$(jq -nc --argjson d "$(dev_says "$S1" first)" '{"dev P1.1": $d}')
  run jq -n --argjson a "$(build '{}' "$r")" --argjson b "$(build '{"test_author":""}' "$r")" \
    --argjson c "$(build '{"test_author":null}' "$r")" --argjson d "$(build '{"test_author":"  "}' "$r")" \
    -e '[$a.calls, $b.calls, $c.calls, $d.calls] | (unique | length == 1) and (.[0] | length == 2)'
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

# Principle: Confirm that no other calls happened.
@test "set: a Dev answer without survivors adds no call, and the Dev is told of the test author" {
  run build "$(set_args '{}')" "$(jq -nc --argjson d "$(dev_says '[]' first)" '{"dev P1.1": $d}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --arg t "$TA" '([.calls[].opts.label] == ["dev P1.1", "close run"])
    and (.calls[0].prompt | contains($t))
    and (.calls[0].opts.schema.required | index("survivors") != null)
    and ([.calls[] | select(.opts.agentType == $t)] | length == 0)' || { echo "$output"; false; }
}

# Principle: Check the call count and the arguments of each mocked call.
@test "set: one survivor leads to one test author call on its check file, then one Dev rerun" {
  run build "$(set_args '{}')" "$(jq -nc --argjson d "$(dev_says "$S1" first)" --argjson t "$TAOK" --argjson e "$(dev_says '[]' second)" \
    '{"dev P1.1": $d, "tests P1.1 tests/c1.sh": $t, "dev (rerun 1) P1.1": $e}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --arg t "$TA" '
    ([.calls[].opts.label] == ["dev P1.1", "tests P1.1 tests/c1.sh", "dev (rerun 1) P1.1", "close run"])
    and (.calls[1].opts.agentType == $t)
    and (.calls[1].prompt | contains("P1.1") and contains("tests/c1.sh") and contains("R1.1") and contains("return true always") and contains("src/pay.sh"))
    and (.calls[2].opts.agentType == "vbw:dev")
    and (.calls[2].prompt | contains("tests/c1.sh") and contains("R1.1") and contains("return true always") and contains("src/pay.sh") and contains("sh tests/c1.sh"))
    and (.result.results[0].status == "done")
    and (.result.results[0].notes == ["first", "second"])' || { echo "$output"; false; }
}

# Principle: Reserve this style for calls that cross the application boundary.
@test "set: with no tests model or effort, the test author call carries no model and no effort, and the rerun keeps both" {
  run build "$(set_args '{"models":{"dev":"sonnet"},"effort":{"dev":{"build":"high"}}}')" \
    "$(jq -nc --argjson d "$(dev_says "$S1" first)" --argjson t "$TAOK" --argjson e "$(dev_says '[]' second)" \
    '{"dev P1.1": $d, "tests P1.1 tests/c1.sh": $t, "dev (rerun 1) P1.1": $e}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e '
    ([.calls[] | select(.opts.label == "tests P1.1 tests/c1.sh")] | length == 1)
    and ([.calls[] | select(.opts.label == "tests P1.1 tests/c1.sh")][0].opts
      | (keys == ["agentType", "label", "phase", "schema"])
      and ((.schema.required | sort) == (["files", "cases", "not_written", "red_run", "blockers", "notes", "refused"] | sort)))
    and ([.calls[] | select(.opts.label == "dev (rerun 1) P1.1")][0].opts | .model == "sonnet" and .effort == "high")' || { echo "$output"; false; }
}

# Principle: Check the call count and the arguments of each mocked call.
@test "set: a set tests model and effort reach the test author call, and every other call stays as without them" {
  local r unset_out
  r=$(jq -nc --argjson d "$(dev_says "$S1" first)" --argjson t "$TAOK" --argjson e "$(dev_says '[]' second)" \
    '{"dev P1.1": $d, "tests P1.1 tests/c1.sh": $t, "dev (rerun 1) P1.1": $e}')
  unset_out=$(build "$(set_args '{"models":{"dev":"sonnet"},"effort":{"dev":{"build":"high"}}}')" "$r")
  run build "$(set_args '{"models":{"dev":"sonnet","tests":"opus"},"effort":{"dev":{"build":"high"},"tests":{"write":"max"}}}')" "$r"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e '[.calls[] | select(.opts.label == "tests P1.1 tests/c1.sh") | .opts | [.model, .effort]] == [["opus", "max"]]' || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --argjson u "$unset_out" '(.calls[] | select(.opts.label == "tests P1.1 tests/c1.sh") | .opts) |= del(.model, .effort) | .calls == $u.calls' || { echo "$output"; false; }
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "set: survivors on two check files lead to two test author calls, each told only its own file" {
  local s2
  s2=$(jq -nc --argjson s "$S1" '$s + [{"rule":"R1.2","break":"skip the fee","files":["src/fee.sh"],"check_file":"tests/c2.sh"}]')
  run build "$(set_args '{}')" "$(jq -nc --argjson d "$(dev_says "$s2" first)" --argjson t "$TAOK" --argjson e "$(dev_says '[]' second)" \
    '{"dev P1.1": $d, "tests P1.1 tests/c1.sh": $t, "tests P1.1 tests/c2.sh": ($t | .files = ["tests/c2.sh"]), "dev (rerun 1) P1.1": $e}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e '
    ([.calls[].opts.label | select(startswith("tests P1.1 "))] | sort == ["tests P1.1 tests/c1.sh", "tests P1.1 tests/c2.sh"])
    and ([.calls[] | select(.opts.label == "tests P1.1 tests/c1.sh")][0].prompt | contains("tests/c1.sh") and (contains("tests/c2.sh") | not))
    and ([.calls[] | select(.opts.label == "tests P1.1 tests/c2.sh")][0].prompt | contains("tests/c2.sh") and (contains("tests/c1.sh") | not))' || { echo "$output"; false; }
}

# Principle: Confirm that no other calls happened.
@test "set: two survivors on one check file lead to one test author call naming both rules" {
  local s2
  s2=$(jq -nc --argjson s "$S1" '$s + [{"rule":"R1.2","break":"skip the fee","files":["src/pay.sh"],"check_file":"tests/c1.sh"}]')
  run build "$(set_args '{}')" "$(jq -nc --argjson d "$(dev_says "$s2" first)" --argjson t "$TAOK" --argjson e "$(dev_says '[]' second)" \
    '{"dev P1.1": $d, "tests P1.1 tests/c1.sh": $t, "dev (rerun 1) P1.1": $e}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e '
    ([.calls[] | select(.opts.label | startswith("tests "))] | length == 1)
    and ([.calls[] | select(.opts.label | startswith("tests "))][0].prompt | contains("R1.1") and contains("R1.2"))' || { echo "$output"; false; }
}

# Principle: Confirm that no other calls happened.
@test "set: survivors naming one check file by its absolute and its relative path lead to one test author call naming both rules" {
  aliased_survivors_share_one_call "/proj/tests/c1.sh"
}

# Principle: Use a parameterized test for several inputs.
@test "set: survivors naming one check file as /proj/./tests/c1.sh and tests/c1.sh lead to one test author call naming both rules" {
  aliased_survivors_share_one_call "/proj/./tests/c1.sh"
}

# Principle: Use a parameterized test for several inputs.
@test "set: survivors naming one check file as /proj/tests/../tests/c1.sh and tests/c1.sh lead to one test author call naming both rules" {
  aliased_survivors_share_one_call "/proj/tests/../tests/c1.sh"
}

aliased_survivors_share_one_call() {
  local s2
  s2=$(jq -nc --argjson s "$S1" --arg f "$1" '($s | .[0].check_file = $f) + [{"rule":"R1.2","break":"skip the fee","files":["src/pay.sh"],"check_file":"tests/c1.sh"}]')
  run build "$(set_args '{"root":"/proj"}')" "$(jq -nc --argjson d "$(dev_says "$s2" first)" --argjson t "$TAOK" --argjson e "$(dev_says '[]' second)" \
    '{"dev P1.1": $d, "tests P1.1 tests/c1.sh": $t, "dev (rerun 1) P1.1": $e}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e '
    ([.calls[].opts.label | select(startswith("tests "))] == ["tests P1.1 tests/c1.sh"])
    and ([.calls[] | select(.opts.label | startswith("tests "))][0].prompt | contains("R1.1") and contains("R1.2"))' || { echo "$output"; false; }
}

# Principle: Write an integration test for each happy path through a controller, plus each edge case that no unit test reaches.
@test "set: a break still green after the first rerun gets a second round and ends done when it turns red" {
  run build "$(set_args '{}')" "$(jq -nc --argjson d "$(dev_says "$S1" first)" --argjson t "$TAOK" --argjson e "$(dev_says "$S1" second)" --argjson f "$(dev_says '[]' third)" \
    '{"dev P1.1": $d, "tests P1.1 tests/c1.sh": $t, "dev (rerun 1) P1.1": $e, "dev (rerun 2) P1.1": $f}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e '
    ([.calls[].opts.label] == ["dev P1.1", "tests P1.1 tests/c1.sh", "dev (rerun 1) P1.1", "tests P1.1 tests/c1.sh", "dev (rerun 2) P1.1", "close run"])
    and (.result.results[0].status == "done")' || { echo "$output"; false; }
}

# Principle: Write an integration test for each happy path through a controller, plus each edge case that no unit test reaches.
@test "set: a break still green after the second round blocks the plan with no third round" {
  run build "$(set_args '{}')" "$(jq -nc --argjson d "$(dev_says "$S1" first)" --argjson t "$TAOK" --argjson e "$(dev_says "$S1" second)" \
    '{"dev P1.1": $d, "tests P1.1 tests/c1.sh": $t, "dev (rerun 1) P1.1": $e, "dev (rerun 2) P1.1": $e, "dev (rerun 3) P1.1": $e}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e '
    ([.calls[] | select(.opts.label == "dev (rerun 2) P1.1")] | length == 1)
    and ([.calls[] | select(.opts.label == "dev (rerun 3) P1.1")] | length == 0)
    and (.result.results[0].status == "blocked")
    and ([.logs[] | select(contains("P1.1") and contains("R1.1"))] | length > 0)' || { echo "$output"; false; }
}

# Principle: Write an integration test for each happy path through a controller, plus each edge case that no unit test reaches.
@test "set: a test author that stops without reporting still gets one rerun and blocks the plan" {
  run build "$(set_args '{}')" "$(jq -nc --argjson d "$(dev_says "$S1" first)" --argjson e "$(dev_says '[]' second)" \
    '{"dev P1.1": $d, "dev (rerun 1) P1.1": $e}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e '
    ([.calls[] | select(.opts.label | startswith("dev (rerun "))] | length == 1)
    and ([.calls[] | select(.opts.label == "dev (rerun 1) P1.1")][0].prompt | contains("tests/c1.sh"))
    and (.result.results[0].status == "blocked")
    and ([.logs[] | select(contains("tests/c1.sh"))] | length > 0)' || { echo "$output"; false; }
}

# Principle: Feed input, check the return value.
@test "set: a test author blocker reaches the rerun, the notes and the logs as given, and blocks the plan" {
  local blk='old_pay case may not be deleted'
  run build "$(set_args '{}')" "$(jq -nc --argjson d "$(dev_says "$S1" first)" --argjson t "$TAOK" --arg b "$blk" --argjson e "$(dev_says '[]' second)" \
    '{"dev P1.1": $d, "tests P1.1 tests/c1.sh": ($t | .files = [] | .blockers = [$b]), "dev (rerun 1) P1.1": $e}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --arg b "$blk" '
    ([.calls[] | select(.opts.label == "dev (rerun 1) P1.1")][0].prompt | contains($b))
    and ([.result.results[0].notes[] | select(contains($b))] | length > 0)
    and ([.logs[] | select(contains($b))] | length > 0)
    and (.result.results[0].status == "blocked")' || { echo "$output"; false; }
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "set: a refusal the test author saw is kept in the result under its label" {
  local ref='vbw: refused here. Next: ask the owner'
  run build "$(set_args '{}')" "$(jq -nc --argjson d "$(dev_says "$S1" first)" --argjson t "$TAOK" --arg r "$ref" --argjson e "$(dev_says '[]' second)" \
    '{"dev P1.1": $d, "tests P1.1 tests/c1.sh": ($t | .refused = [$r]), "dev (rerun 1) P1.1": $e}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --arg r "$ref" '.result.refused | index([{by: "tests P1.1 tests/c1.sh", text: $r}]) != null' || { echo "$output"; false; }
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "set: a documentation plan hands its survivor off and reruns the Docs agent" {
  run build "$(set_args '{"plans":["P1.2"],"docs":["P1.2"]}')" "$(jq -nc --argjson d "$(dev_says "$S1" first)" --argjson t "$TAOK" --argjson e "$(dev_says '[]' second)" \
    '{"docs P1.2": $d, "tests P1.2 tests/c1.sh": $t, "docs (rerun 1) P1.2": $e}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e '
    ([.calls[].opts.label] == ["docs P1.2", "tests P1.2 tests/c1.sh", "docs (rerun 1) P1.2", "close run"])
    and ([.calls[] | select(.opts.label == "docs (rerun 1) P1.2")][0].opts.agentType == "vbw:docs")' || { echo "$output"; false; }
}

# Principle: Write an integration test for each happy path through a controller, plus each edge case that no unit test reaches.
@test "set: a survivor that names no check file gets no test author call, one rerun, and blocks the plan" {
  run build "$(set_args '{}')" "$(jq -nc --argjson d "$(dev_says "$(jq -c 'map(del(.check_file))' <<< "$S1")" first)" --argjson e "$(dev_says '[]' second)" \
    '{"dev P1.1": $d, "dev (rerun 1) P1.1": $e}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e '
    ([.calls[] | select(.opts.label | startswith("tests "))] | length == 0)
    and ([.calls[] | select(.opts.label == "dev (rerun 1) P1.1")] | length == 1)
    and (.result.results[0].status == "blocked")
    and ([.logs[] | select(contains("R1.1"))] | length > 0)' || { echo "$output"; false; }
}

# Principle: Feed input, check the return value.
@test "set: a rerun that stops without reporting leaves the plan interrupted and the run incomplete" {
  run build "$(set_args '{}')" "$(jq -nc --argjson d "$(dev_says "$S1" first)" --argjson t "$TAOK" \
    '{"dev P1.1": $d, "tests P1.1 tests/c1.sh": $t}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e '(.result.results[0].status == "interrupted") and (.result.complete == false)' || { echo "$output"; false; }
}

# Principle: Check the call count and the arguments of each mocked call.
@test "set: the test author schema requires notes and red_run and says what a blocker is" {
  run build "$(set_args '{}')" "$(jq -nc --argjson d "$(dev_says "$S1" first)" --argjson t "$TAOK" --argjson e "$(dev_says '[]' second)" \
    '{"dev P1.1": $d, "tests P1.1 tests/c1.sh": $t, "dev (rerun 1) P1.1": $e}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --arg t "$TA" '[.calls[] | select(.opts.agentType == $t)][0].opts.schema
    | (.required | index("notes") != null and index("red_run") != null)
      and (.properties.blockers.description | type == "string" and (gsub("\\s"; "") | length > 0))' || { echo "$output"; false; }
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "set: test author notes reach the rerun and the plan notes, and the plan ends done" {
  local n='helper lint finding'
  run build "$(set_args '{}')" "$(jq -nc --argjson d "$(dev_says "$S1" first)" --argjson t "$TAOK" --arg n "$n" --argjson e "$(dev_says '[]' second)" \
    '{"dev P1.1": $d, "tests P1.1 tests/c1.sh": ($t | .notes = [$n]), "dev (rerun 1) P1.1": $e}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --arg n "$n" '
    ([.calls[].opts.label] == ["dev P1.1", "tests P1.1 tests/c1.sh", "dev (rerun 1) P1.1", "close run"])
    and ([.calls[] | select(.opts.label == "dev (rerun 1) P1.1")][0].prompt | contains($n))
    and ([.result.results[0].notes[] | select(contains($n))] | length > 0)
    and (.result.results[0].status == "done")' || { echo "$output"; false; }
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "set: test author notes stay in the plan notes when the rerun stops without reporting" {
  local n='helper lint finding'
  run build "$(set_args '{}')" "$(jq -nc --argjson d "$(dev_says "$S1" first)" --argjson t "$TAOK" --arg n "$n" \
    '{"dev P1.1": $d, "tests P1.1 tests/c1.sh": ($t | .notes = [$n])}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --arg n "$n" '.result.results[0]
    | .status == "interrupted" and any(.notes[]; contains($n))' || { echo "$output"; false; }
}
