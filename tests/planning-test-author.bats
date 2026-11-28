#!/usr/bin/env bats
load helper

RUN="$BATS_TEST_DIRNAME/helpers/run-workflow.js"
WF="$PLUGIN_ROOT/workflows"
AUTHOR='adw-light:adw-test-writer'
REQS='[{"id":"R1","proof":"auto","text":"x"}]'
TABLE='{"architect":{"decide":"architect.decide","scope":"architect.scope"},"lead":{"plan":"lead.plan","close":"lead.close"}}'
SCOPE='{"phases":[{"id":"P1","title":"a","reqs":["R1"],"goal":"g","criteria":["c"]}],"notes":[],"research":[]}'
BRIEF_A='{"file":"tests/a.bats","checks":[{"id":"C1","run":["bats","-f","R1 a","tests/a.bats"]},{"id":"C3","run":["bats","-f","R1 z","tests/a.bats"]}],"cases":[{"name":"R1.1 the sum is printed","rule":"R1.1","red":"nothing is printed today"}],"superseded":[{"name":"R1 old","action":"delete"}],"conventions":["bats, one file per area"]}'
BRIEF_B='{"file":"tests/b.bats","checks":[{"id":"C2","run":["bats","tests/b.bats"]}],"cases":[{"name":"R1.2 b case","rule":"R1.2","red":"b is red today"}],"superseded":[],"conventions":["bats, one file per area"]}'
DRAFT='{"phases":[{"id":"P1","plans":[{"id":"D-plan-77","title":"t"}]}]}'
TA_A='{"files":["tests/a.bats"],"cases":[{"name":"R1 authored-a","behaviour":"b","regression":"r","principle":"p"}],"not_written":[],"red_run":{"command":"bats tests/a.bats","exit":1,"tail":"not ok"},"blockers":[],"notes":[],"refused":[]}'
TA_B='{"files":["tests/b.bats"],"cases":[{"name":"R1 authored-b","behaviour":"b","regression":"r","principle":"p"}],"not_written":[],"red_run":{"command":"bats tests/b.bats","exit":1,"tail":"not ok"},"blockers":[],"notes":[],"refused":[]}'
APPLY='{"applied":true,"summary":"s","blockers":[],"refused":[],"rejected":[]}'
REJECT_A='{"applied":false,"summary":"s","blockers":[],"refused":[],"rejected":[{"file":"tests/a.bats","reason":"the case passes today"}]}'
REJECT_B='{"applied":false,"summary":"s","blockers":[],"refused":[],"rejected":[{"file":"tests/b.bats","reason":"b passes today"}]}'
CLOSE='{"ended":true,"recorded":true,"report":"all recorded; run ended"}'
LEAD1=$(jq -nc --argjson a "$BRIEF_A" --argjson b "$BRIEF_B" --argjson d "$DRAFT" '{briefs: [$a, $b], draft: $d, summary: "s", blockers: [], refused: []}')

args() {
  jq -nc --argjson r "$REQS" --argjson t "$TABLE" --argjson x "$1" \
    '{requirements: $r, decided: true, session: "s", models: {lead: "opus", architect: "opus"}, effort: $t} + $x'
}

responses() {
  jq -nc --argjson s "$SCOPE" --argjson l "$LEAD1" --argjson a "$TA_A" --argjson b "$TA_B" \
    --argjson p "$APPLY" --argjson k "$CLOSE" --argjson x "$1" \
    '{"architect (scope)": $s, "lead": $l, "tests tests/a.bats": $a, "tests tests/b.bats": $b, "lead (apply)": $p, "close run": $k} + $x'
}

ROOT='{"root":"/proj"}'

hand_off() {
  local x=${2:-'{}'}
  node "$RUN" "$WF/planning.js" "$(args "$(jq -nc --arg t "$AUTHOR" --argjson x "$x" '{test_author: $t} + $x')")" "$(responses "$1")"
}

unset_run() {
  node "$RUN" "$WF/planning.js" "$(args "$1")" "$(responses "$(jq -nc --argjson p "$APPLY" '{lead: $p}')")"
}

setup_file() {
  command -v node > /dev/null 2>&1 || return 0
  hand_off '{}' > "$BATS_FILE_TMPDIR/standard.json" || true
  unset_run '{}' > "$BATS_FILE_TMPDIR/no-key.json" || true
}

setup() { command -v node > /dev/null 2>&1 || skip "node is not installed"; }

holds() {
  printf '%s' "$output" | jq -e "$1" > /dev/null || { echo "$output"; false; }
}

standard() { output=$(cat "$BATS_FILE_TMPDIR/standard.json"); }

