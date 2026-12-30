import assert from 'node:assert/strict'
import { test } from 'node:test'
import { createHandler, sha256 } from '../functions/agent-api/handler.mjs'

const token = 'x'.repeat(40)

async function setup(scopes) {
  const calls = []
  const hash = await sha256(token)
  const db = async (method, path, options) => {
    calls.push({ method, path, body: options?.body })
    if (path.startsWith('agent_tokens')) return path.includes(hash) ? [{ agent: 'assistente', scopes }] : []
    if (method === 'POST' && path === 'tasks') return [{ id: 'novo', ...options.body }]
    return []
  }
  const handler = createHandler(db, () => '2030-03-13')
  const call = (method, path, body, auth = token) => handler(new Request('https://example.com/functions/v1/agent-api' + path, {
    method, headers: { authorization: `Bearer ${auth}` }, body: body && JSON.stringify(body),
  }))
  return { call, calls }
}

test('token errado não passa', async () => {
  const { call } = await setup(['read'])
  assert.equal((await call('GET', '/v1/tasks', undefined, 'y'.repeat(40))).status, 401)
})

test('escopo é conferido por rota', async () => {
  const { call } = await setup(['read'])
  assert.equal((await call('GET', '/v1/tasks')).status, 200)
  assert.equal((await call('POST', '/v1/tasks', { title: 'a', external_ref: 'r' })).status, 403)
})

test('criar tarefa marca o agente e ignora campos não permitidos', async () => {
  const { call, calls } = await setup(['create'])
  const response = await call('POST', '/v1/tasks', { title: 'a', external_ref: 'r', scheduled_at: '2030-03-13T10:00:00Z', source: 'app' })
  assert.equal(response.status, 201)
  const insert = calls.find((c) => c.method === 'POST' && c.path === 'tasks').body
  assert.equal(insert.source, 'agent:assistente')
  assert.equal(insert.scheduled_at, undefined)
})

test('id que não é uuid não chega ao banco', async () => {
  const { call } = await setup(['update'])
  assert.equal((await call('PATCH', '/v1/tasks/1%20or%201', { title: 'b' })).status, 404)
})

async function habitsSetup(scopes) {
  const calls = []
  const hash = await sha256(token)
  const db = async (method, path) => {
    calls.push({ method, path })
    if (path.startsWith('agent_tokens')) return path.includes(hash) ? [{ agent: 'assistente', scopes }] : []
    if (path.startsWith('habits?')) return [{ id: 'h1', name: 'Ler', color: 'blue', kind: 'check', target: 1, unit: null,
      frequency: 'weekly', weekdays: null, times_per_week: 3, rule_since: '2030-03-12', created_at: '2030-03-01T12:00:00Z',
      previous_rules: [{ from: '2030-03-01', until: '2030-03-11', frequency: 'days', weekdays: [2], times_per_week: null }] }]
    if (path.startsWith('habit_logs?')) return [{ habit_id: 'h1', date: '2030-03-12', value: 1, target: 1, skipped: false, block_start: null, block_min: null }]
    return []
  }
  const handler = createHandler(db, () => '2030-03-13')
  const call = (method, path) => handler(new Request('https://example.com/functions/v1/agent-api' + path, {
    method, headers: { authorization: `Bearer ${token}` }, body: method === 'GET' ? undefined : '{}',
  }))
  return { call, calls }
}

test('hábitos exigem o escopo próprio', async () => {
  const { call } = await habitsSetup(['read', 'create', 'update'])
  assert.equal((await call('GET', '/v1/habits')).status, 403)
})

test('habits_read não abre tarefas', async () => {
  const { call } = await habitsSetup(['habits_read'])
  assert.equal((await call('GET', '/v1/tasks')).status, 403)
})

test('hábitos do dia, sem a regra do calendário', async () => {
  const { call, calls } = await habitsSetup(['habits_read'])
  const response = await call('GET', '/v1/habits')
  assert.equal(response.status, 200)
  const data = await response.json()
  assert.equal(data.from, '2030-03-13')
  assert.equal(data.habits[0].days[0].week_done, 1)
  assert.equal(data.habits[0].days[0].done, false)
  assert.ok(calls.every((c) => !c.path.includes('calendar')))
  assert.ok(calls.every((c) => c.method === 'GET'))
})

test('intervalo usa a regra que valia em cada dia', async () => {
  const { call } = await habitsSetup(['habits_read'])
  const [habit] = (await (await call('GET', '/v1/habits?from=2030-03-11&to=2030-03-13')).json()).habits
  assert.deepEqual(habit.days.map((d) => d.due), [false, true, true])
})

test('intervalo longo ou data inválida é recusado', async () => {
  const { call } = await habitsSetup(['habits_read'])
  for (const query of ['from=2030-01-01&to=2030-03-01', 'date=2030-02-31', 'from=2030-03-02&to=2030-03-01']) {
    assert.equal((await call('GET', '/v1/habits?' + query)).status, 400)
  }
})

test('não existe rota para agente mexer em hábitos', async () => {
  const { call, calls } = await habitsSetup(['habits_read', 'read', 'create', 'update', 'propose', 'briefing_write'])
  for (const method of ['POST', 'PATCH', 'PUT', 'DELETE']) assert.equal((await call(method, '/v1/habits')).status, 404)
  assert.ok(calls.every((c) => c.path.startsWith('agent_tokens')))
})
