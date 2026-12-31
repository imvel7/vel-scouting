// Unit tests for the staff report-detail, conflict and role helpers inside admin.html (no browser, no network).
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const html = fs.readFileSync('admin.html', 'utf8');
const a = html.indexOf('// STAFF-INSIGHT-START'), b = html.indexOf('// STAFF-INSIGHT-END');
assert.ok(a > 0 && b > a, 'markers present');
const ctx = {}; vm.createContext(ctx);
vm.runInContext(html.slice(a, b) + '\nthis.api={buildReportDetail,renderReportDetail,limitationText,isUuid,conflictResolutionError,roleChangeError,runSummary};', ctx);
const api = ctx.api;
const esc = (v) => String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const J = (x) => JSON.parse(JSON.stringify(x));

const v2 = {
  snapshot_schema_version: 2, evidence_grade: 'B', general_rating: 5.57, full_match_count: 3, distinct_evaluators: 2,
  rubric: { version_code: 'CB-1', status: 'pilot', methodology_version: '0.8' },
  reliability_evidence: { status: 'two_evaluators_operational_rehearsal_only' },
  rubric_categories: [{ id: 'c1', category_name: 'Taktik', category_weight_percent: 100, sort_order: 1 }],
  rubric_criteria: [{ id: 'k1', rubric_category_id: 'c1', criterion_code: 'T1', criterion_name: 'Konum <b>', weight_percent: 33, sort_order: 1 }, { id: 'k2', rubric_category_id: 'c1', criterion_code: 'T2', criterion_name: 'Alan', weight_percent: 33, sort_order: 2 }],
  category_metrics: [{ category_id: 'c1', category_name: 'Taktik', area_score: 5.57, coverage_percent: 87.5, eligible: true }],
  criterion_scores: [
    { criterion_id: 'k1', evaluator_user_id: 'aaaaaaaa-1', applicability: 'scored', score: 8, rationale: 'iyi' },
    { criterion_id: 'k1', evaluator_user_id: 'bbbbbbbb-2', applicability: 'scored', score: 6, rationale: 'orta' },
    { criterion_id: 'k2', evaluator_user_id: 'aaaaaaaa-1', applicability: 'not_observed', score: null, rationale: 'açı yok' },
    { criterion_id: 'k2', evaluator_user_id: 'bbbbbbbb-2', applicability: 'not_applicable', score: null, rationale: 'role uygun değil' }
  ],
  rater_comparison: [{ criterion_id: 'k1', score_range: 2, applicability_disagreement: false, rater_count: 2 }, { criterion_id: 'k2', score_range: null, applicability_disagreement: true, rater_count: 2 }],
  limitations: [{ code: 'rubric_not_active', detail: 'pilot' }, { code: 'criteria_not_observed', detail: 1 }, { code: 'weird_code' }],
  supporting_data: { note: 'Kaynak bildirimli', lineups: [{}], events: [{}, {}] }, observation_type_counts: { observed: 5, statistical: 0, analytical_inference: 1 }
};

test('v2 snapshot: N/E and N/A are separate states and never shown as a score', () => {
  const m = J(api.buildReportDetail(v2));
  assert.equal(m.schemaVersion, 2); assert.equal(m.evaluators, 2);
  const crit = m.categories[0].criteria;
  assert.deepEqual(crit[1].rows.map((r) => r.state), ['N/E — Gözlenemedi', 'N/A — Uygulanamaz']);
  assert.deepEqual(crit[1].rows.map((r) => r.score), [null, null]);
  assert.equal(crit[0].disagreement.range, 2); assert.equal(crit[1].disagreement.applicability, true);
  assert.match(m.reliability, /yalnızca operasyonel prova/);
  assert.equal(m.supporting.lineups, 1); assert.equal(m.supporting.events, 2);
});
test('limitation codes become text; unknown codes are shown, not hidden', () => {
  const m = J(api.buildReportDetail(v2));
  assert.match(m.limitations[0], /pilot/); assert.match(m.limitations[1], /^1 kriter/); assert.equal(m.limitations[2], 'weird_code');
});
test('legacy snapshots do not get invented criterion data', () => {
  const m = J(api.buildReportDetail({ evidence_grade: 'C', general_rating: null, category_metrics: [{ category_id: 'c1', category_name: 'Taktik', area_score: 4, coverage_percent: 60, eligible: false }] }));
  assert.equal(m.schemaVersion, 1); assert.equal(m.evaluators, null); assert.deepEqual(m.limitations, []);
  assert.deepEqual(m.categories[0].criteria, []); assert.match(m.legacyNote, /kayıtlı değil/);
  const h = api.renderReportDetail(api.buildReportDetail({}), esc);
  assert.match(h, /puan yok/); assert.doesNotMatch(h, /undefined|NaN/);
});
test('rendering escapes stored text', () => {
  const h = api.renderReportDetail(api.buildReportDetail(v2), esc);
  assert.ok(h.includes('Konum &lt;b&gt;')); assert.doesNotMatch(h, /Konum <b>/);
  assert.match(h, /Kategori puanı 5\.57/); assert.match(h, /uygulanabilirlik uyuşmuyor/);
});
test('conflict decisions need a real reason', () => {
  assert.match(api.conflictResolutionError('kısa', 'resolved'), /en az 10/);
  assert.match(api.conflictResolutionError('uzun bir gerekçe yazıldı', 'merged'), /Geçersiz/);
  assert.equal(api.conflictResolutionError('kaynak A resmî kayıtla uyumlu', 'resolved'), null);
});
test('role changes: admin only, valid uuid, never yourself', () => {
  const me = '123e4567-e89b-12d3-a456-426614174000', other = '123e4567-e89b-12d3-a456-426614174111';
  assert.match(api.roleChangeError('editor', me, other, 'admin'), /yalnızca yönetici/);
  assert.match(api.roleChangeError('admin', me, 'abc', 'admin'), /UUID/);
  assert.match(api.roleChangeError('admin', me, other, 'owner'), /admin veya editor/);
  assert.match(api.roleChangeError('admin', me, me.toUpperCase(), 'editor'), /Kendi rolünü/);
  assert.match(api.roleChangeError('admin', me, me, null), /Kendi rolünü/);
  assert.equal(api.roleChangeError('admin', me, other, 'editor'), null);
  assert.equal(api.roleChangeError('admin', me, other, null), null);
});
test('admin.html wiring: new panels exist, writes check affected rows, no secret keys', () => {
  for (const id of ['conflicts-panel', 'roles-panel', 'report-detail', 'jump-menu', 'conflict-detail']) assert.ok(html.includes(`id="${id}"`), id);
  assert.match(html, /\.from\('data_conflicts'\)\.update\(/); assert.match(html, /\.eq\('status','open'\)\.select\('id,status'\)/);
  assert.match(html, /\.from\('user_roles'\)\.update\(\{role:newRole\}\)\.eq\('user_id',targetId\)\.select/);
  assert.doesNotMatch(html, /service_role|sb_secret_/);
});