blocked_and_closed() {
  holds '.result.status == "blocked"'
  holds '.calls[-1].opts.label == "close run" and (.calls[-1].prompt | contains("vbw run end"))'
}

unset_matches_no_key() {
  run unset_run "$(jq -nc --argjson v "$1" '{test_author: $v}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  holds '.result.status == "planned"'
  printf '%s' "$output" | jq -e --slurpfile k "$BATS_FILE_TMPDIR/no-key.json" '.calls == $k[0].calls' > /dev/null || { echo "$output"; false; }
}

rejected_path_retries() {
  run hand_off "$(jq -nc --argjson r "$REJECT_A" --arg f "$1" --argjson p "$APPLY" '{"lead (apply)": {"$seq": [($r | .rejected[0].file = $f), $p]}}')" "${2:-$ROOT}"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  holds '[.calls[] | select(.opts.label == "tests tests/a.bats")][1].prompt | contains("the case passes today")'
  holds '.result.status == "planned"'
}

rejected_outside_blocks() {
  run hand_off "$(jq -nc --argjson r "$REJECT_A" --arg f "$1" '{"lead (apply)": ($r | .rejected[0].file = $f)}')" "$ROOT"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  blocked_and_closed
  printf '%s' "$output" | jq -e --arg f "$1" '.result.blockers | any(contains($f))' > /dev/null || { echo "$output"; false; }
}

malformed_first_answer_blocks() {
  run hand_off "$(jq -nc --argjson l "$1" '{lead: $l}')" ${2+"$2"}
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  blocked_and_closed
  holds '[.calls[] | select((.opts.label | startswith("tests ")) or .opts.label == "lead (apply)")] | length == 0'
  holds '.result.blockers | length > 0'
}

# Principle: Use a parameterized test for several inputs.
@test "a null test_author leaves every planning call as it is without the key" {
  unset_matches_no_key 'null'
}

# Principle: Use a parameterized test for several inputs.
@test "an empty test_author leaves every planning call as it is without the key" {
  unset_matches_no_key '""'
}

# Principle: Use a parameterized test for several inputs.
@test "a test_author of spaces only leaves every planning call as it is without the key" {
  unset_matches_no_key '"  "'
}

# Principle: Use a parameterized test for several inputs.
@test "a test_author that is not a string leaves every planning call as it is without the key" {
  unset_matches_no_key '7'
}

# Principle: Confirm that no other calls happened.
@test "a set test author gets one call per check file between the lead and lead (apply) calls" {
  standard
  holds '[.calls[].opts.label] == ["architect (scope)", "lead", "tests tests/a.bats", "tests tests/b.bats", "lead (apply)", "close run"]'
  holds '.result.status == "planned"'
}

# Principle: Check the call count and the arguments of each mocked call.
@test "with no tests model or effort, each test author call runs the configured agent type in the Plan phase, with the result schema and no model or effort" {
  standard
  printf '%s' "$output" | jq -e --arg t "$AUTHOR" '[.calls[] | select(.opts.label | startswith("tests ")) | .opts
    | .agentType == $t and .phase == "Plan" and (.schema.required | sort) == ["blockers", "cases", "files", "not_written", "notes", "red_run", "refused"]
      and (has("model") | not) and (has("effort") | not)] == [true, true]' > /dev/null || { echo "$output"; false; }
}

# Principle: Check the call count and the arguments of each mocked call.
@test "a set tests model and effort reach each test author call, and every other call stays as without them" {
  run node "$RUN" "$WF/planning.js" "$(args "$(jq -nc --arg t "$AUTHOR" --argjson e "$TABLE" '{test_author: $t, models: {lead: "opus", architect: "opus", tests: "sonnet"}, effort: ($e + {tests: {write: "low"}})}')")" "$(responses '{}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  holds '[.calls[] | select(.opts.label | startswith("tests ")) | .opts | [.model, .effort]] == [["sonnet", "low"], ["sonnet", "low"]]'
  printf '%s' "$output" | jq -e --slurpfile s "$BATS_FILE_TMPDIR/standard.json" '(.calls[] | select(.opts.label | startswith("tests ")) | .opts) |= del(.model, .effort) | .calls == $s[0].calls' > /dev/null || { echo "$output"; false; }
}

