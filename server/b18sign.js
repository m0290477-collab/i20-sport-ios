'use strict';
// Build 18 (owner): new signings, worked out on the server for every sport; the phone only draws them.
//   GET /x/signings                       every player who joined a club in the last 30 days (soccer worldwide from
//                                         the transfer feed, NBA / WNBA / NFL / NHL / MLB from league transactions)
//   GET /x/signings/team?league=&team=&name=   one club's signings (same rows), for its team page
// Polled every 15 min (soccer: the newest feed pages until they are older than 35 days; US: league transactions).
// When a poll finds a signing that was not there before, every connected phone gets {type:"signings"} on the
// event stream and refreshes. Fields the free data does not carry are left out (never guessed).
const fs = require('fs');
const path = require('path');

const SITE = 'https://site.api.espn.com/apis/site/v2/sports';
const US = ['basketball/nba', 'basketball/wnba', 'football/nfl', 'hockey/nhl', 'baseball/mlb'];
const DAY = 86400000;
// b37 (owner: a club's Transfers tab covers the last 6 months, not one month): kept 190 days; the global feed
// (NEW badges) still shows 30 days, a club's own list 183 days with its departures.
const KEEP_DAYS = 190, SHOW_DAYS = 30, TEAM_DAYS = 183;
const NUM = { one: 1, two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8, nine: 9, ten: 10 };

function fold(s) {
  return String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9 ]/g, ' ').replace(/\s+/g, ' ').trim();
}

