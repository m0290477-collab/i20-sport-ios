// Build 24: live-row extras for every live game, one call for the app instead of a summary per game.
//   GET /x/live?leagues=football/nfl,basketball/nba,…   ->  { at, g: { "<eventId>": { … } } }
// Only real values; a field is left out when the source has none.
//   all:        last  (last play, one line)
//   football:   dd (down & distance), on (ball on), poss (team id), rz (red zone), to { teamId: timeouts }
//   baseball:   b, s, o (count / outs), bases [1st, 2nd, 3rd], half ("top" | "bot" | "mid" | "end"), inning
//   soccer:     reds { teamId: n }, added ("+3")
//   basketball: to { teamId: timeouts left }, bonus { teamId: true }, poss (team id)   (ESPN summary header)
//   hockey/nhl: pp { teamId: "PP" | "EN" | "PP EN" }   (NHL's public score feed, matched by team abbreviation)
'use strict';
const ESPN = 'https://site.api.espn.com/apis/site/v2/sports/';
// Rest-gaps: baseball/college-baseball joins — its scoreboard situation carries the same
// count / outs / bases / half fields as MLB, so the baseball branch below serves it unchanged.
const OK = /^(soccer\/[\w.]+|football\/(nfl|college-football|ufl)|baseball\/(mlb|college-baseball)|basketball\/(nba|wnba|mens-college-basketball|womens-college-basketball)|hockey\/nhl)$/;
// ESPN → NHL abbreviations where they differ.
const NHL_ABBR = { LA: 'LAK', NJ: 'NJD', SJ: 'SJS', TB: 'TBL', UTAH: 'UTA', WSH: 'WSH', MON: 'MTL', NAS: 'NSH' };