# Principle: Check the call count and the arguments of each mocked call.
@test "both Lead calls of a hand-off keep the Lead's agent type, model and plan effort, and ask for briefs then rejections" {
  standard
  holds '[.calls[] | select(.opts.label == "lead" or .opts.label == "lead (apply)") | .opts | [.agentType, .model, .effort]] == [["vbw:lead", "opus", "lead.plan"], ["vbw:lead", "opus", "lead.plan"]]'
  holds '[.calls[] | select(.opts.label == "lead")][0].opts.schema.required | index("briefs") != null and index("draft") != null'
  holds '[.calls[] | select(.opts.label == "lead (apply)")][0].opts.schema.properties | has("rejected")'
}

# Principle: Check the call count and the arguments of each mocked call.
@test "each test author is told the facts of its own brief and not those of another file" {
  standard
  holds '[.calls[] | select(.opts.label == "tests tests/a.bats")][0].prompt
    | contains("tests/a.bats") and contains("C1") and contains("C3") and contains("R1 a") and contains("R1.1 the sum is printed")
      and contains("nothing is printed today") and contains("R1 old") and contains("delete") and contains("bats, one file per area")
      and (contains("tests/b.bats") | not)'
  holds '[.calls[] | select(.opts.label == "tests tests/b.bats")][0].prompt | contains("tests/a.bats") | not'
}

# Principle: Check the call count and the arguments of each mocked call.
@test "the lead (apply) call is given the draft, both files, their checks and the cases the test authors returned" {
  standard
  holds '[.calls[] | select(.opts.label == "lead (apply)")][0].prompt
    | contains("D-plan-77") and contains("tests/a.bats") and contains("tests/b.bats") and contains("C3") and contains("R1 authored-a")'
}

# Principle: Write an integration test for each happy path through a controller, plus each edge case that no unit test reaches.
@test "a plan with no brief starts no test author and applies once" {
  run hand_off "$(jq -nc --argjson l "$LEAD1" '{lead: ($l + {briefs: []})}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  holds '[.calls[].opts.label] == ["architect (scope)", "lead", "lead (apply)", "close run"]'
  holds '.result.status == "planned"'
}

# Principle: Write an integration test for each happy path through a controller, plus each edge case that no unit test reaches.
@test "one rejection sends only that file back with its reason, then the plan applies" {
  run hand_off "$(jq -nc --argjson r "$REJECT_A" --argjson p "$APPLY" '{"lead (apply)": {"$seq": [$r, $p]}}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  holds '[.calls[].opts.label] == ["architect (scope)", "lead", "tests tests/a.bats", "tests tests/b.bats", "lead (apply)", "tests tests/a.bats", "lead (apply)", "close run"]'
  holds '[.calls[] | select(.opts.label == "tests tests/a.bats")][1].prompt | contains("the case passes today")'
  holds '[.calls[] | select(.opts.label == "lead (apply)")][1].prompt | contains("the case passes today")'
  holds '.result.status == "planned"'
}

# Principle: Use a parameterized test for several inputs.
@test "a second rejection of the same file blocks the run, names the file and applies nothing" {
  run hand_off "$(jq -nc --argjson r "$REJECT_A" '{"lead (apply)": $r}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  blocked_and_closed
  holds '.result.blockers | any(contains("tests/a.bats"))'
  holds '[.calls[] | select(.opts.label == "lead (apply)")] | length == 2'
  holds '[.calls[] | select(.opts.label == "tests tests/a.bats")] | length == 2'
  holds '[.result | .. | objects | select(.applied == true)] | length == 0'
}

# Principle: Use a parameterized test for several inputs.
@test "a rejection in the second round blocks the run, names the file and applies nothing" {
  run hand_off "$(jq -nc --argjson a "$REJECT_A" --argjson b "$REJECT_B" '{"lead (apply)": {"$seq": [$a, $b]}}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  blocked_and_closed
  holds '.result.blockers | any(contains("tests/b.bats"))'
  holds '[.calls[] | select(.opts.label == "lead (apply)")] | length == 2'
  holds '[.calls[] | select(.opts.label == "tests tests/a.bats")] | length == 2'
  holds '[.result | .. | objects | select(.applied == true)] | length == 0'
}

# Principle: Write an integration test for each happy path through a controller, plus each edge case that no unit test reaches.
@test "a test author that returns no answer blocks the run, names its file and never reaches lead (apply)" {
  run hand_off '{"tests tests/a.bats": null}'
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  blocked_and_closed
  holds '.result.blockers | any(contains("tests/a.bats"))'
  holds '[.calls[] | select(.opts.label == "lead (apply)")] | length == 0'
}

# Principle: Feed input, check the return value.
@test "a test author's blocker reaches the result word for word with its file, and lead (apply) never runs" {
  run hand_off "$(jq -nc --argjson a "$TA_A" '{"tests tests/a.bats": ($a + {blockers: ["cannot delete tests/old.bats"]})}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  blocked_and_closed
  holds '.result.blockers | any(contains("tests/a.bats") and contains("cannot delete tests/old.bats"))'
  holds '[.calls[] | select(.opts.label == "lead (apply)")] | length == 0'
}

