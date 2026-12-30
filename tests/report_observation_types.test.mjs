import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const admin = fs.readFileSync('admin.html', 'utf8');
const site = fs.readFileSync('index.html', 'utf8');
const slice = (src, a, b) => { const i = src.indexOf(a), j = src.indexOf(b); assert.ok(i > 0 && j > i, a); return src.slice(i, j); };
const j = x => JSON.parse(JSON.stringify(x));

// ---- admin: report history ----
const hctx = {}; vm.createContext(hctx);
vm.runInContext(slice(admin, '// REPORT-HISTORY-START', '// REPORT-HISTORY-END') + '\nthis.f={observationTypesFromSnapshot,formatObservationTypes,buildReportHistory,renderReportHistory};', hctx);
const H = hctx.f;
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const legacySnap = { methodology_version: '0.8', evidence_grade: 'B', general_rating: 6, session_ids: ['s1'], full_match_count: 3, observations: [{ observation: 'old, no type' }] };
const newSnap = { ...legacySnap, observation_type_counts: { observed: 2, statistical: 1, analytical_inference: 1 }, observations: [{ information_type: 'observed' }] };

test('history keeps the counts of every version; older versions stay "not recorded", never guessed', () => {
  const model = H.buildReportHistory({ id: 'r1', report_status: 'draft', methodology_version: '0.8' },
    [{ version_number: 1, created_at: '2026-01-01', report_snapshot: legacySnap }, { version_number: 2, created_at: '2026-02-01', report_snapshot: newSnap }], [], x => x);
  const v = j(model.versions);
  assert.equal(v[0].observationTypes, null);
  assert.deepEqual(v[1].observationTypes, { observed: 2, statistical: 1, analytical_inference: 1 });
  const html = H.renderReportHistory(model, esc);
  assert.match(html, /Kayıt türleri/);
  assert.match(html, /Kayıtlı değil \(bu sürüm bilgi türü kaydından önce oluşturulmuş\)/);
  assert.match(html, /Doğrudan gözlem 2 · İstatistik verisi 1 · Analitik çıkarım 1/);
});
test('malformed or partial counts are treated as not recorded', () => {
  for (const c of [null, undefined, 'x', {}, { observed: 1 }, { observed: 1, statistical: -1, analytical_inference: 0 }, { observed: '2', statistical: 1, analytical_inference: 0 }, { observed: 1.5, statistical: 0, analytical_inference: 0 }])
    assert.equal(H.observationTypesFromSnapshot({ observation_type_counts: c }), null);
  assert.equal(H.observationTypesFromSnapshot(null), null);
  assert.deepEqual(j(H.observationTypesFromSnapshot({ observation_type_counts: { observed: 0, statistical: 0, analytical_inference: 0 } })), { observed: 0, statistical: 0, analytical_inference: 0 });
});
test('history table header and empty row use the new column count', () => {
  const html = H.renderReportHistory(H.buildReportHistory({ id: 'r', report_status: 'draft' }, [], [], x => x), esc);
  assert.match(html, /<td colspan="8"/);
});

// ---- public page ----
const pctx = {}; vm.createContext(pctx);
vm.runInContext(slice(site, '// PUBLIC-BASIS-START', '// PUBLIC-BASIS-END') + '\nthis.f={observationTypeRows,MISSING_TEXT};', pctx);
const P = pctx.f;
test('public rows: three separate labels, counts shown only when all three are recorded', () => {
  const rows = j(P.observationTypeRows({ observed_count: 2, statistical_count: 1, analytical_count: 0 }));
  assert.deepEqual(rows.map(r => [r.label, r.count]), [['Doğrudan gözlem', 2], ['İstatistik verisi', 1], ['Analitik çıkarım', 0]]);
  for (const b of [undefined, null, {}, { observed_count: 2 }, { observed_count: 2, statistical_count: null, analytical_count: 1 }, { observed_count: -1, statistical_count: 0, analytical_count: 0 }, { observed_count: '2', statistical_count: 0, analytical_count: 0 }])
    assert.deepEqual(j(P.observationTypeRows(b)).map(r => r.count), [null, null, null]);
});
test('public wording: inference is never presented as observation or certainty; statistics do not replace observation', () => {
  const rows = j(P.observationTypeRows({}));
  const t = Object.fromEntries(rows.map(r => [r.label, r.text]));
  assert.match(t['Analitik çıkarım'], /doğrudan gözlem veya kesin bilgi değildir/);
  assert.match(t['İstatistik verisi'], /doğrudan gözlemin yerine geçmez/);
  assert.match(t['Doğrudan gözlem'], /temel kanıt/);
});
test('public page wiring: types block on the report card, missing-data text, no raw observation fields requested', () => {
  assert.match(site, /id="observation-types"/);
  assert.ok(site.includes('${dl(reportBasisRows(report, basis))}${typeRowsHtml}<p class="basis-note">'), 'type rows are rendered inside the basis block');
  assert.match(site, /kayıt türleri ayrı tutulmamıştır/);
  assert.doesNotMatch(site, /\.from\('(observations|report_versions)'\)/);
  assert.doesNotMatch(site, /situation|private_notes/);
});
