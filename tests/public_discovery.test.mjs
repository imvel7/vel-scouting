// Unit tests for the public discovery helpers in index.html (no browser, no network).
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const html = fs.readFileSync('index.html', 'utf8');
const a = html.indexOf('// PUBLIC-DISCOVERY-START'), b = html.indexOf('// PUBLIC-DISCOVERY-END');
assert.ok(a > 0 && b > a, 'markers present');
const ctx = {}; vm.createContext(ctx);
vm.runInContext(html.slice(a, b) + '\nthis.api={positionCode,positionKey,positionLabel,footLabel,buildFilterOptions,filterPlayers,sortPlayers,parseRoute,ratingText,scoreText,matchTitle,sortMatches,fmtDate};', ctx);
const api = ctx.api;

const P = [
  { id: 'p1', full_name: 'Ada Test', nationality: 'Türkiye', main_position: 'Stoper', preferred_foot: 'right', clubs: { name: 'Zz FC' } },
  { id: 'p2', full_name: 'Bora Test', nationality: 'Brezilya', main_position: 'cb', preferred_foot: 'left', clubs: null },
  { id: 'p3', full_name: 'Cem Test', nationality: 'türkiye', main_position: 'Libero', preferred_foot: null, clubs: { name: 'Yy FC' } }
];
const R = new Map([['p1', { id: 'r1', evidence_grade: 'B', general_rating: 6.2, report_date: '2026-12-01' }], ['p2', { id: 'r2', evidence_grade: 'C', general_rating: null, report_date: '2026-12-20' }]]);
const none = { q: '', country: '', position: '', foot: '', club: '', assess: '', grade: '' };

test('positions map to codes; unknown text is kept raw, never guessed', () => {
  assert.equal(api.positionCode('Stoper'), 'CB'); assert.equal(api.positionCode(' CB '), 'CB');
  assert.equal(api.positionCode('Libero'), null); assert.equal(api.positionKey('Libero'), 'raw:libero');
  assert.equal(api.positionLabel('Libero'), 'Libero'); assert.equal(api.positionLabel(null), 'Mevki belirtilmemiş');
});
test('filter options come only from data (case-insensitive countries merged)', () => {
  const o = api.buildFilterOptions(P);
  assert.equal(o.countries.length, 2);
  assert.deepEqual([...o.positions.map((x) => x.value)].sort(), ['CB', 'raw:libero']);
  assert.deepEqual([...o.feet.map((x) => x.value)].sort(), ['left', 'right']);
  assert.equal(o.clubs.length, 2);
});
test('filters combine; a null rating is not a rating', () => {
  const ids = (f) => api.filterPlayers(P, R, { ...none, ...f }).map((p) => p.id);
  assert.deepEqual(ids({}), ['p1', 'p2', 'p3']);
  assert.deepEqual(ids({ q: 'zz' }), ['p1']);
  assert.deepEqual(ids({ country: 'türkiye' }), ['p1', 'p3']);
  assert.deepEqual(ids({ position: 'CB' }), ['p1', 'p2']);
  assert.deepEqual(ids({ foot: 'left' }), ['p2']);
  assert.deepEqual(ids({ assess: 'with_report' }), ['p1', 'p2']);
  assert.deepEqual(ids({ assess: 'without_report' }), ['p3']);
  assert.deepEqual(ids({ assess: 'with_rating' }), ['p1']);
  assert.deepEqual(ids({ grade: 'C' }), ['p2']);
  assert.deepEqual(ids({ country: 'türkiye', grade: 'C' }), []);
});
test('sorting: players without a rating go last, not first', () => {
  assert.deepEqual(api.sortPlayers(P, R, 'rating').map((p) => p.id), ['p1', 'p2', 'p3']);
  assert.deepEqual(api.sortPlayers(P, R, 'report_date').map((p) => p.id), ['p2', 'p1', 'p3']);
  assert.deepEqual(api.sortPlayers(P, R, 'name').map((p) => p.id), ['p1', 'p2', 'p3']);
});
test('routes accept only real UUIDs', () => {
  const id = '123e4567-e89b-12d3-a456-426614174000';
  assert.deepEqual(JSON.parse(JSON.stringify(api.parseRoute('#/oyuncu/' + id))), { view: 'player', id });
  assert.equal(api.parseRoute('#/oyuncu/<script>').view, 'notfound');
  assert.equal(api.parseRoute('#/oyuncu/1').view, 'notfound');
  assert.equal(api.parseRoute('').view, 'home'); assert.equal(api.parseRoute('#players').view, 'home');
  for (const [path, view] of [['oyuncu', 'player'], ['kulup', 'club'], ['lig', 'league'], ['mac', 'match']]) {
    assert.deepEqual(JSON.parse(JSON.stringify(api.parseRoute(`#/${path}/${id}`))), { view, id });
    assert.equal(api.parseRoute(`#/${path}/not-a-uuid`).view, 'notfound'); assert.equal(api.parseRoute(`#/${path}/<img src=x>`).view, 'notfound');
  }
  for (const [path, view] of [['oyuncular', 'players'], ['kulupler', 'clubs'], ['ligler', 'leagues'], ['maclar', 'matches'], ['metodoloji', 'method']]) assert.equal(api.parseRoute('#/' + path).view, view);
  assert.equal(api.parseRoute('#/bilinmeyen').view, 'home');
  assert.equal(api.ratingText(null), null); assert.equal(api.ratingText(0), '0');
});
test('index.html never selects date of birth or private tables', () => {
  assert.doesNotMatch(html, /date_of_birth|\.from\('(observations|criterion_scores|report_versions)'\)/);
});

test('match helpers: a score exists only when both numbers were recorded; undated matches go last', () => {
  assert.equal(api.scoreText({ home_score: 2, away_score: 1 }), '2 – 1'); assert.equal(api.scoreText({ home_score: 0, away_score: 0 }), '0 – 0');
  assert.equal(api.scoreText({ home_score: 2, away_score: null }), null); assert.equal(api.scoreText({}), null);
  const clubs = new Map([['a', { name: 'A FC' }]]);
  assert.equal(api.matchTitle({ home_club_id: 'a', away_club_id: 'x' }, clubs), 'A FC – Takım bilgisi yok');
  const ms = [{ id: 1, match_date: null }, { id: 2, match_date: '2026-01-01' }, { id: 3, match_date: '2026-06-01' }];
  assert.deepEqual(api.sortMatches(ms).map((m) => m.id), [3, 2, 1]); assert.deepEqual(api.sortMatches(ms, 'asc').map((m) => m.id), [2, 3, 1]);
  assert.equal(api.fmtDate(null), null); assert.equal(api.fmtDate('garbage'), null);
});
test('age category and competition filters use only recorded match data', () => {
  const Q = [{ id: 'q1', full_name: 'A', ageKeys: ['u17'], comps: [{ id: 'c1', name: 'Lig' }] }, { id: 'q2', full_name: 'B' }];
  const f = (x) => api.filterPlayers(Q, new Map(), { ...none, ...x }).map((p) => p.id);
  assert.deepEqual(f({ age: 'u17' }), ['q1']); assert.deepEqual(f({ comp: 'c1' }), ['q1']); assert.deepEqual(f({ age: 'u19' }), []);
  const o = api.buildFilterOptions(Q); assert.equal(o.ages.length, 1); assert.equal(o.comps.length, 1);
});
