export const meta = {
  name: 'building',
  description: 'VBW: build one wave of ready plans in parallel, a Dev per plan (Docs for documentation plans), each to its own green checks',
  whenToUse: 'Started by /vbw:vibe when vbw next says build, inside a vbw run start build lease',
  phases: [{ title: 'Build', detail: 'a Dev (or Docs) per plan; disjoint files' }],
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
const pathSegments = (base, path) => {
  const out = [...base]
  for (const s of path.split('/')) {
    if (s === '..') { if (!out.length) return null; out.pop() } else if (s && s !== '.') out.push(s)
  }
  return out
}
const rootSegments = pathSegments([], projectRoot) || []
const projectPath = f => {
  if (typeof f !== 'string') return f
  const given = f.trim()
  const resolved = pathSegments(given.startsWith('/') ? [] : rootSegments, given)
  const inside = resolved && (projectRoot || !given.startsWith('/')) && rootSegments.every((s, i) => resolved[i] === s)
  return inside ? resolved.slice(rootSegments.length).join('/') : given
}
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

// args: {plans: ["P1.1", ...], docs?: ["P2.1"], effort?: {dev?: {build}, docs?: {build}, lead?: {close}}, models?: {dev?, docs?; models.lead is not used for closing}, rigor?: {P1: {models, tier}}} (docs/workflows.md).
// docs: the plans the Lead marked as documentation, built by the Docs agent.
const plans = (args && args.plans) || []
const docs = (args && args.docs) || []
const models = (args && args.models) || {}
// R186, D369: the closing step is a few fixed commands and the record stays the source of truth.
const CLOSE_MODEL = 'haiku'
const rigor = (args && args.rigor) || {}
// The user's level, explanation depth and involvement (args.profile, from vbw next --json):
// every agent writes what reaches the user at that level.
const profile = (args && typeof args === 'object' && args.profile) || {}
const voice = `\n\nThe user's level: ${profile.level || 'small scripts or no-code'}. Explanation depth: ${profile.depth || 'plain with technical terms explained'}. Involvement: ${profile.involvement || 'options with a recommendation'}. Write whatever the user will read at that level and depth.`
// The effort the profile gives a role and step (args.effort, from vbw next --json): the option
// for an agent call, or nothing when there is no table or no value (agents then run as before).
const table = (args && typeof args === 'object' && args.effort && typeof args.effort === 'object' && !Array.isArray(args.effort)) ? args.effort : {}
const effortOf = (role, step) => {
  const e = table[role] && typeof table[role] === 'object' ? table[role][step] : null
  return e ? { effort: e } : {}
}
const testAuthor = typeof args?.test_author === 'string' ? args.test_author.trim() : ''
const MUTATION_ROUNDS = 2
if (plans.length === 0) return reply({ results: [], error: 'no plans given: pass args.plans from vbw next --json' })

const CLOSE_RESULT = {
  type: 'object',
  required: ['ended', 'recorded', 'report', 'state', 'refused'],
  properties: {
    refused: REFUSED,
    state: { type: 'string', description: 'What vbw run state printed, exactly as printed (one JSON line)' },
    ended: { type: 'boolean' },
    recorded: { type: 'boolean' },
    report: { type: 'string' },
  },
}

const BUILD_RESULT = {
  type: 'object',
  required: ['status', 'summary', 'notes', 'refused'],
  properties: {
    refused: REFUSED,
    status: { type: 'string', enum: ['done', 'blocked'] },
    summary: { type: 'string' },
    notes: { type: 'array', items: { type: 'string' } },
  },
}

const SURVIVORS = {
  type: 'array',
  description: 'One entry per mutation break that stayed green. Return [] when none.',
  items: {
    type: 'object',
    required: ['rule', 'break', 'files', 'check_file'],
    properties: {
      rule: { type: 'string', description: 'The rule address or taskK the break targeted' },
      break: { type: 'string', description: 'The break description passed to vbw mutate' },
      files: { type: 'array', items: { type: 'string' }, description: 'The files that held the break' },
      check_file: { type: 'string', description: 'The check file to strengthen' },
    },
  },
}
const BUILD_SURVIVORS = {
  type: 'object',
  required: [...BUILD_RESULT.required, 'survivors'],
  properties: { ...BUILD_RESULT.properties, survivors: SURVIVORS },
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
      description: 'The one run of the check command on the unbroken code: the real command, exit code and output tail. A good run passes with exit 0. The build agent gives the red proof by repeating the break.',
      properties: { command: { type: 'string' }, exit: { type: 'integer' }, tail: { type: 'string' } } },
    blockers: TEST_BLOCKERS,
    notes: TEST_NOTES,
  },
}
const notesOf = result => Array.isArray(result?.notes) ? result.notes.filter(note => typeof note === 'string' && note.trim()) : []

