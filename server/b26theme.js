// Build 26: seasonal / occasion themes, chosen on the server so they change by date without an app update.
//   GET /x/theme?lang=ar&region=SA&t=2026-12-01T09:30[&theme=ramadan][&intensity=light]
//     lang    app language (en | ar | tr | fr | es)
//     region  device region (ISO 3166 alpha-2), may be empty
//     t       the device's local wall-clock time (YYYY-MM-DDTHH:mm); without it the server's UTC time is used
//     theme   QA preview: return that theme whatever the date (christmas | newyear | ramadan | eidfitr | eidadha |
//             republic | superbowl | nbafinals | uclfinal | clasico); `intensity=light` forces the MENA version
//   ->  { v: 1, at, theme: { id, kind, start, end, zone, accent, decor, wordmark, intensity, greeting, icon } | null,
//         next: { id, start } | null, ttl }
//
// Who sees what (owner left the choice to us, 2026-11-30):
//   Ramadan, Eid al-Fitr, Eid al-Adha  -> app language ar / tr, or region in MENA / Türkiye
//   Christmas (Dec 1–30), New Year (Dec 31–Jan 2) -> everyone; Christmas is the lighter version in MENA
//   Turkish Republic Day (Oct 29)       -> app language tr or region TR
//   Super Bowl week, NBA Finals, UCL final week, El Clásico match day -> everyone
// Dates (verified 2026-11-30):
//   Umm al-Qura 1448 (ummulqura.org.sa annual reference + Umm al-Qura tables): 1 Ramadan = 8 Feb 2027 (29 days,
//   first night = evening of 7 Feb, last night = evening of 8 Mar), 1 Shawwal = 9 Mar 2027, 10 Dhu al-Hijjah = 16 May 2027.
//   Super Bowl LXI Sun 14 Feb 2027 (NFL operations calendar). UCL final Sat 5 Jun 2027, Madrid (UEFA.com).
//   NBA Finals June 2027: dates not published yet -> only on once ESPN lists "NBA Finals" games (Game 1 .. last game).
//   El Clásico: LaLiga MD35 Real Madrid–Barcelona 9 May 2027 + any other Barcelona–Real Madrid fixture ESPN lists
//   (Copa, Supercopa, Europe), from 18 h before kick-off to 6 h after.
'use strict';
const ESPN = 'https://site.api.espn.com/apis/site/v2/sports/';
const MENA = new Set(['AE', 'BH', 'DZ', 'EG', 'IQ', 'JO', 'KW', 'LB', 'LY', 'MA', 'OM', 'PS', 'QA', 'SA', 'SY', 'TN', 'YE', 'SD', 'MR', 'IR', 'DJ', 'KM', 'SO']);
const LANGS = ['en', 'ar', 'tr', 'fr', 'es'];

// Greetings in the 5 app languages.
const G = {
  christmas: { en: 'Merry Christmas', ar: 'عيد ميلاد مجيد', tr: 'Mutlu Noeller', fr: 'Joyeux Noël', es: '¡Feliz Navidad!' },
  christmasLight: { en: 'Happy holidays', ar: 'أطيب التمنيات بموسم الأعياد', tr: 'İyi bayramlar, mutlu tatiller', fr: 'Bonnes fêtes', es: '¡Felices fiestas!' },
  newyear: (y) => ({ en: `Happy New Year ${y}`, ar: `سنة جديدة سعيدة ${y}`, tr: `Mutlu yıllar ${y}`, fr: `Bonne année ${y}`, es: `¡Feliz año nuevo ${y}!` }),
  ramadan: { en: 'Ramadan Kareem', ar: 'رمضان كريم', tr: 'Hayırlı Ramazanlar', fr: 'Ramadan Moubarak', es: 'Ramadán Kareem' },
  eidfitr: { en: 'Eid Mubarak', ar: 'عيد فطر مبارك', tr: 'Ramazan Bayramınız mübarek olsun', fr: 'Aïd Moubarak', es: '¡Eid Mubarak!' },
  eidadha: { en: 'Eid al-Adha Mubarak', ar: 'عيد أضحى مبارك', tr: 'Kurban Bayramınız mübarek olsun', fr: 'Aïd el-Kébir Moubarak', es: '¡Feliz Eid al-Adha!' },
  republic: { en: 'Happy Republic Day, Türkiye', ar: 'عيد جمهورية سعيد لتركيا', tr: 'Cumhuriyet Bayramımız kutlu olsun!', fr: 'Bonne fête de la République, Türkiye', es: '¡Feliz Día de la República, Turquía!' },
  superbowl: { en: 'Super Bowl LXI week', ar: 'أسبوع السوبر بول', tr: 'Super Bowl haftası', fr: 'Semaine du Super Bowl', es: 'Semana del Super Bowl' },
  nbafinals: { en: 'The NBA Finals are on', ar: 'نهائيات NBA انطلقت', tr: 'NBA Finalleri başladı', fr: 'Les Finales NBA sont lancées', es: 'Llegan las Finales de la NBA' },
  uclfinal: { en: 'Champions League final week · Madrid', ar: 'أسبوع نهائي دوري أبطال أوروبا · مدريد', tr: 'Şampiyonlar Ligi finali haftası · Madrid', fr: 'Semaine de la finale de la Ligue des champions · Madrid', es: 'Semana de la final de la Champions · Madrid' },
  clasico: { en: 'It’s El Clásico day', ar: 'اليوم يوم الكلاسيكو', tr: 'Bugün El Clásico günü', fr: 'C’est jour de Clásico', es: 'Hoy hay Clásico' },
};

