import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const html = fs.readFileSync('index.html', 'utf8');
const a = html.indexOf('// PUBLIC-BASIS-START'), b = html.indexOf('// PUBLIC-BASIS-END');
assert.ok(a > 0 && b > a);
const ctx = {}; vm.createContext(ctx);
vm.runInContext(html.slice(a, b) + '\nthis.f={MISSING_TEXT,EVIDENCE_LEVELS,LIMITATIONS,reportBasisRows,RUBRIC_STATUSES,rubricStatusInfo,observationTypeRows,formatVersion,methodologySummary,heroMethodology,centreBackVersionText};', ctx);
const j = x => JSON.parse(JSON.stringify(x));
const { MISSING_TEXT, LIMITATIONS, reportBasisRows } = ctx.f;
const rows = (r, b) => Object.fromEntries(j(reportBasisRows(r, b)));

test('full data: version, position methodology, match count and evidence level', () => {
  const r = rows({ methodology_version: '0.8', evidence_grade: 'B' }, { position_group: 'centre_back', rubric_version_code: 'CB-METH-0.8-ANCHORS-1.0', matches_reviewed: 3 });
  assert.equal(r['Rapor metodoloji sürümü'], 'v0.8');
  assert.equal(r['Pozisyon metodolojisi'], 'Stoper (CB-METH-0.8-ANCHORS-1.0)');
  assert.equal(r['İncelenen maç sayısı'], '3');
  assert.match(r['Kanıt düzeyi'], /^B — 3–5 tam maç/);
});
test('missing data is never invented: values are null so the page shows the missing-data text', () => {
  const r = rows({}, undefined);
  for (const v of Object.values(r)) assert.equal(v, null);
  for (const bad of [0, -1, 2.5, '3', null, undefined]) assert.equal(rows({}, { matches_reviewed: bad })['İncelenen maç sayısı'], null);
  assert.equal(rows({ evidence_grade: 'Z' }, {})['Kanıt düzeyi'], null);
  assert.equal(MISSING_TEXT, 'Veri mevcut değil');
});
test('evidence levels follow the documented sample definitions, and only A/B/C exist', () => {
  assert.deepEqual(Object.keys(j(ctx.f.EVIDENCE_LEVELS)), ['A', 'B', 'C']);
  assert.match(rows({ evidence_grade: 'A' }, {})['Kanıt düzeyi'], /En az 6 tam maç/);
  assert.match(rows({ evidence_grade: 'C' }, {})['Kanıt düzeyi'], /kesin genel hüküm verilmez/);
});
test('limitations state the four required distinctions', () => {
  const t = j(LIMITATIONS).join(' ');
  assert.match(t, /Gözlem verisi ile istatistiksel veri aynı şey değildir/);
  assert.match(t, /Analitik çıkarım.*kesin bilgi olarak sunulmaz/);
  assert.match(t, /doğrulandığı anlamına gelmez/);
  assert.match(t, /Üç bağımsız değerlendiricili pilot henüz gerçekleştirilmedi.*tamamlanmadı/);
});
test('page wiring: basis shown in the report modal, static section present, reads stay published-only and allow-listed', () => {
  assert.match(html, /Değerlendirmenin dayanağı/);
  assert.match(html, /Değerlendirmenin sınırları/);
  assert.match(html, /id="evidence-limits"/);
  assert.match(html, /supabase\.rpc\('public_report_basis'\)/);
  const rpcs = [...html.matchAll(/\.rpc\(\s*['"]([a-z_]+)['"]/g)].map(m => m[1]);
  assert.deepEqual([...new Set(rpcs)], ['public_report_basis']);
  assert.match(html, /select\('id, player_id, report_date, methodology_version, evidence_grade,/);
  assert.match(html, /\.eq\('report_status','published'\)/); assert.match(html, /\.eq\('profile_status','published'\)/);
  // a basis failure must not break the page
  const i = html.indexOf("rpc('public_report_basis')"); assert.match(html.slice(i - 200, i + 400), /try\s*\{[\s\S]*catch \(basisError\)/);
});

test('rubric status: the four recorded statuses are told apart, and only pilot/draft/retired carry a notice', () => {
  const info = st => j(ctx.f.rubricStatusInfo({ rubric_status: st }));
  assert.equal(info('pilot').label, 'Pilot aşamasında');
  assert.equal(info('active').label, 'Kalibrasyonu tamamlanmış');
  assert.equal(info('retired').label, 'Kullanım dışı / arşivlenmiş');
  assert.equal(info('active').notice, null);
  assert.match(info('pilot').notice, /Metodoloji tanımlanmıştır/);
  assert.match(info('pilot').notice, /pilot ve kalibrasyon tamamlanmamıştır/);
  assert.match(info('pilot').notice, /doğrulanmış bir performans ölçütü olarak yorumlanmamalıdır/);
  assert.match(info('retired').notice, /kullanılmayan/);
  assert.ok(info('draft').notice);
});
test('rubric status: unknown or missing status is never invented', () => {
  for (const b of [undefined, null, {}, { rubric_status: null }, { rubric_status: 'validated' }, { rubric_status: '' }]) {
    assert.equal(ctx.f.rubricStatusInfo(b), null);
    assert.equal(rows({}, b)['Metodoloji durumu (güncel kayıt)'], null);
  }
  assert.equal(rows({}, { rubric_status: 'pilot' })['Metodoloji durumu (güncel kayıt)'], 'Pilot aşamasında');
});
test('rubric status wiring: notice on the report card, tag on the player card', () => {
  assert.match(html, /id="rubric-notice"/);
  assert.match(html, /\$\{noticeHtml\}/);
  assert.match(html, /rubricStatusInfo\(basisByReport\.get\(report\.id\)\)\?\.cardTag/);
});

// ---- methodology versions come from data, never hard-coded ----
const reps = [
  { id: 'r1', methodology_version: '0.8' }, { id: 'r2', methodology_version: 'v0.8' }, { id: 'r3', methodology_version: '1.0' },
  { id: 'r4', methodology_version: '0.9' }, { id: 'r5', methodology_version: '' }, { id: 'r6', methodology_version: '2.0' }
];
const basisMap = new Map([
  ['r1', { position_group: 'centre_back' }], ['r2', { position_group: 'centre_back' }], ['r3', { position_group: 'striker' }],
  ['r4', { position_group: 'centre_back' }], ['r5', { position_group: 'centre_back' }] /* no version */, ['r6', {}] /* no group */
]);
test('summary groups versions per position and skips reports with missing version or position', () => {
  const sum = j(ctx.f.methodologySummary(reps, basisMap));
  assert.deepEqual(sum.map(g => [g.group, g.versions]), [['centre_back', ['v0.8', 'v0.9']], ['striker', ['v1.0']]]);
});
test('summary with no data: no version is invented anywhere', () => {
  for (const [r, m] of [[[], new Map()], [null, null], [reps, new Map()], [[{ id: 'x', methodology_version: '0.8' }], new Map()]]) {
    const sum = j(ctx.f.methodologySummary(r, m));
    assert.deepEqual(sum, []);
    assert.deepEqual(j(ctx.f.heroMethodology(sum)), { value: '—', label: 'Metodoloji sürümü: veri mevcut değil' });
    assert.equal(ctx.f.centreBackVersionText(sum), 'sürüm verisi mevcut değil');
  }
});
test('hero never shows one page-wide version when several position methodologies exist', () => {
  const multi = j(ctx.f.methodologySummary(reps, basisMap));
  const h = j(ctx.f.heroMethodology(multi));
  assert.equal(h.value, '2'); assert.doesNotMatch(h.value, /v\d/); assert.match(h.label, /her raporda/);
  const one = j(ctx.f.methodologySummary([reps[0]], basisMap));
  assert.deepEqual(j(ctx.f.heroMethodology(one)), { value: 'v0.8', label: 'Stoper metodolojisi' });
  const oneStriker = j(ctx.f.methodologySummary([reps[2]], basisMap));
  assert.deepEqual(j(ctx.f.heroMethodology(oneStriker)), { value: 'v1.0', label: 'striker metodolojisi' });
});
test('the centre-back section shows only centre-back versions', () => {
  assert.equal(ctx.f.centreBackVersionText(j(ctx.f.methodologySummary([reps[2]], basisMap))), 'sürüm verisi mevcut değil');
  assert.equal(ctx.f.centreBackVersionText(j(ctx.f.methodologySummary(reps, basisMap))), 'v0.8 · v0.9');
});
test('no hard-coded methodology version remains in the page markup', () => {
  const markup = html.slice(0, html.indexOf('<script'));
  assert.doesNotMatch(markup, /v\d+\.\d+|\b0\.8\b/);
  assert.match(html, /id="hero-method-value"/); assert.match(html, /id="method-version"/);
  assert.match(html, /centreBackVersionText\(methodSummary\)/);
});
test('report vs current-record distinction is stated in the modal', () => {
  assert.match(html, /Rapor metodoloji sürümü/);
  assert.match(html, /raporun oluşturulduğu andaki durum değildir/);
  assert.match(html, /Bu bölüm genel stoper metodolojisini tanıtır/);
});
