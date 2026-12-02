import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const html = fs.readFileSync(path.join(root, 'admin.html'), 'utf8');
const a = html.indexOf('// BULK-RATIONALE-START'), b = html.indexOf('// BULK-RATIONALE-END');
assert.ok(a > 0 && b > a);
const ctx = {}; vm.createContext(ctx);
vm.runInContext(html.slice(a, b) + '\nthis.f=bulkRationaleUpdates;', ctx);
const f = ctx.f;
const plain = (x) => JSON.parse(JSON.stringify(x));

test('fills only unscored rows with blank rationale', () => {
  const r = plain(f([
    { id: 'a', value: 'not_observed', rationale: '' },
    { id: 'b', value: 'not_applicable', rationale: '   ' },
    { id: 'c', value: 'not_observed', rationale: 'already written' },
    { id: 'd', value: '7', rationale: '' },
    { id: 'e', value: '9', rationale: '' },
  ], '  ortak gerekçe  '));
  assert.equal(r.error, null);
  assert.deepEqual(r.updates, [{ id: 'a', rationale: 'ortak gerekçe' }, { id: 'b', rationale: 'ortak gerekçe' }]);
});
test('empty reason is rejected and changes nothing', () => {
  for (const reason of ['', '   ', null, undefined]) {
    const r = plain(f([{ id: 'a', value: 'not_observed', rationale: '' }], reason));
    assert.ok(r.error); assert.deepEqual(r.updates, []);
  }
});
test('scored rows are never touched', () => {
  const r = plain(f([{ id: 'x', value: '10', rationale: '' }], 'x'));
  assert.deepEqual(r.updates, []);
});
test('missing rows list is safe', () => {
  assert.deepEqual(plain(f(undefined, 'x')).updates, []);
});