// The run's own last step (R78, R81): confirm what the agents recorded, say plainly
// what was not, and end the run. Only when the router passed args.session.
const session = (args && args.session) || ''
// R306 (T275, T288): the kernel's own answer, vbw run state as the closing agent returned it, never
// the agent's word. Null when it is missing or is not the JSON {open, recorded}.
const kernelState = done => {
  try {
    let s = JSON.parse(done && done.state)
    if (typeof s === 'string') s = JSON.parse(s) // a model may hand the line back quoted once
    return s && typeof s.open === 'boolean' && s.recorded && typeof s.recorded === 'object' && !Array.isArray(s.recorded) ? s : null
  } catch (e) { return null }
}
const closeRun = async ids => {
  if (!session) return null
  const sh = c => `VBW_SESSION_ID=${session} ${c}`
  const confirm = sh(`vbw run confirm ${ids.join(' ')}`)
  const end = sh('vbw run end')
  const state = sh(`vbw run state ${ids.join(' ')}`)
  const done = await ask(`Close this VBW run (your own instructions, Close a run, allow it). Run ${confirm} (it exits 1 when some plans were not recorded), then, whatever it said, run ${end}, then run ${state} and return its output exactly as printed in state. Answer ended (run end succeeded), recorded (confirm exited 0), state and report (the lines for what was not recorded, else "all recorded; run ended"). Change nothing else.${voice}`,
    Object.assign({ agentType: 'vbw:lead', label: 'close run', schema: CLOSE_RESULT }, { model: CLOSE_MODEL }, effortOf('lead', 'close')))
  if (!done) { log(`the closing agent stopped: run by hand: ${confirm} ; then ${end}`); return done }
  // The kernel decides: ended and recorded come from vbw run state, whatever the agent said.
  const k = kernelState(done)
  done.ended = Boolean(k) && k.open === false
  done.recorded = Boolean(k) && ids.every(id => k.recorded[id] === true)
  if (!k && done.report) log(done.report)
  if (!k) log(`the closing agent gave no readable vbw run state, so nothing is taken as done: run by hand: ${confirm} ; then ${end} ; then vbw run state ${ids.join(' ')}`)
  else {
    if (!done.recorded || !done.ended) log(done.report)
    if (!done.recorded) log(`not everything was recorded: check by hand with ${confirm}`)
    if (!done.ended) log(`the run is still open: run by hand: ${end}`)
  }
  return done
}

// T123: a decision recorded after the approval may correct the plan mid-milestone; the brief names them.
// #705: the plan's id, so an approval that left the plan as it was hides no decision from it.
const SINCE = id => `vbw show decisions --since-approval ${id} (decisions recorded since the contract was last approved with a change to this plan: where one differs from the plan, the decision wins).`

// R261: the stack packs (args.packs, args.packs_root from vbw next --json). A plan with a pack gets a
// note naming the pack's dev text by path (the workflow reads no file); a plan without one gets the empty string.
const packsRoot = (args && typeof args === 'object' && typeof args.packs_root === 'string' && args.packs_root) || ''
const packNote = id => {
  const names = (args && args.packs && args.packs.plans && Array.isArray(args.packs.plans[id])) ? args.packs.plans[id].filter(n => typeof n === 'string' && n) : []
  return packsRoot && names.length ? `\n\nThis plan's stack pack text: read ${names.map(n => `${packsRoot}/${n}/dev.md`).join(' and ')} first.` : ''
}

