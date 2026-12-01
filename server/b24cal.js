// Build 24 (owner): subscribed calendar feed per followed team — no Calendar permission in the app.
//   GET /x/cal/<sport>/<league>/<teamId>.ics   e.g. /x/cal/soccer/eng.1/359.ics
// The app opens webcal://… so iOS Calendar subscribes; Calendar re-reads the feed on its own schedule
// (REFRESH-INTERVAL / X-PUBLISHED-TTL 3 h), so a rescheduled game moves by itself (stable UID per event).
// Past 60 days + every upcoming fixture ESPN lists for the team in that league; finished games carry the score.
'use strict';
const ESPN = 'https://site.api.espn.com/apis/site/v2/sports/';
const LEN = { soccer: 115, basketball: 150, football: 210, baseball: 190, hockey: 160, rugby: 110, 'australian-football': 150, cricket: 480, lacrosse: 150, volleyball: 120 };
const TXT = {
  en: { tbd: 'time to be confirmed', open: 'Open in i24 Sports', cal: '%s · i24 Sports' },
  ar: { tbd: 'الوقت لم يُحدَّد بعد', open: 'افتح في i24 Sports', cal: '%s · i24 Sports' },
  tr: { tbd: 'saat henüz belli değil', open: 'i24 Sports\'ta aç', cal: '%s · i24 Sports' },
  fr: { tbd: 'horaire à confirmer', open: 'Ouvrir dans i24 Sports', cal: '%s · i24 Sports' },
  es: { tbd: 'hora por confirmar', open: 'Abrir en i24 Sports', cal: '%s · i24 Sports' },
};

