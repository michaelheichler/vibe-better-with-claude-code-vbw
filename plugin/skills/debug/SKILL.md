---
name: debug
description: Investigate a bug from three angles at once (reproduce, trace the code, recent changes) and get its root cause with evidence and a proposed fix.
argument-hint: "[what is wrong]"
allowed-tools: Bash("${CLAUDE_PLUGIN_ROOT}/bin/vbw" *) Bash(vbw *) Workflow(vbw:investigating)
---

```!
"${CLAUDE_PLUGIN_ROOT}/bin/vbw" config models 2>&1 || true
"${CLAUDE_PLUGIN_ROOT}/bin/vbw" root 2>&1 || true
"${CLAUDE_PLUGIN_ROOT}/bin/vbw" config effort 2>&1 || true
"${CLAUDE_PLUGIN_ROOT}/bin/vbw" workflows on 2>&1 || true
"${CLAUDE_PLUGIN_ROOT}/bin/vbw" interview 2>&1 || true
"${CLAUDE_PLUGIN_ROOT}/bin/vbw" next --json 2>&1 || true
```

Write to the user's level, explanation depth and involvement shown above. Pass them as `"profile": {"level", "depth", "involvement"}` and omit values shown as `-`.

The problem, in the user's words: $ARGUMENTS

If that is empty, ask what is wrong (what they did, what happened, what they
expected). VBW needs the Workflow tool. The `workflows` line above turns it on.
Say so in one line if it did. If the tool is unavailable, say why and stop.
Outside a VBW project the models command shows an error. Omit `models` in that case.
Take `test_author` from the top level of the `vbw next --json` output above. Pass
`null` if that output is unavailable or the field is missing.

Start the Workflow `vbw:investigating` with args `{"problem": "<the problem>",
"models": <the models JSON above>, "effort": <the effort JSON above>, "profile": ..., "root": <the folder vbw root printed>, "test_author": <the value above>}`.
When it returns, tell the user the root cause, its evidence, rejected hypotheses,
confidence and the proposed fix, then ask whether to fix it now. If yes, start the
Workflow again with args `{"problem": "<the problem>", "fix": <the diagnosis it returned>,
"models": ..., "effort": ..., "profile": ..., "root": ..., "test_author": <the same value>}`.

If the clone names a test author, that agent writes and runs the failing
regression test first. The Debugger then fixes the root cause and verifies
against that test. Otherwise the Debugger writes the regression test. The Debugger also runs `vbw prove` in a VBW
project and commits the fix.

If the workflow returns `blocked`, show every entry in `blocked.blockers` word
for word and stop without reporting a fix or recording a decision. When the
Debugger reports a fix in a VBW project, record that the user requested it. Name
each file it returned by its path: `vbw decide "Debug fix: <root cause>, in <file>, <file>"
"the user asked for the fix (/vbw:debug)"`. QA then treats the change as the user's,
not as a deviation from a plan. Report what changed.