function make({ log = () => {} } = {}) {
  const cache = new Map();
  const memo = (key, ttl, fn) => {
    const c = cache.get(key); if (c && Date.now() - c.at < ttl) return c.p;
    const p = fn(); cache.set(key, { at: Date.now(), p }); p.catch(() => cache.delete(key));
    if (cache.size > 800) for (const [k, v] of cache) if (Date.now() - v.at > 120000) cache.delete(k);
    return p;
  };
  const getJSON = async (u, ms = 6000) => {
    const r = await fetch(u, { signal: AbortSignal.timeout(ms), headers: { 'user-agent': 'Mozilla/5.0 i24-relay', accept: 'application/json' }, redirect: 'follow' });
    if (!r.ok) throw new Error('HTTP ' + r.status + ' ' + u); return r.json();
  };
  const stats = { calls: 0, leagues: 0, summaries: 0, errors: 0, last: null };

  const half = (d) => (/^top/i.test(d) ? 'top' : /^bot/i.test(d) ? 'bot' : /^mid/i.test(d) ? 'mid' : /^end/i.test(d) ? 'end' : undefined);
  const nhlNow = () => memo('nhl:now', 5000, () => getJSON('https://api-web.nhle.com/v1/score/now'));

  async function basketball(lg, e, x) {
    const s = await memo(`bs:${lg}:${e.id}`, 8000, () => { stats.summaries++; return getJSON(`${ESPN}${lg}/summary?event=${e.id}`); });
    const comp = s?.header?.competitions?.[0]?.competitors || [];
    const to = {}, bonus = {};
    for (const c of comp) {
      if (Number.isFinite(c.timeoutsRemaining)) to[c.id] = c.timeoutsRemaining;
      const b = c.fouls?.bonusState; if (b && b !== 'NONE') bonus[c.id] = true;
      if (c.possession === true) x.poss = String(c.id);
    }
    if (Object.keys(to).length) x.to = to;
    if (Object.keys(bonus).length) x.bonus = bonus;
    const p = (s?.plays || []).slice(-1)[0]; if (p?.text) x.last = String(p.text).slice(0, 110);
  }

  async function league(lg) {
    const sb = await memo('sb:' + lg, 5000, () => getJSON(ESPN + lg + '/scoreboard'));
    const sport = lg.split('/')[0]; const out = {}; const jobs = [];
    const live = (sb.events || []).filter((e) => (e.competitions?.[0]?.status?.type?.state || e.status?.type?.state) === 'in');
    let nhl = null;
    if (sport === 'hockey' && live.length) nhl = await nhlNow().catch(() => null);
    for (const e of live.slice(0, 40)) {
      const c = e.competitions?.[0] || {}; const s = c.situation || {}; const comp = c.competitors || [];
      const home = comp.find((y) => y.homeAway === 'home') || {}, away = comp.find((y) => y.homeAway === 'away') || {};
      const x = {};
      if (s.lastPlay?.text) x.last = String(s.lastPlay.text).slice(0, 110);
      if (sport === 'football') {
        if (s.shortDownDistanceText || s.downDistanceText) x.dd = s.shortDownDistanceText || s.downDistanceText;
        if (s.possessionText) x.on = s.possessionText;
        if (s.possession) x.poss = String(s.possession);
        if (s.isRedZone === true) x.rz = true;
        if (Number.isFinite(s.homeTimeouts) && Number.isFinite(s.awayTimeouts) && home.id && away.id) x.to = { [home.id]: s.homeTimeouts, [away.id]: s.awayTimeouts };
      } else if (sport === 'baseball') {
        if (Number.isFinite(s.balls)) x.b = s.balls; if (Number.isFinite(s.strikes)) x.s = s.strikes; if (Number.isFinite(s.outs)) x.o = s.outs;
        if ('onFirst' in s || 'onSecond' in s || 'onThird' in s) x.bases = [!!s.onFirst, !!s.onSecond, !!s.onThird];
        const h = half(c.status?.type?.shortDetail || c.status?.type?.detail || ''); if (h) x.half = h;
        if (Number.isFinite(c.status?.period)) x.inning = c.status.period;
      } else if (sport === 'soccer') {
        const reds = {}; let lastD = null;
        for (const d of c.details || []) { if (d.redCard && d.team?.id) reds[d.team.id] = (reds[d.team.id] || 0) + 1; lastD = d; }
        if (Object.keys(reds).length) x.reds = reds;
        const m = String(c.status?.displayClock || '').match(/\+\s*(\d+)/); if (m) x.added = '+' + m[1];
        if (lastD && !x.last) {
          const who = lastD.athletesInvolved?.[0]?.displayName || lastD.athletesInvolved?.[0]?.shortName;
          const t = [lastD.type?.text, who].filter(Boolean).join(' · ') + (lastD.clock?.displayValue ? ' ' + lastD.clock.displayValue : '');
          if (t.trim()) x.last = t.slice(0, 110);
        }
      } else if (sport === 'basketball') {
        jobs.push(basketball(lg, e, x).catch((err) => { stats.errors++; log('b24live bs', err.message); }));
      } else if (sport === 'hockey' && nhl) {
        const ab = (t) => { const a = String(t?.team?.abbreviation || '').toUpperCase(); return NHL_ABBR[a] || a; };
        const g = (nhl.games || []).find((n) => n.homeTeam?.abbrev === ab(home) && n.awayTeam?.abbrev === ab(away));
        const sit = g?.situation;
        if (sit) {
          const pp = {};
          const d = (side) => (sit[side]?.situationDescriptions || []).filter((z) => z === 'PP' || z === 'EN').join(' ');
          if (d('homeTeam') && home.id) pp[home.id] = d('homeTeam');
          if (d('awayTeam') && away.id) pp[away.id] = d('awayTeam');
          if (Object.keys(pp).length) x.pp = pp;
        }
      }
      out[e.id] = x;
    }
    await Promise.all(jobs);
    for (const k of Object.keys(out)) if (!Object.keys(out[k]).length) delete out[k];
    return out;
  }

  const routes = {
    'GET /x/live': async (req, res, url) => {
      stats.calls++;
      const ls = String(url.searchParams.get('leagues') || '').split(',').map((s) => s.trim()).filter((s) => OK.test(s)).slice(0, 16);
      const key = 'all:' + [...new Set(ls)].sort().join(',');
      try {
        const g = await memo(key, 3000, async () => {
          stats.leagues += ls.length;
          const parts = await Promise.all(ls.map((l) => league(l).catch((err) => { stats.errors++; log('b24live', l, err.message); return {}; })));
          return Object.assign({}, ...parts);
        });
        stats.last = new Date().toISOString();
        res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'public, max-age=3' });
        res.end(JSON.stringify({ at: new Date().toISOString(), g }));
      } catch (err) {
        stats.errors++; res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' }); res.end(JSON.stringify({ at: null, g: {} }));
      }
    },
    'GET /x/live/stats': (req, res) => { res.writeHead(200, { 'Content-Type': 'application/json' }); res.end(JSON.stringify(stats)); },
  };
  return { routes, league, stats };
}
module.exports = { make };