// Look per kind: accent colours (hex), the Home particle layer, the wordmark decoration, the opt-in icon.
const LOOK = {
  christmas: { accent: { primary: 'E8443A', secondary: '2FA36B', glow: 'FFFFFF' }, decor: 'snow', wordmark: 'santa', icon: 'AppIcon-Winter' },
  christmasLight: { accent: { primary: 'BFD9F2', secondary: '2FA36B', glow: 'FFFFFF' }, decor: 'snow', wordmark: 'sparkle', icon: 'AppIcon-Winter' },
  newyear: { accent: { primary: 'F5C451', secondary: 'B98CFF', glow: 'FFE7A3' }, decor: 'confetti', wordmark: 'fireworks', icon: null },
  ramadan: { accent: { primary: 'E8C36A', secondary: '1E6F73', glow: 'FFD98A' }, decor: 'lanterns', wordmark: 'crescent', icon: 'AppIcon-Ramadan' },
  eidfitr: { accent: { primary: 'E8C36A', secondary: '3FB8A0', glow: 'FFE3A0' }, decor: 'stars', wordmark: 'crescent', icon: 'AppIcon-Ramadan' },
  eidadha: { accent: { primary: 'E8C36A', secondary: '3FB8A0', glow: 'FFE3A0' }, decor: 'stars', wordmark: 'crescent', icon: 'AppIcon-Ramadan' },
  republic: { accent: { primary: 'E30A17', secondary: 'FFFFFF', glow: 'FF6B6B' }, decor: 'confetti', wordmark: 'ribbon', icon: null },
  superbowl: { accent: { primary: 'D9B45A', secondary: '4E7BD9', glow: 'FFE3A0' }, decor: 'confetti', wordmark: 'trophy', icon: null },
  nbafinals: { accent: { primary: 'D9B45A', secondary: 'F07A2B', glow: 'FFE3A0' }, decor: 'confetti', wordmark: 'trophy', icon: null },
  uclfinal: { accent: { primary: 'D9DEE8', secondary: '3557C9', glow: 'FFFFFF' }, decor: 'stars', wordmark: 'trophy', icon: null },
  clasico: { accent: { primary: 'D4AF37', secondary: 'F3E2A6', glow: 'FFE7A3' }, decor: 'none', wordmark: 'gold', icon: null },
};

// Fixed calendar windows, in the device's local wall-clock time (inclusive start, exclusive end).
// rank: lower wins when two overlap.  aud: who sees it.
const FIXED = [
  { id: 'christmas-2026', kind: 'christmas', start: '2026-12-01T00:00', end: '2026-12-31T00:00', rank: 7, aud: 'all' },
  { id: 'newyear-2027', kind: 'newyear', year: 2027, start: '2026-12-31T00:00', end: '2027-01-03T00:00', rank: 3, aud: 'all' },
  // Ramadan 1448: first night (evening of 7 Feb, first tarawih) to the last night (evening of 8 Mar, the eve of Eid).
  { id: 'ramadan-1448', kind: 'ramadan', start: '2027-02-07T17:00', end: '2027-03-09T00:00', rank: 2, aud: 'muslim' },
  { id: 'eidfitr-1448', kind: 'eidfitr', start: '2027-03-09T00:00', end: '2027-03-12T00:00', rank: 1, aud: 'muslim' },
  { id: 'eidadha-1448', kind: 'eidadha', start: '2027-05-16T00:00', end: '2027-05-20T00:00', rank: 1, aud: 'muslim' },
  { id: 'superbowl-lxi', kind: 'superbowl', start: '2027-02-08T00:00', end: '2027-02-15T12:00', rank: 5, aud: 'all' },
  { id: 'uclfinal-2027', kind: 'uclfinal', start: '2027-05-31T00:00', end: '2027-06-06T12:00', rank: 5, aud: 'all' },
  { id: 'republic-2027', kind: 'republic', start: '2027-10-28T13:00', end: '2027-10-30T00:00', rank: 4, aud: 'tr' },
  { id: 'christmas-2027', kind: 'christmas', start: '2027-12-01T00:00', end: '2027-12-31T00:00', rank: 7, aud: 'all' },
  { id: 'newyear-2028', kind: 'newyear', year: 2028, start: '2027-12-31T00:00', end: '2028-01-03T00:00', rank: 3, aud: 'all' },
];
const PREVIEW = { christmas: 'christmas-2026', newyear: 'newyear-2027', ramadan: 'ramadan-1448', eidfitr: 'eidfitr-1448', eidadha: 'eidadha-1448', republic: 'republic-2027', superbowl: 'superbowl-lxi', uclfinal: 'uclfinal-2027' };

