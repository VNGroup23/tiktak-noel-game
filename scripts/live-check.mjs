// Plays one test game on the live Supabase project through the public API, then removes it.
// Uses site TT3 and leaves it waiting in a fresh round. Run: node scripts/live-check.mjs
import fs from 'fs'
import crypto from 'crypto'
const html = fs.readFileSync(new URL('../index.html', import.meta.url), 'utf8')
const url = html.match(/url: "(https:\/\/[^"]+\.supabase\.co)"/)[1]
const key = html.match(/key: "(sb_publishable_[^"]+)"/)[1]
const admin = fs.readFileSync(new URL('../.env.local', import.meta.url), 'utf8').match(/^HQN_ADMIN_KEY=(.*)$/m)[1].trim()
const rpc = async (fn, args) => {
  const r = await fetch(`${url}/rest/v1/rpc/${fn}`, { method: 'POST', headers: { apikey: key, 'Content-Type': 'application/json' }, body: JSON.stringify(args) })
  const j = await r.json(); if (!r.ok) throw Object.assign(new Error(j.message), { code: j.message }); return j
}
const ok = (c, m) => { console.log((c ? 'ok   ' : 'FAIL ') + m); if (!c) process.exitCode = 1 }
const err = async (p) => { try { await p; return null } catch (e) { return e.code } }
const cs = 'TT3', phone = '0900000099'
const sites = await rpc('hqn_admin_sites', { p_key: admin })
const code = sites.entry_code
ok(code && code.length === 6, 'entry code set')
ok(await err(rpc('hqn_admin_sites', { p_key: 'wrong' })) === 'FORBIDDEN', 'wrong BTC password refused')
ok(await err(rpc('hqn_start', { p_cs: cs, p_entry: code, p_device: crypto.randomUUID(), p_name: 'Kiem tra', p_phone: phone, p_user_agent: 'live-check' })) === 'NOT_OPEN', 'cannot play before BTC opens')
await rpc('hqn_admin_set', { p_key: admin, p_cs: cs, p_action: 'open' })
ok(await err(rpc('hqn_start', { p_cs: cs, p_entry: 'XXXXXX', p_device: crypto.randomUUID(), p_name: 'Kiem tra', p_phone: phone, p_user_agent: 'live-check' })) === 'BAD_ENTRY', 'wrong QR code refused')
const st = await rpc('hqn_start', { p_cs: cs, p_entry: code, p_device: crypto.randomUUID(), p_name: 'Kiem tra', p_phone: phone, p_user_agent: 'live-check' })
ok(!!st.token, 'game started')
ok(await err(rpc('hqn_start', { p_cs: cs, p_entry: code, p_device: crypto.randomUUID(), p_name: 'Kiem tra', p_phone: phone, p_user_agent: 'live-check' })) === 'ALREADY_PLAYED', 'same phone cannot play twice')
ok(await err(rpc('hqn_finish', { p_token: st.token, p_score: 100, p_logos: 2, p_gifts: 0, p_max_combo: 1 })) === 'BAD_SCORE', 'too-fast finish refused')
console.log('     waiting 41 s (a real game lasts 45 s)…')
await new Promise(r => setTimeout(r, 41000))
const fin = await rpc('hqn_finish', { p_token: st.token, p_score: 100, p_logos: 2, p_gifts: 0, p_max_combo: 1 })
ok(fin.me && fin.me.rank === 1, 'finished, rank 1 on the board')
const res = await rpc('hqn_admin_results', { p_key: admin, p_cs: cs })
ok(res.rows.length === 1 && res.rows[0].phone === phone, 'BTC results show the full phone number')
ok(await rpc('hqn_admin_allow_replay', { p_key: admin, p_cs: cs, p_phone: phone }) >= 1, 'test game removed')
await rpc('hqn_admin_set', { p_key: admin, p_cs: cs, p_action: 'new_round' })
const after = await rpc('hqn_state', { p_cs: cs })
ok(after.status === 'waiting' && after.players === 0, 'TT3 back to waiting with an empty board')
