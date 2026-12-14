// Checks the real Supabase database after `npm run db -- apply supabase/schema.sql`.
// Everything runs as the "anon" role (like the browser) inside one transaction that is rolled
// back, so no test data is left behind. Also checks that the REST API answers with the page's key.
//   node scripts/smoke-test.mjs
import { readFileSync } from 'node:fs'
import { randomUUID } from 'node:crypto'
import { connect } from './db.mjs'

const html = readFileSync(new URL('../index.html', import.meta.url), 'utf8')
const url = html.match(/url: "(https:\/\/[^"]+\.supabase\.co)"/)[1]
const key = html.match(/url: "https:[^"]+", key: "([^"]+)"/)[1]

let failed = 0
const check = (label, ok, extra = '') => { console.log(`${ok ? 'OK  ' : 'FAIL'} ${label}${extra ? ' · ' + extra : ''}`); if (!ok) failed++ }

const { client, host } = await connect()
console.log('connected via', host)
const anon = async (sql, args = []) => {
  await client.query('savepoint s')
  try {
    await client.query('set local role anon')
    const { rows } = await client.query(sql, args)
    await client.query('reset role'); await client.query('release savepoint s')
    return { rows }
  } catch (e) {
    await client.query('rollback to savepoint s'); await client.query('reset role')
    return { error: e.message }
  }
}
try {
  await client.query('begin')
  const code = (await client.query('select entry_code from hqn.config where id = 1')).rows[0].entry_code
  check('entry code set', !!code)
  check('admin key set', (await client.query('select admin_key_hash is not null as ok from hqn.config')).rows[0].ok)
  check('anon cannot read tables', !!(await anon('select count(*) from hqn.plays')).error)
  await client.query("update hqn.sites set status = 'open', practice = false, round = round + 1000 where cs = 'TT3'")
  const dev = randomUUID()
  const st = await anon('select public.hqn_start($1, $2, $3, $4, $5) as r', ['TT3', code, dev, 'Smoke Test', '0900000001'])
  check('start', !st.error, st.error)
  const token = st.rows?.[0].r.token
  check('second start same phone refused', /ALREADY_PLAYED/.test((await anon('select public.hqn_start($1, $2, $3, $4, $5)', ['TT3', code, randomUUID(), 'X Y', '0900000001'])).error || ''))
  check('too fast refused', /BAD_SCORE/.test((await anon('select public.hqn_finish($1, 300, 3, 10, 2)', [token])).error || ''))
  await client.query("update hqn.plays set started_at = now() - interval '50 seconds' where token = $1", [token])
  const fin = await anon('select public.hqn_finish($1, 300, 3, 10, 2) as r', [token])
  check('finish', !fin.error && fin.rows[0].r.me.rank === 1, fin.error || JSON.stringify(fin.rows[0].r.me))
  const adm = await anon('select public.hqn_admin_results($1, $2) as r', ['wrong', 'TT3'])
  check('admin needs the key', /FORBIDDEN/.test(adm.error || ''))
} finally {
  await client.query('rollback')
  await client.end()
}

const res = await fetch(`${url}/rest/v1/rpc/hqn_state`, { method: 'POST', headers: { 'Content-Type': 'application/json', apikey: key }, body: JSON.stringify({ p_cs: 'TT3' }) })
const body = await res.json().catch(() => null)
check('REST API with the page key', res.ok && body && body.cs === 'TT3', `HTTP ${res.status}`)
console.log(failed ? `${failed} check(s) failed` : 'all good')
process.exit(failed ? 1 : 0)
