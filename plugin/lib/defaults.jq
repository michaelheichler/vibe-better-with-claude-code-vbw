# The user defaults (docs/workflows.md, "User defaults") live in <claude-config-dir>/vbw/defaults.json
# as {models: {ROLE: MODEL}, efforts: {ROLE: LEVEL}, test_author: NAME}. They are one layer under
# the project (profile, then user, then the project record), and the clone settings file wins for
# the test author and the tests role. Only vbw config set --user writes the file. This file holds
# only defs and no program. The status line includes it with `include "defaults" {search: "../lib"}`,
# and kernel commands put its text in front of their jq programs.

def defaults_roles: ["architect", "lead", "dev", "qa", "scout", "debugger", "docs"];
def defaults_levels: ["low", "medium", "high", "xhigh", "max"];
def defaults_role: IN(defaults_roles[]) or . == "tests";
def defaults_level: type == "string" and IN(defaults_levels[]);
def defaults_model: type == "string" and . != "";
def haiku: ascii_downcase | contains("haiku");

# test_author_ok: [plugin:]name, never in the vbw namespace and never a bare none (the
# clone's "off" value). hooks/common.jq keeps a copy, because it includes no module.
def test_author_ok: type == "string" and test("\\A(?!vbw:)(?!none\\z)([A-Za-z0-9._-]+:)?[A-Za-z0-9._-]+\\z");

# qa_floor: QA needs Sonnet or stronger, so a Haiku QA model becomes sonnet.
def qa_floor: if ((.qa // "") | haiku) then .qa = "sonnet" else . end;

# user_defaults: the file's raw text ("" when there is none) as {models, efforts} and, when
# valid, test_author. Any entry that is wrong is left out and the rest applies. Text that is not
# a JSON object reads as an empty layer. Never fails.
def user_defaults:
  ([try fromjson catch empty][0]) as $j
  | if ($j | type) != "object" then {models: {}, efforts: {}}
    else {models: ($j.models | objects // {} | with_entries(select((.key | defaults_role) and (.value | defaults_model) and ((.key == "qa" and (.value | haiku)) | not)))),
          efforts: ($j.efforts | objects // {} | with_entries(select((.key | defaults_role) and (.value | defaults_level))))}
      + (if $j.test_author | test_author_ok then {test_author: $j.test_author} else {} end)
    end;

# defaults_problems: the same raw text, as one sentence per entry user_defaults leaves out.
def defaults_problems:
  ([try fromjson catch empty]) as $w
  | if $w == [] then ["it is not valid JSON, so the whole file is ignored"]
    elif ($w[0] | type) != "object" then ["it holds \($w[0] | type), not an object, so the whole file is ignored"]
    else $w[0] as $j
      | [(($j | keys_unsorted[] | select(IN("models", "efforts", "test_author") | not) | "\(.) is not a user default (models, efforts or test_author)"),
         ($j | to_entries[] | select(.key | IN("models", "efforts")) | .key as $k
          | if (.value | type) != "object" then "\($k) is \(.value | type), not an object"
            else .value | to_entries[]
              | if (.key | defaults_role | not) then "\($k).\(.key): VBW has no such role"
                elif $k == "efforts" and (.value | defaults_level | not) then "efforts.\(.key): \(.value | tojson) is not low, medium, high, xhigh or max"
                elif $k == "models" and (.value | defaults_model | not) then "models.\(.key): \(.value | tojson) is not a model name"
                elif $k == "models" and .key == "qa" and (.value | haiku) then "models.qa: QA cannot be Haiku, it needs Sonnet or stronger"
                else empty end
            end),
         (select($j | has("test_author")) | select($j.test_author | test_author_ok | not)
          | "test_author: \($j.test_author | tojson) is not [plugin:]name outside the vbw namespace")
         | . + ", so VBW ignores it")]
    end;

# layered_models($profile_models; $user; $project): each role's model, the profile's under the
# user's under the project's, QA raised to Sonnet. The tests role comes from tests_layer.
def layered_models($profile_models; $user; $project):
  (($profile_models // {}) + (($user.models // {}) | del(.tests)) + ($project // {})) | qa_floor;

# model_source($r; $user; $project): where role $r's model comes from.
def model_source($r; $user; $project):
  if ($project // {}) | has($r) then "project" elif $r != "tests" and (($user.models // {}) | has($r)) then "user" else "profile" end;

# layered_efforts($user; $project): the chosen efforts, the user's under the project's, or null
# when none is chosen: the EFFORTS argument of effort_table (lib/effort.sh).
def layered_efforts($user; $project):
  (($user.efforts // {}) | del(.tests)) + ($project // {}) | if . == {} then null else . end;

def effort_source($r; $user; $project):
  if ($project // {}) | has($r) then "project" elif $r != "tests" and (($user.efforts // {}) | has($r)) then "user" else "profile" end;

# tests_layer($clone_raw; $user_raw): the test author and the tests role's model and effort, from
# the raw texts of the clone settings file and the user defaults file ("" for a missing one), each
# with where it comes from (clone, user or null). A clone test_author false (vbw config set
# test_author none) turns the author off, and any other invalid clone value falls through to the user's.
def tests_layer($clone_raw; $user_raw):
  ([$clone_raw | try fromjson catch empty][0] | objects // {}) as $c
  | ($user_raw | user_defaults) as $u
  | (if $c.test_author == false then {author: null, author_from: "clone"}
     elif $c.test_author | test_author_ok then {author: $c.test_author, author_from: "clone"}
     elif $u.test_author != null then {author: $u.test_author, author_from: "user"}
     else {author: null, author_from: null} end)
  + (if $c.tests_model | defaults_model then {model: $c.tests_model, model_from: "clone"}
     elif $u.models.tests != null then {model: $u.models.tests, model_from: "user"}
     else {model: null, model_from: null} end)
  + (if $c.tests_effort | defaults_level then {effort: $c.tests_effort, effort_from: "clone"}
     elif $u.efforts.tests != null then {effort: $u.efforts.tests, effort_from: "user"}
     else {effort: null, effort_from: null} end);

# defaults_summary($path): the raw text as the value of the "user defaults" line of vbw config,
# where $path "" means there is no file.
def defaults_summary($path):
  if $path == "" then "none"
  elif ([try fromjson catch empty][0] | type) != "object" then "\($path) (damaged, ignored: vbw doctor says why)"
  else user_defaults as $u | (defaults_problems | length) as $n
    | "\($path) (\($u.models | length) models, \($u.efforts | length) efforts\(if $u.test_author then ", test author \($u.test_author)" else "" end)\(if $n > 0 then "; \($n) ignored, vbw doctor says why" else "" end))"
  end;
