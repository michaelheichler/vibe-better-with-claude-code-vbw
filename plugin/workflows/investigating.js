export const meta = {
  name: 'investigating',
  description: 'VBW: Debuggers investigate a bug from three angles in parallel and diagnose its root cause; with a diagnosis given, one Debugger fixes it',
  whenToUse: 'Started by /vbw:debug with a description of the problem, and again with the diagnosis once the user wants it fixed',
  phases: [
    { title: 'Investigate', detail: 'a Debugger per angle: reproduce, trace, history' },
    { title: 'Diagnose', detail: 'one Debugger weighs the evidence into a root cause' },
    { title: 'Fix', detail: 'one Debugger: minimal fix, regression test, verify' },
  ],
}

// Kernel refusals reach the user as written (docs/workflows.md, "Refusals reach the user"):
// every agent schema requires refused, and the result carries them all, each named by
// the agent that saw it, so the router shows them word for word.
const REFUSED = {
  type: 'array',
  description: 'Each refusal VBW gave you: a vbw command that refused (it exited non-zero with a message starting "vbw:") or a tool call a guard blocked (a reason starting "VBW guard:"), each copied verbatim and whole, through its Next: line; [] when none',
  items: { type: 'string' },
}
// The project folder (args.root: vbw next --json or vbw root). A session started in a subfolder
// starts its agents there, so each agent is told where the project's paths are.
const projectRoot = (args && typeof args === 'object' && typeof args.root === 'string' && args.root) || ''
const where = projectRoot ? `\n\nThe project folder is ${projectRoot}. Every path VBW names (plan and check files, .vbw/...) is relative to it, whatever folder you start in: give file tools and shell redirects absolute paths under it, and run other shell commands from it (cd "${projectRoot}" && ...).` : ''
const refused = []
const ask = async (prompt, o) => {
  const r = await agent(prompt + where, o)
  for (const text of r && Array.isArray(r.refused) ? r.refused : []) {
    if (typeof text !== 'string' || !text.trim()) continue
    refused.push({ by: o.label, text })
    log(`${o.label} was refused: ${text}`)
  }
  return r
}
const reply = o => Object.assign(o, { refused })

// args: {problem: "...", models?: {debugger?}} to investigate, or the problem as
// a plain string; {problem, fix: <the diagnosis returned before>, models?} to fix.
const problem = typeof args === 'string' ? args : args && args.problem
if (!problem) return reply({ error: 'no problem given: pass args.problem' })
const models = (args && typeof args === 'object' && args.models) || {}
const model = models.debugger ? { model: models.debugger } : {}
// The effort the profile gives a role and step (args.effort, from vbw next --json): the option
// for an agent call, or nothing when there is no table or no value (agents then run as before).
const table = (args && typeof args === 'object' && args.effort && typeof args.effort === 'object' && !Array.isArray(args.effort)) ? args.effort : {}
const effortOf = (role, step) => {
  const e = table[role] && typeof table[role] === 'object' ? table[role][step] : null
  return e ? { effort: e } : {}
}
const fix = args && typeof args === 'object' ? args.fix : null
// The user's level, explanation depth and involvement (args.profile, from vbw next --json):
// every agent writes what reaches the user at that level.
const profile = (args && typeof args === 'object' && args.profile) || {}
const voice = `\n\nThe user's level: ${profile.level || 'small scripts or no-code'}. Explanation depth: ${profile.depth || 'plain with technical terms explained'}. Involvement: ${profile.involvement || 'options with a recommendation'}. Write whatever the user will read at that level and depth.`

const DONE = {
  type: 'object',
  required: ['status', 'summary', 'root_cause', 'files', 'commit', 'regression_test', 'refused'],
  properties: {
    refused: REFUSED,
    status: { type: 'string', enum: ['fixed', 'not_fixed'] },
    summary: { type: 'string' },
    root_cause: { type: 'string' },
    files: { type: 'array', items: { type: 'string' } },
    commit: { type: 'string' },
    regression_test: { type: 'string' },
    pre_existing: { type: 'array', items: { type: 'string' } },
  },
}

// TEST_BLOCKERS and TEST_NOTES match the other three workflows word for word because every test author follows one definition (docs/workflows.md).
const TEST_BLOCKERS = {
  type: 'array',
  description: 'Only what stops this task. A write or deletion this task needs that a guard or vbw refused, with its reason copied. Or a check you could not start at all: its command is missing, or it exits before any test runs. Never a failing run, never the limit of one run, never a finding about a file outside this task. [] when none.',
  items: { type: 'string' },
}
const TEST_NOTES = {
  type: 'array',
  description: 'Findings outside this task: tool reports about other files, such as lint or clean-code findings in imported helpers, and checks you would have run beyond the one allowed. [] when none.',
  items: { type: 'string' },
}
const TEST_RESULT = {
  type: 'object',
  required: ['files', 'cases', 'not_written', 'red_run', 'blockers', 'notes', 'refused'],
  properties: {
    refused: REFUSED,
    files: { type: 'array', items: { type: 'string' } },
    cases: { type: 'array', items: { type: 'object', required: ['name', 'behaviour', 'regression', 'principle'],
      properties: { name: { type: 'string' }, behaviour: { type: 'string' }, regression: { type: 'string' }, principle: { type: 'string' } } } },
    not_written: { type: 'array', items: { type: 'object', required: ['name', 'reason'],
      properties: { name: { type: 'string' }, reason: { type: 'string' } } } },
    red_run: { type: 'object', required: ['command', 'exit', 'tail'],
      description: 'The first run of the regression test: the real command, exit code and output tail. The bug is not fixed yet, so a good run fails for the bug in the diagnosis.',
      properties: { command: { type: 'string' }, exit: { type: 'integer' }, tail: { type: 'string' } } },
    blockers: TEST_BLOCKERS,
    notes: TEST_NOTES,
  },
}

