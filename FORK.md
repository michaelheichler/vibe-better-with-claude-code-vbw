# VBW fork notes

This repository is a fork of `swt-labs/vibe-better-with-claude-code-vbw`. It
will carry one feature on top of upstream `main`, the hand-off of test writing to
a configured test author. No feature commit exists yet. The parent ticket is #1
and the work is the eight tickets #2 to #9. Each issue title starts with a number
one lower than the issue number, so this file always uses the issue number.

Fork `main` started at commit `3343ed49`, the merge of the 2.1.32 release pull
request. `git ls-remote` showed the fork's `main` and swt-labs `main` at that same
commit. Every upstream release reaches the fork by merge, never by rebase and
never by force push.

`CLAUDE.md` describes the upstream repository, with one `origin` remote, a
permanent `dev` branch and a `main` that takes pull requests only. For this fork
the rules in this file replace the Git Workflow section where the two disagree.

The owner decided on 2026-11-27 that all work deploys to the fork's `main`
(`michaelheichler/vibe-better-with-claude-code-vbw`), and swt-labs `main` stays
intact. Local `main` tracks `fork/main`. A feature branch merges into local
`main`, then a person pushes `main` to the fork. The fork needs no pull request
and applies no green CI gate. The owner accepts a red CI when every failing case
has a known name, such as the #8 guard cases while that ticket is open.

## Remotes

| Remote | URL | Role |
| --- | --- | --- |
| `origin` | `https://github.com/swt-labs/vibe-better-with-claude-code-vbw` | Fetch only, by rule. Source of upstream merges |
| `fork` | `https://github.com/michaelheichler/vibe-better-with-claude-code-vbw` | Push target. Local `main` tracks `fork/main` |

`git remote -v` shows the swt-labs URL for the push side of `origin` too, so a
bare `git push` aimed at `origin` reaches swt-labs. Nobody pushes there. All work
that leaves this clone goes to `fork`, mostly as pushes of `main`.

This clone has two GitHub remotes and no default repository for `gh`
(`gh repo set-default --view` reports none), so every `gh` command below names
its repository.

## Sync procedure

Run these steps when swt-labs releases a new version. The example uses 2.1.33.

1. Fetch both remotes with pruning.

   ```sh
   git fetch origin --prune
   git fetch fork --prune
   ```

2. Switch to local `main` and fast-forward it to the fork.

   ```sh
   git switch main
   git merge --ff-only fork/main
   ```

3. Merge upstream. Always keep the merge commit and never rebase.

   ```sh
   git merge --no-ff origin/main
   ```

4. On a conflict, take upstream's version of the file, then re-apply the fork's
   edit by hand. Stage the file and continue the merge.

   ```sh
   git checkout --theirs <file>
   # re-apply the fork edit in <file>
   git add <file>
   git merge --continue
   ```

5. Move the fork version past the new upstream version. The merge left
   upstream's `X.Y.Z` in the five version files.

   ```sh
   tools/fork-version.sh --next
   ```

6. List what came in, then run the test files of the changed areas with `/bin/bash`
   first on the path. Never rely on the host shell alone, because the kernel's
   floor is macOS bash 3.2.

   ```sh
   git diff --stat fork/main HEAD
   PATH="/bin:$PATH" bats tests/<changed-area>.bats
   ```

7. Push `main` to the fork. This push is the deployment.

   ```sh
   git push fork main
   ```

8. Read the CI run that the push starts. Accept a red run when every failing
   case has a known name, such as the #8 guard cases while that ticket is open.
   Fix any other failure on `main` before the next sync.

A feature branch follows the same shape. Create it from `main`, commit, merge it
back into local `main` with `--no-ff`, run `tools/fork-version.sh --next` once,
push `main` to the fork, then delete the branch. Every feature change pushed to
`main` runs it once before the push.

If a conflict lands in a file the fork never edits, take upstream's copy without
reapplying anything. Follow the version rule below before pushing.

## What CI runs

`.github/workflows/ci.yml` runs on every pull request and on every push to
`main`.

- The `test` job runs three systems times four shards, twelve cells, with
  `fail-fast` off. The systems are `macos-latest` with `/bin/bash` 3.2,
  `ubuntu-latest` with bash 5, and `ubuntu-26.04` with bash 5.
- Each cell works in a checkout path containing a space and keeps the full history
  (`fetch-depth 0`) so CI can compare against the previous tip.
- Shard 1 lints and runs the benchmarks as part of `bash tools/test.sh --shard`.
- The `validate` job on `ubuntu-latest` installs `@anthropic-ai/claude-code`
  and runs `claude plugin validate ./plugin`, `claude plugin validate .`, and
  `node --check` over `plugin/workflows/*.js`.

