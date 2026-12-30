// API mínima para agentes: token próprio com escopos, sem acesso direto ao banco.
// `db(method, path, {body, prefer})` fala com o PostgREST usando a chave do servidor.

const json = (status, body) => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } })
const fail = (status, message) => Object.assign(new Error(message), { status })
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
const DATE = /^\d{4}-\d{2}-\d{2}$/
const enc = encodeURIComponent
const HABIT_COLUMNS = 'id,name,color,kind,target,unit,frequency,weekdays,times_per_week,rule_since,previous_rules,created_at'
const LOG_COLUMNS = 'habit_id,date,value,target,skipped,block_start,block_min'

// Datas locais como texto AAAA-MM-DD; a conta é feita em UTC para não pular dia.
const utc = (day) => new Date(`${day}T00:00:00Z`)
const validDate = (day) => DATE.test(day) && !Number.isNaN(utc(day).getTime()) && utc(day).toISOString().startsWith(day)
const addDays = (day, n) => new Date(utc(day).getTime() + n * 86400000).toISOString().slice(0, 10)
const weekday = (day) => utc(day).getUTCDay() || 7 // ISO: 1 = segunda ... 7 = domingo
const monday = (day) => addDays(day, 1 - weekday(day))
const localDate = (stamp) => new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Sao_Paulo' }).format(new Date(stamp))
const ruleOn = (habit, day) => day >= habit.rule_since ? habit
  : (habit.previous_rules ?? []).find((r) => day >= r.from && day <= r.until) ?? habit

export async function sha256(text) {
  const hash = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))
  return [...new Uint8Array(hash)].map((b) => b.toString(16).padStart(2, '0')).join('')
}

const pick = (source, keys) => Object.fromEntries(keys.filter((k) => source[k] !== undefined).map((k) => [k, source[k]]))

