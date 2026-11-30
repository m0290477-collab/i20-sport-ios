'use strict';
// Build 15 (owner: US team pages need full sections, and the server computes them): /x/teamhub?league=&team=
// One ready-to-draw answer per NFL / NBA / NHL / MLB team: season team stats with the team's rank in the league
// (worked out here from every team's numbers), team leaders, standing line + streak + home/away, injuries, recent
// transactions. Cached (stats of all teams 6 h, the rest 30 min) so the upstream sees very few requests.
const SITE = 'https://site.api.espn.com/apis/site/v2/sports';
const CORE = 'https://sports.core.api.espn.com/v2/sports';

const KEY = {
  'basketball/nba': [['offensive', 'avgPoints', 'PPG'], ['general', 'avgRebounds', 'RPG'], ['offensive', 'avgAssists', 'APG'], ['offensive', 'fieldGoalPct', 'FG%'],
    ['offensive', 'threePointFieldGoalPct', '3P%'], ['offensive', 'freeThrowPct', 'FT%'], ['defensive', 'avgSteals', 'SPG'], ['defensive', 'avgBlocks', 'BPG'], ['offensive', 'avgTurnovers', 'TOPG', true]],
  'football/nfl': [['passing', 'totalPointsPerGame', 'PTS/G'], ['passing', 'yardsPerGame', 'YDS/G'], ['passing', 'passingYardsPerGame', 'PASS/G'], ['rushing', 'rushingYardsPerGame', 'RUSH/G'],
    ['miscellaneous', 'thirdDownConvPct', '3RD%'], ['miscellaneous', 'redzoneScoringPct', 'RZ%'], ['miscellaneous', 'turnOverDifferential', 'TO +/-'], ['defensive', 'sacks', 'SACKS'], ['miscellaneous', 'totalTakeaways', 'TAKE']],
  'hockey/nhl': [['offensive', 'goals', 'G'], ['offensive', 'assists', 'A'], ['offensive', 'shootingPct', 'SH%'], ['offensive', 'powerPlayGoals', 'PPG'], ['offensive', 'faceoffPercent', 'FO%'],
    ['defensive', 'avgGoalsAgainst', 'GA/G', true], ['defensive', 'savePct', 'SV%'], ['offensive', 'shotsTotal', 'SHOTS'], ['penalties', 'penaltyMinutes', 'PIM', true]],
  'baseball/mlb': [['batting', 'avg', 'AVG'], ['batting', 'runs', 'R'], ['batting', 'homeRuns', 'HR'], ['batting', 'OPS', 'OPS'], ['batting', 'stolenBases', 'SB'],
    ['pitching', 'ERA', 'ERA', true], ['pitching', 'WHIP', 'WHIP', true], ['pitching', 'strikeouts', 'K'], ['fielding', 'fieldingPct', 'FLD%']],
};