`tools/ci-scope.sh` decides the scope from a base and a head commit. On a pull
request the base is the merge base and the head is the pull request head. It
prints `scope=full|some|none`, the test files to run, and a reason.

- A top-level `tests/<name>.bats` file (name of letters, digits, dot, dash and
  underscore) is a test file. The scope is `some` only when every changed path is
  one of these. The script drops a deleted test file from the list.
- `.vbw/record.json`, `.vbw/spec.md` and a saved results folder that the record
  names at both commits need no test. If only these change, the scope is `none`.
- Any other path, an unknown base, or a rewritten history means the full suite.
  A sync merge therefore runs the full suite.
- On `some`, only shard 1 runs the changed test files and the other cells skip
  the suite step. On `none`, every cell skips it.

The fork's `main` has no branch protection. The branch protection API returns
404 for it, and the fork has no rulesets. Nothing blocks a direct push to
`fork/main`, so the rules above are a person's to keep by hand.

## Expected conflict hot spots

This list is a forecast from the tickets. No sync produced a conflict yet, so
treat every entry as a place to look, not as a record.

These files carry the feature's changes and conflict first when upstream edits
the same lines.

The workflows and agents.

- `plugin/workflows/planning.js` for the planning hand-off.
- `plugin/workflows/fixing.js` for the fix-round hand-off.
- `plugin/workflows/building.js` for the mutation-survivor hand-off.
- `plugin/workflows/investigating.js` for the debugging hand-off.
- `plugin/agents/lead.md`, `plugin/agents/dev.md`, and
  `plugin/agents/debugger.md` for their test-author sections.

The kernel, hooks and router.

- `plugin/hooks/guard-file.jq` and `plugin/hooks/common.jq` for the file guard,
  with `plugin/hooks/guard-tools.jq` and `plugin/hooks/hooks.json` as possible
  neighbours.
- `plugin/lib/cmd-config.sh`, `plugin/lib/cmd-next.sh`, `plugin/lib/next.jq`,
  and `plugin/lib/core.sh` for the setting and its plumbing.
- `plugin/skills/config/SKILL.md`, because `check_jobs` appears there and the new
  setting follows the same pattern.
- `plugin/skills/vibe/SKILL.md` for the router that passes `test_author`.

The user defaults.

- `plugin/lib/defaults.jq` (new), `plugin/lib/effort.sh` and `plugin/lib/cmd-doctor.sh`.
- `plugin/scripts/statusline.jq` and `plugin/scripts/vbw-statusline.sh` for the team line.
- `plugin/hooks/panel-settings.js` and `plugin/hooks/panel-pane.js` for the source marks.
- `plugin/hooks/hooks.json` line 58 and `plugin/hooks/common.jq`, which now read the
  user defaults file for the test author. `tests/standards.bats` pins the shell
  allowed before jq in that hook command.
- `AGENTS.md`, whose "Nothing outside the project" rule names the fifth exception.

The docs.

- `docs/workflows.md` and `docs/guards.md` for the user documentation, with
  `README.md`, `docs/next.md`, `docs/rigor.md`, `docs/statusline.md`,
  `docs/panel.md`, `docs/record.md` and `docs/diagnostics.md` for the user defaults.

The fork should stay out of `plugin/workflows/mapping.js`,
`researching.js`, `tooling.js`, `recommending.js`, and `verifying.js`. No ticket
touches them, so a conflict there means the change set drifted.

## Files the fork never edits by hand

`bash tools/bump-version.sh --files` lists the five version files.

- `VERSION`
- `plugin/VERSION`
- `plugin/.claude-plugin/plugin.json`
- `.claude-plugin/marketplace.json`
- `marketplace.json`

The fork edits these files only with `tools/fork-version.sh --next`. Run it once
per fork change pushed to `main` and once after each upstream sync. The sync
merge takes upstream's `X.Y.Z` in all five files before the tool runs. The fork
never edits `plugin/CHANGELOG.md`.

## Installing VBW from the fork

Both marketplaces declare the name `vbw-marketplace`, in
`.claude-plugin/marketplace.json` and in `marketplace.json`. Claude Code commands
address a marketplace by name (`marketplace remove <name>`, `plugin@marketplace`),
so ticket #2 requires the swt-labs marketplace to go before the fork's one
arrives.

Run these steps one at a time.

1. `/plugin uninstall vbw`
2. `/plugin marketplace remove vbw-marketplace`
3. `/plugin marketplace add michaelheichler/vibe-better-with-claude-code-vbw`
4. `/plugin install vbw@vbw-marketplace`
5. `/reload-plugins`

The command line forms below come from the `--help` output of each subcommand.

```sh
claude plugin uninstall vbw
claude plugin marketplace remove vbw-marketplace
claude plugin marketplace add michaelheichler/vibe-better-with-claude-code-vbw
claude plugin install vbw@vbw-marketplace
```

