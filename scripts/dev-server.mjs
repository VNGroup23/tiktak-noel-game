// Local preview with a real Postgres (PGlite, in memory) running supabase/schema.sql, so the game
// and the BTC page can be tried without touching Supabase. RPC calls run as the "anon" role, like
// the browser on Supabase, so missing grants show up here too. BTC password: "test".
//   node scripts/dev-server.mjs [--port 5190]
//   then open http://127.0.0.1:5190/?cs=TT3&k=TEST01 and http://127.0.0.1:5190/admin.html
import { createServer } from 'node:http'
import { readFile } from 'node:fs/promises'
import { extname, join, normalize } from 'node:path'
import { fileURLToPath } from 'node:url'
import { PGlite } from '@electric-sql/pglite'
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto'

const ROOT = fileURLToPath(new URL('..', import.meta.url))
const arg = (name, def) => {
  const i = process.argv.indexOf(name)
  return i > 0 ? process.argv[i + 1] : def
}
const PORT = Number(arg('--port', 5190))

const db = new PGlite({ extensions: { pgcrypto } })
await db.exec(`
  do $$ begin
    if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
    if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  end $$;
  create schema if not exists extensions;
  create extension if not exists pgcrypto with schema extensions;
  grant usage on schema public to anon, authenticated;
`)
await db.exec(await readFile(join(ROOT, 'supabase/schema.sql'), 'utf8'))
await db.query("update hqn.config set admin_key_hash = extensions.crypt('test', extensions.gen_salt('bf')), entry_code = 'TEST01' where id = 1")

// The function's argument names, so the call can use named notation like PostgREST.
async function call(fn, args) {
  if (!/^hqn_[a-z_]+$/.test(fn)) throw Object.assign(new Error('not found'), { status: 404 })
  const names = Object.keys(args || {})
  const sql = `select public.${fn}(${names.map((n, i) => `${n} => $${i + 1}`).join(', ')}) as r`
  const vals = names.map((n) => (args[n] === undefined ? null : args[n] !== null && typeof args[n] === 'object' ? JSON.stringify(args[n]) : args[n]))
  return db.transaction(async (tx) => {
    await tx.exec('set local role anon')
    const { rows } = await tx.query(sql, vals)
    return rows[0].r
  })
}

const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.png': 'image/png', '.svg': 'image/svg+xml', '.json': 'application/json' }

createServer(async (req, res) => {
  const url = new URL(req.url, 'http://x')
  try {
    if (req.method === 'OPTIONS') {
      res.writeHead(204, { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': '*' })
      return res.end()
    }
    if (req.method === 'POST' && url.pathname.startsWith('/rest/v1/rpc/')) {
      let body = ''
      for await (const c of req) body += c
      try {
        const out = await call(url.pathname.split('/').pop(), body ? JSON.parse(body) : {})
        res.writeHead(200, { 'Content-Type': 'application/json' })
        return res.end(JSON.stringify(out))
      } catch (e) {
        res.writeHead(e.status || 400, { 'Content-Type': 'application/json' })
        return res.end(JSON.stringify({ message: e.message, code: e.code }))
      }
    }
    // Test helper: run SQL as the owner (backdate a game, inspect tables). Local only.
    if (req.method === 'POST' && url.pathname === '/__dev/sql') {
      let body = ''
      for await (const c of req) body += c
      const { rows } = await db.query(JSON.parse(body).sql)
      res.writeHead(200, { 'Content-Type': 'application/json' })
      return res.end(JSON.stringify(rows))
    }
    let path = normalize(decodeURIComponent(url.pathname)).replace(/^(\.\.[/\\])+/, '')
    if (path.endsWith('/')) path += 'index.html'
    const file = join(ROOT, path)
    if (!file.startsWith(ROOT) || file.includes('node_modules') || file.includes('.env')) throw Object.assign(new Error('nf'), { status: 404 })
    const data = await readFile(file)
    res.writeHead(200, { 'Content-Type': TYPES[extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-store' })
    res.end(data)
  } catch (e) {
    res.writeHead(e.status || 404)
    res.end('not found')
  }
}).listen(PORT, '127.0.0.1', () => console.log(`dev server http://127.0.0.1:${PORT}/?cs=TT3&k=TEST01  ·  BTC: /admin.html (mật khẩu: test)`))
