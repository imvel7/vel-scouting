// Real-stack integration test. Needs: PostgreSQL + PostgREST on POSTGREST_URL (see the workflow), JWT_SECRET, network access to esm.sh.
// Everything the browser asks of "Supabase" is forwarded to the local PostgREST, so row-level security and column privileges are real.
// Supabase Auth is not part of this stack: sessions are test JWTs signed with JWT_SECRET. The Supabase project itself is never contacted.
import { chromium } from 'playwright';
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const REST = process.env.POSTGREST_URL, SECRET = process.env.JWT_SECRET;
if (!REST || !SECRET) { console.error('POSTGREST_URL and JWT_SECRET are required'); process.exit(2); }
const PROJECT = 'https://xlvteloclijsudxbwszd.supabase.co';
const ID = { admin: '11111111-1111-4111-8111-111111111111', editor: '22222222-2222-4222-8222-222222222222', plain: '33333333-3333-4333-8333-333333333333', editor2: '44444444-4444-4444-8444-444444444444' };
const b64 = (o) => Buffer.from(typeof o === 'string' ? o : JSON.stringify(o)).toString('base64url');
function mint(sub) {
  const now = Math.floor(Date.now() / 1000), head = b64({ alg: 'HS256', typ: 'JWT' }), body = b64({ sub, role: 'authenticated', aud: 'authenticated', iat: now, exp: now + 3600 });
  return `${head}.${body}.${crypto.createHmac('sha256', SECRET).update(`${head}.${body}`).digest('base64url')}`;
}
const results = []; let failed = 0;
function check(name, ok, detail = '') { results.push({ name, ok: !!ok }); if (!ok) failed++; console.log(`${ok ? 'PASS' : 'FAIL'} ${name}${ok ? '' : ' :: ' + JSON.stringify(String(detail).slice(0, 1800))}`); }

async function api(method, p, { token, body, prefer } = {}) {
  const headers = { 'content-type': 'application/json' };
  if (token) headers.authorization = 'Bearer ' + token;
  if (prefer) headers.prefer = prefer;
  const r = await fetch(REST + p, { method, headers, body: body ? JSON.stringify(body) : undefined });
  let json = null; try { json = await r.json(); } catch { /* empty body */ }
  return { status: r.status, json };
}
const denied = (r) => [401, 403].includes(r.status) && (r.json?.code === '42501' || /permission denied|row-level security/i.test(r.json?.message || ''));

