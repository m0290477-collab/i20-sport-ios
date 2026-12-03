'use strict';
// Build 10: people & place pages (player P2, coach C1, referee R1, stadium S1), crash log (MetricKit payloads),
// and the "lineups are out" alert job. Everything is free public data; nothing names a source to the app.
//
//   GET  /pp/player?id=<fm id> | ?name=&team=      → profile (P2), date-only fields as YYYY-MM-DD (UTC)
//   GET  /pp/coach?id= | ?name=&team=              → coach (C1)
//   GET  /pp/referee?name=&key=<league>            → referee season stats summed over finished league games (cached)
//   GET  /pp/venue?key=&team= | ?name=             → stadium (S1)
//   POST /crash  {device, app, build, os, payload} → stored (size-capped) for our own crash review
//   GET  /crash/recent?k=<CRASH_KEY>               → newest 20 (owner tooling only; key from env)

const fs = require('fs');
const path = require('path');

function make({ fetchJSON, UA, FM, cached, send, readBody, clean, allow, store, log, dataDir, fmLeague, FM_LEAGUE, findTeamId, flagOf }) {
  const day = (s) => {
    // FotMob dates: ISO ("1990-11-07T00:00:00Z") → date part as written in UTC; never shift into a local zone.
    s = String(s || ''); const m = s.match(/(\d{4})-(\d\d)-(\d\d)/); if (!m) return null;
    if (/T/.test(s)) { const d = new Date(s); if (!isNaN(d)) return d.toISOString().slice(0, 10); }
    return `${m[1]}-${m[2]}-${m[3]}`;
  };
  const iso = (s) => { const d = new Date(String(s || '')); return isNaN(d) ? null : d.toISOString(); };
  const photo = (id) => id ? `https://images.fotmob.com/image_resources/playerimages/${id}.png` : null;
  const crest = (id) => id ? `https://images.fotmob.com/image_resources/logo/teamlogo/${id}.png` : null;
  const num = (v) => { if (v === null || v === undefined || v === '') return null; const n = Number(String(v).replace(',', '.')); return isFinite(n) ? n : null; };

  async function search(term) {
    const j = await cached('sg:' + term.toLowerCase(), 6 * 3600e3, () => fetchJSON(`${FM}/search/suggest?term=${encodeURIComponent(term)}&hits=30&lang=en`, 8000, UA));
    const out = [];
    for (const g of (Array.isArray(j) ? j : [])) for (const s of (g.suggestions || [])) out.push(s);
    return out;
  }
  const fold = (s) => String(s || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^a-z0-9 ]/g, ' ').replace(/\s+/g, ' ').trim();
  async function findPerson(name, team, wantCoach) {
    const hits = (await search(name)).filter((s) => s.type === 'player' || s.type === 'coach');
    const n = fold(name), t = fold(team);
    let best = null, score = -1;
    for (const h of hits) {
      let sc = 0; const hn = fold(h.name);
      if (hn === n) sc += 3; else if (hn.includes(n) || n.includes(hn)) sc += 2; else if (hn.split(' ').pop() === n.split(' ').pop()) sc += 1; else continue;
      if (t && fold(h.teamName).includes(t.split(' ')[0])) sc += 2;
      if (wantCoach && (h.isCoach || h.type === 'coach')) sc += 1;
      if (sc > score) { score = sc; best = h; }
    }
    return best ? String(best.id) : null;
  }

  async function playerData(id) { return cached('pd:' + id, 30 * 60000, () => fetchJSON(`${FM}/playerData?id=${id}`, 10000, UA)); }

  function infoVal(d, key) {
    const x = (d.playerInformation || []).find((i) => i.translationKey === key || i.title === key);
    if (!x) return null;
    return x.value?.fallback ?? x.value?.numberValue ?? null;
  }
  function infoCountry(d) { const x = (d.playerInformation || []).find((i) => i.title === 'Country' || i.translationKey === 'country_sentencecase'); return x ? { name: x.value?.fallback || null, code: x.countryCode || null } : null; }

  function careerOf(d, group) {
    const items = d.careerHistory?.careerItems?.[group]?.teamEntries || [];
    return items.map((e) => ({ team: e.team, teamId: e.teamId ? String(e.teamId) : null, crest: crest(e.teamId), start: day(e.startDate), end: day(e.endDate), active: !!e.active,
      apps: num(e.appearances), goals: num(e.goals), assists: num(e.assists), role: e.role || null, how: e.transferType?.text || null }));
  }

  function profile(d) {
    const fss = d.firstSeasonStats || {};
    const items = [];
    for (const g of (fss.statsSection?.items || [])) for (const x of (g.items || [])) items.push({ key: x.localizedTitleId || x.title, title: x.title, group: g.title || null,
      value: String(x.statValue ?? ''), pct: typeof x.percentileRank === 'number' ? Math.round(x.percentileRank) : null, per90: typeof x.per90 === 'number' ? Math.round(x.per90 * 100) / 100 : null, format: x.statFormat || null });
    const top = (fss.topStatCard?.items || []).map((x) => ({ key: x.localizedTitleId || x.title, title: x.title, value: String(x.statValue ?? ''), pct: typeof x.percentileRank === 'number' ? Math.round(x.percentileRank) : null }));
    const pos = d.positionDescription || {};
    const keeper = (pos.primaryPosition?.key || '').startsWith('keeper');
    const recent = (Array.isArray(d.recentMatches) ? d.recentMatches : []).slice(0, 10).map((m) => ({ id: String(m.id), date: iso(m.matchDate?.utcTime), opponent: m.opponentTeamName, opponentId: String(m.opponentTeamId || ''),
      opponentCrest: crest(m.opponentTeamId), home: !!m.isHomeTeam, gf: m.isHomeTeam ? m.homeScore : m.awayScore, ga: m.isHomeTeam ? m.awayScore : m.homeScore, league: m.leagueName,
      rating: num(m.ratingProps?.rating), goals: m.goals || 0, assists: m.assists || 0, minutes: m.minutesPlayed ?? null, yellow: m.yellowCards || 0, red: m.redCards || 0, motm: !!m.playerOfTheMatch, bench: !!m.onBench }));
    // b43 (owner IMG_9214): one row per competition across every club / national-team stint (Ronaldo's 2008
    // Champions League with Manchester United joins his four with Real Madrid → ×5). `team` = the first stint the source lists,
    // `teams` = every club it was won with; `seasons` newest first, de-duplicated; coach titles stay separate.
    const byComp = new Map();
    const addT = (t, tr, coach) => {
      const won = (tr.seasonsWon || []).map(String); if (!won.length) return;
      const k = (coach ? 'c|' : 'p|') + String(tr.leagueId || tr.leagueName || '').toLowerCase() + '|' + String(tr.leagueName || '').toLowerCase();
      let x = byComp.get(k);
      if (!x) { x = { name: tr.leagueName, team: t.teamName, teamId: String(t.teamId || ''), teams: [], seasons: [], coach: coach || undefined, leagueId: tr.leagueId ? String(tr.leagueId) : undefined }; byComp.set(k, x); }
      if (t.teamName && !x.teams.some((y) => y.name === t.teamName)) x.teams.push({ name: t.teamName, id: String(t.teamId || '') });
      for (const s of won) if (!x.seasons.includes(s)) x.seasons.push(s);
    };
    for (const t of (d.trophies?.playerTrophies || [])) for (const tr of (t.tournaments || [])) addT(t, tr, false);
    for (const t of (d.trophies?.coachTrophies || [])) for (const tr of (t.tournaments || [])) addT(t, tr, true);
    const endY = (s) => { const m = String(s).match(/(18|19|20)\d{2}/g); return m ? +m[m.length - 1] : 0; };
    const trophies = [...byComp.values()].map((x) => {
      x.seasons.sort((a, b) => endY(b) - endY(a) || String(b).localeCompare(String(a)));
      x.won = x.seasons.length;
      return x;
    });
    trophies.sort((a, b) => b.won - a.won);
    const values = (d.marketValues?.values || []).map((v) => ({ date: day(v.date), value: v.value, team: v.teamName })).filter((v) => v.date && v.value);
    const traits = d.traits ? { title: d.traits.title, items: (d.traits.items || []).map((x) => ({ key: x.key, title: x.title, pct: Math.round((x.value || 0) * 100) })) } : null;
    const shots = (fss.keeperShotmap || fss.shotmap || []).slice(0, 120).map((s) => ({ x: s.goalCrossedY ?? null, y: s.goalCrossedZ ?? null, goal: s.eventType === 'Goal', saved: s.isSavedOffLine || s.eventType === 'AttemptSaved' })).filter((s) => s.x !== null && s.y !== null);
    const team = d.primaryTeam || {};
    const nat = careerOf(d, 'national team');
    const inj = d.injuryInformation;
    return {
      id: String(d.id), name: d.name, photo: photo(d.id), born: day(d.birthDate?.utcTime), contractEnd: day(d.contractEnd?.utcTime), isCoach: !!d.isCoach, captain: !!d.isCaptain,
      team: team.teamId ? { id: String(team.teamId), name: team.teamName, crest: crest(team.teamId), color: team.teamColors?.color || null, onLoan: !!team.onLoan } : null,
      league: d.mainLeague ? { id: String(d.mainLeague.leagueId), name: d.mainLeague.leagueName, season: d.mainLeague.season, stats: (d.mainLeague.stats || []).map((s) => ({ key: s.localizedTitleId, title: s.title, value: String(s.value) })) } : null,
      position: pos.primaryPosition ? { label: pos.primaryPosition.label, key: pos.primaryPosition.key, short: (pos.positions || []).find((p) => p.isMainPosition)?.strPosShort?.label || null } : null,
      keeper, shirt: num(infoVal(d, 'shirt')), height: infoVal(d, 'height_sentencecase'), foot: infoVal(d, 'preferred_foot'), country: infoCountry(d),
      injury: inj ? { text: inj.name || inj.injuryName || null, back: day(inj.expectedReturn) } : null,
      top, season: items, traits, recent, trophies: trophies.slice(0, 60), career: careerOf(d, 'senior'), national: nat, values,
      shotsFaced: keeper ? shots : [], next: d.nextMatch ? { id: String(d.nextMatch.matchId), home: d.nextMatch.homeName, away: d.nextMatch.awayName, date: iso(d.nextMatch.matchDate), league: d.nextMatch.leagueName } : null,
    };
  }

  async function wiki(title) {
    if (!title) return null;
    try {
      const j = await cached('wk:' + title, 24 * 3600e3, () => fetchJSON(`https://en.wikipedia.org/api/rest_v1/page/summary/${encodeURIComponent(title.replace(/ /g, '_'))}`, 8000, 'i20-relay/1.0 (https://i20i.com)'));
      if (!j || j.type === 'disambiguation') return null;
      const img = j.thumbnail?.source || null;
      // Only free images (Commons); non-free images live under /wikipedia/en/.
      return { extract: j.extract || null, photo: img && img.includes('/wikipedia/commons/') ? img.replace(/\/\d+px-/, '/500px-') : null, desc: j.description || null };
    } catch { return null; }
  }

  // ------------------------------------------------------------------ referee season stats (own sums, cached)
  const refDir = path.join(dataDir, 'refmd'); try { fs.mkdirSync(refDir, { recursive: true }); } catch {}
  const building = new Set();
  function rowOf(j) {
    const c = j.content || {}; const ib = c.matchFacts?.infoBox || {};
    const st = {};
    for (const g of (c.stats?.Periods?.All?.stats || [])) for (const x of (g.stats || [])) if (['yellow_cards', 'red_cards', 'fouls'].includes(x.key)) st[x.key] = (x.stats || []).map((v) => Number(v) || 0);
    const ev = c.matchFacts?.events?.events || [];
    const pens = ev.filter((e) => (e.type === 'Goal' && /pen/i.test(e.goalDescriptionKey || e.goalDescription || '')) || e.type === 'MissedPenalty').length;
    const reds = ev.filter((e) => e.type === 'Card' && (e.card === 'Red' || e.card === 'YellowRed')).length;
    const yel = ev.filter((e) => e.type === 'Card' && e.card === 'Yellow').length;
    const t = j.header?.teams || [];
    return { id: String(j.general?.matchId), date: iso(j.general?.matchTimeUTCDate), ref: ib.Referee?.text || null, refCountry: ib.Referee?.country || null,
      home: t[0]?.name, hid: String(t[0]?.id || ''), away: t[1]?.name, aid: String(t[1]?.id || ''), hs: t[0]?.score, as: t[1]?.score,
      yc: st.yellow_cards ? st.yellow_cards[0] + st.yellow_cards[1] : yel, rc: st.red_cards ? st.red_cards[0] + st.red_cards[1] : reds, fouls: st.fouls ? st.fouls[0] + st.fouls[1] : null, pens,
      stadium: ib.Stadium?.name || null, att: ib.Attendance ?? null };
  }
  async function leagueRows(key) {
    const lg = await fmLeague(key);
    const fin = (lg.fixtures?.allMatches || lg.matches?.allMatches || []).filter((m) => m.status?.finished && !m.status?.cancelled);
    const rows = [], missing = [];
    for (const m of fin) {
      const f = path.join(refDir, `${m.id}.json`);
      try { rows.push(JSON.parse(fs.readFileSync(f, 'utf8'))); } catch { missing.push(m.id); }
    }
    if (missing.length && !building.has(key)) {
      building.add(key);
      (async () => {
        for (const id of missing) {
          try { const j = await fetchJSON(`${FM}/matchDetails?matchId=${id}`, 10000, UA); fs.writeFileSync(path.join(refDir, `${id}.json`), JSON.stringify(rowOf(j))); }
          catch (e) { log('refmd', id, e.message); }
          await new Promise((r) => setTimeout(r, 900));
        }
        building.delete(key); log('refmd done', key, missing.length);
      })();
    }
    return { rows, total: fin.length, season: lg.details?.selectedSeason || lg.details?.season || null, league: lg.details?.name || null };
  }
  function refStats(name, data) {
    const n = fold(name);
    const all = data.rows.filter((r) => r.ref);
    const mine = all.filter((r) => fold(r.ref) === n || fold(r.ref).split(' ').pop() === n.split(' ').pop() && fold(r.ref)[0] === n[0]);
    const avg = (rs, k) => { const v = rs.map((r) => r[k]).filter((x) => typeof x === 'number'); return v.length ? Math.round(v.reduce((a, b) => a + b, 0) / v.length * 100) / 100 : null; };
    const res = (rs) => { const h = rs.filter((r) => r.hs > r.as).length, d = rs.filter((r) => r.hs === r.as).length, a = rs.length - h - d; return { home: h, draw: d, away: a }; };
    const sum = (rs, k) => rs.reduce((a, r) => a + (r[k] || 0), 0);
    mine.sort((a, b) => String(b.date).localeCompare(String(a.date)));
    return {
      name: mine[0]?.ref || name, country: mine[0]?.refCountry || null, league: data.league, season: data.season, leagueGames: all.length, complete: all.length >= data.total,
      games: mine.length, yellows: sum(mine, 'yc'), reds: sum(mine, 'rc'), penalties: sum(mine, 'pens'),
      perGame: { yellows: avg(mine, 'yc'), fouls: avg(mine, 'fouls'), penalties: avg(mine, 'pens'), reds: avg(mine, 'rc') },
      leagueAvg: { yellows: avg(all, 'yc'), fouls: avg(all, 'fouls'), penalties: avg(all, 'pens'), reds: avg(all, 'rc') },
      results: res(mine), leagueResults: res(all),
      recent: mine.slice(0, 8).map((r) => ({ id: r.id, date: r.date, home: r.home, homeId: r.hid, homeCrest: crest(r.hid), away: r.away, awayId: r.aid, awayCrest: crest(r.aid), hs: r.hs, as: r.as, yellows: r.yc, reds: r.rc, penalties: r.pens })),
    };
  }

  // ------------------------------------------------------------------ crash log
  const crashDir = path.join(dataDir, 'crash'); try { fs.mkdirSync(crashDir, { recursive: true }); } catch {}
  function pruneCrash() {
    try { const f = fs.readdirSync(crashDir).sort(); while (f.length > 500) fs.unlinkSync(path.join(crashDir, f.shift())); } catch {}
  }

  const routes = {
    'GET /pp/player': async (req, res, url) => {
      try {
        let id = clean(url.searchParams.get('id'), 12);
        if (!/^\d+$/.test(id)) { const name = clean(url.searchParams.get('name'), 60); if (!name) return send(res, 400, { error: 'name or id' }); id = await findPerson(name, clean(url.searchParams.get('team'), 60), false); }
        if (!id) return send(res, 404, { error: 'not found' });
        send(res, 200, profile(await playerData(id)), { 'Cache-Control': 'public, max-age=900' });
      } catch (e) { send(res, e.status || 502, { error: e.message }); }
    },
    'GET /pp/coach': async (req, res, url) => {
      try {
        let id = clean(url.searchParams.get('id'), 12); const name = clean(url.searchParams.get('name'), 60);
        if (!/^\d+$/.test(id)) { if (!name) return send(res, 400, { error: 'name or id' }); id = await findPerson(name, clean(url.searchParams.get('team'), 60), true); }
        if (!id) return send(res, 404, { error: 'not found' });
        const d = await playerData(id); const p = profile(d);
        const coachCareer = careerOf(d, 'coach').length ? careerOf(d, 'coach') : careerOf(d, 'Coach');
        const cs = d.coachStats || {};
        const entry = (e) => e ? { team: e.teamName, teamId: String(e.teamId || ''), crest: crest(e.teamId), start: day(e.startDate?.utcTime), end: day(e.endDate?.utcTime), matches: e.matches ?? null, wins: e.wins ?? null, draws: e.draws ?? null, losses: e.losses ?? null, ppg: e.pointsPerGame ?? null } : null;
        const record = { current: entry(cs.activeCareerEntry), history: (cs.historicalCareerEntries || []).map(entry) };
        let recent = p.recent;
        if (p.team?.id) {
          try {
            const t = await cached('tm:' + p.team.id, 20 * 60000, () => fetchJSON(`${FM}/teams?id=${p.team.id}`, 10000, UA));
            const fx = (t.fixtures?.allFixtures?.fixtures || []).filter((f) => f.status?.finished && !f.status?.cancelled).slice(-8).reverse();
            recent = fx.map((f) => { const home = String(f.home?.id) === String(p.team.id); const [hs, as] = String(f.status?.scoreStr || '').split('-').map((x) => parseInt(x, 10));
              return { id: String(f.id), date: iso(f.status?.utcTime), opponent: f.opponent?.name, opponentId: String(f.opponent?.id || ''), opponentCrest: crest(f.opponent?.id), home, gf: home ? hs : as, ga: home ? as : hs, league: f.tournament?.name || null, rating: null, goals: 0, assists: 0, minutes: null, yellow: 0, red: 0, motm: false, bench: false }; });
          } catch {}
        }
        const w = await wiki(p.name);
        send(res, 200, { ...p, recent, coachCareer, playing: careerOf(d, 'senior'), record, bio: w?.extract || null, wikiPhoto: w?.photo || null }, { 'Cache-Control': 'public, max-age=1800' });
      } catch (e) { send(res, e.status || 502, { error: e.message }); }
    },
    'GET /pp/referee': async (req, res, url) => {
      const name = clean(url.searchParams.get('name'), 60), key = clean(url.searchParams.get('key'), 40);
      if (!name) return send(res, 400, { error: 'name' });
      try {
        let stats = null;
        if (FM_LEAGUE[key]) stats = await cached('rf:' + key + ':' + fold(name), 20 * 60000, async () => { const s = refStats(name, await leagueRows(key)); if (!s.complete) cache_del('rf:' + key + ':' + fold(name)); return s; });
        const w = await wiki(name + ' (referee)') || await wiki(name);
        const bioOk = w && /referee|official/i.test((w.desc || '') + (w.extract || ''));
        send(res, 200, { name: stats?.name || name, stats, building: building.has(key), bio: bioOk ? w.extract : null, photo: bioOk ? w.photo : null });
      } catch (e) { send(res, e.status || 502, { error: e.message }); }
    },
    'GET /pp/venue': async (req, res, url) => {
      const key = clean(url.searchParams.get('key'), 40), team = clean(url.searchParams.get('team'), 60), name = clean(url.searchParams.get('name'), 80);
      try {
        let venue = null, teamId = null, upcoming = [], last = [];
        if (FM_LEAGUE[key] && team) {
          teamId = await findTeamId(key, team).catch(() => null);
          if (teamId) {
            const t = await cached('tm:' + teamId, 20 * 60000, () => fetchJSON(`${FM}/teams?id=${teamId}`, 10000, UA));
            const v = t.overview?.venue || {};
            const w = v.widget || {}, st = v.statPairs || [];
            const pick = (k) => (st.find((p) => String(p[0]).toLowerCase().includes(k)) || [])[1] ?? null;
            venue = { name: w.name || name || null, city: w.city || null, lat: num(w.location?.[0]), lng: num(w.location?.[1]), capacity: num(pick('capacity')), opened: num(pick('opened')), surface: pick('surface') };
            const fx = t.fixtures?.allFixtures?.fixtures || [];
            const homeFx = fx.filter((f) => String(f.home?.id) === String(teamId));
            last = homeFx.filter((f) => f.status?.finished).slice(-6).reverse().map((f) => ({ id: String(f.id), date: iso(f.status?.utcTime), opponent: f.away?.name, opponentId: String(f.away?.id || ''), opponentCrest: crest(f.away?.id), score: f.status?.scoreStr || null }));
            upcoming = homeFx.filter((f) => !f.status?.finished && !f.status?.started && !f.status?.cancelled).slice(0, 3).map((f) => ({ id: String(f.id), date: iso(f.status?.utcTime), opponent: f.away?.name, opponentId: String(f.away?.id || ''), opponentCrest: crest(f.away?.id) }));
          }
        }
        const vn = venue?.name || name;
        const w = vn ? await wiki(vn) : null;
        send(res, 200, { venue: venue || (vn ? { name: vn } : null), team: teamId ? { id: String(teamId), name: team, crest: crest(teamId) } : null, last, upcoming, about: w?.extract || null, photo: w?.photo || null }, { 'Cache-Control': 'public, max-age=1800' });
      } catch (e) { send(res, e.status || 502, { error: e.message }); }
    },
    'POST /crash': async (req, res) => {
      const ip = req.headers['x-real-ip'] || req.socket.remoteAddress;
      if (!allow('crash:' + ip, 10, 3600e3)) return send(res, 429, { error: 'rate limited' });
      let b; try { b = JSON.parse(await readBody(req, 256 * 1024)); } catch { return send(res, 400, { error: 'bad body' }); }
      const rec = { at: new Date().toISOString(), device: clean(b.device, 64), app: clean(b.app, 20), build: clean(b.build, 10), os: clean(b.os, 40), kind: clean(b.kind, 20) || 'crash', payload: b.payload };
      const f = path.join(crashDir, `${Date.now()}-${Math.random().toString(36).slice(2, 8)}.json`);
      try { fs.writeFileSync(f, JSON.stringify(rec)); pruneCrash(); log('crash', rec.build, rec.os, rec.kind); } catch (e) { return send(res, 500, { error: 'store' }); }
      send(res, 200, { ok: true });
    },
    'GET /crash/recent': (req, res, url) => {
      const k = process.env.CRASH_KEY;
      if (!k || url.searchParams.get('k') !== k) return send(res, 404, { error: 'not found' });
      const f = fs.readdirSync(crashDir).sort().slice(-20).reverse();
      send(res, 200, f.map((x) => { try { return JSON.parse(fs.readFileSync(path.join(crashDir, x), 'utf8')); } catch { return null; } }).filter(Boolean));
    },
  };
  let cache_del = () => {};
  return { routes, setCacheDel: (fn) => { cache_del = fn; }, profile, refStats, rowOf, day };
}

module.exports = { make };