function make({ log = () => {} } = {}) {
  const cache = new Map();
  const stats = { calls: 0, built: 0, errors: 0 };
  const getJSON = async (u) => {
    const r = await fetch(u, { signal: AbortSignal.timeout(8000), headers: { 'user-agent': 'Mozilla/5.0 i24-relay', accept: 'application/json' } });
    if (!r.ok) throw new Error('HTTP ' + r.status); return r.json();
  };
  const esc = (s) => String(s || '').replace(/\\/g, '\\\\').replace(/;/g, '\\;').replace(/,/g, '\\,').replace(/\r?\n/g, '\\n');
  // RFC 5545 line folding at 75 octets.
  const fold = (line) => {
    const b = Buffer.from(line, 'utf8'); if (b.length <= 75) return line;
    const out = []; let cur = ''; let n = 0;
    for (const ch of line) { const l = Buffer.byteLength(ch); if (n + l > (out.length ? 74 : 75)) { out.push(cur); cur = ''; n = 0; } cur += ch; n += l; }
    out.push(cur); return out.join('\r\n ');
  };
  const dt = (d) => d.toISOString().replace(/[-:]/g, '').replace(/\.\d{3}/, '');
  const day = (d, tz) => new Intl.DateTimeFormat('en-CA', { timeZone: tz, year: 'numeric', month: '2-digit', day: '2-digit' }).format(d).replace(/-/g, '');

  async function events(lg, team) {
    const urls = [`${ESPN}${lg}/teams/${team}/schedule`];
    if (lg.startsWith('soccer/')) urls.push(`${ESPN}${lg}/teams/${team}/schedule?fixture=true`);
    const rs = await Promise.allSettled(urls.map(getJSON));
    const byId = new Map(); let name = null;
    for (const r of rs) {
      if (r.status !== 'fulfilled') continue;
      name = name || r.value?.team?.displayName;
      for (const e of r.value?.events || []) byId.set(String(e.id), e);
    }
    if (!byId.size && rs.every((r) => r.status === 'rejected')) throw new Error('upstream');
    return { name, list: [...byId.values()] };
  }

  async function build(sport, league, team, lang) {
    const lg = `${sport}/${league}`;
    const T = TXT[lang] || TXT.en;
    const { name, list } = await events(lg, team);
    const now = Date.now(), from = now - 60 * 86400000;
    const lines = ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//i24 Sports//Fixtures//EN', 'CALSCALE:GREGORIAN', 'METHOD:PUBLISH',
      'X-WR-CALNAME:' + esc(T.cal.replace('%s', name || 'Fixtures')), 'X-WR-TIMEZONE:UTC', 'REFRESH-INTERVAL;VALUE=DURATION:PT3H', 'X-PUBLISHED-TTL:PT3H'];
    const stamp = dt(new Date());
    for (const e of list) {
      const d = new Date(e.date); if (!isFinite(d) || d.getTime() < from) continue;
      const c = e.competitions?.[0] || {};
      const comp = c.competitors || [];
      const home = comp.find((x) => x.homeAway === 'home'), away = comp.find((x) => x.homeAway === 'away');
      const nm = (x) => x?.team?.shortDisplayName || x?.team?.displayName || '';
      const st = c.status?.type || e.status?.type || {};
      const done = st.completed === true || st.state === 'post';
      const sc = (x) => (x?.score && typeof x.score === 'object' ? x.score.displayValue : x?.score);
      let summary;
      if (sport === 'soccer' || sport === 'rugby') summary = done ? `${nm(home)} ${sc(home) ?? ''}–${sc(away) ?? ''} ${nm(away)}` : `${nm(home)} – ${nm(away)}`;
      else summary = done ? `${nm(away)} ${sc(away) ?? ''} @ ${nm(home)} ${sc(home) ?? ''}` : `${nm(away)} @ ${nm(home)}`;
      if (!home || !away) summary = e.name || e.shortName || 'Game';
      if (/postpon|cancel/i.test(st.name || '')) summary += ' (' + (st.shortDetail || st.description || 'postponed') + ')';
      const timeOk = c.timeValid !== false && e.timeValid !== false;
      const venue = c.venue?.fullName;
      const compName = e.seasonType?.name || e.league?.name || '';
      lines.push('BEGIN:VEVENT', `UID:${e.id}@i24i.com`, `DTSTAMP:${stamp}`);
      if (timeOk) {
        lines.push(`DTSTART:${dt(d)}`, `DTEND:${dt(new Date(d.getTime() + (LEN[sport] || 150) * 60000))}`);
      } else {
        const tz = sport === 'soccer' || sport === 'rugby' ? 'Europe/London' : 'America/New_York';   // the date the league itself gives
        lines.push(`DTSTART;VALUE=DATE:${day(d, tz)}`, `DTEND;VALUE=DATE:${day(new Date(d.getTime() + 86400000), tz)}`);
      }
      lines.push(fold('SUMMARY:' + esc(summary)));
      if (venue) lines.push(fold('LOCATION:' + esc(venue)));
      const desc = [compName, timeOk ? null : T.tbd, `${T.open}: i20sport://game?league=${lg}&event=${e.id}`].filter(Boolean).join('\n');
      lines.push(fold('DESCRIPTION:' + esc(desc)));
      lines.push('TRANSP:TRANSPARENT', 'END:VEVENT');
    }
    lines.push('END:VCALENDAR');
    return lines.join('\r\n') + '\r\n';
  }

  async function handle(p, url, req, res) {
    const m = /^\/x\/cal\/([a-z-]+)\/([\w.]+)\/(\d+)\.ics$/.exec(p);
    if (!m) return false;
    stats.calls++;
    const lang = (url.searchParams.get('lang') || 'en').slice(0, 2);
    const key = m.slice(1).join('/') + ':' + lang;
    let c = cache.get(key);
    try {
      if (!c || Date.now() - c.at > 30 * 60000) {
        const body = await build(m[1], m[2], m[3], lang); stats.built++;
        c = { at: Date.now(), body }; cache.set(key, c);
        if (cache.size > 3000) for (const [k, v] of cache) if (Date.now() - v.at > 3 * 3600000) cache.delete(k);
      }
    } catch (e) {
      stats.errors++; log('b24cal', key, e.message);
      if (!c) { res.writeHead(502, { 'content-type': 'text/plain' }); res.end('upstream error'); return true; }
    }
    res.writeHead(200, { 'content-type': 'text/calendar; charset=utf-8', 'cache-control': 'public, max-age=900',
      'content-disposition': `inline; filename="i24-${m[3]}.ics"` });
    res.end(req.method === 'HEAD' ? undefined : c.body);
    return true;
  }
  return { handle, stats, build };
}
module.exports = { make };