`claude plugin marketplace add` takes a URL, a path, or a GitHub repo.
`claude plugin install` takes `plugin@marketplace` and also a
`--marketplace <source>` flag that adds the source first when it is not present.
`plugin uninstall` and `plugin install` default to the `user` scope, so add
`--scope` when VBW sits at project or local scope.

Nobody ran the slash forms or this order yet. Treat the whole section as a plan
until someone does.

`/vbw:update` names the marketplace rather than a repository. The skill runs
`claude plugin marketplace update vbw-marketplace` and
`claude plugin update vbw@vbw-marketplace`, so after the swap it should follow
the fork. Nobody ran that yet.

`/vbw:report` files on swt-labs, both in its draft text and in its
`gh issue create -R swt-labs/...` call. A fork bug therefore goes to the fork by
hand.

```sh
gh issue create -R michaelheichler/vibe-better-with-claude-code-vbw
```

## Change set and what to re-check

Each row is one ticket of #1. The last column is what to look at after a sync, so
a release that spilled into the feature's files shows up here.

| Ticket | Title | Re-check after a sync |
| --- | --- | --- |
| #2 | Fork layout and sync procedure | This file matches the remotes, the CI matrix and the missing branch protection. `git remote -v` still shows `origin` at swt-labs and `fork` at michaelheichler. |
| #3 | The test_author setting, end to end | `vbw config` lists `test_author` and it is unset by default, as a bare `none`. A set value ends in `(clone)` or `(user)`, and a clone's `none` shows `none (clone)`. Set, refusal of a malformed agent type, and `default` all behave. `vbw next --json` carries `test_author` as null when unset. The router passes it into every workflow's args. The docs name it. |
| #4 | Planning hand-off to the test author | With the setting unset the call sequence is unchanged. With it set the calls are lead, then one `tests <file>` per brief with the configured agent type, then `lead (apply)`. Each brief carries file, check id, run argv, cases with rule and expected red reason, superseded cases, and the project's test conventions. Two rejections of a file end in a blocker naming it, and the workflow applies nothing. `plugin/agents/lead.md` has the section. |
| #5 | Fix-round hand-off to the test author | Unset stays as today. Per group holding a QA-finding fix, a test author call runs before the Dev call with the finding and its check file. The Dev prompt says the regression case exists. Groups without a QA finding run as today. `plugin/agents/dev.md` has the section. |
| #6 | Mutation-survivor hand-off to the test author | Unset stays as today. A Dev result with survivors leads to one test author call per survivor's check file, then a Dev step re-runs the same break. A result without survivors adds no calls. The two-attempt block stays. `plugin/agents/dev.md` says to report survivors. |
| #7 | Debugging hand-off to the test author | Unset stays as today. With the setting, the calls run diagnose, then the test author with the diagnosis, then the Debugger fix with the test's file and run command. A test author blocker stops before the fix, and the workflow returns it. `plugin/agents/debugger.md` has the section. |
| #8 | File guard for the test-author hand-off | Unset answers as today. The guard reads the clone's test author, else the user default from `<claude-config-dir>/vbw/defaults.json`, and a clone `false` (`none`) turns it off. With the setting, the guard refuses a Write or Edit of a test path by `vbw:lead`, `vbw:dev`, or `vbw:debugger` with a `Next` line. The configured author may write a test path under a plan lease, and the guard refuses it outside the editable files under build and fix leases. A hook seam test pins the answer and the hot-path budget holds. `docs/guards.md` describes it. |
| (no ticket, 2.1.32-fork.2) | The tests role sets the test author's model and effort | `vbw config set model.tests` and `effort.tests` work, `default` removes them, and both stay unset by default with no profile default. They live in the clone settings file beside `test_author`, not in the record, so the record schema stays unchanged. `vbw next --json` carries `tests: {write: LEVEL}` in the effort table only when set. Only the test author call in the four workflows gets the model and effort. The panel does not show the role. |
| (no ticket, T9) | Test hand-off files judged by their project path | Agents are told to give absolute paths, so the planning and build hand-offs read a brief file, a rejected file and a survivor's check file as a path inside the project folder. Each workflow resolves the path against `args.root` with its own identical copy of the segment logic. It drops empty and `.` segments and applies each `..`. A path that lands inside the folder counts as the same file as its relative form, so `/root/./tests/a.bats`, `/root/tests/../tests/a.bats` and `tests/./a.bats` count too. A path that lands outside keeps its given text, so `/root2/...`, `/root/../outside/...` and `../outside/...` block as outside. A rejection of `/root/tests/a.bats` sends `tests/a.bats` back, two briefs for one file named both ways block, and two survivors naming one check file both ways give one test author call. |
| (no ticket, T8) | What a test author blocker is | The test author result schema in all four workflows defines `blockers` with the same words, requires a `notes` list with the same words, and gives `red_run` a description of a good run for that workflow. No task text defines a blocker. A blocker still stops each hand-off. Notes never stop one. Planning logs each note and hands it to `lead (apply)`, building adds it to the rerun task and the plan notes, fixing keeps it in the `test_author` result and logs it, and debugging returns it with `regression` and logs it. A planning retry keeps the notes of both rounds, and an `interrupted` building rerun or fixing Dev still carries them. `docs/workflows.md` has the section "What a test author returns". |
| (no ticket, T10) | A rule `--none` judges the named plan and the plans still to build | `mutate_rule_none` in `plugin/lib/cmd-mutate.sh` judges the read list against the named plan and the plans of the requirement not yet done. A check that reads only files of done plans is accepted while no unfinished plan of any requirement covers them, and the accepting line names those plans. An unfinished plan of another requirement that covers such a file refuses it. `plugin/agents/dev.md`, `plugin/agents/docs.md` and the test author prompts in `plugin/workflows/building.js` try `vbw mutate PLAN Rn.k --none` first when a rule break stays green, then strengthen or report survivors. They keep every green task break in `survivors`, and run `vbw plan done` only when no task break stayed green. `docs/workflows.md` and `docs/proof.md` state the same rule. |
| (no ticket, user defaults) | User defaults for role models, efforts and the test author | `vbw config set --user` and `vbw config --user` work outside a project and outside git. Models and efforts layer profile, then user, then project. The test author and the tests role layer user, then clone, and `vbw config set test_author none` turns the author off in a clone. `vbw config` ends each model and effort line with `(profile)`, `(user)`, `(project)` or `(clone)`. `vbw config models`, `vbw config effort`, `vbw next --json`, the file guard, the status line and the panel agree. A damaged file breaks nothing and `vbw doctor` warns. Only `vbw config set --user` writes the file, the fifth exception to "Nothing outside the project". Vision check: adapted, not adopted as first asked. The real problem is that a user's team setup cannot follow them between projects, which is a general need like Claude Code's own user-over-project settings. So VBW got one general user layer with the record's keys and validation (D1), the test author got a user level too, reversing the first plan's D4 (PLAN-DELTA Delta 1), and the panel shows each value's source but never edits a user value (D8). The record schema and the workflow args are unchanged. |
| #9 | Fork release and live-probe handover | No code lands under this ticket. It closes when `main` lands on the fork with CI green, or red only for named known cases, the fork installs from its own marketplace, and the handover names the evidence level and a Not tested list. |

