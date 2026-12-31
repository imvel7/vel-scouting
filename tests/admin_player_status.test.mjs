import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const html = fs.readFileSync(path.join(root, 'admin.html'), 'utf8');
const a = html.indexOf('// PLAYER-STATUS-START'), b = html.indexOf('// PLAYER-STATUS-END');
assert.ok(a > 0 && b > a);
const ctx = {}; vm.createContext(ctx);
vm.runInContext(html.slice(a, b) + '\nthis.f={PLAYER_STATUS_TRANSITIONS,playerStatusLabel,playerStatusActionsFor,playerStatusConfirmText,changePlayerStatus};', ctx);
const { PLAYER_STATUS_TRANSITIONS, playerStatusLabel, playerStatusActionsFor, playerStatusConfirmText, changePlayerStatus } = ctx.f;

// fake supabase client that records the update chain
function fakeClient(result) {
  const calls = [];
  const chain = { update(v) { calls.push(['update', v]); return chain; }, eq(c, v) { calls.push(['eq', c, v]); return chain; },
    select(c) { calls.push(['select', c]); return Promise.resolve(result); } };
  return { calls, from(t) { calls.push(['from', t]); return chain; } };
}
const j = x => JSON.parse(JSON.stringify(x));
const draft = { id: 'p1', full_name: 'ZZ Oyuncu', profile_status: 'draft' };
const pub = { ...draft, profile_status: 'published' };
const arch = { ...draft, profile_status: 'archived' };

test('actions per role and status: admin only', () => {
  assert.deepEqual(j(playerStatusActionsFor('draft', 'admin').map(t => t.action)), ['publish']);
  assert.deepEqual(j(playerStatusActionsFor('published', 'admin').map(t => t.action)), ['archive']);
  assert.deepEqual(j(playerStatusActionsFor('archived', 'admin').map(t => t.action)), ['restore']);
  for (const r of ['editor', '', null, undefined, 'Admin']) for (const s of ['draft', 'published', 'archived']) assert.deepEqual(j(playerStatusActionsFor(s, r)), []);
  assert.deepEqual(j(playerStatusActionsFor('weird', 'admin')), []);
});
test('transitions match the database rules', () => {
  assert.deepEqual(j(PLAYER_STATUS_TRANSITIONS).map(t => t.from + '>' + t.to).sort(), ['archived>draft', 'draft>published', 'published>archived']);
});
test('labels and confirm texts', () => {
  assert.equal(playerStatusLabel('draft'), 'Taslak'); assert.equal(playerStatusLabel('published'), 'Yayında');
  assert.equal(playerStatusLabel('archived'), 'Arşivlendi'); assert.equal(playerStatusLabel(null), '—');
  assert.match(playerStatusConfirmText('publish', 'ZZ'), /YAYINLANACAK/);
  assert.match(playerStatusConfirmText('archive', 'ZZ'), /ARŞİVLENECEK/);
  assert.match(playerStatusConfirmText('restore', 'ZZ'), /taslağa/);
  assert.equal(playerStatusConfirmText('nope', 'ZZ'), '');
});
test('publish sends the guarded update and succeeds only on a verified row', async () => {
  const c = fakeClient({ data: [{ id: 'p1', profile_status: 'published' }], error: null });
  const r = await changePlayerStatus(c, draft, 'publish', 'admin');
  assert.equal(r.ok, true); assert.equal(r.to, 'published');
  assert.deepEqual(j(c.calls), [['from', 'players'], ['update', { profile_status: 'published' }], ['eq', 'id', 'p1'], ['eq', 'profile_status', 'draft'], ['select', 'id,profile_status']]);
});
test('archive and restore target the right statuses', async () => {
  let c = fakeClient({ data: [{ id: 'p1', profile_status: 'archived' }], error: null });
  assert.equal((await changePlayerStatus(c, pub, 'archive', 'admin')).ok, true);
  assert.deepEqual(j(c.calls[1]), ['update', { profile_status: 'archived' }]);
  c = fakeClient({ data: [{ id: 'p1', profile_status: 'draft' }], error: null });
  assert.equal((await changePlayerStatus(c, arch, 'restore', 'admin')).ok, true);
  assert.deepEqual(j(c.calls[1]), ['update', { profile_status: 'draft' }]);
});
test('editors and invalid transitions send no request', async () => {
  let c = fakeClient({ data: [], error: null });
  assert.equal((await changePlayerStatus(c, draft, 'publish', 'editor')).ok, false);
  assert.equal((await changePlayerStatus(c, draft, 'archive', 'admin')).ok, false);
  assert.equal((await changePlayerStatus(c, pub, 'publish', 'admin')).ok, false);
  assert.equal((await changePlayerStatus(c, arch, 'publish', 'admin')).ok, false);
  assert.equal((await changePlayerStatus(c, draft, 'bogus', 'admin')).ok, false);
  assert.equal(c.calls.length, 0);
});
test('database errors are failures, 42501 gives the admin-only message', async () => {
  let r = await changePlayerStatus(fakeClient({ data: null, error: { code: '42501', message: 'x' } }), draft, 'publish', 'admin');
  assert.equal(r.ok, false); assert.match(r.message, /yönetici/);
  r = await changePlayerStatus(fakeClient({ data: null, error: { code: '55000', message: 'bad transition' } }), draft, 'publish', 'admin');
  assert.equal(r.ok, false); assert.match(r.message, /bad transition/);
});
test('zero rows or a wrong returned status is not success', async () => {
  for (const data of [[], null, [{ id: 'p1', profile_status: 'draft' }], [{ id: 'p1', profile_status: 'published' }, { id: 'p2', profile_status: 'published' }]]) {
    const r = await changePlayerStatus(fakeClient({ data, error: null }), draft, 'publish', 'admin');
    assert.equal(r.ok, false);
  }
});
test('panel wiring: role-gated buttons, no status in the form, confirm -> call -> reload -> verify -> success', () => {
  assert.match(html, /playerStatusActionsFor\(p\.profile_status,currentRole\)/);
  const f = html.indexOf('async function changePlayerStatusFromPanel'); const body = html.slice(f, html.indexOf('async function erasePlayer'));
  const order = ['currentRole!==\'admin\'', 'window.confirm', 'changePlayerStatus(supabase', 'await loadPlayers()', 'fresh.profile_status!==result.to', "result.message,'ok'"].map(x => body.indexOf(x));
  assert.ok(order.every(i => i >= 0), 'all steps present'); assert.deepEqual([...order].sort((x, y) => x - y), order);
  // the player form payload must never carry profile_status
  const fp=html.indexOf('const payload={full_name:'); assert.ok(fp>0);
  const payloadDecl=html.slice(fp, html.indexOf(';',fp)+1); assert.doesNotMatch(payloadDecl,/profile_status/);
  assert.match(html, /insert\(\{\.\.\.payload,profile_status:'draft'\}\)/);
});