const pad = (n) => String(n).padStart(2, '0');
const wall = (d) => `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}T${pad(d.getUTCHours())}:${pad(d.getUTCMinutes())}`;

function make({ log = () => {} } = {}) {
  const stats = { calls: 0, previews: 0, errors: 0, dyn: null };
  const getJSON = async (u, ms = 7000) => {
    const r = await fetch(u, { signal: AbortSignal.timeout(ms), headers: { 'user-agent': 'Mozilla/5.0 i24-relay', accept: 'application/json' } });
    if (!r.ok) throw new Error('HTTP ' + r.status); return r.json();
  };

  // Dynamic windows (absolute UTC): El Clásico match days and the NBA Finals, refreshed every 6 h.
  let dyn = { at: 0, list: [] }, busy = null;
  async function refreshDyn() {
    const list = [];
    try {
      const d = await getJSON(`${ESPN}soccer/all/teams/83/schedule?fixture=true`);
      const d2 = await getJSON(`${ESPN}soccer/all/teams/83/schedule`).catch(() => ({ events: [] }));
      const seen = new Set();
      for (const e of [...(d.events || []), ...(d2.events || [])]) {
        const ids = (e.competitions?.[0]?.competitors || []).map((c) => String(c.id));
        const ko = Date.parse(e.date);
        if (!ids.includes('86') || !Number.isFinite(ko) || seen.has(e.id)) continue;
        seen.add(e.id);
        list.push({ id: 'clasico-' + new Date(ko).toISOString().slice(0, 10), kind: 'clasico', s: ko - 18 * 3600e3, e: ko + 6 * 3600e3, rank: 6, aud: 'all' });
      }
    } catch (err) { stats.errors++; log('b26theme clasico', err.message); }
    // Fixed fallback for the league Clásico (in case ESPN is down): 9 May 2027, 21:00 CEST = 19:00 UTC (time TBC).
    if (!list.some((x) => x.id === 'clasico-2027-05-09')) {
      const ko = Date.parse('2027-05-09T19:00:00Z');
      list.push({ id: 'clasico-2027-05-09', kind: 'clasico', s: ko - 18 * 3600e3, e: ko + 6 * 3600e3, rank: 6, aud: 'all' });
    }
    // NBA Finals: scan the playoff days ESPN lists late May – end of June (only in that season window).
    const now = Date.now(), y = new Date(now).getUTCFullYear();
    const from = Date.UTC(y, 4, 25), to = Date.UTC(y, 5, 30);
    if (now > from - 14 * 86400e3 && now < to) {
      const games = [];
      for (let t = from; t <= to; t += 86400e3) {
        const ds = new Date(t).toISOString().slice(0, 10).replace(/-/g, '');
        try {
          const sb = await getJSON(`${ESPN}basketball/nba/scoreboard?dates=${ds}`, 5000);
          for (const e of sb.events || []) {
            const h = (e.competitions?.[0]?.notes || []).map((n) => n.headline || '').join(' ');
            if (/NBA Finals/i.test(h)) games.push({ at: Date.parse(e.date), done: !!e.status?.type?.completed, series: e.competitions?.[0]?.series });
          }
        } catch (err) { /* a missing day is fine */ }
      }
      if (games.length) {
        games.sort((a, b) => a.at - b.at);
        list.push({ id: `nbafinals-${y}`, kind: 'nbafinals', s: games[0].at - 30 * 3600e3, e: games[games.length - 1].at + 10 * 3600e3, rank: 5, aud: 'all' });
      }
    }
    dyn = { at: Date.now(), list };
    stats.dyn = { at: new Date().toISOString(), n: list.length, ids: list.map((x) => x.id) };
  }
  const ensureDyn = () => {
    if (Date.now() - dyn.at < 6 * 3600e3) return Promise.resolve();
    if (!busy) busy = refreshDyn().finally(() => { busy = null; });
    return dyn.at ? Promise.resolve() : Promise.race([busy, new Promise((r) => setTimeout(r, 2500))]);
  };

  function audience(lang, region) {
    const mena = MENA.has(region);
    return {
      muslim: lang === 'ar' || lang === 'tr' || mena || region === 'TR',
      tr: lang === 'tr' || region === 'TR',
      light: mena || (!region && lang === 'ar'),
    };
  }
  const allowed = (w, a) => w.aud === 'all' || (w.aud === 'muslim' && a.muslim) || (w.aud === 'tr' && a.tr);

  function shape(w, a, lang, forceLight) {
    let key = w.kind;
    const light = forceLight || (w.kind === 'christmas' && a.light);
    if (w.kind === 'christmas' && light) key = 'christmasLight';
    const look = LOOK[key];
    const gr = typeof G[key] === 'function' ? G[key](w.year || 2027) : G[key];
    const fixed = typeof w.start === 'string';
    return {
      id: w.id, kind: w.kind,
      start: fixed ? w.start : new Date(w.s).toISOString(), end: fixed ? w.end : new Date(w.e).toISOString(),
      zone: fixed ? 'local' : 'utc',
      accent: look.accent, decor: look.decor, wordmark: look.wordmark,
      intensity: light ? 'light' : 'full',
      greeting: gr, text: gr[lang] || gr.en,
      icon: look.icon,
    };
  }

  function pick(nowWall, nowUTC, a) {
    const live = [];
    for (const w of FIXED) if (allowed(w, a) && nowWall >= w.start && nowWall < w.end) live.push(w);
    for (const w of dyn.list) if (allowed(w, a) && nowUTC >= w.s && nowUTC < w.e) live.push(w);
    live.sort((x, y) => x.rank - y.rank);
    const upcoming = FIXED.filter((w) => allowed(w, a) && w.start > nowWall).sort((x, y) => (x.start < y.start ? -1 : 1));
    return { cur: live[0] || null, next: upcoming[0] || null };
  }

  const routes = {
    'GET /x/theme': async (req, res, url) => {
      stats.calls++;
      const q = url.searchParams;
      const lang = LANGS.includes(String(q.get('lang') || '').slice(0, 2)) ? String(q.get('lang')).slice(0, 2) : 'en';
      const region = String(q.get('region') || '').toUpperCase().replace(/[^A-Z]/g, '').slice(0, 2);
      const t = String(q.get('t') || '');
      const nowUTC = Date.now();
      const nowWall = /^\d{4}-\d\d-\d\dT\d\d:\d\d/.test(t) ? t.slice(0, 16) : wall(new Date(nowUTC));
      const a = audience(lang, region);
      const preview = String(q.get('theme') || '').toLowerCase();
      const forceLight = q.get('intensity') === 'light';
      let body;
      try {
        await ensureDyn();
        if (preview) {
          stats.previews++;
          let w = PREVIEW[preview] ? FIXED.find((x) => x.id === PREVIEW[preview]) : dyn.list.find((x) => x.kind === preview);
          if (!w && (preview === 'nbafinals' || preview === 'clasico')) {
            const s = nowUTC - 3600e3; w = { id: preview + '-preview', kind: preview, s, e: s + 86400e3, rank: 5, aud: 'all' };
          }
          body = { v: 1, at: new Date().toISOString(), preview: true, theme: w ? shape(w, a, lang, forceLight) : null, next: null, ttl: 60 };
        } else {
          const { cur, next } = pick(nowWall, nowUTC, a);
          body = { v: 1, at: new Date().toISOString(), theme: cur ? shape(cur, a, lang, false) : null,
            next: next ? { id: next.id, kind: next.kind, start: next.start } : null, ttl: 3 * 3600 };
        }
        res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': preview ? 'no-store' : 'public, max-age=900' });
        res.end(JSON.stringify(body));
      } catch (err) {
        stats.errors++; log('b26theme', err.message);
        res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
        res.end(JSON.stringify({ v: 1, at: new Date().toISOString(), theme: null, next: null, ttl: 600 }));
      }
    },
    'GET /x/theme/stats': (req, res) => { res.writeHead(200, { 'Content-Type': 'application/json' }); res.end(JSON.stringify(stats)); },
  };
  return { routes, stats, _pick: pick, _audience: audience, _refresh: refreshDyn };
}
module.exports = { make, FIXED };
