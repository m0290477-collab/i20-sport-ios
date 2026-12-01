'use strict';
// Build 15 (owner: "everything heavy on my server"): the derived numbers the phone used to work out itself,
// served ready to draw. The phone keeps its own code only as a silent fallback when the relay cannot answer.
//   /x/table?league=             parsed, sorted tables (+ the live table: provisional results of live games applied,
//                                places moved since kick-off, who is playing) with a score signature `sig` so the
//                                phone knows the live table matches the scores it shows
//   /x/stakes?league=&h=&a=      what's at stake for both teams of a game (rank after a win / draw / loss)
//   /x/facts?league=&team=       a team's notable runs (won N in a row, clean sheets, home runs …) as codes
//   /x/hot?leagues=a,b           who's hot this week across leagues (goals / points / yards over 7 days)
//   /x/faces?u=…&u=…             face-aware head-and-shoulders crop boxes for round player photos (face sidecar)
const SITE = 'https://site.api.espn.com/apis/site/v2/sports';

function make({ UA, log, PORT, dataDir = '/data', FACE = process.env.FACE_URL || 'http://face:8791' }) {
  const fs = require('fs');
  const path = require('path');
  const LOCAL = `http://127.0.0.1:${PORT}`;
  const cache = new Map();
  const stats = { table: 0, stakes: 0, facts: 0, hot: 0, faces: 0, faceRuns: 0, faceErr: 0, ms: 0 };
  async function get(url, ttl) {
    const c = cache.get(url); if (c && Date.now() - c.at < ttl) return c.v;
    if (c?.p) return c.p;
    const p = (async () => {
      const ac = new AbortController(); const to = setTimeout(() => ac.abort(), 10000);
      try {
        const r = await fetch(url, { headers: { 'User-Agent': UA, Accept: 'application/json', 'Accept-Encoding': 'gzip' }, signal: ac.signal });
        if (!r.ok) { const e = new Error('HTTP ' + r.status); e.status = r.status; throw e; }
        const v = await r.json(); cache.set(url, { at: Date.now(), v });
        if (cache.size > 4000) cache.delete(cache.keys().next().value);
        return v;
      } catch (e) { if (c) { cache.set(url, c); return c.v; } cache.delete(url); throw e; } finally { clearTimeout(to); }
    })();
    cache.set(url, { ...(c || {}), at: c?.at || 0, p });
    try { return await p; } finally { const x = cache.get(url); if (x) delete x.p; }
  }
  const isFm = (l) => /^soccer\/fm\.\d+$/.test(l);
  const sportOf = (l) => l.split('/')[0];
  const num = (s) => { const v = parseFloat(String(s ?? '').replace('+', '')); return Number.isFinite(v) ? v : 0; };

  // ---------------------------------------------------------------- live boards from the poller
  const boards = new Map();       // league -> Map(day -> { at, j }) (the poller may read more than one day)
  function seed(league, day, j) {
    let m = boards.get(league); if (!m) { m = new Map(); boards.set(league, m); }
    m.set(String(day), { at: Date.now(), j });
    for (const [d, b] of m) if (Date.now() - b.at > 3 * 3600000) m.delete(d);
  }
  // Every event of the league's fresh boards (one list), or null when the poller has not read it lately.
  function polled(league) {
    const m = boards.get(league); if (!m) return null;
    const fresh = [...m.values()].filter((b) => Date.now() - b.at < 60000);
    if (!fresh.length) return null;
    const seen = new Set(); const events = [];
    for (const b of fresh) for (const e of b.j.events || []) if (!seen.has(String(e.id))) { seen.add(String(e.id)); events.push(e); }
    return { events };
  }
  async function liveBoard(league) {
    const p = polled(league); if (p) return p;
    if (isFm(league)) return null;
    try { return await get(`${SITE}/${league}/scoreboard`, 15000); } catch { return null; }
  }
  const scoreOf = (x) => String(x?.score?.displayValue ?? x?.score ?? '');
  function liveGames(j) {
    const out = [];
    for (const e of j?.events || []) {
      const c = (e.competitions || [])[0]; if (!c) continue;
      const st = c.status?.type?.state || e.status?.type?.state;
      if (st !== 'in') continue;
      const h = (c.competitors || []).find((x) => x.homeAway === 'home'), a = (c.competitors || []).find((x) => x.homeAway === 'away');
      if (!h || !a) continue;
      out.push({ eid: String(e.id), hid: String(h.id || h.team?.id), aid: String(a.id || a.team?.id), hs: scoreOf(h), as: scoreOf(a) });
    }
    return out;
  }
  // Same signature the phone builds from the games it shows: "eventId:home-away" of every live game, sorted.
  const sigOf = (live) => live.map((g) => `${g.eid}:${g.hs}-${g.as}`).sort().join(',');

  // ---------------------------------------------------------------- tables (port of ESPNClient.standingsTables)
  function columns(league) {
    switch (sportOf(league)) {
      case 'soccer': return league === 'soccer/usa.1' ? ['GP', 'W', 'L', 'T', 'GD', 'PTS'] : ['GP', 'W', 'D', 'L', 'GD', 'P'];
      case 'basketball': return ['W', 'L', 'PCT', 'GB'];
      case 'hockey': return ['GP', 'W', 'L', 'OTL', 'PTS'];
      case 'football': return ['W', 'L', 'T', 'PCT'];
      case 'baseball': return ['W', 'L', 'PCT', 'GB'];
      // Rest-gaps: same per-sport sets as the app's ESPNClient.columns (the two builders must agree).
      case 'cricket': return ['M', 'W', 'L', 'T', 'N/R', 'NRR', 'PT'];
      case 'rugby': case 'rugby-league': return ['GP', 'W', 'D', 'L', 'F', 'A', 'PD', 'BP', 'PTS', 'FORM'];
      case 'australian-football': return ['PL', 'W', 'L', 'D', 'F', 'A', 'PER', 'TP'];
      case 'lacrosse': return ['W', 'L', 'PCT', 'PF', 'PA', 'DIFF'];
      case 'volleyball': return ['W', 'L', 'PCT', 'GB'];
      case 'racing': return ['PTS'];
      default: return ['W', 'L'];
    }
  }
  function badge(name, league) {
    const sport = sportOf(league);
    if (!name || !['rugby', 'rugby-league', 'cricket', 'australian-football', 'lacrosse', 'volleyball'].includes(sport)) return null;
    return 'https://srv.irqus.com/i20/teams/badge.png?name=' + encodeURIComponent(name) + '&sport=' + encodeURIComponent(sport);
  }
  function tablesOf(j, league) {
    const groups = [];
    (function collect(n) { if (!n) return; if (n.standings?.entries) groups.push(n); for (const c of n.children || []) collect(c); })(j);
    const wanted = columns(league);
    const out = [];
    groups.forEach((g, idx) => {
      const entries = g.standings.entries || []; if (!entries.length) return;
      const zones = new Map();
      let rows = entries.map((e, i) => {
        const st = {};
        for (const s of e.stats || []) {
          const ab = s.abbreviation || s.shortDisplayName || s.name || '';
          st[ab] = s.displayValue ?? (s.value != null ? String(s.value) : undefined);
          if (ab === 'D') st.T = st.T ?? st.D;
          if (ab === 'P' && !league.startsWith('australian-football')) st.PTS = st.PTS ?? st.P;   // AFL: P is played, points are TP
          if (s.name === 'gamesPlayed' && league.startsWith('australian-football')) st.PL = s.displayValue;
          if (ab === 'OTL' || s.name === 'otLosses') st.OTL = s.displayValue;
          if (ab === 'FORM' && st.FORM) st.FORM = String(st.FORM).slice(-5);
          if (s.name === 'overall' && s.displayValue && /^[WLD]+$/.test(s.displayValue)) st.FORM = String(s.displayValue).slice(-5);
        }
        const t = e.team || e.athlete || {};
        const name = t.shortDisplayName || t.displayName || (typeof t === 'string' ? t : '') || '';
        const rank = parseInt(st.R ?? st.RK, 10) || e.note?.rank || (i + 1);
        const color = e.note?.color ? String(e.note.color).replace('##', '#') : null;
        const zn = e.note?.description || null;
        if (color && zn) { if (!zones.has(zn)) zones.set(zn, { name: zn, colorHex: color, ranks: [] }); zones.get(zn).ranks.push(rank); }
        const cl = st.CLINCH; const seed = (e.stats || []).find((s) => s.abbreviation === 'SEED')?.value;
        return { teamId: String(t.id || e.id || i), rank, name, abbreviation: t.abbreviation || name.slice(0, 3).toUpperCase(),
          logoURL: t.logos?.[0]?.href || t.flag?.href || e.logo?.[0]?.href || badge(name, league) || undefined,
          values: wanted.map((k) => st[k] ?? '–'), zoneColorHex: color || undefined, zoneName: zn || undefined,
          clincher: cl && cl !== '-' ? cl : undefined, _seed: typeof seed === 'number' ? seed : null };
      });
      if (league.startsWith('soccer')) rows.sort((a, b) => a.rank - b.rank);
      else {
        let pI = wanted.indexOf('PTS'); if (pI < 0) pI = wanted.indexOf('TP'); if (pI < 0) pI = wanted.indexOf('PT');
        const cI = wanted.indexOf('PCT');
        const n = (r, i) => (i < 0 ? 0 : num(r.values[i]));
        rows.sort((a, b) => {
          if (a._seed != null && b._seed != null && a._seed !== b._seed) return a._seed - b._seed;
          if (pI >= 0 && n(a, pI) !== n(b, pI)) return n(b, pI) - n(a, pI);
          return n(b, cI) - n(a, cI);
        });
        rows.forEach((r, i) => { r.rank = i + 1; });
      }
      rows.forEach((r) => { delete r._seed; });
      const name = g.name || g.header || 'Table ' + (idx + 1);
      out.push({ id: `${league}#${idx}#${name}`, name, columns: wanted.map((c) => (c === 'P' ? 'PTS' : c === 'PL' ? 'P' : c === 'PER' ? '%' : c === 'TP' ? 'PTS' : c)), rows,
        zones: [...zones.values()].sort((a, b) => Math.min(...a.ranks) - Math.min(...b.ranks)) });
    });
    return out;
  }
  // Port of LiveTable.adjust (soccer): live scores as provisional results, re-sorted, places moved.
  function adjust(t, live, league) {
    const gp = t.columns.indexOf('GP'), pts = t.columns.indexOf('PTS');
    if (!league.startsWith('soccer') || !live.length || gp < 0 || pts < 0) return t;
    const w = t.columns.indexOf('W'); let d = t.columns.indexOf('D'); if (d < 0) d = t.columns.indexOf('T');
    const l = t.columns.indexOf('L'), gd = t.columns.indexOf('GD');
    const rows = t.rows.map((r) => ({ ...r, values: [...r.values] }));
    const before = new Map(t.rows.map((r) => [r.teamId, r.rank]));
    const playing = new Set(live.flatMap((g) => [g.hid, g.aid]));
    const bump = (id, i, by) => {
      if (i < 0) return; const r = rows.find((x) => x.teamId === id); if (!r) return;
      const v = parseInt(String(r.values[i]).replace('+', ''), 10) || 0; const n = v + by;
      r.values[i] = i === gd && n > 0 ? '+' + n : String(n);
    };
    for (const g of live) {
      const sh = parseInt(g.hs, 10), sa = parseInt(g.as, 10);
      if (!Number.isFinite(sh) || !Number.isFinite(sa) || String(sh) !== g.hs || String(sa) !== g.as) continue;
      bump(g.aid, gp, 1); bump(g.hid, gp, 1);
      bump(g.hid, gd, sh - sa); bump(g.aid, gd, sa - sh);
      if (sh === sa) { bump(g.hid, d, 1); bump(g.aid, d, 1); bump(g.hid, pts, 1); bump(g.aid, pts, 1); }
      else { const [win, lose] = sh > sa ? [g.hid, g.aid] : [g.aid, g.hid]; bump(win, w, 1); bump(win, pts, 3); bump(lose, l, 1); }
    }
    const gdv = (r) => (gd < 0 ? 0 : parseInt(String(r.values[gd]).replace('+', ''), 10) || 0);
    rows.sort((x, y) => { const px = parseInt(x.values[pts], 10) || 0, py = parseInt(y.values[pts], 10) || 0; return px !== py ? py - px : gdv(y) - gdv(x); });
    rows.forEach((r, i) => {
      r.rank = i + 1;
      const b = before.get(r.teamId); r.liveMove = b != null ? b - (i + 1) : undefined;
      r.playingLive = playing.has(r.teamId);
      const z = t.zones.find((z) => z.ranks.includes(i + 1)); r.zoneColorHex = z?.colorHex; r.zoneName = z?.name;
    });
    return { ...t, rows };
  }
  async function baseTables(league) {
    const url = isFm(league) ? `${LOCAL}/sb/v2/${league}/standings` : `${LOCAL}/x/v2/${league}/standings`;
    return tablesOf(await get(url, 120000), league);
  }
  // Rest-gaps (hockey): the NHL table from the league's OWN standings feed, which carries the
  // full column set (GF / GA / GD / regulation wins / last-10 / streak) the general feed's table
  // never had. Team ids and logos still come from the general feed's standings (keyed by the
  // abbreviation map where the two feeds spell a city differently), so rows keep matching the
  // app's teams. Any failure falls back to the general table, exactly as before.
  const NHL_ABBR = { LA: 'LAK', NJ: 'NJD', SJ: 'SJS', TB: 'TBL', UTAH: 'UTA', WSH: 'WSH', MON: 'MTL', NAS: 'NSH' };
  async function nhlTables() {
    const off = await get('https://api-web.nhle.com/v1/standings/now', 120000);
    const teams = off?.standings || [];
    if (!teams.length) throw new Error('nhl standings empty');
    const ids = new Map();
    try {
      const ej = await get(`${LOCAL}/x/v2/hockey/nhl/standings`, 120000);
      (function walk(n) { if (!n) return; for (const e of n.standings?.entries || []) { const t = e.team || {}; const ab = NHL_ABBR[t.abbreviation] || t.abbreviation; if (ab) ids.set(ab, { id: String(t.id || ''), logo: t.logos?.[0]?.href }); } for (const c of n.children || []) walk(c); })(ej);
    } catch { /* ids are a nicety; the numbers are the point */ }
    const cols = ['GP', 'W', 'L', 'OTL', 'PTS', 'GF', 'GA', 'GD', 'RW', 'L10', 'STRK'];
    const gd = (v) => (v > 0 ? '+' + v : String(v ?? 0));
    const byDiv = new Map();
    for (const t of teams) { const d = t.divisionName || 'NHL'; if (!byDiv.has(d)) byDiv.set(d, []); byDiv.get(d).push(t); }
    const out = [];
    for (const [div, rows] of byDiv) {
      rows.sort((a, b) => (a.divisionSequence || 99) - (b.divisionSequence || 99));
      out.push({ id: `hockey/nhl#nhl#${div}`, name: div, columns: cols, zones: [],
        rows: rows.map((t, i) => {
          const ab = t.teamAbbrev?.default || '';
          const meta = ids.get(ab) || {};
          return { teamId: meta.id || ab, rank: i + 1, name: t.teamName?.default || ab, abbreviation: ab,
            logoURL: meta.logo || t.teamLogo || undefined,
            values: [String(t.gamesPlayed ?? '–'), String(t.wins ?? '–'), String(t.losses ?? '–'), String(t.otLosses ?? '–'),
              String(t.points ?? '–'), String(t.goalFor ?? '–'), String(t.goalAgainst ?? '–'), gd(t.goalDifferential),
              String(t.regulationWins ?? '–'), `${t.l10Wins ?? 0}-${t.l10Losses ?? 0}-${t.l10OtLosses ?? 0}`,
              (t.streakCode || '') + (t.streakCount ?? '')] };
        }) });
    }
    return out;
  }
  async function table(league, onlyBase) {
    // Rest-gaps: hockey/nhl prefers the league's own full standings; fallback is the general table.
    const base = league === 'hockey/nhl' ? await nhlTables().catch(() => baseTables(league)) : await baseTables(league);
    if (onlyBase) return { league, sig: '', live: false, tables: base, at: new Date().toISOString() };
    const lb = league.startsWith('soccer') ? await liveBoard(league) : null;
    const live = lb ? liveGames(lb) : [];
    return { league, sig: sigOf(live), live: live.length > 0, tables: live.length ? base.map((t) => adjust(t, live, league)) : base, at: new Date().toISOString() };
  }

  // ---------------------------------------------------------------- stakes (port of Stakes.compute)
  function stakesFor(tables, league, teamId, oppId) {
    const sport = sportOf(league);
    const table = tables.find((t) => t.rows.some((r) => r.teamId === teamId));
    if (!table || table.rows.length < 4) return null;
    const cols = table.columns; const ix = (k) => cols.indexOf(k);
    const ptsI = ix('PTS'), gdI = ix('GD'), wI = ix('W'), lI = ix('L'); let tI = ix('T'); if (tI < 0) tI = ix('D');
    let mode;
    if (sport === 'soccer' && ptsI >= 0) mode = 'p3';
    else if (sport === 'hockey' && ptsI >= 0 && wI >= 0) mode = 'p2';
    else if (wI >= 0 && lI >= 0 && ['basketball', 'football', 'baseball'].includes(sport)) mode = 'pct';
    else return null;
    const n = (r, i) => (i < 0 ? 0 : num(r.values[i]));
    const has = (r, i) => i >= 0 && Number.isFinite(parseFloat(String(r.values[i] ?? '').replace('+', '')));
    const mine = table.rows.find((r) => r.teamId === teamId);
    if (mode === 'pct' ? !(has(mine, wI) && has(mine, lI)) : !has(mine, ptsI)) return null;
    const key = (r) => {
      if (mode === 'p3') return { a: n(r, ptsI), b: n(r, gdI), rank: r.rank, id: r.teamId };
      if (mode === 'p2') return { a: n(r, ptsI), b: n(r, wI), rank: r.rank, id: r.teamId };
      const w = n(r, wI), l = n(r, lI), t = n(r, tI), gp = w + l + t;
      return { a: gp > 0 ? (w + 0.5 * t) / gp : 0, b: w, rank: r.rank, id: r.teamId };
    };
    const pct = (r, win) => { const w = n(r, wI) + (win ? 1 : 0), l = n(r, lI) + (win ? 0 : 1), t = n(r, tI), gp = w + l + t; return gp > 0 ? (w + 0.5 * t) / gp : 0; };
    const zone = (rank) => table.zones.find((z) => z.ranks.includes(rank)) || null;
    const nowZone = zone(mine.rank);
    const results = mode === 'p3' ? ['w', 'd', 'l'] : ['w', 'l'];
    const outcomes = [];
    for (const res of results) {
      const ks = table.rows.map((r) => {
        const k = key(r);
        if (r.teamId === teamId) {
          if (mode === 'p3') { if (res === 'w') { k.a += 3; k.b += 1; } else if (res === 'd') k.a += 1; else k.b -= 1; }
          else if (mode === 'p2') { if (res === 'w') { k.a += 2; k.b += 1; } }
          else if (res === 'w') { k.a = pct(r, true); k.b += 1; } else k.a = pct(r, false);
        } else if (r.teamId === oppId) {
          if (mode === 'p3') { if (res === 'w') k.b -= 1; else if (res === 'd') k.a += 1; else { k.a += 3; k.b += 1; } }
          else if (mode === 'p2') { if (res === 'l') { k.a += 2; k.b += 1; } }
          else if (res === 'w') k.a = pct(r, false); else { k.a = pct(r, true); k.b += 1; }
        }
        return k;
      });
      const me = ks.find((k) => k.id === teamId); if (!me) continue;
      const ahead = ks.filter((o) => o.id !== teamId && (o.a !== me.a ? o.a > me.a : o.b !== me.b ? o.b > me.b : o.rank < me.rank)).length;
      const z = zone(ahead + 1);
      outcomes.push({ result: res, rank: ahead + 1, zone: z?.name || null, zoneHex: z?.colorHex || null, zoneChanged: (z?.name || null) !== (nowZone?.name || null) });
    }
    return outcomes.length ? { teamId, rank: mine.rank, zone: nowZone?.name || null, outcomes } : null;
  }

  // ---------------------------------------------------------------- streak facts (port of StreakFacts.facts)
  const hasDraws = (s) => ['soccer', 'rugby', 'rugby-league', 'australian-football'].includes(s);
  function resultOf(e, teamId) {
    const c = (e.competitions || [])[0]; if (!c) return null;
    const st = c.status?.type?.state || e.status?.type?.state; if (st !== 'post') return null;
    const cs = c.competitors || []; if (cs.length !== 2) return null;
    const me = cs.find((x) => String(x.id || x.team?.id) === teamId), op = cs.find((x) => String(x.id || x.team?.id) !== teamId);
    if (!me || !op) return null;
    const a = parseInt(scoreOf(me), 10), b = parseInt(scoreOf(op), 10);
    const sc = Number.isFinite(a) && Number.isFinite(b) && String(a) === scoreOf(me) && String(b) === scoreOf(op) ? { gf: a, ga: b } : null;
    let r = null;
    if (me.winner === true) r = 'w'; else if (op.winner === true) r = 'l'; else if (sc) r = sc.gf > sc.ga ? 'w' : sc.gf < sc.ga ? 'l' : 'd';
    return r ? { r, sc, home: me.homeAway === 'home', away: me.homeAway === 'away', date: Date.parse(c.date || e.date || '') || 0 } : null;
  }
  async function facts(league, teamId) {
    const url = isFm(league) ? null : `${LOCAL}/x/site/${league}/teams/${teamId}/schedule`;
    if (!url) return [];
    const j = await get(url, 300000);
    const sport = sportOf(league);
    const done = (j.events || []).map((e) => resultOf(e, teamId)).filter(Boolean).sort((a, b) => b.date - a.date);
    if (done.length < 3) return [];
    const rs = done.map((x) => x.r);
    const run = (list, p) => { let k = 0; for (const x of list) { if (!p(x)) break; k++; } return k; };
    const out = []; const draws = hasDraws(sport);
    const wins = run(rs, (x) => x === 'w'), unbeaten = run(rs, (x) => x !== 'l'), losses = run(rs, (x) => x === 'l'), winless = run(rs, (x) => x !== 'w');
    if (wins >= 3) out.push({ id: 'w', n: wins }); else if (draws && unbeaten >= 4) out.push({ id: 'u', n: unbeaten });
    if (losses >= 3) out.push({ id: 'l', n: losses }); else if (draws && winless >= 4) out.push({ id: 'nw', n: winless });
    if (wins < 3 && draws && unbeaten >= 4 && out[0]?.id !== 'u') out.push({ id: 'u2', n: unbeaten });
    const scores = done.map((x) => x.sc);
    if (scores.every(Boolean)) {
      if (sport === 'soccer') {
        const clean = run(scores, (s) => s.ga === 0), scored = run(scores, (s) => s.gf > 0), blank = run(scores, (s) => s.gf === 0);
        if (clean >= 2) out.push({ id: 'cs', n: clean });
        if (scored >= 5) out.push({ id: 'sc', n: scored });
        if (blank >= 3) out.push({ id: 'bl', n: blank });
      }
      const last = scores[0];
      if (last && rs[0] === 'w') {
        const margin = last.gf - last.ga, best = Math.max(...scores.map((s) => s.gf - s.ga));
        const th = sport === 'soccer' || sport === 'hockey' ? 3 : sport === 'basketball' ? 25 : 21;
        if (margin >= th && margin >= best && done.length >= 5) out.push({ id: 'big', gf: last.gf, ga: last.ga });
      }
    }
    const home = done.filter((x) => x.home).map((x) => x.r), away = done.filter((x) => x.away).map((x) => x.r);
    const hw = run(home, (x) => x === 'w'), hu = run(home, (x) => x !== 'l'), aw = run(away, (x) => x === 'w');
    if (hw >= 4) out.push({ id: 'hw', n: hw }); else if (draws && hu >= 5) out.push({ id: 'hu', n: hu });
    if (aw >= 3) out.push({ id: 'aw', n: aw });
    return out;
  }

  // ---------------------------------------------------------------- who's hot (port of HotStore.compute / rank)
  const hotSupports = (k) => k.startsWith('soccer/') || ['basketball/nba', 'basketball/wnba', 'hockey/nhl', 'football/nfl'].includes(k);
  const ymd = (t) => { const d = new Date(t); return `${d.getUTCFullYear()}${String(d.getUTCMonth() + 1).padStart(2, '0')}${String(d.getUTCDate()).padStart(2, '0')}`; };
  function teamOf(e, id) {
    const x = ((e.competitions || [])[0]?.competitors || []).find((c) => String(c.id || c.team?.id) === String(id)); if (!x) return null;
    const t = x.team || {};
    let short = t.shortDisplayName || t.shortName || t.displayName || '';
    if (short.length > 15 && t.location && t.location.length < short.length && short.startsWith(t.location)) short = t.location;
    return { name: t.displayName || '', short, logo: t.logo || t.logos?.[0]?.href || null };
  }
  async function dayBoard(league, day, settled) {
    const url = isFm(league) ? `${LOCAL}/sb/site/${league}/scoreboard?dates=${day}&limit=300` : `${SITE}/${league}/scoreboard?dates=${day}&limit=300`;
    try { return await get(url, settled ? 12 * 3600000 : 600000); } catch { return { events: [] }; }
  }
  function rankHot(events, league) {
    const acc = new Map();
    const P = (o) => ({ name: o.name, athleteId: o.athleteId ?? null, leagueKey: league, teamId: o.teamId, teamName: o.team?.short || '', teamFull: o.team?.name || '',
      teamLogo: o.team?.logo || null, headshot: o.head || null, kind: o.kind, total: o.total, games: o.games, values: o.values || [], detail: o.detail || null, score: o.score });
    if (league.startsWith('soccer/')) {
      for (const e of events) {
        const c = (e.competitions || [])[0] || {};
        for (const d of c.details || []) {
          if (d.scoringPlay !== true || d.ownGoal) continue;
          const tid = d.team?.id; const who = (d.athletesInvolved || [])[0] || {};
          const name = who.displayName || who.shortName || ''; if (!tid || !name) continue;
          const k = who.id || name;
          const a = acc.get(k) || { name, athleteId: who.id || null, teamId: String(tid), team: teamOf(e, tid), total: 0, g: new Set() };
          a.total += 1; a.g.add(String(c.id || e.id)); acc.set(k, a);
        }
      }
      return [...acc.values()].filter((a) => a.total >= 2).map((a) => P({ ...a, kind: 'goals', games: a.g.size, score: a.total / 3 + 0.02 * a.g.size }))
        .sort((x, y) => y.score - x.score).slice(0, 3);
    }
    const leadersOf = (e) => {
      const c = (e.competitions || [])[0] || {}; const out = [];
      const add = (l, stat, tid) => {
        const a = l.athlete || {}; const t = tid || l.team?.id; if (!a.id || !t) return;
        out.push({ stat, value: typeof l.value === 'number' ? l.value : parseFloat(l.displayValue) || 0, athleteId: String(a.id),
          name: a.displayName || a.fullName || a.shortName || '', head: a.headshot?.href || (typeof a.headshot === 'string' ? a.headshot : null), teamId: String(t) });
      };
      for (const x of c.competitors || []) for (const cat of x.leaders || []) if (cat.leaders?.[0]) add(cat.leaders[0], cat.name || '', x.id || x.team?.id);
      for (const cat of c.leaders || []) if (cat.leaders?.[0]) add(cat.leaders[0], cat.name || '', null);
      return out;
    };
    const basketball = league.startsWith('basketball/');
    if (basketball || league === 'hockey/nhl') {
      for (const e of [...events].sort((a, b) => Date.parse(a.date) - Date.parse(b.date))) {
        for (const l of leadersOf(e)) {
          if (l.stat !== 'points') continue;
          const a = acc.get(l.athleteId) || { name: l.name, athleteId: l.athleteId, teamId: l.teamId, team: teamOf(e, l.teamId), head: l.head, total: 0, g: new Set(), values: [] };
          if (!a.g.has(String(e.id))) { a.g.add(String(e.id)); a.total += l.value; a.values.push(Math.trunc(l.value)); }
          acc.set(l.athleteId, a);
        }
      }
      return [...acc.values()].filter((a) => (basketball ? a.g.size >= 2 && a.total / a.g.size >= 22 : a.total >= 4)).map((a) => {
        const avg = a.total / Math.max(1, a.g.size);
        return P({ ...a, kind: basketball ? 'points' : 'hockeyPoints', games: a.g.size, score: basketball ? avg / 32 + 0.03 * a.g.size : a.total / 7 });
      }).sort((x, y) => y.score - x.score).slice(0, 3);
    }
    if (league === 'football/nfl') {
      const out = [];
      for (const e of events) for (const l of leadersOf(e)) {
        const bar = l.stat === 'passingYards' ? 300 : (l.stat === 'rushingYards' || l.stat === 'receivingYards') ? 120 : 0;
        if (!bar || l.value < bar) continue;
        out.push(P({ ...l, team: teamOf(e, l.teamId), kind: 'yards', total: l.value, games: 1, values: [Math.trunc(l.value)], detail: l.stat, score: l.value / bar * 0.75 }));
      }
      const seen = new Set();
      return out.sort((x, y) => y.score - x.score).filter((p) => { const k = p.athleteId || p.name; if (seen.has(k)) return false; seen.add(k); return true; }).slice(0, 3);
    }
    return [];
  }
  const hotOut = new Map();
  async function hot(leagues) {
    const now = Date.now(), from = now - 7 * 86400000;
    let all = [];
    for (const l of leagues) {
      const days = [...new Set([0, 1, 2, 3, 4, 5, 6, 7, 8].map((k) => ymd(now - k * 86400000)))];
      const lists = await Promise.all(days.map((d, i) => dayBoard(l, d, i >= 3)));
      const seen = new Set(); const week = [];
      for (const j of lists) for (const e of j.events || []) {
        const st = e.competitions?.[0]?.status?.type?.state || e.status?.type?.state; const t = Date.parse(e.date || '');
        if (st !== 'post' || !(t >= from && t <= now) || seen.has(String(e.id))) continue;
        seen.add(String(e.id)); week.push(e);
      }
      all = all.concat(rankHot(week, l));
    }
    const out = []; const per = {};
    for (const p of all.sort((a, b) => b.score - a.score)) { if (out.length >= 8) break; if ((per[p.leagueKey] || 0) >= 3) continue; out.push(p); per[p.leagueKey] = (per[p.leagueKey] || 0) + 1; }
    return out;
  }

  // ---------------------------------------------------------------- face boxes (sidecar, cached on disk)
  const FACE_FILE = path.join(dataDir, 'faces.json');
  let faces = {}; try { faces = JSON.parse(fs.readFileSync(FACE_FILE, 'utf8')); } catch {}
  let faceDirty = 0;
  const saveFaces = () => { faceDirty = 0; fs.promises.writeFile(FACE_FILE, JSON.stringify(faces)).catch(() => {}); };
  setInterval(() => { if (faceDirty) saveFaces(); }, 60000).unref();
  const faceFlight = new Map(); let faceRunning = 0; const faceQueue = [];
  function faceRun(u, front) {
    if (u in faces) return Promise.resolve(faces[u]);
    if (faceFlight.has(u)) return faceFlight.get(u);
    // A phone's ask goes ahead of the background prewarm.
    const p = new Promise((ok) => (front ? faceQueue.unshift({ u, ok }) : faceQueue.push({ u, ok })));
    faceFlight.set(u, p); pump();
    return p;
  }
  function pump() {
    while (faceRunning < 2 && faceQueue.length) {
      const { u, ok } = faceQueue.shift(); faceRunning++;
      const ac = new AbortController(); const to = setTimeout(() => ac.abort(), 8000);
      fetch(FACE + '/box?url=' + encodeURIComponent(u), { signal: ac.signal }).then((r) => (r.ok ? r.json() : null)).then((j) => {
        stats.faceRuns++;
        if (j && 'box' in j) { faces[u] = j.box; faceDirty++; if (Object.keys(faces).length > 60000) faces = {}; }
        ok(j ? j.box ?? null : undefined);
      }).catch(() => { stats.faceErr++; ok(undefined); }).finally(() => { clearTimeout(to); faceRunning--; faceFlight.delete(u); pump(); });
    }
  }

  // Build 17: popular players' boxes ahead of time, a few at a time, never more than 300 queued.
  let prewarmList = [];
  function prewarmFaces(urls) {
    prewarmList = urls.filter((u) => !(u in faces));
    log('face prewarm', prewarmList.length, 'to do');
    const tick = () => {
      while (faceQueue.length < 4 && prewarmList.length) { const u = prewarmList.shift(); if (!(u in faces)) faceRun(u).catch(() => {}); }
      if (prewarmList.length) setTimeout(tick, 400).unref?.();
    };
    tick();
  }

  // ---------------------------------------------------------------- routes
  const outCache = new Map();
  async function cached(k, ttl, f) {
    const c = outCache.get(k); if (c && Date.now() - c.at < ttl) return c.body;
    if (c?.p) return c.p;
    const p = f().then((v) => Buffer.from(JSON.stringify(v)));
    outCache.set(k, { ...(c || {}), p });
    try { const body = await p; outCache.set(k, { at: Date.now(), body }); if (outCache.size > 3000) outCache.delete(outCache.keys().next().value); return body; }
    catch (e) { if (c?.body) { outCache.set(k, c); return c.body; } outCache.delete(k); throw e; }
  }
  const zlib = require('zlib');
  function send(req, res, body) {
    const gz = body.length > 1024 && /\bgzip\b/.test(req.headers['accept-encoding'] || '');
    const b = gz ? zlib.gzipSync(body, { level: 6 }) : body;
    res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', 'Content-Length': b.length, ...(gz ? { 'Content-Encoding': 'gzip' } : {}) });
    res.end(b);
  }
  const LEAGUE = /^[a-z\-]+\/[a-z0-9.\-]+$/;
  const fail = (res, e, what) => { log('derive', what, e.message); res.writeHead(e.status && e.status < 500 ? e.status : 502, { 'X-Up': '1', 'Cache-Control': 'no-store' }); res.end(); };
  async function timed(f) { const t = Date.now(); try { return await f(); } finally { stats.ms += Date.now() - t; } }
  const routes = {
    'GET /x/table': async (req, res, url) => {
      const league = String(url.searchParams.get('league') || ''); if (!LEAGUE.test(league)) { res.writeHead(400); res.end(); return; }
      stats.table++;
      try {
        // Live soccer tables move with every goal: 3 s; otherwise 2 min.
        const onlyBase = url.searchParams.get('base') === '1';
        const lb = league.startsWith('soccer') && !onlyBase ? polled(league) : null;
        const ttl = onlyBase ? 120000 : lb && liveGames(lb).length ? 3000 : 20000;
        send(req, res, await timed(() => cached((onlyBase ? 'tb|' : 't|') + league, ttl, () => table(league, onlyBase))));
      } catch (e) { fail(res, e, 'table ' + league); }
    },
    'GET /x/stakes': async (req, res, url) => {
      const league = String(url.searchParams.get('league') || ''), h = String(url.searchParams.get('h') || ''), a = String(url.searchParams.get('a') || '');
      if (!LEAGUE.test(league) || !/^\d{1,9}$/.test(h) || !/^\d{1,9}$/.test(a)) { res.writeHead(400); res.end(); return; }
      stats.stakes++;
      try {
        send(req, res, await timed(() => cached(`s|${league}|${h}|${a}`, 300000, async () => {
          const t = await baseTables(league);
          return { league, teams: { [h]: stakesFor(t, league, h, a), [a]: stakesFor(t, league, a, h) } };
        })));
      } catch (e) { fail(res, e, 'stakes ' + league); }
    },
    'GET /x/facts': async (req, res, url) => {
      const league = String(url.searchParams.get('league') || ''), team = String(url.searchParams.get('team') || '');
      if (!LEAGUE.test(league) || !/^\d{1,9}$/.test(team)) { res.writeHead(400); res.end(); return; }
      stats.facts++;
      try { send(req, res, await timed(() => cached(`f|${league}|${team}`, 300000, async () => ({ league, team, facts: await facts(league, team) })))); }
      catch (e) { fail(res, e, 'facts ' + league); }
    },
    'GET /x/hot': async (req, res, url) => {
      const ls = String(url.searchParams.get('leagues') || '').split(',').filter((l) => LEAGUE.test(l) && hotSupports(l)).slice(0, 6);
      stats.hot++;
      try { send(req, res, await timed(() => cached('h|' + ls.join(','), 3600000, async () => ({ players: ls.length ? await hot(ls) : [] })))); }
      catch (e) { fail(res, e, 'hot'); }
    },
    'GET /x/faces': async (req, res, url) => {
      const us = url.searchParams.getAll('u').filter((u) => /^https:\/\/[a-z0-9.\-]+\//i.test(u) && u.length < 600).slice(0, 40);
      stats.faces++;
      // Known boxes at once. Build 17 (device: 1.6 s per batch): new pictures get `wait` ms (default 0: the answer
      // never waits; the sidecar works them out behind and the phone gets them next time). `pending` lists them.
      const out = {};
      const pend = [];
      for (const u of us) { if (u in faces) out[u] = faces[u]; else pend.push(u); }
      const waitMs = Math.max(0, Math.min(1500, parseInt(url.searchParams.get('wait') || '0', 10) || 0));
      if (pend.length && !waitMs) {
        for (const u of pend) faceRun(u, true).catch(() => {});
        send(req, res, Buffer.from(JSON.stringify({ boxes: out, pending: pend })));
        return;
      }
      if (pend.length) {
        const wait = new Promise((ok) => setTimeout(ok, waitMs));
        await Promise.race([Promise.all(pend.map((u) => faceRun(u).then((b) => { if (b !== undefined) out[u] = b; }))), wait]);
      }
      send(req, res, Buffer.from(JSON.stringify({ boxes: out })));
    },
    'GET /x/dstats': (req, res) => { res.writeHead(200, { 'Content-Type': 'application/json' }); res.end(JSON.stringify({ ...stats, cache: cache.size, out: outCache.size, faces: Object.keys(faces).length, faceQueue: faceQueue.length })); },
  };
  return { routes, seed, tablesOf, adjust, stakesFor, rankHot, sigOf, liveGames, prewarmFaces };
}
module.exports = { make };