# Principle: Use a parameterized test for several inputs.
@test "a brief with no file blocks the run before any test author runs" {
  malformed_first_answer_blocks "$(jq -nc --argjson l "$LEAD1" --argjson a "$BRIEF_A" '$l + {briefs: [($a | del(.file))]}')"
}

# Principle: Use a parameterized test for several inputs.
@test "two briefs for one file block the run before any test author runs, naming the file" {
  malformed_first_answer_blocks "$(jq -nc --argjson l "$LEAD1" --argjson a "$BRIEF_A" '$l + {briefs: [$a, $a]}')"
  holds '.result.blockers | any(contains("tests/a.bats"))'
}

# Principle: Use a parameterized test for several inputs.
@test "a first Lead answer without a draft blocks the run before any test author runs" {
  malformed_first_answer_blocks "$(jq -nc --argjson l "$LEAD1" '$l | del(.draft)')"
}

# Principle: Feed input, check the return value.
@test "a test author's refusal reaches the result under its call's label" {
  run hand_off "$(jq -nc --argjson a "$TA_A" '{"tests tests/a.bats": ($a + {refused: ["vbw: apply refused\nNext: vbw show phase P1"]})}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  holds '.result.refused == [{"by": "tests tests/a.bats", "text": "vbw: apply refused\nNext: vbw show phase P1"}]'
}

# Principle: Use a parameterized test for several inputs.
@test "a rejection that names its file by the absolute path under the project sends that file back, then the plan applies" {
  rejected_path_retries "/proj/tests/a.bats"
}

# Principle: Use a parameterized test for several inputs.
@test "a rejection that names its file with a leading ./ sends that file back, then the plan applies" {
  rejected_path_retries "./tests/a.bats"
}

# Principle: Write an integration test for each happy path through a controller, plus each edge case that no unit test reaches.
@test "a rejection of a file outside the project folder blocks the run and names that path" {
  rejected_outside_blocks "/elsewhere/tests/a.bats"
}

# Principle: Use a parameterized test for several inputs.
@test "a rejection that names its file as /proj/./tests/a.bats sends that file back, then the plan applies" {
  rejected_path_retries "/proj/./tests/a.bats"
}

# Principle: Use a parameterized test for several inputs.
@test "a rejection that names its file with a repeated leading ././ sends that file back, then the plan applies" {
  rejected_path_retries "././tests/a.bats"
}

# Principle: Use a parameterized test for several inputs.
@test "a project root given with a trailing slash still turns the absolute path of a rejected file into its project path" {
  rejected_path_retries "/proj/tests/a.bats" '{"root":"/proj/"}'
}

# Principle: Use a parameterized test for several inputs.
@test "a rejection of a file in a sibling folder that shares the root as a prefix blocks the run and names that path" {
  rejected_outside_blocks "/proj2/tests/a.bats"
}

# Principle: Use a parameterized test for several inputs.
@test "a rejection that names its file as /proj/tests/../tests/a.bats sends that file back, then the plan applies" {
  rejected_path_retries "/proj/tests/../tests/a.bats"
}

# Principle: Use a parameterized test for several inputs.
@test "a rejection that names its file as tests/./a.bats sends that file back, then the plan applies" {
  rejected_path_retries "tests/./a.bats"
}

# Principle: Use a parameterized test for several inputs.
@test "a rejection of /proj/../outside/tests/a.bats, which climbs out of the project, blocks the run and names that path" {
  rejected_outside_blocks "/proj/../outside/tests/a.bats"
}

# Principle: Use a parameterized test for several inputs.
@test "a rejection of the relative path ../outside/a.bats, which climbs out of the project, blocks the run and names that path" {
  rejected_outside_blocks "../outside/a.bats"
}

# Principle: Use a parameterized test for several inputs.
@test "an absolute brief and a relative brief for one file block the run before any test author runs, naming the file" {
  malformed_first_answer_blocks "$(jq -nc --argjson l "$LEAD1" --argjson a "$BRIEF_A" '$l + {briefs: [($a | .file = "/proj/tests/a.bats"), $a]}')" "$ROOT"
  holds '.result.blockers | any(contains("tests/a.bats"))'
}

