import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const html = fs.readFileSync(path.join(root, 'admin.html'), 'utf8');
const a = html.indexOf('// ERASE-PLAYER-START'), b = html.indexOf('// ERASE-PLAYER-END');
assert.ok(a > 0 && b > a);
const ctx = {}; vm.createContext(ctx);
vm.runInContext(html.slice(a, b) + '\nthis.f={canErasePlayer,erasureConfirmationOk,erasureResultText};', ctx);
const { canErasePlayer, erasureConfirmationOk, erasureResultText } = ctx.f;

test('only admins may see the erase action', () => {
  assert.equal(canErasePlayer('admin'), true);
  for (const r of ['editor', '', null, undefined, 'Admin']) assert.equal(canErasePlayer(r), false);
});
test('confirmation must match the exact name', () => {
  assert.equal(erasureConfirmationOk('ZZ Oyuncu', 'ZZ Oyuncu'), true);
  for (const t of ['zz oyuncu', 'ZZ Oyuncu ', '', null, undefined]) assert.equal(erasureConfirmationOk('ZZ Oyuncu', t), false);
  assert.equal(erasureConfirmationOk('', ''), false);
  assert.equal(erasureConfirmationOk(undefined, undefined), false);
});
test('result text reports counts and tolerates missing fields', () => {
  assert.match(erasureResultText({ reports_deleted: 2, sessions_deleted: 3, observations_deleted: 4, player_matches_deleted: 5 }), /2 rapor, 3 oturum, 4 gözlem, 5 maç/);
  assert.match(erasureResultText(null), /0 rapor/);
});
