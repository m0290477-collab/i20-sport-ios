'use strict';
// racing-gaps: the F1 classification detail ESPN's payload does not carry at all (no times, gaps,
// laps or points — the result column was empty for every driver). Two documented free sources,
// joined to the ESPN event by date, nil-tolerant throughout:
//   OpenF1  — session_result (position, race time / gap, laps, points, DNF/DNS/DSQ), drivers, grid.
//   Jolpica — the live Ergast mirror for qualifying Q1/Q2/Q3 (ergast.com itself is gone).
// NASCAR / IndyCar detail has no documented free API (nascar.com / indycar.com only) — not served.
const OF1 = 'https://api.openf1.org/v1';
const JOL = 'https://api.jolpi.ca/ergast/f1';

function make({ fetchJSON, send, log, UA }) {
  const cache = new Map();
  async function cached(key, ms, fn) {
    const c = cache.get(key);
    if (c && Date.now() - c.at < ms) return c.v;
    const v = await fn().catch(() => null);
    if (v) cache.set(key, { at: Date.now(), v });
    return v;
  }
  const fmtGap = (r) => {
    if (r.dsq) return 'DSQ';
    if (r.dns) return 'DNS';
    if (r.dnf) return 'DNF';
    if (r.position === 1) {
      const s = r.duration;
      if (s == null) return '';
      const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), ss = (s % 60).toFixed(3).padStart(6, '0');
      return h > 0 ? `${h}:${String(m).padStart(2, '0')}:${ss}` : `${m}:${ss}`;
    }
    const g = r.gap_to_leader;
    if (g == null || g === '') return '';
    return typeof g === 'number' ? `+${g.toFixed(3)}` : String(g);
  };
  async function result(req, res, url) {
    const date = url.searchParams.get('date') || '';
    if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) return send(res, 400, { error: 'date' });
    const out = await cached('f1res:' + date, 600000, async () => {
      const sessions = await fetchJSON(`${OF1}/sessions?year=${date.slice(0, 4)}&session_type=Race`, 9000, UA);
      if (!Array.isArray(sessions)) return null;
      const exact = sessions.find((x) => String(x.date_start || '').slice(0, 10) === date);
      const near = sessions.filter((x) => Math.abs(new Date(x.date_start) - new Date(date + 'T12:00:00Z')) < 36 * 3600e3)
        .sort((a, b) => Math.abs(new Date(a.date_start) - new Date(date)) - Math.abs(new Date(b.date_start) - new Date(date)))[0];
      const ses = exact || near;
      if (!ses) return null;
      const [res1, drivers, grid] = await Promise.all([
        fetchJSON(`${OF1}/session_result?session_key=${ses.session_key}`, 9000, UA).catch(() => null),
        fetchJSON(`${OF1}/drivers?session_key=${ses.session_key}`, 9000, UA).catch(() => null),
        fetchJSON(`${OF1}/starting_grid?session_key=${ses.session_key}`, 9000, UA).catch(() => null),
      ]);
      if (!Array.isArray(res1) || !res1.length) return null;
      const dmap = {}; for (const d of drivers || []) dmap[d.driver_number] = d;
      const gmap = {}; if (Array.isArray(grid)) for (const g of grid) gmap[g.driver_number] = g.position;
      const rows = res1.slice().sort((a, b) => a.position - b.position).map((r) => ({
        pos: r.position, name: dmap[r.driver_number]?.full_name || '', code: dmap[r.driver_number]?.name_acronym || '',
        team: dmap[r.driver_number]?.team_name || '', laps: r.number_of_laps ?? null,
        points: r.points ?? null, grid: gmap[r.driver_number] ?? null, gap: fmtGap(r),
      }));
      return { rows, circuit: ses.circuit_short_name || ses.location || '' };
    });
    if (!out) return send(res, 502, { error: 'no data' });
    return send(res, 200, out, { 'Cache-Control': 'public, max-age=300' });
  }
  async function quali(req, res, url) {
    const date = url.searchParams.get('date') || '';
    if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) return send(res, 400, { error: 'date' });
    const out = await cached('f1q:' + date, 3600000, async () => {
      const year = date.slice(0, 4);
      const sched = await fetchJSON(`${JOL}/${year}.json?limit=100`, 9000, UA);
      const races = sched?.MRData?.RaceTable?.Races || [];
      const target = new Date(date + 'T12:00:00Z').getTime();
      // The race whose Sunday is the asked date, else the next race within three days (qualifying
      // runs the day before the race; sprint weekends shuffle it a day earlier still).
      const race = races.find((r) => r.date === date)
        || races.filter((r) => { const d = new Date(r.date + 'T12:00:00Z').getTime() - target; return d > 0 && d <= 3 * 86400e3; })
          .sort((a, b) => new Date(a.date) - new Date(b.date))[0];
      if (!race) return null;
      const q = await fetchJSON(`${JOL}/${year}/${race.round}/qualifying.json`, 9000, UA);
      const list = q?.MRData?.RaceTable?.Races?.[0]?.QualifyingResults || [];
      if (!list.length) return null;
      return { rows: list.map((x) => ({ pos: +x.position, name: `${x.Driver.givenName} ${x.Driver.familyName}`, code: x.Driver.code || '', q1: x.Q1 || '', q2: x.Q2 || '', q3: x.Q3 || '' })) };
    });
    if (!out) return send(res, 502, { error: 'no data' });
    return send(res, 200, out, { 'Cache-Control': 'public, max-age=600' });
  }
  return { routes: { 'GET /x/f1/result': result, 'GET /x/f1/quali': quali } };
}
module.exports = { make };