const survivorsOf = result => Array.isArray(result?.survivors) ? result.survivors : []
const describeBreak = entry => `${entry.rule}: ${entry.break} (files: ${entry.files.join(', ')})`

const strengthen = async (id, file, breaks) => {
  const result = await ask(`Strengthen only the check file ${file} for VBW plan ${id}. Read vbw show plan ${id} for rule text and check IDs. Follow the test conventions in .vbw/map.md if present.

Make the check fail on these breaks without weakening any existing assertion:
${breaks.map(describeBreak).join('\n')}

Do not edit other files, re-create a break, or run vbw commit. Edits to this check file wait for one approval. Run its check command once on the unbroken code. Report the command, exit code (expected 0), and output tail in red_run. The build agent will supply the red proof by repeating the break with vbw mutate.${voice}`,
    Object.assign({ agentType: testAuthor, label: `tests ${id} ${file}`, phase: 'Build', schema: TEST_RESULT },
      models.tests ? { model: models.tests } : {}, effortOf('tests', 'write')))
  const notes = notesOf(result).map(note => `tests ${id} ${file}: ${note}`)
  const blockers = result?.blockers || []
  if (!result || blockers.length || !result.files?.length) {
    return { file, notes, failures: blockers.length ? blockers : [result ? 'the test author reported no changed files' : 'the test author stopped without reporting'] }
  }
  return { file, notes, breaks, result }
}

const handOffRound = async (id, survivors) => {
  const byFile = new Map()
  const failures = []
  for (const entry of survivors) {
    const { rule, check_file } = entry || {}
    const file = projectPath(check_file)
    if (typeof file !== 'string' || !file.trim()) {
      failures.push(`not strengthened: (no check file): survivor ${rule || '(unknown rule)'} names no check file`)
    } else if (typeof rule !== 'string' || !rule.trim()) {
      failures.push(`not strengthened: ${file}: survivor names no rule`)
    } else {
      if (!byFile.has(file)) byFile.set(file, [])
      byFile.get(file).push(entry)
    }
  }
  const handed = []
  const notes = []
  for (const handoff of await Promise.all([...byFile].map(([file, breaks]) => strengthen(id, file, breaks)))) {
    notes.push(...handoff.notes)
    if (handoff.failures) failures.push(...handoff.failures.map(reason => `not strengthened: ${handoff.file}: ${reason}`))
    else handed.push(handoff)
  }
  return { handed, failures, notes }
}

const rerunPrompt = (id, round, handed, failures, notes) => {
  const reports = handed.map(({ file, breaks, result }) => `Strengthened ${file}. Reported files: ${JSON.stringify(result.files)}. Run on unbroken code: ${result.red_run?.command} (exit ${result.red_run?.exit}).
${breaks.map(describeBreak).join('\n')}`).join('\n\n')
  const authorNotes = notes.length ? `\nThe test author's notes on findings outside its task, already kept in this plan's notes:\n${notes.join('\n')}` : ''
  const repeat = handed.length ? `First commit each strengthened check file with vbw commit ${id} "<msg>" <check file>. If there is nothing to commit for a file, block the plan and report why instead of repeating a break against the same committed tree. Re-create only the listed breaks and run vbw mutate ${id} <rule> "<same break>" <files> for each one. Keep the original check selection. Edit each break out right after vbw mutate. In notes, say that the strengthened files wait for one approval.` : ''
  const finish = failures.length
    ? `Do not repeat breaks for the failed handoffs. Run vbw plan block ${id} with these reasons as written:
${failures.join('\n')}`
    : `Once every break is edited out, keep in survivors every task break that stays green. If no task break stayed green, run vbw plan done ${id} and keep in survivors only the rules it still lists. ${round === MUTATION_ROUNDS
      ? `If a survivor remains, run vbw plan block ${id} "<rule or task, what you tried>".`
      : 'Do not run vbw plan block for them.'}`
  return `Execute VBW plan ${id}. Start with: vbw show plan ${id}; then ${SINCE(id)}

This is mutation handoff round ${round} of ${MUTATION_ROUNDS}. Do not repeat the build tasks or write or edit test or check files. Return [] in survivors if none remain.
${reports}${authorNotes}
${repeat}
${finish}${voice}`
}

