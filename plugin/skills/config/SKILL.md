---
name: config
description: Show or change VBW settings - the model profile (quality, balanced, budget), per-role models, how much VBW does on its own, and the status line.
argument-hint: "[what to change]"
allowed-tools: Bash("${CLAUDE_PLUGIN_ROOT}/bin/vbw" *) Bash(vbw *)
---

```!
"${CLAUDE_PLUGIN_ROOT}/bin/vbw" config 2>&1 || true
"${CLAUDE_PLUGIN_ROOT}/bin/vbw" statusline status 2>&1 || true
"${CLAUDE_PLUGIN_ROOT}/bin/vbw" interview 2>&1 || true
```

Write to the user's level, explanation depth and involvement (above; "-": plain words).

The user said: $ARGUMENTS

Output above says not a VBW project: set up first (`vbw init` and `vbw statusline on`, one line saying so), then run `vbw config` again. A user default (`vbw config set --user`, below) needs no project.

Change asked: make it with `vbw config set KEY VALUE`, show the result. Else show the settings above in plain words. Keys:

- `profile`: models VBW's agents run on. `quality` (Opus for Architect, Lead, Dev and Debugger; Sonnet for QA, Scout and Docs), `balanced` (default: Opus for Architect and Lead, Sonnet for the rest), `budget` (Haiku for Scout, Sonnet for the rest, QA included).
- `model.<role>` (architect, lead, dev, qa, scout, debugger, docs): override one agent (`opus`, `sonnet`, `haiku`, a model id; `default` removes it). QA never runs on Haiku, only on Sonnet or stronger (it judges whether work meets the spec): `model.qa` accepts `sonnet`, `opus`, `default` and non-Haiku model ids, and refuses any Haiku id. A stored Haiku value is raised to Sonnet.
- `effort.<role>` (the same roles): how hard that agent thinks at every step, `low`, `medium`, `high`, `xhigh` or `max`, over the profile's per-step table (`vbw config effort` prints the result); `default` removes it. Shared through git; a project with one needs VBW 2.1.13 or newer for everyone.
- `model.tests` and `effort.tests`: the model and the effort of the test author, the agent `test_author` names. They take the same values as the other roles, and `default` removes them. They are unset by default and no profile sets them, so the test author then runs with no model or effort of its own. Like `test_author`, they belong to this clone and are not shared through git.
- `autonomy`: how much `/vbw:vibe` does alone: `guided` (explains each step, waits), `balanced` (default: stops for decisions, approval, checking, shipping), `hands-off` (takes its own recommendations, lists them).
- `autonomy_cap`: steps one autonomous run takes before stopping.
- `rigor`: how thorough each phase's checking is. `auto` (default) picks a tier per phase from its risk; `express`, `standard` or `deep` forces it. Set with `vbw config rigor MODE`; phases not yet started are re-tiered.
- `motion`: panel animation, `full`, `calm` or `off`; `default`: by interview level.
- `sound`: the panel's "needs you" sound: `off`, or the voice to play, a folder name under the plugin's `assets/audio/` (`arnold`, `charlize`, `darth`, `eric`, `homer`, `peter`, `stephen`; a wrong name is refused with the list); `default`: the panel picks among all voices. This clone's own choice, kept beside `check_jobs` in the clone's settings, not shared through git.
- `test_author`: stores an agent type for this clone as `name` or `plugin:name`. Use letters, digits, dots, hyphens or underscores. The `vbw:` prefix is not allowed. Use `none` to turn the test author off in this clone even when a user default names one, and `default` to remove the setting. When it is set, that agent writes and changes the tests while planning, in fix rounds for QA findings, after mutation survivors and in `/vbw:debug`. The Lead, Dev and Debugger then write no tests. Example: `adw-light:adw-test-writer` for ADW Lite.
- `check_jobs`: how many checks run at the same time, shared by every VBW command in this project, 1 to 64; `default`: three quarters of the processor cores (at least 1). Kept in this clone, not in the record. The computer-wide limit (three quarters of the cores, shared by every VBW project, not a setting; docs/proof.md) caps it.
- `command_timeout`: seconds `vbw prove` lets one project command (the test command above all) run before stopping it, 1 to 86400; `default`: 3600 (60 minutes). A check keeps its own timeout.
- `check_budget`: seconds one unit of a proof (a check, project command or test file) may take before the summaries name it over budget, 1 to 86400; `default`: 120. Reported only, never a limit.
- `mcp`: the MCP servers whose tools the agents may use, entries separated by spaces: `SERVER` (open to the writing agents only: Dev, Debugger and Docs), `SERVER:read-only` (a pure read-only server: every agent) or `SERVER:read-only=TOOL,TOOL` (a mixed server: those tools for every agent, the rest for the writing agents); names use letters, digits, `_`, `.` and `-`. `default`: none, the agents keep exactly their built-in tools. Shared through git; the panel shows it read-only.
- User defaults: `vbw config set --user KEY VALUE` sets the user's own default for every project on this computer, for `model.<role>`, `effort.<role>` (the roles above and `tests`) and `test_author`, with the same values and refusals. `default` removes one, and `vbw config --user` lists them. A project's own value wins, and this clone's wins for the test author. `vbw config` ends each model and effort line with its source: `(profile)`, `(user)`, `(project)` or `(clone)`. Change a value where its source says, and use `--user` only when the user asks for every project.
- Status line: `vbw statusline on` or `off`.

Your own session keeps the model you chose with `/model`; it must be Sonnet, Opus or Fable for auto mode.