export function createHandler(db, today = () => new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Sao_Paulo' }).format(new Date())) {
  async function authenticate(request) {
    const token = (request.headers.get('authorization') ?? '').replace(/^Bearer\s+/i, '')
    if (token.length < 32) throw fail(401, 'token ausente')
    const rows = await db('GET', `agent_tokens?select=agent,scopes&token_hash=eq.${await sha256(token)}&revoked_at=is.null`)
    if (!rows?.length) throw fail(401, 'token inválido')
    return rows[0]
  }

  const audit = (agent, action, taskID = null) => db('POST', 'agent_audit', { body: { agent, action, task_id: taskID } })

  async function body(request) {
    const value = await request.json().catch(() => null)
    if (!value || typeof value !== 'object' || Array.isArray(value)) throw fail(400, 'JSON inválido')
    return value
  }

  // Só leitura. A regra do calendário e os eventos ficam fora: o banco nem deixa a função lê-los.
  async function habits(query) {
    const from = query.get('from') ?? query.get('date') ?? today()
    const to = query.get('to') ?? from
    if (!validDate(from) || !validDate(to) || to < from) throw fail(400, 'use date=AAAA-MM-DD ou from= e to=')
    if (addDays(from, 30) < to) throw fail(400, 'intervalo máximo de 31 dias')
    const [rows, logs] = await Promise.all([
      db('GET', `habits?select=${HABIT_COLUMNS}&archived_at=is.null&order=position,created_at`),
      db('GET', `habit_logs?select=${LOG_COLUMNS}&date=gte.${monday(from)}&date=lte.${addDays(monday(to), 6)}&limit=10000`),
    ])
    const days = []
    for (let day = from; day <= to; day = addDays(day, 1)) days.push(day)
    return {
      from, to,
      habits: rows.map((h) => {
        const mine = logs.filter((l) => l.habit_id === h.id)
        const done = (l) => !!l && l.value >= l.target
        return {
          ...pick(h, ['id', 'name', 'color', 'kind', 'target', 'unit', 'frequency', 'weekdays', 'times_per_week']),
          days: days.filter((day) => day >= localDate(h.created_at)).map((day) => {
            const log = mine.find((l) => l.date === day)
            const rule = ruleOn(h, day)
            const out = {
              date: day,
              due: rule.frequency !== 'days' || rule.weekdays.includes(weekday(day)),
              done: done(log),
              skipped: log?.skipped ?? false,
              value: log?.value ?? 0,
              target: log?.target ?? h.target,
              block_start: log?.block_start ?? null,
              block_min: log?.block_min ?? null,
            }
            if (rule.frequency === 'weekly') {
              out.week_done = mine.filter((l) => monday(l.date) === monday(day) && done(l)).length
              out.week_goal = rule.times_per_week
            }
            return out
          }),
        }
      }),
    }
  }

  async function route(request) {
    const who = await authenticate(request)
    const parts = new URL(request.url).pathname.split('/').filter(Boolean)
    const start = parts.lastIndexOf('v1')
    if (start < 0) throw fail(404, 'rota desconhecida')
    const [resource, id, extra] = parts.slice(start + 1)
    if (extra) throw fail(404, 'rota desconhecida')
    const need = (scope) => { if (!who.scopes.includes(scope)) throw fail(403, `falta o escopo ${scope}`) }
    const method = request.method

    if (method === 'GET' && resource === 'habits' && !id) {
      need('habits_read')
      return json(200, await habits(new URL(request.url).searchParams))
    }

    if (method === 'GET') {
      need('read')
      if (resource === 'briefing' && !id) return json(200, (await db('GET', `daily_briefings?select=*&date=eq.${today()}`))[0] ?? null)
      if (resource === 'tasks' && !id) return json(200, await db('GET', 'tasks_view?select=*&status=in.(todo,doing)&archived_at=is.null&order=due_date.asc.nullslast&limit=500'))
      if (resource === 'projects' && !id) return json(200, await db('GET', 'projects?select=id,name,status,color&archived_at=is.null&order=name'))
      if (resource === 'day-reviews' && DATE.test(id ?? '')) return json(200, (await db('GET', `day_reviews?select=*&date=eq.${id}`))[0] ?? null)
    }

    if (method === 'POST' && resource === 'tasks' && !id) {
      need('create')
      const input = await body(request)
      if (!input.external_ref || !String(input.title ?? '').trim()) throw fail(400, 'title e external_ref são obrigatórios')
      const source = `agent:${who.agent}`
      const find = `tasks?select=*&source=eq.${enc(source)}&external_ref=eq.${enc(input.external_ref)}`
      const existing = (await db('GET', find))[0]
      if (existing) return json(200, existing)
      const row = { ...pick(input, ['title', 'description', 'project_id', 'due_date', 'due_time', 'priority', 'external_ref']), source, agent_name: who.agent, agent_state: 'mine' }
      const created = (await db('POST', 'tasks', { body: row, prefer: 'return=representation' }))[0]
      await audit(who.agent, 'create', created.id)
      return json(201, created)
    }

    if (method === 'PATCH' && resource === 'tasks' && UUID.test(id ?? '')) {
      need('update')
      const changes = pick(await body(request), ['title', 'description', 'status', 'priority', 'due_date', 'due_time', 'project_id', 'agent_state'])
      if (!Object.keys(changes).length) throw fail(400, 'nenhum campo permitido')
      if (changes.agent_state && changes.agent_state !== 'mine') changes.agent_name = who.agent
      const rows = await db('PATCH', `tasks?id=eq.${id}&deleted_at=is.null`, { body: changes, prefer: 'return=representation' })
      if (!rows.length) throw fail(404, 'tarefa não encontrada')
      await audit(who.agent, 'update', id)
      return json(200, rows[0])
    }

    if (method === 'POST' && resource === 'proposals' && !id) {
      need('propose')
      const input = await body(request)
      if (!input.external_ref || !input.kind || !input.payload) throw fail(400, 'kind, payload e external_ref são obrigatórios')
      const row = { ...pick(input, ['kind', 'payload', 'reason', 'source_label', 'source_url', 'task_id', 'external_ref']), agent: who.agent }
      await db('POST', 'agent_proposals?on_conflict=agent,external_ref', { body: row, prefer: 'resolution=ignore-duplicates' })
      await audit(who.agent, 'propose', input.task_id ?? null)
      return json(202, { ok: true })
    }

    if (method === 'PUT' && resource === 'briefings' && DATE.test(id ?? '')) {
      need('briefing_write')
      const input = await body(request)
      await db('POST', 'rpc/upsert_daily_briefing', { body: { p_date: id, p_payload: input.payload ?? input, p_run_id: input.run_id ?? null } })
      await audit(who.agent, 'briefing')
      return json(200, { ok: true })
    }

    throw fail(404, 'rota desconhecida')
  }

  return async (request) => {
    try {
      return await route(request)
    } catch (error) {
      if (error.status) return json(error.status, { error: error.message })
      console.error(error.message)
      return json(500, { error: 'erro interno' })
    }
  }
}
