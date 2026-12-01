'use strict';
// lacrosse-gaps: ESPN's PLL summaries are empty shells — the league's own free stats API is the
// only documented source. It answers only with the stats site's own Referer. Events join to ESPN
// by start time (±3 h) + team code (the codes agree: ATL/CHA/… on both sides).
//   GET /x/pll/box?date=<ISO>&home=<code>&away=<code>
//     → { players: { CODE: [rows] }, teams: { CODE: {...} } } — raw payload numbers, shaped flat.
const API = 'https://stats.premierlacrosseleague.com/api/v4';
const REF = { Referer: 'https://stats.premierlacrosseleague.com/', 'User-Agent': 'i24-relay' };

function make({ send, log }) {
  const years = new Map();
  async function get(u) {
    const r = await fetch(u, { headers: REF, signal: AbortSignal.timeout(9000) }).catch(() => null);
    if (!r || !r.ok) return null;
    return r.json().catch(() => null);
  }
  async function eventsOf(year) {
    if (years.has(year)) return years.get(year);
    const j = await get(`${API}/events?year=${year}`);
    const items = j?.data?.items || null;
    if (items) years.set(year, items);
    return items;
  }
  async function box(req, res, url) {
    const date = url.searchParams.get('date') || '';
    const home = (url.searchParams.get('home') || '').toUpperCase();
    const away = (url.searchParams.get('away') || '').toUpperCase();
    const t = new Date(date).getTime();
    if (!t || !home || !away) return send(res, 400, { error: 'date/home/away' });
    const items = await eventsOf(new Date(t).getUTCFullYear());
    if (!items) return send(res, 502, { error: 'no data' });
    const ev = items.find((e) => {
      const codes = [e.homeTeam?.officialId, e.awayTeam?.officialId];
      return Math.abs((+e.startTime) * 1000 - t) < 3 * 3600e3 && codes.includes(home) && codes.includes(away);
    });
    if (!ev) return send(res, 404, { error: 'no match' });
    const [ps, ts] = await Promise.all([
      get(`${API}/events/${ev.slugname}/players/stats`),
      get(`${API}/events/${ev.slugname}/teams/stats`),
    ]);
    const players = {};
    for (const p of ps?.data?.items || []) {
      (players[p.teamId] = players[p.teamId] || []).push({
        name: `${p.firstName || ''} ${p.lastName || ''}`.trim(), points: p.points ?? 0,
        g1: p.onePointGoals ?? 0, g2: p.twoPointGoals ?? 0, assists: p.assists ?? 0,
        shots: p.shots ?? 0, sog: p.shotsOnGoal ?? 0, gb: p.groundBalls ?? 0,
        foW: p.faceoffsWon ?? 0, foL: p.faceoffsLost ?? 0, saves: p.saves ?? 0, to: p.turnovers ?? 0, ct: p.causedTurnovers ?? 0,
      });
    }
    for (const k of Object.keys(players)) players[k].sort((a, b) => b.points - a.points || b.g1 - a.g1);
    const teams = {};
    for (const x of ts?.data?.items || []) {
      const code = x.teamId || x.officialId || x.team?.officialId;
      if (!code) continue;
      teams[code] = {
        goals: x.goals ?? null, assists: x.assists ?? null, groundBalls: x.groundBalls ?? null,
        faceoffsWon: x.faceoffsWon ?? null, faceoffsLost: x.faceoffsLost ?? null, faceoffPct: x.faceoffPct ?? null,
        clears: x.clears ?? null, clearAttempts: x.clearAttempts ?? null, powerPlayGoals: x.powerPlayGoals ?? null,
        causedTurnovers: x.causedTurnovers ?? null, turnovers: x.turnovers ?? null,
      };
    }
    if (!Object.keys(players).length && !Object.keys(teams).length) return send(res, 502, { error: 'empty' });
    return send(res, 200, { players, teams }, { 'Cache-Control': 'public, max-age=300' });
  }
  return { routes: { 'GET /x/pll/box': box } };
}
module.exports = { make };