// ------------------------------------------------------------------ A. HTTP level: real PostgREST, real RLS, real grants
{
  const anon = await api('GET', '/players?select=full_name&order=full_name');
  check('anon: only published players are listed', anon.status === 200 && JSON.stringify(anon.json.map((x) => x.full_name)) === JSON.stringify(['Entegrasyon Oyuncu', 'Entegrasyon Raporsuz']), JSON.stringify(anon));
  const dob = await api('GET', '/players?select=date_of_birth');
  check('anon: date_of_birth is refused by the API', denied(dob), JSON.stringify(dob));
  const star = await api('GET', '/players?select=*');
  check('anon: select=* on players is refused (not silently trimmed)', denied(star), JSON.stringify(star));
  const reps = await api('GET', '/scout_reports?select=report_status');
  check('anon: only the published report is visible', reps.status === 200 && reps.json.length === 1 && reps.json[0].report_status === 'published', JSON.stringify(reps));
  for (const t of ['report_versions', 'scouting_sessions', 'criterion_scores', 'observations', 'user_roles', 'data_conflicts', 'ingestion_runs']) {
    const r = await api('GET', `/${t}?select=*&limit=1`);
    check(`anon: ${t} is refused`, denied(r), JSON.stringify(r));
  }
  const basis = await api('POST', '/rpc/public_report_basis', { body: {} });
  check('anon: public_report_basis returns the published report only', basis.status === 200 && basis.json.length === 1, JSON.stringify(basis));
  const w = await api('POST', '/players', { body: { full_name: 'Entegrasyon Hack' }, prefer: 'return=representation' });
  check('anon: cannot create players', denied(w), JSON.stringify(w));

  const plain = mint(ID.plain);
  const p1 = await api('GET', '/players?select=full_name,date_of_birth', { token: plain });
  check('signed-in user without a role: sees no player rows and no birth dates', p1.status === 200 && p1.json.length === 0, JSON.stringify(p1));
  const p2 = await api('GET', '/scout_reports?select=id', { token: plain });
  check('signed-in user without a role: sees no reports', p2.status === 200 && p2.json.length === 0, JSON.stringify(p2));
  const p3 = await api('POST', '/user_roles', { token: plain, body: { user_id: ID.plain, role: 'admin' } });
  check('signed-in user without a role: cannot grant themselves admin', denied(p3), JSON.stringify(p3));
  const p4 = await api('POST', '/rpc/session_rater_comparison', { token: plain, body: { p_player_match_id: crypto.randomUUID() } });
  check('signed-in user without a role: no evaluator comparison', p4.status >= 400, JSON.stringify(p4));

  const ed = mint(ID.editor);
  const e1 = await api('GET', '/players?select=full_name,date_of_birth', { token: ed });
  check('editor: reads all player records including drafts', e1.status === 200 && e1.json.length === 3, JSON.stringify(e1));
  const e2 = await api('PATCH', `/user_roles?user_id=eq.${ID.editor}`, { token: ed, body: { role: 'admin' }, prefer: 'return=representation' });
  check('editor: cannot promote themselves', (e2.status === 200 && e2.json.length === 0) || denied(e2), JSON.stringify(e2));
  const e3 = await api('POST', '/user_roles', { token: ed, body: { user_id: ID.plain, role: 'editor' } });
  check('editor: cannot grant roles', denied(e3), JSON.stringify(e3));
  const e4 = await api('POST', '/rpc/erase_player', { token: ed, body: { p_player_id: crypto.randomUUID(), p_confirm_name: 'x' } });
  check('editor: cannot erase players', e4.status >= 400, JSON.stringify(e4));
  const e5 = await api('PATCH', '/scout_reports?report_status=eq.review', { token: ed, body: { report_status: 'published' }, prefer: 'return=representation' });
  check('editor: cannot publish a report', e5.status >= 400 || (Array.isArray(e5.json) && e5.json.length === 0), JSON.stringify(e5));
  const e6 = await api('GET', '/user_roles?select=user_id,role', { token: ed });
  check('editor: sees only their own role row', e6.status === 200 && e6.json.length === 1 && e6.json[0].user_id === ID.editor, JSON.stringify(e6));

  const ad = mint(ID.admin);
  const a1 = await api('GET', '/user_roles?select=user_id,role', { token: ad });
  check('admin: sees all role rows', a1.status === 200 && a1.json.length >= 4, JSON.stringify(a1));
  const rv = await api('GET', '/report_versions?select=version_number,report_snapshot', { token: ad });
  check('admin: stored report snapshot is schema v2 with per-evaluator scores', rv.status === 200 && rv.json.some((x) => x.report_snapshot?.snapshot_schema_version === 2 && x.report_snapshot.criterion_scores?.length === 9), JSON.stringify(rv).slice(0, 300));
  const rr = await api('GET', '/scout_reports?select=general_rating,evidence_grade,report_status&report_status=eq.published', { token: ad });
  check('admin: published report has a computed rating and grade B', rr.status === 200 && rr.json.length === 1 && rr.json[0].evidence_grade === 'B' && rr.json[0].general_rating !== null, JSON.stringify(rr));
}

// ------------------------------------------------------------------ B. Browser: real esm.sh supabase-js -> local PostgREST
const static_ = http.createServer((q, r) => {
  const f = decodeURIComponent(q.url.split('?')[0]); const p = path.join(root, f === '/' ? 'index.html' : f);
  if (!p.startsWith(root) || !fs.existsSync(p) || fs.statSync(p).isDirectory()) { r.writeHead(404); return r.end(); }
  r.writeHead(200, { 'content-type': 'text/html; charset=utf-8' }); r.end(fs.readFileSync(p));
}).listen(8770);
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': 'authorization,apikey,content-type,x-client-info,prefer,accept,accept-profile,content-profile,range,x-supabase-api-version', 'access-control-allow-methods': 'GET,POST,PATCH,DELETE,OPTIONS', 'access-control-expose-headers': 'content-range' };
const browser = await chromium.launch();

