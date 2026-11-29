'use strict';
// Build 8: leagues the public scoreboard feed does not cover (Iraqi Stars League, Egyptian Premier League,
// Qatar Stars League, UAE Pro League, Botola Pro, …) are read from FotMob's public league JSON and re-shaped
// into the exact scoreboard / standings / summary / teams JSON the app already parses, so the app treats
// "soccer/fm.<id>" like any other league. Everything is cached (fixtures 60 s while a match is live, else 10 min).
//
// App URLs (ESPNClient routes league keys "soccer/fm.<id>" here):
//   /i20/sb/site/soccer/fm.<id>/scoreboard?dates=YYYYMM|YYYYMMDD
//   /i20/sb/site/soccer/fm.<id>/summary?event=<matchId>
//   /i20/sb/site/soccer/fm.<id>/teams            /teams/<teamId>   /teams/<teamId>/schedule   /teams/<teamId>/roster
//   /i20/sb/v2/soccer/fm.<id>/standings

const FM = 'https://www.fotmob.com/api/data';
// FotMob league ids allowed through the adapter (verified 2026-11-28: each returns fixtures + table).
const FM_LEAGUES = {
  524: { name: 'Iraqi Stars League', country: 'IRQ' }, 519: { name: 'Egyptian Premier League', country: 'EGY' },
  535: { name: 'Qatar Stars League', country: 'QAT' }, 538: { name: 'UAE Pro League', country: 'UAE' },
  530: { name: 'Botola Pro', country: 'MAR' }, 529: { name: 'Kuwait Premier League', country: 'KUW' },
  516: { name: 'Algerian Ligue 1', country: 'ALG' }, 544: { name: 'Tunisian Ligue 1', country: 'TUN' },
};
const teamLogo = (id) => `https://images.fotmob.com/image_resources/logo/teamlogo/${id}.png`;
const leagueLogo = (id) => `https://images.fotmob.com/image_resources/logo/leaguelogo/dark/${id}.png`;