#8 ships later than the others. Its guard cases stay red until that ticket lands,
and a red CI that names them does not block the sync.

Tickets #3 to #8 also carry seam tests that fail before the code. Ticket #3 uses
the kernel command seam. Tickets #4 to #7 use the workflow seam. Ticket #8 uses the
hook seam.

After a fetch of both remotes, `git log --oneline --no-merges origin/main..fork/main`
prints nothing today, because the fork's `main` is still at `3343ed49`. Once the tickets land it should
list one commit per ticket #2 to #8, and #9 should add none. `test_author` appears
nowhere in the tree today, so #3 to #8 are all still open work.

## Rules for fork commits

- One atomic commit per ticket, with explicit paths and a message of the form
  `{type}({scope}): {description}`.
- Write the test first and watch it fail first. Only `adw-light:adw-test-writer`
  writes or edits tests, under the ADW Lite contract.
- Each bats test carries a `# Principle:` line and tests behaviour, not wording.
  The ADW test writer drops any assertion that pins a message string.
- Follow the version rule above. The fork opens no pull request against
  swt-labs because ticket #1 puts upstreaming out of scope.
- Every report names its evidence level, L1 to L4 as `CLAUDE.md` defines them,
  and closes with a Not tested list.

## Not verified

- The slash command forms and their order in the install section. Nobody ran them.
- What Claude Code does when two marketplaces share the name `vbw-marketplace`.
- Whether `/vbw:update` follows the fork after the swap.
- Whether `claude plugin marketplace add` accepts the bare `owner/repo` form. Its
  help says a URL, a path, or a GitHub repo. The help of
  `claude plugin install --marketplace` lists `owner/repo`, and nobody ran either.
- Any CI run on the fork. The fork has Actions on, yet it has no workflow run, so
  nobody saw a CI result. The `ubuntu-26.04` runner label comes from `ci.yml`.
  Nobody checked it against GitHub's runner list.
- Any sync conflict. The hot spot list is a forecast.
- A `git push` through the `fork` remote. The `gh` account holds ADMIN permission
  on the fork, but nobody pushed from this clone yet.