async function newPage(viewport, { token, sub } = {}) {
  const ctx = await browser.newContext({ viewport });
  const page = await ctx.newPage();
  const log = { requests: [], bad: [], errors: [], auths: [] };
  page.on('pageerror', (e) => log.errors.push(e.message));
  await page.route(PROJECT + '/**', async (route) => {
    const req = route.request(), u = new URL(req.url());
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    if (u.pathname.startsWith('/auth/')) return route.fulfill({ status: 404, headers: CORS, contentType: 'application/json', body: '{"error":"auth not part of this stack"}' });
    const target = REST + u.pathname.replace(/^\/rest\/v1/, '') + u.search;
    const h = { ...req.headers() }; delete h.host; delete h['content-length'];
    const bearer = (h.authorization || '').replace(/^Bearer /, '');
    if (bearer.split('.').length !== 3 || bearer.startsWith('sb_')) delete h.authorization;
    log.requests.push(u.pathname + u.search); log.auths.push(bearer);
    const r = await fetch(target, { method: req.method(), headers: h, body: ['GET', 'HEAD'].includes(req.method()) ? undefined : req.postData() });
    const text = await r.text();
    if (r.status >= 400) log.bad.push(`${r.status} ${req.method()} ${u.pathname}${u.search.slice(0, 80)} ${text.slice(0, 120)}`);
    return route.fulfill({ status: r.status, headers: { ...CORS, 'content-type': r.headers.get('content-type') || 'application/json', 'content-range': r.headers.get('content-range') || '' }, body: text });
  });
  if (token) {
    const now = Math.floor(Date.now() / 1000);
    await ctx.addInitScript(([key, session]) => { try { localStorage.setItem(key, session); } catch {} },
      ['sb-xlvteloclijsudxbwszd-auth-token', JSON.stringify({ access_token: token, token_type: 'bearer', expires_in: 3600, expires_at: now + 3600, refresh_token: 'not-used', user: { id: sub, aud: 'authenticated', role: 'authenticated', email: 'test@example.invalid' } })]);
  }
  return { ctx, page, log };
}
async function section(name, fn) { try { await fn(); } catch (e) { check(`${name}: finished without an exception`, false, e.stack || e.message); } }
const noOverflow = (page) => page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth + 1);

