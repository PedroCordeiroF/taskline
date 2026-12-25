// Copia projetos e tarefas do Notion para o Supabase. Só lê o Notion. Por padrão apenas simula.
//
//   node scripts/migrate_notion.mjs            # simulação: mostra as contagens
//   node scripts/migrate_notion.mjs --apply    # grava
//
// Variáveis de ambiente (nunca grave em arquivo do repositório):
//   NOTION_TOKEN, NOTION_TASKS_DB, NOTION_PROJECTS_DB, SUPABASE_URL, SUPABASE_SECRET_KEY
// Rodar de novo não duplica (chave: legacy_ref). Responsável, arquivos e lugar não são migrados.

import { pathToFileURL } from 'node:url'

const text = (parts) => (parts ?? []).map((p) => p.plain_text).join('').trim()
const option = (prop) => (prop?.status ?? prop?.select)?.name ?? null
const relation = (prop) => prop?.relation?.[0]?.id ?? null
const titleOf = (page) => text(Object.values(page.properties).find((p) => p.type === 'title')?.title) || 'Sem título'

const PROJECT_STATUS = { 'planned': 'planned', 'on hold': 'on_hold', 'doing': 'doing', 'in progress': 'doing', 'ongoing': 'ongoing', 'done': 'done' }
const TASK_STATUS = { 'to do': 'todo', 'in progress': 'doing', 'doing': 'doing', 'done': 'done', 'canceled': 'canceled' }
const RECUR = { hour: 'hours', day: 'days', week: 'weeks', month: 'months', year: 'years' }

export function mapProject(page) {
  const p = page.properties
  return {
    name: titleOf(page),
    status: PROJECT_STATUS[option(p.Status)?.toLowerCase()] ?? 'new',
    tags: (p.Tags?.multi_select ?? []).map((t) => t.name),
    start_date: p['Início']?.date?.start?.slice(0, 10) ?? null,
    due_date: p['Fim previsto']?.date?.start?.slice(0, 10) ?? null,
    end_date: p['Fim real']?.date?.start?.slice(0, 10) ?? null,
    legacy_ref: page.url,
    source: 'notion',
  }
}

export function mapTask(page, lines = []) {
  const p = page.properties
  const due = p.Due?.date
  const unit = RECUR[option(p['Recur Unit'])?.toLowerCase().replace(/\(?s\)?$/, '')]
  const every = p['Recur Interval']?.number
  const checklist = []
  const description = [text(p.Description?.rich_text)]
  for (const line of lines) {
    const todo = line.match(/^- \[( |x)\] (.*)$/)
    if (todo) checklist.push({ title: todo[2], done: todo[1] === 'x' })
    else description.push(line)
  }
  if (due?.end) description.push(`Fim no Notion: ${due.end}`)
  const row = {
    title: titleOf(page),
    status: TASK_STATUS[option(p.Status)?.toLowerCase()] ?? 'todo',
    priority: option(p.Priority)?.toLowerCase() ?? 'medium',
    due_date: due?.start?.slice(0, 10) ?? null,
    due_time: due?.start?.length > 10 ? due.start.slice(11, 16) : null,
    description: description.filter(Boolean).join('\n'),
    recur_interval: unit && every > 0 ? every : null,
    recur_unit: unit && every > 0 ? unit : null,
    created_at: page.created_time,
    legacy_ref: page.url,
    source: 'notion',
  }
  if (!['low', 'medium', 'high'].includes(row.priority)) row.priority = 'medium'
  return { row, checklist, project: relation(p.Project), parent: relation(p['Parent task']) }
}

/** Ordem de gravação: tarefas-mãe primeiro. Mãe concluída vira nota na descrição. */
export function arrange(items) {
  const byID = new Map(items.map((i) => [i.id, i]))
  for (const item of items) {
    let parent = byID.get(item.parent)
    if (!parent) { item.parent = null; continue }
    if (parent.row.status === 'done') {
      item.row.description = [`Parte de: ${parent.row.title}`, item.row.description].filter(Boolean).join('\n')
      item.parent = null
      continue
    }
    // o taskline aceita um nível: liga na mãe de cima
    const seen = new Set([item.id])
    while (byID.has(parent.parent) && !seen.has(parent.id)) { seen.add(parent.id); parent = byID.get(parent.parent) }
    item.parent = parent.id
    item.project ??= parent.project
  }
  return [items.filter((i) => !i.parent), items.filter((i) => i.parent)]
}

