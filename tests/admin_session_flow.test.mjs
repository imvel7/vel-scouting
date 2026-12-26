import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const html = fs.readFileSync('admin.html', 'utf8');
const a = html.indexOf('// SESSION-FLOW-START'), b = html.indexOf('// SESSION-FLOW-END');
assert.ok(a > 0 && b > a);
const ctx = {}; vm.createContext(ctx);
vm.runInContext(html.slice(a, b) + '\nthis.f={PILOT_DATA_NOTICE,rubricStatusText,isUnvalidatedRubric,normalizePositionCode,rubricFitsPosition,rubricOptionsForPosition,INFORMATION_TYPES,informationTypeLabel,informationTypeError,sessionSummary};', ctx);
const f = ctx.f; const j = x => JSON.parse(JSON.stringify(x));
const cb = { id: 'r1', position_group: 'centre_back', status: 'pilot', version_code: 'CB-METH-0.8-ANCHORS-1.0' };
const other = { id: 'r2', position_group: 'some_new_group', status: 'active', version_code: 'X-1' };

test('rubric fits only the matching position: centre-back rubric is never offered for other positions', () => {
  for (const pos of ['CB', 'cb', 'Stoper', ' stoper ', 'centre-back']) assert.equal(f.rubricFitsPosition(cb, pos), true, pos);
  for (const pos of ['GK', 'RB', 'ST', 'Kaleci', '', null, undefined]) assert.equal(f.rubricFitsPosition(cb, pos), false, String(pos));
});
test('rubrics of unknown groups stay selectable (they cannot be judged), and are never invented as a match for CB', () => {
  assert.equal(f.rubricFitsPosition(other, 'GK'), true);
  const o = j(f.rubricOptionsForPosition([cb, other], 'GK'));
  assert.deepEqual(o.options.map(r => r.id), ['r2']); assert.match(o.hint, /Yalnızca oyuncunun mevkisine \(GK\) uygun/);
});
test('option hints: missing position, no rubric available, filtered', () => {
  assert.match(f.rubricOptionsForPosition([cb], '').hint, /mevkisi kayıtlı değil/);
  const none = j(f.rubricOptionsForPosition([cb], 'GK')); assert.equal(none.options.length, 0); assert.match(none.hint, /oturum oluşturulamaz/);
  const ok = j(f.rubricOptionsForPosition([cb], 'CB')); assert.equal(ok.options.length, 1); assert.equal(ok.hint, '');
});
test('pilot and draft rubrics are flagged as unvalidated; active and retired are not; labels never invent a status', () => {
  assert.equal(f.isUnvalidatedRubric({ status: 'pilot' }), true); assert.equal(f.isUnvalidatedRubric({ status: 'draft' }), true);
  assert.equal(f.isUnvalidatedRubric({ status: 'active' }), false); assert.equal(f.isUnvalidatedRubric({ status: 'retired' }), false);
  assert.equal(f.isUnvalidatedRubric(null), false);
  assert.equal(f.rubricStatusText({ status: 'pilot' }), 'Pilot'); assert.equal(f.rubricStatusText({}), 'Durum bilinmiyor'); assert.equal(f.rubricStatusText(null), 'Durum bilinmiyor');
  assert.match(f.PILOT_DATA_NOTICE, /pilot verisi/); assert.match(f.PILOT_DATA_NOTICE, /doğrulanmış performans ölçütü/);
});
test('information types: the three kinds are separate and rules match the database', () => {
  assert.deepEqual(Object.keys(j(f.INFORMATION_TYPES)), ['observed', 'statistical', 'analytical_inference']);
  assert.equal(f.informationTypeError('observed', 'high', ''), null);
  assert.match(f.informationTypeError('statistical', 'high', 'x'), /Yüksek/);
  assert.match(f.informationTypeError('analytical_inference', 'high', ''), /Yüksek/);
  assert.equal(f.informationTypeError('analytical_inference', 'medium', ''), null);
  assert.match(f.informationTypeError('statistical', 'medium', '  '), /kaynağı/);
  assert.equal(f.informationTypeError('statistical', 'low', 'Opta'), null);
  assert.match(f.informationTypeError('guess', 'low', 'x'), /seçilmelidir/); assert.match(f.informationTypeError(undefined, 'low', 'x'), /seçilmelidir/);
  assert.equal(f.informationTypeLabel('observed'), 'Doğrudan gözlem'); assert.equal(f.informationTypeLabel('zzz'), 'Tür bilinmiyor');
});
test('session summary counts N/E and N/A separately and each information type separately', () => {
  const s = j(f.sessionSummary(5, [{ applicability: 'scored' }, { applicability: 'scored' }, { applicability: 'not_observed' }, { applicability: 'not_applicable' }, { applicability: 'weird' }],
    [{ information_type: 'observed' }, { information_type: 'observed' }, { information_type: 'statistical' }, { information_type: 'analytical_inference' }, { information_type: null }]));
  assert.deepEqual(s, { criteria: 5, scored: 2, not_observed: 1, not_applicable: 1, unsaved: 1, observed: 2, statistical: 1, analytical_inference: 1 });
  assert.equal(j(f.sessionSummary(0, null, null)).unsaved, 0);
});
test('wiring: rubric filter, position check on create, detail view, pilot notice, observation type in payload', () => {
  assert.match(html, /rubricFitsPosition\(rubric,sessionPlayer\?\.main_position\)/);
  assert.match(html, /\$\('session-player-match'\)\.addEventListener\('change',refreshSessionRubricOptions\)/);
  assert.match(html, /data-session-detail/); assert.match(html, /async function showSessionDetail/);
  const r = html.indexOf('function renderCriterionScoring'); assert.match(html.slice(r, r + 160), /updatePilotDataNotice\(session\)/); assert.match(html, /id="pilot-data-notice"/);
  assert.match(html, /information_type:\$\('observation-information-type'\)\.value/);
  assert.match(html, /informationTypeError\(\$\('observation-information-type'\)\.value/);
  assert.match(html, /information_type,created_at'\)\.not\('session_id'/);
});
test('existing guards are kept: no new writes to session status or scores in the new code, locked/completed still blocked for observations', () => {
  assert.match(html, /Tamamlanmış veya kilitli oturuma yeni gözlem eklenemez/);
  const detail = html.slice(html.indexOf('async function showSessionDetail'), html.indexOf('async function loadSessions'));
  assert.doesNotMatch(detail, /\.(insert|update|delete|upsert)\(/);
});