function make({ UA, log }) {
  const cache = new Map();
  async function get(url, ttl) {
    const c = cache.get(url); if (c && Date.now() - c.at < ttl) return c.v;
    const ac = new AbortController(); const to = setTimeout(() => ac.abort(), 10000);
    try {
      const r = await fetch(url.replace(/^http:/, 'https:'), { headers: { 'User-Agent': UA, Accept: 'application/json' }, signal: ac.signal });
      if (!r.ok) { const e = new Error('HTTP ' + r.status); e.status = r.status; throw e; }
      const v = await r.json(); cache.set(url, { at: Date.now(), v });
      if (cache.size > 3000) cache.delete(cache.keys().next().value);
      return v;
    } catch (e) { if (c) return c.v; throw e; } finally { clearTimeout(to); }
  }
  const statOf = (j, cat, name) => {
    const c = (j?.results?.stats?.categories || []).find((x) => x.name === cat);
    return (c?.stats || []).find((x) => x.name === name) || null;
  };

  // Every team's key numbers in a league (6 h), so a rank is "3rd of 30", worked out once for everybody.
  const leagueStats = new Map();
  async function allStats(league) {
    const c = leagueStats.get(league); if (c && Date.now() - c.at < 6 * 3600000) return c.v;
    if (c?.p) return c.p;
    const p = (async () => {
      const teams = (await get(`${SITE}/${league}/teams?limit=50`, 86400000)).sports?.[0]?.leagues?.[0]?.teams || [];
      const ids = teams.map((t) => String(t.team?.id)).filter(Boolean);
      const out = {};
      for (let i = 0; i < ids.length; i += 6) {
        await Promise.all(ids.slice(i, i + 6).map(async (id) => { try { out[id] = await get(`${SITE}/${league}/teams/${id}/statistics`, 6 * 3600000); } catch {} }));
      }
      leagueStats.set(league, { at: Date.now(), v: out });
      return out;
    })();
    leagueStats.set(league, { ...(c || {}), p });
    try { return await p; } finally { const x = leagueStats.get(league); if (x) delete x.p; }
  }

  async function leaders(league, teamId) {
    const [sport, lg] = league.split('/');
    const year = (await get(`${SITE}/${league}/scoreboard?limit=1`, 86400000)).leagues?.[0]?.season?.year;
    if (!year) return [];
    let j;
    try { j = await get(`${CORE}/${sport}/leagues/${lg}/seasons/${year}/types/2/teams/${teamId}/leaders`, 1800000); }
    catch { j = await get(`${CORE}/${sport}/leagues/${lg}/seasons/${year - 1}/types/2/teams/${teamId}/leaders`, 6 * 3600000); }
    const cats = (j.categories || []).slice(0, 8);
    const out = [];
    for (const c of cats) {
      const top = (c.leaders || [])[0]; if (!top?.athlete?.$ref) continue;
      let a = null; try { a = await get(top.athlete.$ref, 86400000); } catch {}
      if (!a) continue;
      out.push({ title: c.displayName || c.name, short: c.abbreviation || c.shortDisplayName || '', value: top.displayValue || '',
        athleteId: String(a.id || ''), name: a.displayName || '', photo: a.headshot?.href || null, pos: a.position?.abbreviation || null });
    }
    return out;
  }

  async function hub(league, teamId) {
    const key = KEY[league]; if (!key) { const e = new Error('unsupported'); e.status = 404; throw e; }
    const [team, mine, all, inj, tr, ld] = await Promise.all([
      get(`${SITE}/${league}/teams/${teamId}`, 1800000).then((j) => j.team).catch(() => null),
      get(`${SITE}/${league}/teams/${teamId}/statistics`, 1800000).catch(() => null),
      allStats(league).catch(() => ({})),
      get(`${SITE}/${league}/injuries`, 1800000).catch(() => null),
      get(`${SITE}/${league}/transactions?team=${teamId}`, 1800000).catch(() => null),
      leaders(league, teamId).catch((e) => { log('hub leaders', e.message); return []; }),
    ]);
    const n = Object.keys(all).length;
    const stats = key.map(([cat, name, short, low]) => {
      const s = statOf(mine, cat, name); if (!s) return null;
      const vals = Object.values(all).map((j) => statOf(j, cat, name)?.value).filter((v) => typeof v === 'number');
      const v = s.value; const better = vals.filter((x) => (low ? x < v : x > v)).length;
      return { key: name, short, title: s.displayName || short, value: s.displayValue ?? String(v), rank: vals.length > 1 ? better + 1 : null, of: vals.length || n || null };
    }).filter(Boolean);
    const items = team?.record?.items || [];
    const rec = (type) => items.find((x) => x.type === type)?.summary || null;
    const st = (name) => (items[0]?.stats || []).find((x) => x.name === name)?.value;
    const streak = st('streak');
    const injuries = ((inj?.injuries || []).find((t) => String(t.id) === String(teamId))?.injuries || []).slice(0, 20).map((i) => {
      const href = (i.athlete?.links || []).map((l) => l.href).find((h) => /\/id\/\d+/.test(h || '')) || '';
      return { name: i.athlete?.displayName || '', athleteId: (href.match(/\/id\/(\d+)/) || [])[1] || null, pos: i.athlete?.position?.abbreviation || null,
        photo: i.athlete?.headshot?.href || null, status: i.status || '', part: [i.details?.side, i.details?.type].filter(Boolean).join(' ') || null,
        detail: i.details?.detail || null, returnDate: i.details?.returnDate || null };
    });
    const transactions = (tr?.transactions || []).slice(0, 12).map((t) => ({ date: t.date || null, text: t.description || '' })).filter((t) => t.text);
    // Out of season (MLB in winter) the season numbers are a handful of exhibition games: leave them out.
    const statsOut = !items[0]?.summary && league === 'baseball/mlb' ? [] : stats;
    return { league, teamId: String(teamId), standing: team?.standingSummary || null, record: items[0]?.summary || null,
      home: rec('home'), away: rec('road') || rec('away'), streak: typeof streak === 'number' ? streak : null,
      stats: statsOut, leaders: ld, injuries, transactions, at: new Date().toISOString() };
  }

  const out = new Map();
  const routes = {
    'GET /x/teamhub': async (req, res, url) => {
      const league = String(url.searchParams.get('league') || ''), team = String(url.searchParams.get('team') || '');
      if (!KEY[league] || !/^\d{1,8}$/.test(team)) { res.writeHead(400); res.end(); return; }
      const k = league + '#' + team;
      try {
        let c = out.get(k);
        if (!c || Date.now() - c.at > 1800000) { c = { at: Date.now(), body: Buffer.from(JSON.stringify(await hub(league, team))) }; out.set(k, c); if (out.size > 400) out.delete(out.keys().next().value); }
        res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', 'Content-Length': c.body.length });
        res.end(c.body);
      } catch (e) { log('teamhub', league, team, e.message); res.writeHead(e.status || 502, { 'X-Up': '1' }); res.end(); }
    },
  };
  return { routes, hub };
}
module.exports = { make, KEY };