# Principle: Use a parameterized test for several inputs.
@test "a brief naming /proj/./tests/a.bats beside a relative brief for that file blocks the run before any test author runs" {
  malformed_first_answer_blocks "$(jq -nc --argjson l "$LEAD1" --argjson a "$BRIEF_A" '$l + {briefs: [($a | .file = "/proj/./tests/a.bats"), $a]}')" "$ROOT"
  holds '.result.blockers | any(contains("tests/a.bats"))'
}

# Principle: Confirm that no other calls happened.
@test "a brief that names its file by the absolute path under the project reaches the test author under the project path" {
  run hand_off "$(jq -nc --argjson l "$LEAD1" --argjson a "$BRIEF_A" --argjson b "$BRIEF_B" '{lead: ($l + {briefs: [($a | .file = "/proj/tests/a.bats"), $b]})}')" "$ROOT"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  holds '[.calls[].opts.label] == ["architect (scope)", "lead", "tests tests/a.bats", "tests tests/b.bats", "lead (apply)", "close run"]'
  holds '.result.status == "planned"'
}

NOTE='helper lint finding'

author_schema() {
  node "$BATS_TEST_DIRNAME/helpers/run-workflow-all.js" "$WF/$1" "$2" "${3:-}" \
    | jq -c --arg t "$AUTHOR" '[.calls[] | select(.opts.agentType == $t)][0].opts.schema'
}

# Principle: Check the call count and the arguments of each mocked call.
@test "the test author schema requires notes and red_run and says what a blocker is" {
  standard
  printf '%s' "$output" | jq -e --arg t "$AUTHOR" '[.calls[] | select(.opts.agentType == $t)][0].opts.schema
    | (.required | index("notes") != null and index("red_run") != null)
      and (.properties.blockers.description | type == "string" and (gsub("\\s"; "") | length > 0))' > /dev/null || { echo "$output"; false; }
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "the four workflows give their test authors the same blockers and notes descriptions" {
  local p b f i
  p=$(jq -c --arg t "$AUTHOR" '[.calls[] | select(.opts.agentType == $t)][0].opts.schema' "$BATS_FILE_TMPDIR/standard.json")
  b=$(author_schema building.js "$(jq -nc --arg t "$AUTHOR" '{plans: ["P1.1"], rigor: {P1: {tier: "standard"}}, test_author: $t}')" \
    '{"dev P1.1":{"status":"done","summary":"s","notes":[],"refused":[],"survivors":[{"rule":"R1.1","break":"x","files":["src/a.sh"],"check_file":"tests/c1.sh"}]}}')
  f=$(author_schema fixing.js "$(jq -nc --arg t "$AUTHOR" '{groups: [["F1"]], test_author: $t, qa_fixes: [{id: "F1", req: "R1", finding: "x", checks: ["C1"], check_files: ["tests/a.bats"]}]}')")
  i=$(author_schema investigating.js "$(jq -nc --arg t "$AUTHOR" '{problem: "p", fix: {root_cause: "r"}, test_author: $t}')")
  run jq -n --argjson p "$p" --argjson b "$b" --argjson f "$f" --argjson i "$i" -e '[$p, $b, $f, $i]
    | (map(.properties.blockers.description) | unique) as $d | (map(.properties.notes.description) | unique) as $n
    | ($d | length) == 1 and ($n | length) == 1
      and ($d[0] | type == "string" and length > 0) and ($n[0] | type == "string" and length > 0)'
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

# Principle: Write an integration test for each happy path through a controller, plus each edge case that no unit test reaches.
@test "test author notes with a failing red run and no blocker reach lead (apply) and the log, and the plan applies" {
  run hand_off "$(jq -nc --argjson a "$TA_A" --arg n "$NOTE" '{"tests tests/a.bats": ($a + {notes: [$n]})}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --arg n "$NOTE" '([.calls[] | select(.opts.label == "lead (apply)")][0].prompt | contains($n))
    and any(.logs[]; contains("tests/a.bats") and contains($n))
    and .result.status == "planned"' > /dev/null || { echo "$output"; false; }
}

# Principle: Act, then check the state of the system under test or its collaborators through the public API.
@test "a test author note from the first round reaches the final lead (apply) hand-off after the file is sent back and rewritten" {
  run hand_off "$(jq -nc --argjson a "$TA_A" --arg n "$NOTE" --argjson r "$REJECT_A" --argjson p "$APPLY" \
    '{"tests tests/a.bats": {"$seq": [($a + {notes: [$n]}), $a]}, "lead (apply)": {"$seq": [$r, $p]}}')"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  printf '%s' "$output" | jq -e --arg n "$NOTE" '([.calls[] | select(.opts.label == "lead (apply)")][1].prompt | contains($n))
    and .result.status == "planned"' > /dev/null || { echo "$output"; false; }
}
