'use strict';
// Build 15 (owner: US team pages need full sections, and the server computes them): /x/teamhub?league=&team=
// One ready-to-draw answer per NFL / NBA / NHL / MLB team: season team stats with the team's rank in the league
// (worked out here from every team's numbers), team leaders, standing line + streak + home/away, injuries, recent
// transactions. Cached (stats of all teams 6 h, the rest 30 min) so the upstream sees very few requests.
const SITE = 'https://site.web.api.espn.com/apis/site/v2/sports';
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


  // ------------------------------------------------------------------ b43: transactions as cards
  // Owner IMG_9213: the Transfers tab of a US team listed raw English sentences. Each sentence becomes one move:
  // date (ISO), kind (signed / resigned / extension / tenDay / twoWay / waived / released / trade / claimed /
  // injured / activated / assigned / recalled / suspended / retired / other), the players it names — matched to a
  // real athlete id + headshot (the team's roster first, then the league's athlete search; a name that matches
  // nothing stays unlinked) — and, for trades / claims, the other team (id, name, crest) when the sentence names
  // one. The source sentence rides along as `text`. Last 6 months, newest first. Old builds keep `transactions`.
  const SIX_MONTHS = 183 * 86400000;
  const fold = (x) => String(x || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9 ]/g, '').replace(/\s+/g, ' ').trim();
  const VERBS = /^(Acquired|Traded|Signed|Re-signed|Resigned|Waived|Released|Claimed|Placed|Activated|Assigned|Recalled|Optioned|Reinstated|Suspended|Exercised|Declined|Extended|Agreed|Converted|Designated|Selected|Sent|Named|Hired|Fired|Promoted|Retired|Announced|Transferred|Outrighted|Purchased|Called|Elevated|Promoted)\b/;
  const POS = /(^|\s)(?:Gs|Fs|Cs|PG|SG|SF|PF|G|F|C|QBs?|RBs?|WRs?|TEs?|OLs?|OTs?|OGs?|DLs?|DEs?|DTs?|LBs?|ILBs?|OLBs?|CBs?|DBs?|S|K|P|LS|FBs?|FS|SS|RHPs?|LHPs?|SPs?|RPs?|1B|2B|3B|OFs?|LF|CF|RF|DH|D|LW|RW|INFs?|Ds)(?=\s)/g;
  function kindOf(x) {
    const s = x.toLowerCase();
    if (/injured|\bil\b|\bir\b|disabled list/.test(s) && /^(placed|moved|transferred)\b/.test(s)) return 'injured';
    if (/^(acquired|traded)\b/.test(s) || /in exchange for/.test(s)) return 'trade';
    if (/10-day/.test(s)) return 'tenDay';
    if (/two-way/.test(s)) return 'twoWay';
    if (/^re-?signed\b/.test(s)) return 'resigned';
    if (/extension|^extended\b/.test(s)) return 'extension';
    if (/^signed\b|^agreed\b/.test(s)) return 'signed';
    if (/^waived\b/.test(s)) return 'waived';
    if (/^released\b|^outrighted\b|^designated\b|^designed\b/.test(s)) return 'released';
    if (/^claimed\b/.test(s)) return 'claimed';
    if (/injured|\bil\b|\bir\b|disabled list/.test(s) && /^placed\b|^moved\b|^transferred\b/.test(s)) return 'injured';
    if (/^activated\b|^reinstated\b/.test(s)) return 'activated';
    if (/^(assigned|optioned|sent)\b/.test(s)) return 'assigned';
    if (/^(recalled|called up|purchased|selected|elevated|promoted)\b/.test(s)) return 'recalled';
    if (/^suspended\b/.test(s)) return 'suspended';
    if (/^retired\b|announced .*retirement/.test(s)) return 'retired';
    return 'other';
  }
  function candidates(sentence) {
    const t = sentence.replace(VERBS, ',').replace(POS, '$1, ');
    const re = /(\p{Lu}[\p{L}'\u2019.\-]+(?:\s+(?:\p{Lu}[\p{L}'\u2019.\-]+|Jr\.?|Sr\.?|II|III|IV|de|da|van|von|St\.))+)/gu;
    const out = []; let m;
    while ((m = re.exec(t))) { const n = m[1].replace(/[.,]$/, '').trim(); if (n.split(' ').length <= 5 && !out.includes(n)) out.push(n); }
    return out.slice(0, 6);
  }
  const rosterCache = new Map();
  async function rosterIndex(league, teamId) {
    const k = league + '#' + teamId, c = rosterCache.get(k); if (c && Date.now() - c.at < 6 * 3600000) return c.v;
    const v = new Map();
    try {
      const j = await get(`${SITE}/${league}/teams/${teamId}/roster`, 6 * 3600000);
      const list = (j.athletes || []).flatMap((a) => (Array.isArray(a.items) ? a.items : [a]));
      for (const a of list) if (a?.id && a.displayName) v.set(fold(a.displayName), { id: String(a.id), name: a.displayName, photo: a.headshot?.href || null });
    } catch {}
    rosterCache.set(k, { at: Date.now(), v }); return v;
  }
  const people = new Map(); // fold(name)|league → {at, v}
  const pending = new Set();
  async function searchOne(league, name) {
    const lg = league.split('/')[1], k = fold(name) + '|' + lg;
    const c = people.get(k); if (c && Date.now() - c.at < 7 * 86400000) return c.v;
    let v = null;
    try {
      const j = await get(`https://site.web.api.espn.com/apis/common/v3/search?query=${encodeURIComponent(name)}&limit=6&type=player`, 7 * 86400000);
      const hit = (j.items || []).find((i) => i.league === lg && fold(i.displayName) === fold(name));
      if (hit?.id) v = { id: String(hit.id), name: hit.displayName, photo: hit.headshot?.href || null };
    } catch { return undefined; }
    people.set(k, { at: Date.now(), v }); if (people.size > 20000) people.delete(people.keys().next().value);
    return v;
  }
  const teamIdx = new Map();
  async function teamsOf(league) {
    const c = teamIdx.get(league); if (c && Date.now() - c.at < 86400000) return c.v;
    let v = [];
    try {
      const teams = (await get(`${SITE}/${league}/teams?limit=50`, 86400000)).sports?.[0]?.leagues?.[0]?.teams || [];
      for (const { team: t } of teams) {
        if (!t?.id) continue;
        const crest = (t.logos || []).find((l) => (l.rel || []).includes('dark'))?.href || t.logos?.[0]?.href || null;
        const o = { id: String(t.id), name: t.displayName || t.name, crest };
        for (const n of [t.displayName, t.shortDisplayName, t.location, t.name]) if (n && n.length > 2) v.push([n, o]);
      }
      v.sort((a, b) => b[0].length - a[0].length);
    } catch {}
    teamIdx.set(league, { at: Date.now(), v }); return v;
  }
  function otherTeam(sentence, teams, selfId) {
    const m = sentence.match(/\b(?:from|to|by|off waivers from|with)\s+(?:the\s+)?([A-Z][A-Za-z.\- ]+)/g) || [];
    for (const frag of m) {
      for (const [n, o] of teams) if (o.id !== String(selfId) && frag.includes(n)) return o;
    }
    return null;
  }
  async function movesOf(league, teamId, raw) {
    const since = Date.now() - SIX_MONTHS;
    const roster = await rosterIndex(league, teamId).catch(() => new Map());
    const teams = await teamsOf(league).catch(() => []);
    const list = []; const lookups = [];
    for (const t of raw) {
      const ms = t.date ? Date.parse(t.date) : NaN; if (!isFinite(ms) || ms < since) continue;
      const date = new Date(ms).toISOString();
      const parts = String(t.description || '').split(/(?<!\b(?:St|Jr|Sr|Mr|Dr|[A-Z])\.)(?<=\.)\s+(?=[A-Z])/).map((x) => x.trim()).filter(Boolean);
      for (const sentence of parts) {
        const kind = kindOf(sentence);
        const names = candidates(sentence);
        const players = names.map((n) => ({ name: n, ...(roster.get(fold(n)) || {}) }));
        const other = kind === 'trade' || kind === 'claimed' ? otherTeam(sentence, teams, teamId) : null;
        const item = { date, kind, text: sentence, players, other: other || undefined };
        for (const p of players) if (!p.id) lookups.push([p, item]);
        list.push(item);
      }
    }
    // Names not on the roster: league athlete search (cached 7 days), ~4 s budget, the rest warms in the background.
    let partial = false;
    const work = (async () => {
      for (const [p] of lookups) {
        const v = await searchOne(league, p.name);
        if (v) Object.assign(p, v);
      }
    })();
    const done = await Promise.race([work.then(() => true), new Promise((r) => setTimeout(() => r(false), 4000))]);
    if (!done) partial = true;
    const teamNames = new Set(teams.map(([n]) => fold(n)));
    for (const it of list) it.players = it.players.filter((p) => !teamNames.has(fold(p.name)) && (p.id || it.players.length === 1)).map((p) => ({ name: p.name, id: p.id || null, photo: p.photo || null }));
    return { list: list.slice(0, 120), partial };
  }

  async function hub(league, teamId) {
    const key = KEY[league]; if (!key) { const e = new Error('unsupported'); e.status = 404; throw e; }
    const [team, mine, all, inj, tr, ld] = await Promise.all([
      get(`${SITE}/${league}/teams/${teamId}`, 1800000).then((j) => j.team).catch(() => null),
      get(`${SITE}/${league}/teams/${teamId}/statistics`, 1800000).catch(() => null),
      allStats(league).catch(() => ({})),
      get(`${SITE}/${league}/injuries`, 1800000).catch(() => null),
      get(`${SITE}/${league}/transactions?team=${teamId}&limit=200`, 1800000).catch(() => null),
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
    const mv = await movesOf(league, teamId, tr?.transactions || []);
    // Out of season (MLB in winter) the season numbers are a handful of exhibition games: leave them out.
    const statsOut = !items[0]?.summary && league === 'baseball/mlb' ? [] : stats;
    return { league, teamId: String(teamId), standing: team?.standingSummary || null, record: items[0]?.summary || null,
      home: rec('home'), away: rec('road') || rec('away'), streak: typeof streak === 'number' ? streak : null,
      stats: statsOut, leaders: ld, injuries, transactions, moves: mv.list, at: new Date().toISOString(), _partial: mv.partial || undefined };
  }

  const out = new Map();
  const routes = {
    'GET /x/teamhub': async (req, res, url) => {
      const league = String(url.searchParams.get('league') || ''), team = String(url.searchParams.get('team') || '');
      if (!KEY[league] || !/^\d{1,8}$/.test(team)) { res.writeHead(400); res.end(); return; }
      const k = league + '#' + team;
      try {
        let c = out.get(k);
        if (!c || Date.now() - c.at > (c.ttl || 1800000)) { const h = await hub(league, team); const ttl = h._partial ? 90000 : 1800000; delete h._partial; c = { at: Date.now(), ttl, body: Buffer.from(JSON.stringify(h)) }; out.set(k, c); if (out.size > 400) out.delete(out.keys().next().value); }
        res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', 'Content-Length': c.body.length });
        res.end(c.body);
      } catch (e) { log('teamhub', league, team, e.message); res.writeHead(e.status || 502, { 'X-Up': '1' }); res.end(); }
    },
  };
  return { routes, hub };
}
module.exports = { make, KEY };
