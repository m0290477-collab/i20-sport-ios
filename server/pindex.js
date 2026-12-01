'use strict';
// Build 9: in-memory player + team index so search answers from memory (<150 ms) instead of waiting on upstream.
// Filled by a slow background crawl of the big leagues' squads (one request a second), kept on disk so a restart
// answers at once, refreshed daily. The app downloads the compact index (GET /players/index) and searches it on
// every keystroke; GET /players/search answers from the same index and merges the upstream suggestions it already has.

const fs = require('fs');
const path = require('path');
const zlib = require('zlib');

// League order = popularity proxy (with each club's popularity position inside the league).
const LEAGUES = [47, 87, 55, 54, 53, 536, 130, 57, 61, 71, 268, 112, 230, 48, 524, 519, 535, 538, 530, 529, 516, 544];
// pop-order (2026-12-01): ranked clubs per FotMob league id (folded names, global-follower order from
// the 2026-12-01 audits). A ranked club's in-league rank is its position here, not its live table
// position; unranked clubs keep table order after them. Mirrors ClubPopularity in the app.
const POPULAR = {
  47: ['manchester united', 'manchester city', 'liverpool', 'chelsea', 'arsenal', 'tottenham hotspur'],
  87: ['real madrid', 'barcelona', 'atletico madrid'],
  55: ['juventus', 'ac milan', 'inter', 'internazionale', 'roma'],
  54: ['bayern munich', 'bayern munchen', 'borussia dortmund'],
  53: ['paris saint germain'],
  536: ['al nassr', 'al hilal', 'al ittihad', 'al ahli'],
  130: ['inter miami'],
  519: ['al ahly', 'zamalek', 'pyramids'],
};
const POS = { keepers: 'k', defenders: 'd', midfielders: 'm', attackers: 'f' };
const POS_NAME = { k: 'keeper', d: 'defender', m: 'midfielder', f: 'forward' };

const fold = (s) => String(s || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '')
  .replace(/ø/g, 'o').replace(/æ/g, 'ae').replace(/ß/g, 'ss').replace(/ł/g, 'l').replace(/đ/g, 'd').replace(/ı/g, 'i')
  .replace(/[^\p{L}\p{N} ]/gu, ' ').replace(/\s+/g, ' ').trim();

