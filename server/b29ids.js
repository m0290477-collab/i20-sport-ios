'use strict';
// Build 29 (owner item 9: every club must have a page): a generic club page for ANY free-data team id, so career
// clubs, transfer clubs and table rows outside the leagues the app scans (Serie B/C, lower divisions, other
// countries) open a real page instead of "team page not available".
//
//   GET /pp/team?id=<free-data team id>  → { id, name, shortName, country, league:{id,name}, color, crest,
//        coach:{id,name}|null, squad:[{group, players:[{id,name,shirt,pos,age,country,photo}]}],
//        last:[match], next:[match], table:{league, rows:[{id,name,crest,rank,played,w,d,l,gd,pts,me}]}|null,
//        venue:{name,city,capacity}|null }
//   match = { id, date (ISO), tournament, opponent, opponentId, opponentCrest, home (bool), score|null }
//
// Only fields the free data has are sent (nothing invented); missing parts are null / empty.
// Read through the relay's fetchJSON (which already falls back to the site's page data when the JSON API refuses)
// and its cache (20 min, like /pp/coach and /pp/venue).

function make({ fetchJSON, UA, FM, cached, send, clean }) {
  const crest = (id) => (id ? `https://images.fotmob.com/image_resources/logo/teamlogo/${id}.png` : null);
  const photo = (id) => (id ? `https://images.fotmob.com/image_resources/playerimages/${id}.png` : null);
  const iso = (s) => { const d = new Date(String(s || '')); return isNaN(d) ? null : d.toISOString(); };
  const num = (v) => { if (v === null || v === undefined || v === '') return null; const n = Number(v); return isFinite(n) ? n : null; };
  const GROUP = { keepers: 'Goalkeepers', defenders: 'Defenders', midfielders: 'Midfielders', attackers: 'Forwards' };

  function shape(id, t) {
    const d = t.details || {};
    const ov = t.overview || {};
    const sq = (t.squad && t.squad.squad) || ov.squad || [];
    let coach = null;
    const squad = [];
    for (const g of (Array.isArray(sq) ? sq : [])) {
      const members = g.members || [];
      if (g.title === 'coach') { const c = members[0]; if (c && c.id) coach = { id: String(c.id), name: c.name || '' }; continue; }
      const players = members.filter((m) => m && m.id && m.name).map((m) => ({
        id: String(m.id), name: m.name, shirt: m.shirtNumber != null ? String(m.shirtNumber) : null,
        pos: m.positionIdsDesc || (m.role && m.role.fallback) || null, age: num(m.age), country: m.cname || null, photo: photo(m.id),
      }));
      if (players.length) squad.push({ group: GROUP[g.title] || 'Squad', players });
    }
    const fx = (t.fixtures && t.fixtures.allFixtures && t.fixtures.allFixtures.fixtures) || [];
    const me = String(id);
    const match = (f) => {
      const home = String(f.home && f.home.id) === me;
      const opp = home ? f.away : f.home;
      const st = f.status || {};
      return { id: String(f.id), date: iso(st.utcTime), tournament: (f.tournament && f.tournament.name) || null,
        opponent: (opp && opp.name) || '', opponentId: opp && opp.id ? String(opp.id) : '', opponentCrest: crest(opp && opp.id), home,
        score: st.finished && st.scoreStr ? String(st.scoreStr).replace(/\s+/g, '') : null };
    };
    const last = fx.filter((f) => f.status && f.status.finished && !f.status.cancelled).slice(-6).reverse().map(match);
    const next = fx.filter((f) => f.status && !f.status.finished && !f.status.started && !f.status.cancelled).slice(0, 4).map(match);
    let table = null;
    const tb = Array.isArray(t.table) ? t.table[0] : null;
    // One table, or a league split into groups (Serie C Girone A/B/C …): the group this team is in.
    let all = tb && tb.data && tb.data.table && tb.data.table.all, tname = tb && tb.data && tb.data.leagueName;
    if (!Array.isArray(all) && tb && tb.data && Array.isArray(tb.data.tables)) {
      const g = tb.data.tables.find((x) => ((x.table && x.table.all) || []).some((r) => String(r.id) === me));
      if (g) { all = g.table.all; tname = [tb.data.leagueName, g.leagueName].filter(Boolean).join(' · '); }
    }
    if (Array.isArray(all) && all.length) {
      table = { league: tname || null, rows: all.map((r) => {
        const [gf, ga] = String(r.scoresStr || '').split('-').map((x) => parseInt(x, 10));
        return { id: String(r.id), name: r.name || r.shortName || '', crest: crest(r.id), rank: num(r.idx), played: num(r.played), w: num(r.wins), d: num(r.draws), l: num(r.losses),
          gd: num(r.goalConDiff) ?? (isFinite(gf) && isFinite(ga) ? gf - ga : null), pts: num(r.pts), me: String(r.id) === me };
      }) };
    }
    const v = ov.venue || {};
    const w = v.widget || {};
    const cap = ((v.statPairs || []).find((p) => /capacity/i.test(String(p[0]))) || [])[1];
    const venue = w.name ? { name: w.name, city: w.city || null, capacity: num(cap) } : null;
    const colors = d.teamColors || ov.teamColors || {};
    return {
      id: me, name: d.name || '', shortName: d.shortName || null, country: d.country || null,
      league: d.primaryLeagueId ? { id: String(d.primaryLeagueId), name: d.primaryLeagueName || null } : null,
      color: colors.darkMode || d.teamColor || null, crest: crest(me), coach, squad, last, next, table, venue,
    };
  }

  const routes = {
    'GET /pp/team': async (req, res, url) => {
      const id = clean(url.searchParams.get('id'), 12);
      if (!/^\d+$/.test(id)) return send(res, 400, { error: 'id' });
      try {
        const t = await cached('tm:' + id, 20 * 60000, () => fetchJSON(`${FM}/teams?id=${id}`, 10000, UA));
        if (!t || !t.details) return send(res, 404, { error: 'not found' });
        send(res, 200, shape(id, t), { 'Cache-Control': 'public, max-age=900' });
      } catch (e) { send(res, e.status || 502, { error: e.message }); }
    },
  };
  return { routes, shape };
}

module.exports = { make };
