import assert from 'node:assert/strict'
import { test } from 'node:test'
import { arrange, mapTask } from '../../scripts/migrate_notion.mjs'

const page = (title, extra = {}) => ({
  url: 'https://example.com/' + title,
  created_time: '2030-01-01T00:00:00Z',
  properties: { Name: { type: 'title', title: [{ plain_text: title }] }, ...extra },
})

test('tarefa do Notion vira tarefa do taskline', () => {
  const { row, checklist } = mapTask(page('a', {
    Status: { status: { name: 'In Progress' } },
    Priority: { select: { name: 'High' } },
    Due: { date: { start: '2030-02-01T14:00:00-03:00' } },
    'Recur Unit': { select: { name: 'Week(s)' } },
    'Recur Interval': { number: 2 },
  }), ['texto', '- [x] feito', '- [ ] falta'])
  assert.deepEqual([row.status, row.priority, row.due_date, row.due_time, row.recur_unit, row.recur_interval],
    ['doing', 'high', '2030-02-01', '14:00', 'weeks', 2])
  assert.equal(row.description, 'texto')
  assert.deepEqual(checklist.map((c) => c.done), [true, false])
})

test('só um nível de subtarefa; mãe concluída vira nota', () => {
  const item = (id, parent, status = 'todo') => ({ id, parent, project: null, row: { title: id, status, description: '' } })
  const [parents, children] = arrange([item('avo', null), item('mae', 'avo'), item('filha', 'mae'), item('velha', null, 'done'), item('solta', 'velha')])
  assert.deepEqual(children.map((c) => [c.id, c.parent]), [['mae', 'avo'], ['filha', 'avo']])
  assert.equal(parents.find((p) => p.id === 'solta').row.description, 'Parte de: velha')
})