// --- public site, anonymous visitor, desktop and mobile
for (const [label, vp] of [['desktop', { width: 1280, height: 900 }], ['mobile 390px', { width: 390, height: 800 }]]) await section('public ' + label, async () => {
  const { ctx, page, log } = await newPage(vp);
  await page.goto('http://localhost:8770/index.html');
  await page.waitForSelector('.player-card', { timeout: 30000 }).catch(() => {});
  const names = await page.locator('.player-card h3').allTextContents();
  check(`public (${label}): real supabase-js from esm.sh loaded and lists exactly the published players`, JSON.stringify(names.sort()) === JSON.stringify(['Entegrasyon Oyuncu', 'Entegrasyon Raporsuz']), JSON.stringify({ names, errors: log.errors, bad: log.bad }));
  check(`public (${label}): no request asked for date_of_birth`, !log.requests.some((u) => /date_of_birth|birth/.test(u)), log.requests.join('\n'));
  check(`public (${label}): no horizontal overflow`, await noOverflow(page));
  await page.evaluate(() => { document.getElementById('filters').open = true; });
  await page.fill('#search', 'raporsuz'); check(`public (${label}): search narrows results`, (await page.locator('.player-card').count()) === 1);
  await page.click('#filter-reset');
  await page.selectOption('#f-assess', 'with_report'); check(`public (${label}): "has report" filter`, (await page.locator('.player-card').count()) === 1);
  await page.click('#filter-reset');
  const href = await page.locator('.player-card', { hasText: 'Entegrasyon Oyuncu' }).locator('a').getAttribute('href');
  await page.goto('http://localhost:8770/index.html' + href); await page.waitForSelector('#profile-title', { timeout: 15000 }).catch(() => {});
  const txt = (await page.locator('#player-view').innerText()).toLocaleLowerCase('tr');
  for (const [what, re] of [['role', /cover defender/i], ['verdict text', /entegrasyon genel değerlendirme/i], ['strengths', /entegrasyon güçlü yön/i], ['evidence grade', /kanıt b/i], ['pilot rubric notice', /pilot aşamasındaki metodoloji/i], ['N/E explanation', /n\/e — gözlenemedi/i], ['limitations block', /değerlendirmenin sınırları/i]]) check(`public (${label}): profile shows ${what}`, re.test(txt), txt.slice(-900));
  check(`public (${label}): profile never shows birth date or draft data`, !/2010|doğum|taslak/.test(txt), txt.slice(0, 400));
  check(`public (${label}): profile has no horizontal overflow`, await noOverflow(page));
  check(`public (${label}): no page errors`, log.errors.length === 0, log.errors.join('|'));
  await ctx.close();
});
// --- public site opened in a browser that holds a staff session: it must still act as the anonymous role
await section('public with staff session', async () => {
  const adminToken = mint(ID.admin);
  const { ctx, page, log } = await newPage({ width: 1280, height: 900 }, { token: adminToken, sub: ID.admin });
  await page.goto('http://localhost:8770/index.html'); await page.waitForSelector('.player-card', { timeout: 30000 }).catch(() => {});
  check('public page ignores a stored staff session (anonymous role only)', !log.auths.includes(adminToken) && (await page.locator('.player-card').count()) === 2, JSON.stringify({ n: await page.locator('.player-card').count() }));
  await ctx.close();
});
// --- staff panel as admin
await section('admin panel', async () => {
  const { ctx, page, log } = await newPage({ width: 1280, height: 900 }, { token: mint(ID.admin), sub: ID.admin });
  await page.goto('http://localhost:8770/admin.html');
  await page.waitForFunction(() => !document.getElementById('dashboard').classList.contains('hidden'), null, { timeout: 30000 }).catch(() => {});
  await page.waitForTimeout(2500);
  check('admin panel: session from storage opens the dashboard', await page.locator('#dashboard').evaluate((e) => !e.classList.contains('hidden')), (await page.locator('#login-panel').innerText().catch(() => '')).slice(0, 200));
  check('admin panel: role panel visible to admin', await page.locator('#roles-panel').evaluate((e) => !e.classList.contains('hidden')));
  check('admin panel: reports list shows the seeded report', (await page.locator('#reports-body').innerText()).includes('Entegrasyon Oyuncu'));
  await page.click('button[data-report-action="detail"]'); await page.waitForTimeout(1500);
  for (const sm of await page.locator('#report-detail details summary').all()) await sm.click();
  const det = (await page.locator('#report-detail').innerText()).toLocaleLowerCase('tr');
  check('admin panel: report detail shows N/E, per-evaluator rows and the pilot rubric', /N\/E — Gözlenemedi/i.test(det) && /pilot/i.test(det) && /kamera açısı bu aksiyonu göstermiyor/i.test(det), det.slice(0, 500));
  check('admin panel: conflict and ingestion screens show seeded rows', (await page.locator('#conflicts-body tr').count()) >= 1 && (await page.locator('#runs-body').innerText()).includes('Entegrasyon Kaynak'));
  await page.click('button[data-conflict]'); await page.waitForTimeout(1200);
  check('admin panel: conflict shows both source values', /185/.test(await page.locator('#conflict-detail').innerText()) && /188/.test(await page.locator('#conflict-detail').innerText()));
  await page.fill('#conflict-note', 'Entegrasyon testi: kaynak değerleri karşılaştırıldı'); await page.click('button[data-conflict-decide="resolved"]'); await page.waitForTimeout(1500);
  const cf = await api('GET', '/data_conflicts?select=status,resolved_by', { token: mint(ID.admin) });
  check('admin panel: resolving a conflict is stored by the database with the real user id', cf.json?.[0]?.status === 'resolved' && cf.json[0].resolved_by === ID.admin, JSON.stringify(cf));
  await page.selectOption(`select[data-role-select="${ID.editor2}"]`, 'admin'); await page.click(`button[data-role-save="${ID.editor2}"]`); await page.waitForTimeout(1500);
  const rl = await api('GET', `/user_roles?select=role&user_id=eq.${ID.editor2}`, { token: mint(ID.admin) });
  check('admin panel: role change is stored by the database', rl.json?.[0]?.role === 'admin', JSON.stringify(rl));
  check('admin panel: no failed API calls and no page errors during the admin flow', log.bad.length === 0 && log.errors.length === 0, JSON.stringify({ bad: log.bad, errors: log.errors }));
  check('admin panel: no horizontal overflow (desktop)', await noOverflow(page));
  await ctx.close();
});
// --- staff panel as editor (mobile): role panel hidden; as a user with no role: no access
await section('editor panel', async () => {
  const { ctx, page, log } = await newPage({ width: 390, height: 800 }, { token: mint(ID.editor), sub: ID.editor });
  await page.goto('http://localhost:8770/admin.html');
  await page.waitForFunction(() => !document.getElementById('dashboard').classList.contains('hidden'), null, { timeout: 30000 }).catch(() => {});
  await page.waitForTimeout(2000);
  check('editor panel (mobile): dashboard opens, role management hidden', (await page.locator('#dashboard').evaluate((e) => !e.classList.contains('hidden'))) && (await page.locator('#roles-panel').evaluate((e) => e.classList.contains('hidden'))));
  check('editor panel (mobile): no horizontal overflow', await noOverflow(page));
  await ctx.close();
});
await section('no-role user', async () => {
  const { ctx, page } = await newPage({ width: 390, height: 800 }, { token: mint(ID.plain), sub: ID.plain });
  await page.goto('http://localhost:8770/admin.html'); await page.waitForTimeout(3500);
  check('user without a role: dashboard stays closed', await page.locator('#dashboard').evaluate((e) => e.classList.contains('hidden')));
  await ctx.close();
});

await browser.close(); static_.close();
console.log(`\n${results.length - failed}/${results.length} checks passed`);
process.exit(failed ? 1 : 0);