async function request(url, init, attempt = 0) {
  const response = await fetch(url, init)
  if (response.status === 429 && attempt < 5) {
    await new Promise((r) => setTimeout(r, 1000 * (attempt + 1)))
    return request(url, init, attempt + 1)
  }
  if (!response.ok) throw new Error(`${init?.method ?? 'GET'} falhou: ${response.status} ${await response.text()}`)
  const body = await response.text()
  return body ? JSON.parse(body) : null
}

async function main() {
  const env = (name) => process.env[name] || (() => { throw new Error(`defina ${name}`) })()
  const apply = process.argv.includes('--apply')
  const notion = (path, body) => request(`https://api.notion.com/v1/${path}`, {
    method: body ? 'POST' : 'GET',
    headers: { authorization: `Bearer ${env('NOTION_TOKEN')}`, 'notion-version': '2022-06-28', 'content-type': 'application/json' },
    body: body && JSON.stringify(body),
  })
  const all = async (database) => {
    const pages = []
    let cursor
    do {
      const result = await notion(`databases/${database}/query`, { page_size: 100, start_cursor: cursor })
      pages.push(...result.results)
      cursor = result.has_more ? result.next_cursor : undefined
    } while (cursor)
    return pages
  }
  const linesOf = async (id) => {
    const lines = []
    let cursor = ''
    do {
      const result = await notion(`blocks/${id}/children?page_size=100${cursor}`)
      for (const block of result.results) {
        const content = text(block[block.type]?.rich_text)
        if (block.type === 'to_do') lines.push(`- [${block.to_do.checked ? 'x' : ' '}] ${content}`)
        else if (content) lines.push(content)
      }
      cursor = result.has_more ? `&start_cursor=${result.next_cursor}` : ''
    } while (cursor)
    return lines
  }

  const projects = await all(env('NOTION_PROJECTS_DB'))
  const tasks = []
  for (const page of await all(env('NOTION_TASKS_DB'))) tasks.push({ id: page.id, ...mapTask(page, await linesOf(page.id)) })
  const [parents, children] = arrange(tasks)
  console.log(`Projetos: ${projects.length} · tarefas: ${parents.length} · subtarefas: ${children.length} · itens de checklist: ${tasks.reduce((n, t) => n + t.checklist.length, 0)}`)
  if (!apply) return console.log('Simulação. Nada foi gravado. Use --apply para gravar.')

  const base = `${env('SUPABASE_URL')}/rest/v1`
  const key = env('SUPABASE_SECRET_KEY')
  const headers = { apikey: key, authorization: `Bearer ${key}`, 'content-type': 'application/json' }
  const insert = (table, rows, query = '') => rows.length
    ? request(`${base}/${table}${query}`, { method: 'POST', headers: { ...headers, prefer: 'resolution=ignore-duplicates,return=representation' }, body: JSON.stringify(rows) })
    : []
  const ids = async (table) => {
    const rows = await request(`${base}/${table}?select=id,legacy_ref&legacy_ref=not.is.null&limit=10000`, { headers })
    return new Map(rows.map((r) => [r.legacy_ref, r.id]))
  }

  await insert('projects', projects.map(mapProject), '?on_conflict=legacy_ref')
  const projectIDs = await ids('projects')
  const projectFor = new Map(projects.map((p) => [p.id, projectIDs.get(p.url) ?? null]))
  const created = []
  for (const group of [parents, children]) {
    const taskIDs = await ids('tasks')
    const refOf = new Map(tasks.map((t) => [t.id, t.row.legacy_ref]))
    const rows = group.map((t) => ({ ...t.row, project_id: projectFor.get(t.project) ?? null, parent_id: taskIDs.get(refOf.get(t.parent)) ?? null }))
    created.push(...await insert('tasks', rows, '?on_conflict=legacy_ref'))
  }
  // checklist só das tarefas criadas agora, para não duplicar numa segunda rodada
  const byRef = new Map(tasks.map((t) => [t.row.legacy_ref, t]))
  await insert('checklist_items', created.flatMap((row) => byRef.get(row.legacy_ref).checklist.map((item, i) => ({ task_id: row.id, position: i + 1, ...item }))))
  console.log(`Gravado. Tarefas novas: ${created.length}.`)
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  main().catch((error) => { console.error(error.message); process.exit(1) })
}