function make({ fetchJSON, UA, FM, flagOf, cache, dataDir, log }) {
  const file = path.join(dataDir, 'players-index.json');
  let players = new Map();   // id -> { i, n, t, tn, p, no, f, r }
  let teams = new Map();     // id -> { i, n, s, lg, r }
  let builtAt = 0, gz = null, version = '0', crawling = false;
  let rows = [];             // [{ e, fn, tok }] for search

  function reindex() {
    rows = [...players.values()].map((e) => { const fn = fold(e.n); return { e, fn, tok: fn.split(' ') }; });
    rows.sort((a, b) => a.e.r - b.e.r);
    const compact = rows.map(({ e }) => [e.i, e.n, e.t, e.tn, e.p, e.no, e.f, e.r]);
    const tcompact = [...teams.values()].sort((a, b) => a.r - b.r).map((t) => [t.i, t.n, t.s, t.lg, t.r]);
    version = String(builtAt || Date.now());
    gz = zlib.gzipSync(JSON.stringify({ v: version, players: compact, teams: tcompact }));
  }
  function load() {
    try {
      const j = JSON.parse(fs.readFileSync(file, 'utf8'));
      players = new Map(j.players.map((e) => [e.i, e])); teams = new Map(j.teams.map((t) => [t.i, t])); builtAt = j.builtAt || 0;
      reindex(); log && log(`player index loaded: ${players.size} players, ${teams.size} teams`);
    } catch { /* first run */ }
  }
  function save() {
    try { fs.writeFileSync(file + '.tmp', JSON.stringify({ builtAt, players: [...players.values()], teams: [...teams.values()] })); fs.renameSync(file + '.tmp', file); } catch (e) { log && log('index save failed ' + e.message); }
  }
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

  function popIndex(list, name) { const p = ' ' + fold(name) + ' '; return list.findIndex((k) => p.includes(' ' + k + ' ')); }

  function addSquad(teamId, j, rank, leagueName, leagueId, li, ti) {
    const name = j?.details?.name || null;
    // pop-order (2026-12-01): the club rank (its teams entry and its players' club rank) uses the
    // popularity position above where the club is ranked; unranked clubs keep table order after the
    // ranked ones (offset past the longest ranked list, inside the league's 40-wide rank band).
    const pop = POPULAR[leagueId];
    const pi = pop && name ? popIndex(pop, name) : -1;
    const clubRank = pi >= 0 ? li * 40 + pi : (pop ? li * 40 + ti + 8 : rank);
    const groups = (j?.squad?.squad || []).filter((g) => g.title !== 'coach');
    // Same shape the relay's /squad cache uses, so the lineup builder and search enrichment get it for free.
    cache.set('sq:' + teamId, { at: Date.now(), ttl: 12 * 3600000, v: {
      team: { id: String(teamId), name },
      groups: groups.map((g) => ({ key: POS_NAME[POS[g.title]] || g.title, players: (g.members || []).map((m) => ({ id: String(m.id), name: m.name,
        number: m.shirtNumber != null ? String(m.shirtNumber) : null, flag: flagOf(m.ccode), country: m.cname || null, age: m.age ?? null })) })).filter((g) => g.players.length),
    } });
    if (name) teams.set(String(teamId), { i: String(teamId), n: name, s: j?.details?.shortName || name, lg: leagueName || null, r: clubRank });
    for (const g of groups) for (const m of g.members || []) {
      if (!m?.id || !m.name) continue;
      const id = String(m.id), old = players.get(id);
      if (old && old.r < clubRank && old.t !== String(teamId)) continue;   // keep the higher-ranked club when two lists overlap
      players.set(id, { i: id, n: m.name, t: String(teamId), tn: name, p: POS[g.title] || null, no: m.shirtNumber != null ? String(m.shirtNumber) : null, f: flagOf(m.ccode), r: clubRank });
    }
  }

  async function crawl() {
    if (crawling) return; crawling = true;
    const t0 = Date.now(); let nTeams = 0;
    try {
      for (let li = 0; li < LEAGUES.length; li++) {
        let lg = null;
        try { lg = await fetchJSON(`${FM}/leagues?id=${LEAGUES[li]}`, 12000, UA); } catch { await sleep(1500); continue; }
        await sleep(1000);
        const tbl = Array.isArray(lg?.table) ? lg.table[0]?.data : lg?.table;
        const lists = tbl?.table?.all ? [tbl.table.all] : (tbl?.tables || []).map((x) => x?.table?.all || []);
        const ids = []; for (const l of lists) for (const t of l) if (t?.id && !ids.includes(t.id)) ids.push(t.id);
        const lname = lg?.details?.name || null;
        for (let ti = 0; ti < ids.length; ti++) {
          try { const j = await fetchJSON(`${FM}/teams?id=${ids[ti]}`, 12000, UA); addSquad(ids[ti], j, li * 40 + ti, lname, LEAGUES[li], li, ti); nTeams++; } catch {}
          await sleep(1000);
        }
        builtAt = Date.now(); reindex();       // searchable as each league lands
      }
      save();
      log && log(`player index built: ${players.size} players, ${teams.size} teams, ${nTeams} squads in ${Math.round((Date.now() - t0) / 1000)} s`);
    } finally { crawling = false; }
  }

  /** Best matches for a query: every query word must start a word of the name (or the folded name contains it). */
  function search(q, limit = 15) {
    const qf = fold(q); if (qf.length < 2) return [];
    const qt = qf.split(' ');
    const out = [];
    for (const row of rows) {
      let score = -1;
      if (qt.every((w) => row.tok.some((t) => t.startsWith(w)))) score = row.tok[row.tok.length - 1].startsWith(qt[qt.length - 1]) || row.fn.startsWith(qf) ? 0 : 1;
      else if (qf.length >= 3 && row.fn.replace(/ /g, '').includes(qf.replace(/ /g, ''))) score = 2;
      if (score >= 0) { out.push([score, row.e]); if (out.length > 400) break; }
    }
    out.sort((a, b) => a[0] - b[0] || a[1].r - b[1].r);
    return out.slice(0, limit).map(([, e]) => e);
  }
  function searchTeams(q, limit = 12) {
    const qf = fold(q); if (qf.length < 2) return [];
    const qt = qf.split(' ');
    return [...teams.values()].filter((t) => { const tok = fold(t.n + ' ' + t.s).split(' '); return qt.every((w) => tok.some((x) => x.startsWith(w))); })
      .sort((a, b) => a.r - b.r).slice(0, limit);
  }
  const toApi = (e) => ({ id: e.i, name: e.n, teamId: e.t, team: e.tn, pos: POS_NAME[e.p] || null, number: e.no, flag: e.f });

  load();
  const stale = () => Date.now() - builtAt > 20 * 3600000;
  setTimeout(() => { if (stale() || players.size < 1000) crawl().catch(() => {}); }, 15000);
  setInterval(() => { if (stale()) crawl().catch(() => {}); }, 3600000);

  return {
    search, searchTeams, toApi, get: (id) => players.get(String(id)), allTeams: () => [...teams.values()],
    topIds: (n) => rows.slice(0, n).map((r) => r.e.i),   // build 17: most popular first (league + club rank)
    size: () => players.size, version: () => version, crawling: () => crawling,
    indexRoute: (req, res) => {
      if (!gz) { res.writeHead(503, { 'Content-Type': 'application/json', 'Retry-After': '60' }); return res.end('{"error":"building"}'); }
      if (req.headers['if-none-match'] === `"${version}"`) { res.writeHead(304, { ETag: `"${version}"` }); return res.end(); }
      const zipOk = /\bgzip\b/.test(req.headers['accept-encoding'] || '');
      res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'public, max-age=21600', ETag: `"${version}"`, ...(zipOk ? { 'Content-Encoding': 'gzip' } : {}) });
      res.end(zipOk ? gz : zlib.gunzipSync(gz));
    },
  };
}

module.exports = { make, fold };
