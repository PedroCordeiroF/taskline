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
