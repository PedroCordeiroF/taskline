import { createHandler } from './handler.mjs'

// SUPABASE_URL e SUPABASE_SERVICE_ROLE_KEY são injetadas pelo próprio Supabase na função.
const base = Deno.env.get('SUPABASE_URL')!
const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!

async function db(method: string, path: string, options: { body?: unknown; prefer?: string } = {}) {
  const headers: Record<string, string> = { apikey: key, authorization: `Bearer ${key}`, 'content-type': 'application/json' }
  if (options.prefer) headers.prefer = options.prefer
  const response = await fetch(`${base}/rest/v1/${path}`, {
    method, headers, body: options.body === undefined ? undefined : JSON.stringify(options.body),
  })
  const text = await response.text()
  const data = text ? JSON.parse(text) : null
  if (!response.ok) {
    // erros de validação do banco voltam como 400; o resto vira 500
    const error = new Error(data?.message ?? `erro ${response.status}`) as Error & { status?: number }
    if (response.status >= 400 && response.status < 500) error.status = 400
    throw error
  }
  return data
}

Deno.serve(createHandler(db))
