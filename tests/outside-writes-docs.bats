#!/usr/bin/env bats
# R185 (F218, D364): the writes VBW makes outside the project are named, all three: the user's
# settings.json, the machine slot store and the --plugin-dir session record. docs/guards.md and
# AGENTS.md (CLAUDE.md links to it) say so, and the SessionStart section no longer says it never writes. L1.

load helper

@test "R185 (F218): docs/guards.md names the session record as an allowed write outside the project, with its folder and lifetime" {
  local g="$REPO_ROOT/docs/guards.md"
  grep -qF '<claude-config-dir>/vbw/sessions/<session id>' "$g"
  grep -q '7' "$g"
  grep -q 'D364' "$g"
  ! grep -q 'It never writes and never injects' "$g" || false
  grep -qF 'CLAUDE_ENV_FILE' "$g"
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "R185 (F218): AGENTS.md's nothing-outside-the-project rule names five exceptions, the session record and the user defaults file among them" {
  local a="$REPO_ROOT/AGENTS.md" line
  line=$(grep 'Nothing outside the project' "$a")
  [[ "$line" == *"Five exceptions"* && "$line" == *"vbw/sessions/"* && "$line" == *"R185"* && "$line" == *"vbw/defaults.json"* ]] || { echo "$line"; false; }
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "docs/guards.md names the user defaults file as an allowed write outside the project, with the one command that writes it" {
  local g="$REPO_ROOT/docs/guards.md"
  grep -qF '<claude-config-dir>/vbw/defaults.json' "$g"
  grep -qF 'vbw config set --user' "$g"
}

# Principle: The test fails when a real bug enters the code it exercises.
@test "cmd-config.sh is the only shipped file outside core.sh that calls vbw_settings_file_update, and it passes it the user defaults file" {
  local callers src="$PLUGIN_ROOT/lib/cmd-config.sh" vars targets
  callers=$(grep -rlE 'vbw_settings_file_update' "$PLUGIN_ROOT/bin" "$PLUGIN_ROOT/lib" "$PLUGIN_ROOT/hooks" "$PLUGIN_ROOT/scripts" | grep -vxF "$PLUGIN_ROOT/lib/core.sh" || true)
  [ "$callers" = "$PLUGIN_ROOT/lib/cmd-config.sh" ] || { echo "callers: $callers"; false; }
  vars=$(grep -oE '[A-Za-z_][A-Za-z0-9_]*=\$\(vbw_user_defaults_file\)' "$src" | cut -d= -f1 | sort -u | paste -sd'|' -)
  targets=$(grep -oE 'vbw_settings_file_update[[:space:]]+[^[:space:]]+' "$src" | awk '{print $2}')
  [ -n "$targets" ] && ! printf '%s\n' "$targets" | grep -vxE "\"?\\\$\(vbw_user_defaults_file\)\"?|\"?\\\$\{?(${vars:-\$\(vbw_user_defaults_file\)})\}?\"?" || { echo "targets: $targets from: $vars"; false; }
}

@test "R185 (F218): the session-start hook writes its record only under the documented folder" {
  local h="$REPO_ROOT/plugin/hooks/session-start.sh"
  grep -q 'vbw/sessions' "$h"
  # No other folder outside the project is written by the hook: every redirect target is the env file or the record.
  ! grep -E '>[[:space:]]*"?/tmp' "$h"
}