const handOff = async (id, role, m, built) => {
  for (let round = 1; round <= MUTATION_ROUNDS; round++) {
    const { handed, failures, notes } = await handOffRound(id, survivorsOf(built))
    for (const reason of failures) log(`${id}: ${reason}`)
    const rerun = await ask(rerunPrompt(id, round, handed, failures, notes),
      Object.assign({ agentType: `vbw:${role}`, label: `${role} (rerun ${round}) ${id}`, phase: 'Build', schema: BUILD_SURVIVORS },
        m ? { model: m } : {}, effortOf(role, 'build')))
    if (!rerun) return { status: 'interrupted', summary: `${role} (rerun ${round}) stopped before reporting`, notes: [...(built.notes || []), ...notes] }
    built = { ...rerun, notes: [...(built.notes || []), ...notes, ...(rerun.notes || [])] }
    if (failures.length) return { ...built, status: 'blocked', notes: [...built.notes, ...failures] }
    const remaining = survivorsOf(built)
    if (!remaining.length) return built
    if (round === MUTATION_ROUNDS) {
      const note = `${id}: mutation still green after ${round} rounds: ${remaining.map(entry => entry?.rule || '(unknown rule)').join(', ')}`
      log(note)
      return { ...built, status: 'blocked', notes: [...built.notes, note] }
    }
  }
  return built
}

phase('Build')
const results = await pipeline(plans, async id => {
  const role = docs.includes(id) ? 'docs' : 'dev'
  const cell = rigor[id.split('.')[0]]
  const m = (cell && cell.models && cell.models[role]) || models[role]
  const tier = cell && cell.tier
  const mutate = tier === 'standard' || tier === 'deep' ? ` This plan's rigor tier: ${tier}. Do the mutation step of your instructions before vbw plan done.` : ''
  const testNote = testAuthor ? `\n\nThe test author is ${testAuthor}. Do not write or edit any test or check file. Edit each mutation break out right after vbw mutate. When a rule break stays green, first run vbw mutate ${id} Rn.k --none "<reason>". Report a break the kernel refuses in survivors instead of strengthening the checks. Report every task break that stays green in survivors too. If no task break stayed green, run vbw plan done ${id} and drop from survivors every rule it no longer lists. If one did, leave vbw plan done to the rerun. Do not run vbw plan block for them in this call. Return [] in survivors if none remain.` : ''
  const built = await ask(`Execute VBW plan ${id}. Start with: vbw show plan ${id}; then ${SINCE(id)}${mutate}${role === 'dev' ? packNote(id) : ''}${testNote}${voice}`,
    Object.assign({ agentType: `vbw:${role}`, label: `${role} ${id}`, phase: 'Build', schema: BUILD_RESULT },
      testAuthor ? { schema: BUILD_SURVIVORS } : {}, m ? { model: m } : {}, effortOf(role, 'build')))
  return testAuthor && survivorsOf(built).length ? handOff(id, role, m, built) : built
})

// An agent that was stopped or died returns null: its plan stays "building"
// until vbw run end returns it to the next wave. Say so instead of hiding it.
const out = plans.map((id, i) => results[i]
  ? Object.assign({ plan: id }, results[i])
  : { plan: id, status: 'interrupted', summary: 'the agent stopped before reporting', notes: [] })
const interrupted = out.filter(r => r.status === 'interrupted').length
if (interrupted > 0) log(`${interrupted} agents stopped before reporting; their plans return to the next wave`)
const confirmation = await closeRun(plans)
const complete = interrupted === 0 && (!session || Boolean(confirmation && confirmation.recorded && confirmation.ended))
return reply(confirmation ? { results: out, complete, confirmation } : { results: out, complete })