function make({ fetchJSON, UA, fmDate, cached }) {
  const leagueJSON = (id) => cached('fmlg:' + id, 10 * 60000, () => fetchJSON(`${FM}/leagues?id=${id}`, 10000, UA));
  const liveLeagueJSON = (id) => cached('fmlgL:' + id, 60000, () => fetchJSON(`${FM}/leagues?id=${id}`, 10000, UA));

  function abbr(name) {
    const w = String(name || '').replace(/^(Al|El)[ -]/i, '').split(/[\s-]+/).filter(Boolean);
    return (w.length > 1 ? w.map((x) => x[0]).join('').slice(0, 3) : String(w[0] || '').slice(0, 3)).toUpperCase();
  }
  function team(t) {
    return { id: String(t?.id ?? ''), displayName: t?.name || '', shortDisplayName: t?.shortName || t?.name || '',
      name: t?.name || '', abbreviation: abbr(t?.shortName || t?.name), logo: t?.id ? teamLogo(t.id) : null,
      logos: t?.id ? [{ href: teamLogo(t.id) }] : [] };
  }
  function statusOf(m) {
    const s = m.status || {};
    const live = s.started && !s.finished && !s.cancelled;
    const lt = s.liveTime?.short || '';
    const reason = s.reason?.short || '';
    let state = 'pre', name = 'STATUS_SCHEDULED', detail = 'Scheduled';
    if (s.cancelled) { state = 'post'; name = /postp/i.test(s.reason?.long || reason) ? 'STATUS_POSTPONED' : 'STATUS_CANCELED'; detail = reason || 'Canceled'; }
    else if (s.finished) { state = 'post'; name = 'STATUS_FULL_TIME'; detail = reason === 'AET' ? 'AET' : reason === 'Pen' ? 'FT-Pens' : 'FT'; }
    else if (live) { state = 'in'; name = /HT/i.test(lt) ? 'STATUS_HALFTIME' : 'STATUS_IN_PROGRESS'; detail = /HT/i.test(lt) ? 'HT' : (lt || 'Live'); }
    const min = parseInt(lt, 10);
    return { clock: live && Number.isFinite(min) ? min * 60 : 0, displayClock: live ? lt : '', period: live ? (min > 45 ? 2 : 1) : 0,
      type: { state, name, detail, shortDetail: detail, description: detail, completed: state === 'post' } };
  }
  function scorePair(m) {
    const [h, a] = String(m.status?.scoreStr || '').split('-').map((x) => x.trim());
    return { h: h ?? '', a: a ?? '' };
  }
  function event(m, round) {
    const date = fmDate(m.status?.utcTime) || null;
    const st = statusOf(m); const sc = scorePair(m);
    const started = st.type.state !== 'pre';
    const hs = parseInt(sc.h, 10), as = parseInt(sc.a, 10);
    const comp = (side, t, score, win) => ({ id: String(t?.id ?? ''), homeAway: side, order: side === 'home' ? 0 : 1, team: team(t),
      score: started ? score : undefined, winner: st.type.completed && Number.isFinite(hs) && Number.isFinite(as) ? win : undefined });
    return { id: String(m.id), date, name: `${m.away?.name} at ${m.home?.name}`, shortName: `${abbr(m.away?.name)} @ ${abbr(m.home?.name)}`, status: st,
      competitions: [{ id: String(m.id), date, status: st, notes: round ? [{ headline: `Round ${round}` }] : [],
        competitors: [comp('home', m.home, sc.h, hs > as), comp('away', m.away, sc.a, as > hs)] }] };
  }
  const allMatches = (lg) => lg?.fixtures?.allMatches || lg?.matches?.allMatches || [];
  function seasonOf(lg) {
    const ds = allMatches(lg).map((m) => fmDate(m.status?.utcTime)).filter(Boolean).sort();
    return { startDate: ds[0] || null, endDate: ds[ds.length - 1] || null };
  }
  function leagueBlock(id, lg) {
    return { id: String(id), name: lg?.details?.name || FM_LEAGUES[id]?.name || '', abbreviation: '', logos: [{ href: leagueLogo(id) }], season: seasonOf(lg) };
  }
  // dates = YYYYMM or YYYYMMDD (UTC day boundaries are close enough for these leagues; the app filters by local day).
  function inRange(iso, dates) {
    if (!iso) return false;
    const d = iso.slice(0, 10).replace(/-/g, '');
    if (/^\d{6}$/.test(dates)) return d.slice(0, 6) === dates;
    if (/^\d{8}$/.test(dates)) {
      const t = Date.parse(iso), y = +dates.slice(0, 4), mo = +dates.slice(4, 6) - 1, da = +dates.slice(6, 8);
      const start = Date.UTC(y, mo, da) - 14 * 3600e3, end = Date.UTC(y, mo, da + 1) + 14 * 3600e3;   // ±14 h: any time zone
      return t >= start && t < end;
    }
    return true;
  }
  async function scoreboard(id, dates) {
    let lg = await leagueJSON(id);
    if (allMatches(lg).some((m) => m.status?.started && !m.status?.finished && !m.status?.cancelled)) lg = await liveLeagueJSON(id);
    const ms = allMatches(lg);
    const pick = dates ? ms.filter((m) => inRange(fmDate(m.status?.utcTime), dates)) : (() => {
      // No date: the current round (first round with an unfinished match, else the last one).
      const r = ms.find((m) => !m.status?.finished)?.round ?? ms[ms.length - 1]?.round;
      return ms.filter((m) => m.round === r);
    })();
    return { leagues: [leagueBlock(id, lg)], events: pick.map((m) => event(m, m.round)) };
  }
  function tableRows(lg) {
    const t = lg?.table?.[0]?.data; const all = t?.table?.all || t?.tables?.[0]?.table?.all || [];
    const legend = t?.legend || t?.tables?.[0]?.legend || [];
    const zoneOf = (idx) => legend.find((l) => (l.indices || []).includes(idx - 1)) || null;
    return all.map((r) => {
      const z = zoneOf(r.idx); const [gf, ga] = String(r.scoresStr || '').split('-').map((x) => parseInt(x, 10));
      const gd = Number.isFinite(gf) && Number.isFinite(ga) ? gf - ga : (r.goalConDiff ?? 0);
      return { team: { id: String(r.id), displayName: r.name, shortDisplayName: r.shortName || r.name, abbreviation: abbr(r.shortName || r.name), logos: [{ href: teamLogo(r.id) }] },
        note: z ? { color: z.color, description: z.title, rank: r.idx } : { rank: r.idx },
        stats: [['R', r.idx], ['GP', r.played], ['W', r.wins], ['D', r.draws], ['L', r.losses], ['GD', (gd > 0 ? '+' : '') + gd], ['P', r.pts]]
          .map(([abbreviation, v]) => ({ abbreviation, displayValue: String(v ?? '–') })) };
    });
  }
  async function standings(id) {
    const lg = await leagueJSON(id);
    return { name: lg?.details?.name || '', children: [{ name: lg?.details?.name || '', standings: { entries: tableRows(lg) } }] };
  }
  async function summary(id, matchId) {
    const lg = await leagueJSON(id);
    const m = allMatches(lg).find((x) => String(x.id) === String(matchId));
    if (!m) { const e = new Error('not found'); e.status = 404; throw e; }
    const ev = event(m, m.round);
    return { header: { id: ev.id, competitions: ev.competitions, league: leagueBlock(id, lg) }, boxscore: { teams: [] }, plays: [], standings: { groups: [] } };
  }
  async function teams(id) {
    const lg = await leagueJSON(id);
    const rows = tableRows(lg);
    const fromFixtures = new Map();
    for (const m of allMatches(lg)) for (const t of [m.home, m.away]) if (t?.id) fromFixtures.set(String(t.id), t);
    const list = rows.length ? rows.map((r) => r.team) : [...fromFixtures.values()].map(team);
    return { sports: [{ leagues: [{ teams: list.map((t) => ({ team: { ...t, color: null, alternateColor: null } })) }] }] };
  }
  async function teamInfo(id, teamId) {
    const lg = await leagueJSON(id);
    const row = tableRows(lg).find((r) => r.team.id === String(teamId));
    let t = row?.team;
    if (!t) for (const m of allMatches(lg)) for (const x of [m.home, m.away]) if (String(x?.id) === String(teamId)) t = team(x);
    if (!t) { const e = new Error('not found'); e.status = 404; throw e; }
    return { team: { ...t, standingSummary: row ? `${row.note.rank}. ${lg?.details?.name || ''}` : null, record: { items: [] } } };
  }
  async function teamSchedule(id, teamId, fixtures) {
    const lg = await leagueJSON(id);
    const mine = allMatches(lg).filter((m) => String(m.home?.id) === String(teamId) || String(m.away?.id) === String(teamId));
    const pick = fixtures ? mine.filter((m) => !m.status?.finished) : mine.filter((m) => m.status?.finished || m.status?.started);
    return { events: pick.map((m) => event(m, m.round)) };
  }
  // Route: returns true when handled.
  async function handle(p, url, send, res) {
    let m = p.match(/^\/sb\/site\/soccer\/fm\.(\d+)\/(scoreboard|summary|teams)(?:\/(\d+))?(?:\/(schedule|roster))?$/);
    const v2 = p.match(/^\/sb\/v2\/soccer\/fm\.(\d+)\/standings$/);
    if (!m && !v2) return false;
    const id = +(m ? m[1] : v2[1]);
    if (!FM_LEAGUES[id]) { send(res, 404, { error: 'unsupported' }); return true; }
    try {
      if (v2) return send(res, 200, await standings(id)), true;
      const [, , what, teamId, sub] = m;
      const dates = String(url.searchParams.get('dates') || '').replace(/[^0-9]/g, '').slice(0, 8);
      if (what === 'scoreboard') send(res, 200, await scoreboard(id, dates));
      else if (what === 'summary') send(res, 200, await summary(id, String(url.searchParams.get('event') || '').replace(/\D/g, '')));
      else if (!teamId) send(res, 200, await teams(id));
      else if (!sub) send(res, 200, await teamInfo(id, teamId));
      else if (sub === 'schedule') send(res, 200, await teamSchedule(id, teamId, url.searchParams.get('fixture') === 'true'));
      else send(res, 200, { athletes: [] });
    } catch (e) { send(res, e.status || 502, { error: e.message }); }
    return true;
  }
  return { handle, scoreboard, standings, summary, teams, FM_LEAGUES };
}
module.exports = { make, FM_LEAGUES };