/// One sentence of an ESPN transaction → signings ({name, pos, from, years, term, value}) or [].
function parseSentence(s) {
  s = s.trim();
  let m, rest, how;
  if ((m = s.match(/^(?:Signed|Acquired|Claimed)\s+(.*)$/))) { rest = m[1]; how = s.split(' ')[0].toLowerCase(); }
  else if ((m = s.match(/^Agreed to terms with\s+(.*)$/i))) { rest = m[1]; how = 'signed'; }
  else return [];
  if (/^(?:the|a|an)\s/i.test(rest)) return [];
  // Who: "POS Name and POS Name" up to the clause that says how.
  rest = rest.replace(/\.\s*$/, '');
  const cut = rest.search(/\s(?:to (?:a|an|the|terms)\b|from\b|off waivers\b|on (?:a|an|the|minor|major|rest|two|ten|10|seven|practice|reserve)\b|in exch|for\b)|;|$/);
  const who = rest.slice(0, cut < 0 ? rest.length : cut);
  const tail = rest.slice(who.length);
  let from = null;
  if ((m = tail.match(/\bfrom (?:the )?([A-Z][\w.' -]+?)(?:'s? practice squad| in exch| for |\.|,|$)/))) from = m[1].trim();
  let years = null, term = null, value = null;
  if ((m = tail.match(/\b(\d+|one|two|three|four|five|six|seven|eight|nine|ten)-year\b/i))) years = NUM[m[1].toLowerCase()] || parseInt(m[1], 10) || null;
  if ((m = tail.match(/\b(two-way|10-day|ten-day|seven-day|rest-of-season(?: hardship)?|hardship|minor league|exhibit 10|player development|practice squad|active roster)\b/i))) term = m[1].toLowerCase();
  if ((m = tail.match(/\$\s?(\d+(?:\.\d+)?)\s?(million|m|billion|k)?/i))) value = '$' + m[1] + (m[2] ? (/^b/i.test(m[2]) ? 'B' : /^k/i.test(m[2]) ? 'K' : 'M') : '');
  if (how === 'claimed' && /off waivers/.test(tail)) term = term || 'waivers';
  const out = [];
  for (const part of who.split(/\s+and\s+|,\s*/)) {
    const p = part.trim().match(/^([A-Z0-9]{1,3}(?:\/[A-Z0-9]{1,3})?)\s+(.+)$/);
    const name = (p ? p[2] : part).trim();
    if (!name || name.split(' ').length < 2 || /\d/.test(name)) continue;
    out.push({ name, pos: p ? p[1] : null, from, years, term, value });
  }
  return out;
}

function make({ fetchJSON, UA_MC, FM, fmDate, findTeamId, sim, broadcast, log, dataDir, UA, fmLeague, tableRows, cached }) {
  const file = path.join(dataDir, 'b18signings.json');
  let state = { soccer: [], us: [], at: null };
  try { state = { ...state, ...JSON.parse(fs.readFileSync(file, 'utf8')) }; } catch {}
  const save = () => { try { fs.writeFileSync(file, JSON.stringify(state)); } catch (e) { log('signings save', e.message); } };
  const keyOf = (x) => [x.s, fold(x.n), x.to?.id || x.to?.name || ''].join('|');

  async function espn(url) {
    const ac = new AbortController(); const to = setTimeout(() => ac.abort(), 12000);
    try {
      const r = await fetch(url, { headers: { 'User-Agent': UA, Accept: 'application/json' }, signal: ac.signal });
      if (!r.ok) throw new Error('HTTP ' + r.status);
      return await r.json();
    } finally { clearTimeout(to); }
  }

  async function pollSoccer() {
    const since = Date.now() - KEEP_DAYS * DAY;
    const out = [];
    for (let page = 1; page <= 10; page++) {
      const j = await fetchJSON(`${FM}/transfers?page=${page}`, 12000, UA_MC);
      const list = j.transfers || [];
      let older = 0;
      for (const t of list) {
        const d = fmDate(t.transferDate); if (!d) continue;
        if (Date.parse(d) < since) { older++; continue; }
        if (t.contractExtension || !t.toClubId || String(t.toClubId) === '2') continue;   // 2 = "Free agent" (released)
        const ft = String(t.fee?.feeText || '').toLowerCase();
        const until = fmDate(t.toDate);
        out.push({
          s: 'soccer', n: t.name || '', pid: String(t.playerId || ''), pos: t.position?.label || null, d,
          to: { id: String(t.toClubId), name: t.toClubFullName || t.toClub || '', crest: `https://images.fotmob.com/image_resources/logo/teamlogo/${t.toClubId}.png` },
          from: t.fromClubId && String(t.fromClubId) !== '2'
            ? { id: String(t.fromClubId), name: t.fromClubFullName || t.fromClub || '', crest: `https://images.fotmob.com/image_resources/logo/teamlogo/${t.fromClubId}.png` }
            : null,
          fee: typeof t.fee?.value === 'number' && t.fee.value > 0 ? t.fee.value : null,
          free: /free/.test(ft) || null, loan: (!!t.onLoan || /loan/.test(ft)) || null,
          until: until ? until.slice(0, 10) : null,
        });
      }
      if (older * 2 > list.length || list.length < 50) break;   // the feed is newest first (roughly)
      await new Promise((r) => setTimeout(r, 1500));
    }
    return out;
  }

  // Build 19: the worldwide transfer feed answers 401 since 2026-11-30. Same free data from each club's own page
  // (players in, newest first) for the main leagues, at most every 6 h, one club every 1.5 s. Old rows stay.
  const SCAN = ['soccer/eng.1', 'soccer/esp.1', 'soccer/ita.1', 'soccer/ger.1', 'soccer/fra.1', 'soccer/eng.2', 'soccer/ned.1', 'soccer/por.1', 'soccer/usa.1', 'soccer/ksa.1'];
  async function pollSoccerTeams() {
    if (!fmLeague || !tableRows) return null;
    if (state.scanAt && Date.now() - Date.parse(state.scanAt) < 6 * 3600000) return null;
    const since = Date.now() - KEEP_DAYS * DAY;
    const out = [];
    for (const key of SCAN) {
      let rows = [];
      try { rows = tableRows(await fmLeague(key)); } catch (e) { log('signings scan league', key, e.message); continue; }
      for (const r of rows) {
        let t;
        try {
          const get = () => fetchJSON(`${FM}/teams?id=${r.id}`, 10000, UA_MC);
          t = cached ? await cached('tm:' + r.id, 20 * 60000, get) : await get();
        } catch (e) { log('signings scan team', r.id, e.message); await new Promise((z) => setTimeout(z, 1500)); continue; }
        for (const x of (t.transfers?.data?.['Players in'] || [])) {
          const d = fmDate(x.transferDate); if (!d || Date.parse(d) < since || x.contractExtension) continue;
          const ft = String(x.fee?.feeText || '').toLowerCase();
          const until = fmDate(x.toDate);
          out.push({
            s: 'soccer', n: x.name || '', pid: String(x.playerId || ''), pos: x.position?.label || null, d,
            to: { id: String(r.id), name: t.details?.name || r.name || '', crest: `https://images.fotmob.com/image_resources/logo/teamlogo/${r.id}.png` },
            from: x.fromClubId && String(x.fromClubId) !== '2'
              ? { id: String(x.fromClubId), name: x.fromClubFullName || x.fromClub || '', crest: `https://images.fotmob.com/image_resources/logo/teamlogo/${x.fromClubId}.png` }
              : null,
            fee: typeof x.fee?.value === 'number' && x.fee.value > 0 ? x.fee.value : null,
            free: /free/.test(ft) || null, loan: (!!x.onLoan || /loan/.test(ft)) || null,
            until: until ? until.slice(0, 10) : null,
          });
        }
        await new Promise((z) => setTimeout(z, 1500));
      }
    }
    state.scanAt = new Date().toISOString();
    return out;
  }

  async function pollUS() {
    const since = Date.now() - KEEP_DAYS * DAY;
    const out = [];
    for (const lg of US) {
      let j;
      try { j = await espn(`${SITE}/${lg}/transactions?limit=200`); } catch (e) { log('signings us', lg, e.message); continue; }
      for (const t of j.transactions || []) {
        const d = t.date ? new Date(t.date).toISOString() : null; if (!d || Date.parse(d) < since) continue;
        const team = t.team || {};
        const logo = (team.logos || []).find((l) => (l.rel || []).includes('dark'))?.href || team.logos?.[0]?.href || null;
        for (const sentence of String(t.description || '').split(/(?<!\b(?:St|Jr|Sr|Mr|Dr|[A-Z])\.)(?<=\.)\s+(?=[A-Z])/)) {
          for (const p of parseSentence(sentence)) {
            out.push({ s: lg, n: p.name, pos: p.pos, d, to: { id: String(team.id || ''), name: team.displayName || '', crest: logo },
              from: p.from ? { name: p.from } : null, years: p.years, term: p.term, value: p.value });
          }
        }
      }
      await new Promise((r) => setTimeout(r, 800));
    }
    return out;
  }

  function merge(old, fresh) {
    const byKey = new Map(old.map((x) => [keyOf(x), x]));
    let added = 0;
    for (const x of fresh) { const k = keyOf(x); if (!byKey.has(k)) added++; byKey.set(k, x); }
    const since = Date.now() - KEEP_DAYS * DAY;
    return { list: [...byKey.values()].filter((x) => Date.parse(x.d) >= since).sort((a, b) => Date.parse(b.d) - Date.parse(a.d)), added };
  }

  let running = false;
  async function poll() {
    if (running) return; running = true;
    let added = 0;
    try {
      try { const r = merge(state.soccer, await pollSoccer()); state.soccer = r.list; added += r.added; } catch (e) {
        log('signings soccer', e.message);
        try { const f = await pollSoccerTeams(); if (f) { const r = merge(state.soccer, f); state.soccer = r.list; added += r.added; } } catch (e2) { log('signings scan', e2.message); }
      }
      try { const r = merge(state.us, await pollUS()); state.us = r.list; added += r.added; } catch (e) { log('signings us', e.message); }
      state.at = new Date().toISOString();
      body = null; save();
      if (added > 0 && broadcast) broadcast({ type: 'signings', added });
    } finally { running = false; }
  }
  setTimeout(poll, 20000).unref();
  setInterval(poll, 15 * 60000).unref();

  const recent = (x) => Date.parse(x.d) >= Date.now() - SHOW_DAYS * DAY;
  const recentTeam = (x) => Date.parse(x.d) >= Date.now() - TEAM_DAYS * DAY;
  let body = null, bodyAt = 0;
  function all() {
    if (!body || Date.now() - bodyAt > 10 * 60000) {
      body = Buffer.from(JSON.stringify({ at: state.at, items: [...state.soccer, ...state.us].filter(recent) }));
      bodyAt = Date.now();
    }
    return body;
  }

  const routes = {
    'GET /x/signings': (req, res) => {
      const b = all();
      res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', 'Content-Length': b.length });
      res.end(b);
    },
    'GET /x/signings/team': async (req, res, url) => {
      const league = String(url.searchParams.get('league') || ''), team = String(url.searchParams.get('team') || '');
      const name = String(url.searchParams.get('name') || '').slice(0, 80);
      if (!/^[a-z\-]+\/[a-z0-9.\-]+$/.test(league)) { res.writeHead(400); res.end(); return; }
      let items = [];
      if (league.startsWith('soccer/')) {
        let fid = null;
        try { fid = await findTeamId(league, name); } catch {}
        const isTo = (c) => !!c && (fid ? c.id === String(fid) : !!name && sim(c.name, name) >= 0.8);
        items = state.soccer.filter(recentTeam).filter((x) => isTo(x.to) || isTo(x.from)).map((x) => (isTo(x.to) ? x : { ...x, out: true }));
      } else {
        items = state.us.filter(recentTeam).filter((x) => x.s === league && (x.to.id === team || x.from?.id === team))
          .map((x) => (x.to.id === team ? x : { ...x, out: true }));
      }
      items.sort((a, b) => Date.parse(b.d) - Date.parse(a.d));
      const b = Buffer.from(JSON.stringify({ at: state.at, items }));
      res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', 'Content-Length': b.length });
      res.end(b);
    },
  };
  return { routes, poll, parseSentence, state: () => state };
}

module.exports = { make, parseSentence, fold };