const regressionBlockers = regression => {
  if (!regression) return ['the test author returned no result']
  const blockers = Array.isArray(regression.blockers) ? regression.blockers.filter(text => typeof text === 'string') : []
  if (blockers.length) return blockers
  if (!Array.isArray(regression.files) || !regression.files.length) return ['the test author wrote no test file']
  if (!(Number(regression.red_run?.exit) > 0)) return ['the regression test did not fail before the fix']
  return []
}

if (fix) {
  phase('Fix')
  const testAuthor = typeof args.test_author === 'string' ? args.test_author.trim() : ''
  let regression = null
  if (testAuthor) {
    regression = await ask(`Write only the failing regression test for this diagnosis. Do not change production code or commit. Read .vbw/map.md for the project's test conventions if it exists. Add the case to the existing test file for the area. Create a file only when none exists. The first run must fail for the bug in the diagnosis. Report its command, exit code and output tail. For each case, report the behaviour it protects, the regression it catches and the principle it follows. Copy refusals into refused verbatim through their Next: line.\n\nProblem: ${problem}\n\nDiagnosis: ${JSON.stringify(fix)}`,
      Object.assign({ agentType: testAuthor, label: 'tests regression', phase: 'Fix', schema: TEST_RESULT },
        models.tests ? { model: models.tests } : {}, effortOf('tests', 'write')))
    for (const note of Array.isArray(regression?.notes) ? regression.notes : []) {
      if (typeof note === 'string' && note.trim()) log(`tests regression: ${note}`)
    }
    const blockers = regressionBlockers(regression)
    if (blockers.length) return reply({ blocked: { by: 'tests regression', blockers }, regression })
  }
  const prompt = regression
    ? `Fix mode (steps 5 to 7, with a test author). Fix the bug at its root cause, verify, and document. The test author already wrote the regression test. Use the red run output to check that it failed for the diagnosed bug. Do not change any test or check file. If the fix needs a test change, return not_fixed and name the change in summary. After the fix, run the reported test command and require it to pass. Report the regression test file in regression_test. Run vbw prove in a VBW project and commit only production files you changed.\n\nProblem: ${problem}\n\nDiagnosis: ${JSON.stringify(fix)}\n\nRegression test files: ${JSON.stringify(regression.files)}\n\nRed run: ${JSON.stringify(regression.red_run)}${voice}`
    : `Fix mode (steps 5 to 7). Fix this bug at its root cause, add a regression test, verify, and document.\n\nProblem: ${problem}\n\nDiagnosis: ${JSON.stringify(fix)}${voice}`
  const done = await ask(prompt,
    Object.assign({ agentType: 'vbw:debugger', label: 'debugger fix', phase: 'Fix', schema: DONE }, model, effortOf('debugger', 'fix')))
  return reply(regression ? { fixed: done, regression } : { fixed: done })
}

const LENSES = [
  { key: 'reproduce', ask: 'Reproduce it: find the smallest command or test that shows the problem, run it, and report the exact steps and output (or that it does not reproduce).' },
  { key: 'trace', ask: 'Trace the code path involved, from the entry point to where the behavior goes wrong: name the exact place and why.' },
  { key: 'history', ask: 'Check the recent changes (git log, git show, git blame of the files involved) for what introduced or touched this behavior.' },
]

const EVIDENCE = {
  type: 'object',
  required: ['hypotheses', 'refused'],
  properties: {
    refused: REFUSED,
    reproduction: { type: 'string' },
    hypotheses: {
      type: 'array',
      items: {
        type: 'object',
        required: ['cause', 'evidence_for', 'evidence_against', 'confidence'],
        properties: {
          cause: { type: 'string' },
          evidence_for: { type: 'string' },
          evidence_against: { type: 'string' },
          confidence: { type: 'string', enum: ['high', 'medium', 'low'] },
        },
      },
    },
  },
}
const DIAGNOSIS = {
  type: 'object',
  required: ['root_cause', 'evidence', 'confidence', 'rejected', 'fix', 'unknowns', 'refused'],
  properties: {
    refused: REFUSED,
    root_cause: { type: 'string' },
    evidence: { type: 'string' },
    confidence: { type: 'string', enum: ['high', 'medium', 'low'] },
    rejected: { type: 'array', items: { type: 'string' } },
    fix: { type: 'string' },
    unknowns: { type: 'array', items: { type: 'string' } },
  },
}

phase('Investigate')
const reports = await parallel(LENSES.map(l => () =>
  ask(`Investigation mode (steps 1 to 4), from one angle only. Change nothing.\n\nProblem: ${problem}\n\nYour angle: ${l.ask}${voice}`,
    Object.assign({ agentType: 'vbw:debugger', label: `debugger ${l.key}`, phase: 'Investigate', schema: EVIDENCE }, model, effortOf('debugger', 'investigate')))))

const evidence = LENSES.map((l, i) => ({ angle: l.key, report: reports[i] }))

phase('Diagnose')
const diagnosis = await ask(`Investigation mode, step 4: weigh this evidence into the root cause. Prefer causes with reproduced or traced evidence; check the deciding fact yourself before you conclude; list the hypotheses you rejected and why. Propose the minimal fix for the root cause, not the symptom. Change nothing.\n\nProblem: ${problem}\n\nEvidence: ${JSON.stringify(evidence)}${voice}`,
  Object.assign({ agentType: 'vbw:debugger', label: 'debugger diagnose', phase: 'Diagnose', schema: DIAGNOSIS }, model, effortOf('debugger', 'diagnose')))

return reply({ diagnosis, evidence })
