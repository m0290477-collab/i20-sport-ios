'use strict';
// Build 19 (owner 2026-11-30): official match highlight videos + publisher headlines, $0, no keys.
// Build 20 media fix (2026-11-30): videos/news came back empty for most teams.
//   - Channel RSS only carries a channel's newest 15 uploads, mostly Shorts, so a game or a club scrolled out
//     within hours (PL's channel doesn't post per-match highlights at all). Now: the channel's long-form uploads
//     playlist (UULF…, no Shorts) + YouTube's public search page, keeping only results from the league's official
//     channel or the club's own verified channel (club channels are found by name and remembered).
//   - ESPN RSS answers 403 to the server's IP, so NBA/NFL/NHL/MLB news was empty. Now CBS Sports, Yahoo Sports,
//     RealGM (NBA), ProFootballTalk (NFL), Sky Sports + BBC (soccer); nickname / city / short-name matching;
//     /x/news?league= with no team = league top headlines.
//
//   GET /x/videos?league=&home=&away=&kickoff=<ISO>   official league/club YouTube uploads for one game
//   GET /x/videos?league=&team=                       recent official uploads about one club
//   GET /x/news?league=&team=&team2=&player=          publisher RSS headlines naming the team / player (≤8, 10 days)
//   GET /x/news?league=                               league top headlines (≤8, 10 days)
//   GET /embed?v=<id>                                 the official YouTube embed player from our own https page
// Fast media (2026-11-30): publisher RSS + league YouTube channel feeds are polled every 30–60 s (jittered) with
// conditional requests (ETag / If-Modified-Since, body-hash short-circuit), per-host backoff on 429/5xx/network;
// YouTube WebSub (pubsubhubbub.appspot.com, free) pushes official-channel uploads within seconds. New items go out
// on /events as {type:'news'|'video'} and land in:
//   GET /x/news/latest?league=&limit=&since=          newest publisher headlines (no team needed), newest first
//   GET /x/videos/latest?league=&limit=&since=        newest official league-channel uploads (no Shorts), newest first
//   GET /x/media/stats                                poll health + measured delay (first seen − published)
//   GET|POST /x/websub                                WebSub verification / notifications
// Google News links are resolved to the publisher's own URL when Google answers (cached), else left as is.
// Nothing is downloaded or re-hosted: the app plays YouTube's own player; news opens the publisher's page.
// Every list is empty (never guessed) when nothing matches.
// Thumbs (2026-11-30, owner: no photo-less cards): every RSS image shape is read (media:content / media:thumbnail /
// media:group, enclosure image/*, itunes:image, first real <img> in description / content:encoded), the largest wins,
// known small CDN sizes are upgraded (BBC ichef 240 → 976, WordPress ?w= → 1200, NY Post's encoded paths). An item
// still without one gets its article page read once (og:image / twitter:image / JSON-LD image; ≤512 KB, 5 s,
// 4 at a time), remembered per URL (LRU + /data/thumbs.json). Only https absolute URLs. An item with no image is not
// listed in /x/news, /x/news/latest nor pushed on /events. /x/news and /x/videos with no team/home/away/player = the
// league's latest (same as /latest).

const https = require('https');
const crypto = require('crypto'); const zlib = require('zlib'); const fs = require('fs'); const path = require('path');
const UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15';

// Official league channels (verified ids).
const CH = {
  PL: 'UCG5qGWdu8nIRZqJ_GgDwQ-w', LALIGA: 'UCTv-XvfzLX3i4IGWAm4sbmA', SERIEA: 'UCBJeMCIeLQos7wacox4hmLQ',
  LIGUE1: 'UCQsH5XtIc9hONE1BQjucM0g', MLS: 'UCSZbXT5TLLW_i-5W8FZpFsg', UEFA: 'UCyGa1YEx9ST66rYrJTGIKOw',
  FIFA: 'UCpcTrCXblq78GZrTUTLWeBw', NBA: 'UCWJ2lWNubArHWmf3FIHbfcQ', NFL: 'UCDVYQ4Zhbm3S2dlz7P1GBDg',
  NHL: 'UCqFMzb-4AUf6WAIbl132QKA', MLB: 'UCoLrcjPV5PbUrUyXq5mjc_A',
  RSL: 'UCqXAWrjSgLb0EPa_icPt-pw',   // 2026-12-01: Saudi Pro League (b30saudi.js)
};
const LEAGUE_CH = {
  'soccer/eng.1': [CH.PL], 'soccer/esp.1': [CH.LALIGA], 'soccer/ita.1': [CH.SERIEA], 'soccer/fra.1': [CH.LIGUE1], 'soccer/ger.1': [],   // ger.1: club channels only (no verified league id yet)
  'soccer/usa.1': [CH.MLS], 'soccer/uefa.champions': [CH.UEFA], 'soccer/uefa.europa': [CH.UEFA], 'soccer/uefa.europa.conf': [CH.UEFA],
  'soccer/fifa.world': [CH.FIFA], 'basketball/nba': [CH.NBA], 'football/nfl': [CH.NFL], 'hockey/nhl': [CH.NHL], 'baseball/mlb': [CH.MLB],
  'soccer/ksa.1': [CH.RSL],
};
// Build 25 (owner: "every team must have videos"): verified rights-holder / broadcaster channels whose uploads count as
// official highlights for any league (matched by the channel's exact name AND YouTube's verified badge).
// Build 25d: the US rights-holder whose highlight uploads usually allow embedding (a search word, not a filter).
const BCAST_HINT = { 'soccer/eng.1': 'NBC Sports', 'soccer/ita.1': 'CBS Sports Golazo', 'soccer/uefa.champions': 'CBS Sports Golazo', 'soccer/uefa.europa': 'CBS Sports Golazo',
  'soccer/esp.1': 'ESPN FC', 'soccer/ger.1': 'ESPN FC', 'soccer/fra.1': 'beIN SPORTS USA', 'soccer/usa.1': 'MLS', 'basketball/nba': 'NBA', 'hockey/nhl': 'NHL', 'football/nfl': 'NFL', 'baseball/mlb': 'MLB' };
const BROADCAST = /^(espn fc|espn|espn deportes|espn brasil|cbs sports golazo|cbs sports|cbs sports hq|paramount\+|nbc sports|peacock|tnt sports|tnt sports br|sky sports|sky sports football|sky sports premier league|sky sport|bt sport|dazn|dazn football|dazn españa|dazn espana|dazn italia|dazn deutschland|dazn france|dazn uefa women's champions league|uefa women's champions league|uefa|fox soccer|fox sports|fox sports mx|tudn|tudn usa|univision deportes|telemundo deportes|bein sports|bein sports usa|bein sports france|movistar plus\+|canal\+ sport|canal+ sport|optus sport|apple tv|mls|nwsl|wnba|ncaa|big ten network|acc digital network|sec network|nba|nfl|nhl|mlb|liga mx|liga bbva mx|ligue 1 mcdonald's|bundesliga|eredivisie|liga portugal|liga portugal betclic|roshn saudi league|ssc|shahid|ssc sports|thmanyah sports|thmanyah|ثمانية|رياضة ثمانية|espn nl|ziggo sport|eredivisie|sport tv|canal 11|liga portugal betclic|barclays wsl|wsl|the fa wsl|adobe women's fa cup|fifa)$/i;
const WOMEN_LG = /(wchampions|women|womens|nwsl|wnba|fem|\.w\.|^soccer\/eng\.w|wsl|liga\.f|ncaaw|wbb|\bw$)/i;
const WOMEN_TXT = /\b(women|womens|women's|ladies|femenino|femenil|femení|feminine|féminine|feminin|féminin|frauen|femminile|vrouwen|feminino|uwcl|wsl|nwsl|wnba|liga f|d1 arkema|w\.?s\.?l)\b/i;
// Words that help YouTube search land on the official uploads.
const LEAGUE_WORD = {
  'soccer/eng.1': 'Premier League', 'soccer/esp.1': 'LALIGA', 'soccer/ita.1': 'Serie A', 'soccer/fra.1': 'Ligue 1', 'soccer/ger.1': 'Bundesliga', 'soccer/usa.1': 'MLS',
  'soccer/uefa.champions': 'Champions League', 'soccer/uefa.europa': 'Europa League', 'soccer/uefa.europa.conf': 'Conference League',
  'soccer/fifa.world': 'FIFA', 'basketball/nba': 'NBA', 'football/nfl': 'NFL', 'hockey/nhl': 'NHL', 'baseball/mlb': 'MLB',
  'soccer/ksa.1': 'Saudi Pro League',
};
// Publisher feeds per sport (free syndication; headline + link + feed thumbnail only). All answer 200 from the VPS
// (checked 2026-11-30); ESPN (403), NBA.com/NHL.com/MLB.com/Guardian (403/404) do not.
const NEWS = {
  soccer: [['BBC Sport', 'https://feeds.bbci.co.uk/sport/football/rss.xml'], ['Sky Sports', 'https://www.skysports.com/rss/12040'],
    ['CBS Sports', 'https://www.cbssports.com/rss/headlines/soccer/'],
    // 2026-11-30: league-specific publishers so LaLiga / Serie A screens don't depend on Google News (429s the VPS)
    ['Football España', 'https://www.football-espana.net/feed', ['soccer/esp.1']], ['Football Italia', 'https://football-italia.net/feed/', ['soccer/ita.1']],
    // 2026-11-30 (aliases pass): Bundesliga / Ligue 1 clubs had no publisher naming them; FourFourTwo for wider club coverage
    ['Bulinews', 'https://bulinews.com/rss.xml', ['soccer/ger.1']], ['Get French Football News', 'https://www.getfootballnewsfrance.com/feed/', ['soccer/fra.1']],
    ['FourFourTwo', 'https://www.fourfourtwo.com/feeds.xml']],
  // Build 27 (owner IMG_9080: NBA stories under NCAA Men's Basketball): these feeds are one league each.
  basketball: [['CBS Sports', 'https://www.cbssports.com/rss/headlines/nba/', ['basketball/nba']], ['Yahoo Sports', 'https://sports.yahoo.com/nba/rss/', ['basketball/nba']],
    ['RealGM', 'https://www.realgm.com/rss/wiretap/0/0.xml', ['basketball/nba']], ['ClutchPoints', 'https://clutchpoints.com/nba/feed', ['basketball/nba']]],
  football: [['CBS Sports', 'https://www.cbssports.com/rss/headlines/nfl/', ['football/nfl']], ['Yahoo Sports', 'https://sports.yahoo.com/nfl/rss/', ['football/nfl']],
    ['ProFootballTalk', 'https://profootballtalk.nbcsports.com/feed/', ['football/nfl']], ['ClutchPoints', 'https://clutchpoints.com/nfl/feed', ['football/nfl']]],
  hockey: [['CBS Sports', 'https://www.cbssports.com/rss/headlines/nhl/', ['hockey/nhl']], ['Yahoo Sports', 'https://sports.yahoo.com/nhl/rss/', ['hockey/nhl']]],
  baseball: [['CBS Sports', 'https://www.cbssports.com/rss/headlines/mlb/', ['baseball/mlb']], ['Yahoo Sports', 'https://sports.yahoo.com/mlb/rss/', ['baseball/mlb']]],
};
// League words for ranking soccer headlines on a league's general News screen.
const LEAGUE_KW = {
  'soccer/eng.1': ['premier league'], 'soccer/esp.1': ['la liga', 'laliga'], 'soccer/ita.1': ['serie a'], 'soccer/fra.1': ['ligue 1'], 'soccer/ger.1': ['bundesliga'],
  'soccer/usa.1': ['mls', 'mls cup'], 'soccer/uefa.champions': ['champions league'], 'soccer/uefa.europa': ['europa league'],
  'soccer/uefa.europa.conf': ['conference league'], 'soccer/fifa.world': ['world cup'],
  // Build 27: US college + pro words (a story must name the league, a team of it, or come from its own feed)
  'basketball/mens-college-basketball': ['college basketball', 'ncaa tournament', 'march madness', 'final four', 'ncaa men s basketball', 'ncaab'],
  'basketball/womens-college-basketball': ['women s college basketball', 'ncaaw', 'women s final four'],
  'football/college-football': ['college football', 'cfp', 'college football playoff', 'heisman', 'ncaaf'],
  'basketball/nba': ['nba'], 'basketball/wnba': ['wnba'], 'football/nfl': ['nfl'], 'hockey/nhl': ['nhl'], 'baseball/mlb': ['mlb'],
};
// Google News search as a last resort when publisher feeds name a team fewer than 3 times. Its feed terms say
// "personal, non-commercial use"; flip to false to drop it.
const GNEWS_FALLBACK = true;
// …and only from established sports publishers (Google News also surfaces betting sites and content farms).
const GNEWS_OK = /^(espn|espn fc|bbc|bbc sport|sky sports|the athletic|the new york times|nytimes|reuters|associated press|ap news|the guardian|cbs sports|yahoo sports|nbc sports|fox sports|usa today|usa today sports|la times|los angeles times|sb nation|bleacher report|sports illustrated|si\.com|the independent|the telegraph|mirror|evening standard|marca|as\.com|as english|diario as|mundo deportivo|sport|goal|goal\.com|football espana|football italia|get french football news|l'equipe|le parisien|la gazzetta dello sport|kicker|mlssoccer\.com|mls|nba\.com|nba|nfl\.com|nfl|nhl\.com|nhl|mlb\.com|mlb|the ringer|the score|thescore|sportsnet|tsn|cbc sports|edmonton journal|the hockey news|pro football talk|profootballtalk|ny post|new york post|ny post sports|washington post|boston globe|chicago tribune|san francisco chronicle|the mercury news|dallas morning news|houston chronicle|miami herald|philadelphia inquirer|nj\.com|arsenal\.com|manchester evening news|liverpool echo|football london|90min|fourfourtwo|transfermarkt|onefootball|real madrid cf|fc barcelona|uefa\.com|uefa|fifa|premier league|laliga|serie a|ligue 1)$/i;

const fold = (s) => String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()
  .replace(/&amp;/g, '&').replace(/[^a-z0-9& ]/g, ' ').replace(/\s+/g, ' ').trim();
// Team names: one index for every team the app covers (ESPN names + common names, accent-insensitive) — teamalias.js.
const TA = require('./teamalias');
// 2026-12-01: Saudi Pro League clubs are also named in Arabic ("ملخص مباراة الاتحاد 1 × 0 نيوم") — b30saudi.js.
const SA = require('./b30saudi');
const aliases = (name, league) => TA.aliases(name, league);
const mentions = (text, name, league) => TA.mentions(text, name, league) || SA.mentionsAr(text, (TA.resolve(name, league) || {}).display || name);
/// A player: full name, or the surname when the item also names the player's team.
function mentionsPlayer(text, name, teams, league) {
  const t = ' ' + fold(text) + ' '; const f = fold(name); if (!f) return false;
  if (t.includes(' ' + f + ' ')) return true;
  const last = f.split(' ').pop();
  return last.length >= 4 && f.includes(' ') && t.includes(' ' + last + ' ') && teams.some((tm) => mentions(text, tm, league));
}
const unx = (s) => String(s || '').replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, '$1').replace(/&amp;/g, '&').replace(/&quot;/g, '"').replace(/&#39;|&apos;|&#x27;/g, "'")
  .replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(+n)).replace(/&#x([0-9a-f]+);/gi, (_, n) => String.fromCodePoint(parseInt(n, 16))).trim();

/// ISO-8601 UTC exactly as before (Date#toISOString, e.g. 2026-11-30T17:48:13.000Z), or null.
const isoZ = (v) => { if (v == null || v === '') return null; const d = typeof v === 'number' ? new Date(v) : new Date(String(v)); return isNaN(d) ? null : d.toISOString(); };

// ── thumbnails ──────────────────────────────────────────────────────────────────────────────────────────────────
const attr = (tag, name) => { const m = tag.match(new RegExp('\\b' + name + '\\s*=\\s*("([^"]*)"|\'([^\']*)\')', 'i')); return m ? unx(m[2] != null ? m[2] : m[3]) : null; };
const BAD_IMG = /(\b|_)(1x1|pixel|spacer|blank|favicon|sprite|placeholder|default[-_]?(image|thumb|og)|logo)(\b|_|\.)|\.svg(\?|$)|\.gif(\?|$)|gravatar\.com|\/avatars?\//i;
const AD_HOST = /doubleclick|googlesyndication|actionnetwork\.com|switchboard\.|adsrvr|amazon-adsystem/i;
/// https + absolute (relative resolved against `base`), else null.
function httpsAbs(u, base) {
  if (!u) return null;
  try { const x = new URL(String(u).trim(), base || undefined); return x.protocol === 'https:' && x.hostname.includes('.') ? x.href : null; } catch { return null; }
}
/// Known small CDN sizes → ~1200 px where the URL format allows it.
function upgradeImg(u) {
  if (!u) return u;
  let x = u;
  // NY Post / WordPress VIP sometimes percent-encode the whole path + query in feeds.
  if (/^https:\/\/[^/]*nypost\.com\/wp-content%2F/i.test(x)) { try { const i = x.indexOf('/wp-content'); x = x.slice(0, i) + decodeURIComponent(x.slice(i)); } catch {} }
  x = x.replace(/[?&]$/, '');
  // BBC ichef: /ace/standard/240/ → 976 (largest standard rendition)
  x = x.replace(/^(https:\/\/ichef\.bbci\.co\.uk\/(?:ace\/(?:standard|ws)|news))\/(\d{2,3})\//, (m, a, w) => (+w < 976 ? `${a}/976/` : m));
  // Sky (365dm): /768x432/ etc. → /1600x900/
  x = x.replace(/^(https:\/\/e\d\.365dm\.com\/\d\d\/\d\d)\/(\d{3})x(\d{3})\//, (m, a) => `${a}/1600x900/`);
  // WordPress / Jetpack / VIP (?w= / ?resize=) incl. NY Post, NBC Sports (PFT)
  try {
    const p = new URL(x);
    if (/(^|\.)(nypost\.com|wp\.com|wordpress\.com|nbcsports\.com|profootballtalk\.nbcsports\.com)$/i.test(p.hostname) || /\/wp-content\/uploads\//.test(p.pathname)) {
      const w = +p.searchParams.get('w');
      if (p.searchParams.has('resize') || p.searchParams.has('fit')) { p.searchParams.delete('resize'); p.searchParams.delete('fit'); p.searchParams.delete('h'); p.searchParams.set('w', '1200'); }
      else if (/nypost\.com$/i.test(p.hostname) || (w && w < 1200)) { p.searchParams.delete('h'); p.searchParams.set('w', '1200'); }
      x = p.href;
    }
  } catch {}
  return x;
}
/// Every image an RSS <item> carries, largest first. Returns the best https URL or null.
function feedThumb(i, base) {
  const c = [];
  const add = (u, w, h, pri) => {
    const a = httpsAbs(u, base); if (!a || BAD_IMG.test(a) || AD_HOST.test(a)) return;
    w = +w || 0; h = +h || 0;
    if ((w && w < 120) || (h && h < 90)) return;            // icons, avatars, tracking pixels
    if (w && h && (w / h > 3.2 || h / w > 2.5)) return;      // banners / skyscrapers (ads)
    c.push({ u: a, w: w || pri, pri });
  };
  for (const m of i.matchAll(/<media:(content|thumbnail)\b[^>]*>/gi)) {
    const t = m[0]; const type = attr(t, 'type') || ''; const med = attr(t, 'medium') || '';
    if (/^(video|audio)/i.test(type) || /^(video|audio)$/i.test(med)) continue;
    add(attr(t, 'url'), attr(t, 'width'), attr(t, 'height'), m[1].toLowerCase() === 'content' ? 700 : 400);
  }
  for (const m of i.matchAll(/<enclosure\b[^>]*>/gi)) { const t = m[0]; if (/^image\//i.test(attr(t, 'type') || '') || /\.(jpe?g|png|webp)(\?|$)/i.test(attr(t, 'url') || '')) add(attr(t, 'url'), 0, 0, 650); }
  for (const m of i.matchAll(/<itunes:image\b[^>]*>/gi)) add(attr(m[0], 'href'), 0, 0, 300);
  // first real <img> inside description / content:encoded (CDATA or entity-escaped)
  for (const tag of ['content:encoded', 'description']) {
    const body = unx((i.match(new RegExp('<' + tag + '>([\\s\\S]*?)<\\/' + tag + '>')) || [])[1] || '');
    for (const m of body.matchAll(/<img\b[^>]*>/gi)) {
      const t = m[0]; const st = attr(t, 'style') || '';
      const w = attr(t, 'width') || (st.match(/width:\s*(\d+)px/) || [])[1]; const h = attr(t, 'height') || (st.match(/height:\s*(\d+)px/) || [])[1];
      const n = c.length; add(attr(t, 'data-crop-orig-src') || attr(t, 'src') || attr(t, 'data-src'), w, h, 350);
      if (c.length > n) break;
    }
  }
  if (!c.length) return null;
  c.sort((a, b) => (b.w - a.w) || (b.pri - a.pri));
  return upgradeImg(c[0].u);
}
/// Original-size Yahoo (zenfs) files are multi-MB; the article page's og:image is a 1200 px rendition — prefer it.
const wantsPage = (thumb) => !thumb || /^https:\/\/media\.zenfs\.com\//.test(thumb);
/// og:image / twitter:image / JSON-LD image from an article page.
function pageImage(html, base) {
  const head = html.slice(0, 600000);
  const meta = {};
  for (const m of head.matchAll(/<meta\b[^>]*>/gi)) {
    const t = m[0]; const k = (attr(t, 'property') || attr(t, 'name') || attr(t, 'itemprop') || '').toLowerCase(); const v = attr(t, 'content');
    if (k && v && !meta[k]) meta[k] = v;
  }
  const order = ['og:image:secure_url', 'og:image', 'og:image:url', 'twitter:image', 'twitter:image:src', 'image', 'thumbnailurl'];
  for (const k of order) { const u = httpsAbs(meta[k], base); if (u && !BAD_IMG.test(u)) return upgradeImg(u); }
  for (const m of head.matchAll(/<script[^>]*application\/ld\+json[^>]*>([\s\S]*?)<\/script>/gi)) {
    let j; try { j = JSON.parse(m[1].trim()); } catch { continue; }
    const pick = (o, d = 0) => {
      if (!o || d > 6) return null;
      if (typeof o === 'string') return null;
      if (Array.isArray(o)) { for (const x of o) { const r = pick(x, d + 1); if (r) return r; } return null; }
      if (o.image) { const im = o.image; const u = typeof im === 'string' ? im : Array.isArray(im) ? (typeof im[0] === 'string' ? im[0] : im[0] && (im[0].url || im[0].contentUrl)) : (im.url || im.contentUrl); if (u) return u; }
      if (o['@graph']) return pick(o['@graph'], d + 1);
      return null;
    };
    const u = httpsAbs(pick(j), base); if (u && !BAD_IMG.test(u)) return upgradeImg(u);
  }
  return null;
}

function make({ log = () => {}, broadcast = () => {}, dataDir = null, onThumb = () => {}, clips = null } = {}) {
  const cache = new Map(); const inflight = new Map();
  let isUnpRef = () => false;   // set once the unplayable list exists (Build 25d)
  /// Cached with in-flight sharing; a failure is remembered for `negTtl` (no hammering a 403) and an old value is served instead.
  /// `gen` (optional): the entry is stale as soon as the source generation moves (a polled feed got a new item).
  async function cached(key, ttl, fn, negTtl = 5 * 60000, gen) {
    const c = cache.get(key);
    if (c && (gen === undefined || c.gen === gen) && Date.now() - c.at < (c.err ? negTtl : ttl)) { if (c.err) throw c.err; return c.v; }
    // Stale-while-revalidate: a value under 6 h old is answered at once and refreshed in the background.
    const swr = c && !c.err && Date.now() - c.at < 6 * 3600000;
    if (inflight.has(key)) return swr ? c.v : inflight.get(key);
    const p = (async () => {
      try { const v = await fn(); cache.set(key, { at: Date.now(), v, gen }); if (cache.size > 1500) cache.delete(cache.keys().next().value); return v; }
      catch (e) { if (c && !c.err) { cache.set(key, { at: Date.now() - ttl + negTtl, v: c.v, gen }); return c.v; } cache.set(key, { at: Date.now(), err: e }); throw e; }
      finally { inflight.delete(key); }
    })();
    inflight.set(key, p);
    if (swr) { p.catch(() => {}); return c.v; }
    return p;
  }
  /// GET with a big header budget (YouTube's headers overflow fetch's 16 KB limit).
  function get(url, ms = 9000, headers = {}) {
    return new Promise((resolve, reject) => {
      const req = https.get(url, { maxHeaderSize: 262144, headers: { 'User-Agent': UA, 'Accept-Language': 'en-US,en;q=0.9', ...headers } }, (r) => {
        if (r.statusCode >= 300 && r.statusCode < 400 && r.headers.location) { r.resume(); return resolve(get(new URL(r.headers.location, url).href, ms, headers)); }
        let b = ''; r.setEncoding('utf8'); r.on('data', (d) => { b += d; if (b.length > 4e6) req.destroy(new Error('too big')); });
        r.on('end', () => (r.statusCode === 200 ? resolve(b) : reject(Object.assign(new Error('HTTP ' + r.statusCode), { status: r.statusCode }))));
      });
      req.setTimeout(ms, () => req.destroy(new Error('timeout'))); req.on('error', reject);
    });
  }


  // ── fast upstream layer ───────────────────────────────────────────────────────────────────────────────────
  const hosts = new Map();   // host → { until, fails, last }
  const hostOf = (u) => { try { return new URL(u).host; } catch { return ''; } };
  const blockedUntil = (u) => { const h = hosts.get(hostOf(u)); return h && h.until > Date.now() ? h.until : 0; };
  function hostFail(u, why, retryAfter) {
    const k = hostOf(u); const h = hosts.get(k) || { fails: 0 }; h.fails++; h.last = String(why);
    const ra = Number(retryAfter); const base = ra > 0 ? Math.min(ra, 1800) * 1000 : Math.min(15 * 60000, 30000 * 2 ** (h.fails - 1));
    h.until = Date.now() + base * (0.85 + Math.random() * 0.3); hosts.set(k, h);
    if (h.fails <= 3 || h.fails % 10 === 0) log('b21 backoff', k, why, Math.round(base / 1000) + 's', 'x' + h.fails);
  }
  const hostOk = (u) => { const k = hostOf(u); if (hosts.has(k)) hosts.delete(k); };
  /// Conditional GET (If-None-Match / If-Modified-Since), gzip, ≤3 redirects. Resolves { status, body, etag, lm, retryAfter }.
  function cget(url, prev = {}, ms = 8000, extra = {}, hops = 0) {
    return new Promise((resolve, reject) => {
      const headers = { 'User-Agent': UA, 'Accept-Language': 'en-US,en;q=0.9', 'Accept-Encoding': 'gzip', ...extra };
      if (prev.etag) headers['If-None-Match'] = prev.etag;
      if (prev.lm) headers['If-Modified-Since'] = prev.lm;
      const req = https.get(url, { maxHeaderSize: 262144, headers }, (r) => {
        if (r.statusCode >= 300 && r.statusCode < 400 && r.statusCode !== 304 && r.headers.location && hops < 3) {
          r.resume(); return resolve(cget(new URL(r.headers.location, url).href, prev, ms, extra, hops + 1));
        }
        const chunks = []; let n = 0;
        r.on('data', (d) => { chunks.push(d); n += d.length; if (n > 4e6) req.destroy(new Error('too big')); });
        r.on('end', () => {
          let buf = Buffer.concat(chunks);
          try { if (/gzip/i.test(r.headers['content-encoding'] || '')) buf = zlib.gunzipSync(buf); } catch (e) { return reject(e); }
          resolve({ status: r.statusCode, body: buf.toString('utf8'), etag: r.headers.etag || null, lm: r.headers['last-modified'] || null, retryAfter: r.headers['retry-after'] });
        });
      });
      req.setTimeout(ms, () => req.destroy(new Error('timeout'))); req.on('error', reject);
    });
  }
  const sha = (x) => crypto.createHash('sha1').update(x).digest('base64url');
  // Build 41: stories our lists handed out (link → item), so /x/article reads only those (not an open fetcher).
  const known = new Map();
  function b41Know(n) { if (!n || !n.link) return; known.delete(n.link); known.set(n.link, { title: n.title, source: n.source, published: n.published, thumb: n.thumb, desc: n.desc, seen: Date.now() });
    while (known.size > 8000) known.delete(known.keys().next().value); }
  const metaMem = new Map();   // link → Promise<{desc, image, title, published}|null>
  /// og:description / og:image / og:title / article:published_time of the article page (head only, ≤512 KB, 5 s).
  function pageMeta(link) {
    if (metaMem.has(link)) return metaMem.get(link);
    const p = (async () => {
      if (!/^https:\/\//.test(link) || /^https:\/\/news\.google\.com\//.test(link) || blockedUntil(link)) return null;
      const html = await new Promise((resolve) => {
        const go = (u, hops) => {
          const req = https.get(u, { maxHeaderSize: 262144, headers: { 'User-Agent': UA, Accept: 'text/html,application/xhtml+xml', 'Accept-Language': 'en-US,en;q=0.9', 'Accept-Encoding': 'gzip' } }, (r) => {
            if (r.statusCode >= 300 && r.statusCode < 400 && r.headers.location && hops < 3) { r.resume(); return go(new URL(r.headers.location, u).href, hops + 1); }
            if (r.statusCode !== 200) { r.resume(); return resolve(''); }
            const z = /gzip/i.test(r.headers['content-encoding'] || '') ? r.pipe(zlib.createGunzip()) : r;
            let b = ''; z.setEncoding('utf8');
            z.on('data', (d) => { b += d; if (b.length > 512 * 1024 || /<\/head>/i.test(d)) { req.destroy(); resolve(b); } });
            z.on('end', () => resolve(b)); z.on('error', () => resolve(b));
          });
          req.setTimeout(5000, () => { req.destroy(); resolve(''); }); req.on('error', () => resolve(''));
        };
        go(link, 0);
      });
      if (!html) return null;
      const meta = (names) => { for (const nm of names) {
        const re1 = new RegExp(`<meta[^>]+(?:property|name)=["']${nm}["'][^>]*content=["']([^"']*)["']`, 'i');
        const re2 = new RegExp(`<meta[^>]+content=["']([^"']*)["'][^>]*(?:property|name)=["']${nm}["']`, 'i');
        const m = html.match(re1) || html.match(re2); if (m && m[1].trim()) return unx(m[1]).replace(/&#(\d+);/g, (_, c) => String.fromCodePoint(+c)).trim(); } return ''; };
      return { desc: meta(['og:description', 'twitter:description', 'description']), image: pageImage(html, link), title: meta(['og:title', 'twitter:title']), published: meta(['article:published_time']) };
    })().catch(() => null);
    metaMem.set(link, p); while (metaMem.size > 3000) metaMem.delete(metaMem.keys().next().value);
    return p;
  }
  // Build 41: the feed's own summary for the app's article page (plain text; nothing written by us). Empty when it only
  // repeats the headline or is a "read more" stub.
  function cleanDesc(d, title) {
    let x = String(d || '').replace(/<[^>]+>/g, ' ').replace(/&nbsp;/g, ' ').replace(/\s+/g, ' ').trim();
    x = x.replace(/\s*(\[(…|\.\.\.)\]|(continue|read) (reading|more)\b.*|the post .* appeared first on .*)$/i, '').trim();
    if (x.length < 25 || fold(x).startsWith(fold(title || '').slice(0, 80)) && x.length <= String(title || '').length + 10) return '';
    return x.slice(0, 600);
  }

  // ── article-page images (og:image …), fetched once per URL ─────────────────────────────────────────────────
  const THUMBS_FILE = dataDir && path.join(dataDir, 'thumbs.json');
  const pimg = new Map();   // link → { u: url|null, at }
  try { if (THUMBS_FILE && fs.existsSync(THUMBS_FILE)) for (const [k, v] of Object.entries(JSON.parse(fs.readFileSync(THUMBS_FILE, 'utf8')))) pimg.set(k, v); } catch {}
  let pimgDirty = false;
  const pimgSave = () => { if (!pimgDirty || !THUMBS_FILE) return; pimgDirty = false;
    try { const tmp = THUMBS_FILE + '.tmp'; fs.writeFileSync(tmp, JSON.stringify(Object.fromEntries([...pimg].slice(-6000)))); fs.renameSync(tmp, THUMBS_FILE); } catch (e) { log('b22 thumbs save', e.message); } };
  setInterval(pimgSave, 60000).unref?.();
  const tstats = { fetched: 0, found: 0, none: 0, errors: 0, queued: 0 };
  const pimgGet = (link) => { const e = pimg.get(link); if (!e) return undefined;
    if (e.u) return e.u; return Date.now() - e.at < 6 * 3600000 ? null : undefined; };   // a miss is retried after 6 h
  const pimgPut = (link, u) => { pimg.delete(link); pimg.set(link, { u: u || null, at: Date.now() }); while (pimg.size > 6000) pimg.delete(pimg.keys().next().value); pimgDirty = true; gen.thumb++; };
  let active = 0; const queue = [];
  const slot = () => new Promise((r) => { if (active < 4) { active++; r(); } else queue.push(r); });
  const release = () => { const n = queue.shift(); if (n) n(); else active--; };
  const pending = new Map();
  /// The article page's image for `link` (cached; one fetch per URL ever, misses retried after 6 h).
  function pageThumb(link) {
    const c = pimgGet(link); if (c !== undefined) return Promise.resolve(c);
    if (pending.has(link)) return pending.get(link);
    if (!/^https:\/\//.test(link) || /^https:\/\/news\.google\.com\//.test(link)) return Promise.resolve(null);
    if (blockedUntil(link)) return Promise.resolve(null);
    tstats.queued++;
    const p = (async () => {
      await slot();
      try {
        const html = await new Promise((resolve, reject) => {
          const go = (u, hops) => {
            const req = https.get(u, { maxHeaderSize: 262144, headers: { 'User-Agent': UA, Accept: 'text/html,application/xhtml+xml', 'Accept-Language': 'en-US,en;q=0.9', 'Accept-Encoding': 'gzip' } }, (r) => {
              if (r.statusCode >= 300 && r.statusCode < 400 && r.headers.location && hops < 3) { r.resume(); return go(new URL(r.headers.location, u).href, hops + 1); }
              if (r.statusCode !== 200) { r.resume(); return reject(Object.assign(new Error('HTTP ' + r.statusCode), { status: r.statusCode })); }
              const z = /gzip/i.test(r.headers['content-encoding'] || '') ? r.pipe(zlib.createGunzip()) : r;
              let b = ''; z.setEncoding('utf8');
              z.on('data', (d) => { b += d; if (b.length > 512 * 1024 || /<\/head>/i.test(d)) { req.destroy(); resolve(b); } });
              z.on('end', () => resolve(b)); z.on('error', () => resolve(b));
            });
            req.setTimeout(5000, () => req.destroy(new Error('timeout'))); req.on('error', (e) => reject(e));
          };
          go(link, 0);
        });
        tstats.fetched++;
        const u = pageImage(html, link); pimgPut(link, u); u ? tstats.found++ : tstats.none++; return u;
      } catch (e) {
        tstats.errors++;
        if (e.status === 429 || e.status >= 500) hostFail(link, e.status);
        pimgPut(link, null); return null;
      } finally { release(); pending.delete(link); }
    })();
    pending.set(link, p); return p;
  }
  /// Give a news item its best image (feed → page). Mutates `n.thumb`; resolves to it (or null).
  async function enrich(n) {
    if (n.thumb && !wantsPage(n.thumb)) return n.thumb;
    let link = n.link;
    if (/^https:\/\/news\.google\.com\//.test(link)) { link = await gnResolve(link); if (link !== n.link) n.link = link; }
    const u = await pageThumb(link);
    if (u) n.thumb = u;
    return n.thumb || null;
  }
  /// Enrich a list, waiting at most `ms` (the rest finish in the background and land on the next read).
  async function enrichAll(items, ms) {
    const all = Promise.all(items.map((n) => enrich(n).catch(() => null)));
    await Promise.race([all, new Promise((r) => setTimeout(r, ms))]);
    return items;
  }
  /// Cached page image applied synchronously (no fetch).
  const applyCached = (n) => { if (wantsPage(n.thumb)) { const c = pimgGet(n.link); if (c) n.thumb = c; } return n; };

  // Polled feeds. A feed's first good read only primes it (nothing is "new" at boot); later reads push what is new.
  const polled = new Map();   // url → feed state
  const gen = { news: 0, yt: 0, thumb: 0 };
  const stats = { delays: [], pushed: { news: 0, video: 0 }, websub: { notes: 0, bad: 0, verified: {}, last: [] }, started: null };
  const seenNews = new Map();  // fold(title)|link → first-seen ms (across feeds: one story, one push)
  const seenVid = new Map();   // videoId → { at, via }
  const ytExtra = new Map();   // channelId → Map(videoId → item) (WebSub arrivals the cached feed has not caught up with)
  const trim = (m, n) => { while (m.size > n) m.delete(m.keys().next().value); };
  const sportLeagues = (sport) => Object.keys(LEAGUE_WORD).filter((l) => l.startsWith(sport + '/'));
  const chLeagues = (cid) => Object.keys(LEAGUE_CH).filter((l) => LEAGUE_CH[l].includes(cid));
  function recordDelay(kind, src, it, via) {
    const pub = Date.parse(it.published || ''); if (!Number.isFinite(pub)) return;
    const d = Math.round((Date.now() - pub) / 1000); if (d > 6 * 3600 || d < -600) return;   // older = a re-dated story, not a new one
    stats.delays.push({ kind, src, title: String(it.title).slice(0, 90), published: it.published, seen: isoZ(Date.now()), delaySec: d, via });
    if (stats.delays.length > 200) stats.delays.shift();
  }
  const toClients = (leagues) => (c) => !c.leagues || c.leagues.size === 0 || leagues.some((l) => c.leagues.has(l));

  function parseNews(src, x) {
    return [...x.matchAll(/<item[\s>]([\s\S]*?)<\/item>/g)].map((m) => {
      const i = m[1];
      const link = unx((i.match(/<link>([\s\S]*?)<\/link>/) || [])[1]);
      const source = unx((i.match(/<source[^>]*>([\s\S]*?)<\/source>/) || [])[1]).replace(/\s+/g, ' ') || src;
      let title = unx((i.match(/<title>([\s\S]*?)<\/title>/) || [])[1]).replace(/\s+/g, ' ');
      if (source !== src && title.endsWith(' - ' + source)) title = title.slice(0, -(source.length + 3));
      return { title, desc: unx((i.match(/<description>([\s\S]*?)<\/description>/) || [])[1]).replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').slice(0, 300),
        link, source, published: isoZ(unx((i.match(/<pubDate>([\s\S]*?)<\/pubDate>/) || i.match(/<dc:date>([\s\S]*?)<\/dc:date>/) || [])[1])),
        thumb: feedThumb(i, link) };
    }).filter((n) => n.title && /^https:\/\//.test(n.link) && !/\/(sounds|iplayer|programmes|betting)\//.test(n.link)
      && !/latest .*news from|wiretap$|^(live|watch live)\b/i.test(n.title)).map(applyCached);
  }
  function parseYT(cid, x) {
    const channel = unx((x.match(/<author>\s*<name>([\s\S]*?)<\/name>/) || [])[1]);
    return [...x.matchAll(/<entry>([\s\S]*?)<\/entry>/g)].map((m) => {
      const e = m[1];
      return { videoId: (e.match(/<yt:videoId>([\w-]+)<\/yt:videoId>/) || [])[1], title: unx((e.match(/<title>([\s\S]*?)<\/title>/) || [])[1]),
        published: (e.match(/<published>([^<]+)<\/published>/) || [])[1], channel, channelId: cid, exact: true,
        thumb: (e.match(/<media:thumbnail url="([^"]+)"/) || [])[1] || null, desc: unx((e.match(/<media:description>([\s\S]*?)<\/media:description>/) || [])[1]).slice(0, 400) };
    }).filter((v) => v.videoId && v.title);
  }
  const newsKey = (n) => fold(n.title).slice(0, 60);
  const pubNews = (n, f) => (b41Know(n), { id: sha(n.link).slice(0, 12), title: n.title, link: n.link, source: n.source, published: isoZ(n.published), thumb: n.thumb, desc: cleanDesc(n.desc, n.title),
    sport: f.sport, seen: n.seen ? isoZ(n.seen) : null });
  const LIVEISH = /🔴|\blive\b|livestream|watchalong|premiere/i;
  const pubVid = (v) => ({ videoId: v.videoId, title: v.title, published: v.published, channel: v.channel, channelId: v.channelId, leagues: chLeagues(v.channelId),
    thumb: v.thumb || `https://i.ytimg.com/vi/${v.videoId}/hqdefault.jpg`, seen: seenVid.get(v.videoId) ? isoZ(seenVid.get(v.videoId).at) : null });
  const videoOk = (v) => !SHORTISH.test(v.title + ' ' + (v.desc || '')) && !LIVEISH.test(v.title);

  function ingestNews(f, items) {
    const now = Date.now(); const fresh = [];
    for (const n of items) {
      const k = newsKey(n);
      if (!seenNews.has(k)) { seenNews.set(k, now); if (f.primed) fresh.push(n); }
      n.seen = seenNews.get(k);
    }
    trim(seenNews, 4000);
    f.items = items; f.primed = true;
    // every item gets its image looked up once (cached per URL), so the lists fill without waiting on a request
    for (const n of items) if (wantsPage(n.thumb)) enrich(n).catch(() => {});
    if (!fresh.length) return;
    gen.news++;
    for (const n of fresh) recordDelay('news', f.src, n, 'poll');
    (async () => {
      for (const n of fresh) {
        if (Date.now() - Date.parse(n.published || 0) > 36 * 3600000) continue;   // an old story re-surfacing is not news
        if (!(await Promise.race([enrich(n).catch(() => null), new Promise((r) => setTimeout(() => r(n.thumb || null), 8000))]))) { stats.pushed.noThumb = (stats.pushed.noThumb || 0) + 1; continue; }
        stats.pushed.news++;
        broadcast({ type: 'news', sport: f.sport, leagues: sportLeagues(f.sport), item: pubNews(n, f) }, toClients(sportLeagues(f.sport)));
      }
    })().catch((e) => log('b22 push', e.message));
    log('b21 news +' + fresh.length, f.src, f.sport);
  }
  async function ingestVideos(cid, items, via, primed) {
    const fresh = [];
    for (const v of items) {
      if (!seenVid.has(v.videoId)) { seenVid.set(v.videoId, { at: Date.now(), via }); if (primed) fresh.push(v); }
    }
    trim(seenVid, 6000);
    if (!fresh.length) return;
    gen.yt++;
    for (const v of fresh) {
      recordDelay('video', v.channel || cid, v, via);
      if (!videoOk(v) || Date.now() - Date.parse(v.published || 0) > 2 * 864e5) continue;
      if ((await embeddable(v.videoId)) === false) continue;
      stats.pushed.video++;
      broadcast({ type: 'video', leagues: chLeagues(cid), item: pubVid(v) }, toClients(chLeagues(cid)));
    }
    log('b21 video +' + fresh.length, via, cid);
  }

  async function pollOne(f) {
    const until = blockedUntil(f.url); if (until) return until - Date.now() + 500;
    if (f.slowUntil > Date.now()) return f.slowUntil - Date.now();
    f.polls++; const t0 = Date.now();
    try {
      const r = await cget(f.url, f, 8000);
      f.ms = Date.now() - t0; f.last = r.status; f.at = Date.now();
      if (r.status === 304) { f.n304++; hostOk(f.url); return null; }
      if (r.status === 429 || r.status >= 500) { f.errors++; hostFail(f.url, r.status, r.retryAfter); return blockedUntil(f.url) - Date.now() + 500; }
      if (r.status !== 200) { f.errors++; f.slowUntil = Date.now() + 10 * 60000; return null; }   // 403 / 404: this url only, slowly
      hostOk(f.url); f.ok = Date.now(); f.etag = r.etag; f.lm = r.lm;
      const h = sha(r.body); if (h === f.hash) { f.same++; return null; }
      f.hash = h; f.n200++;
      if (f.kind === 'news') ingestNews(f, parseNews(f.src, r.body));
      else { const items = parseYT(f.cid, r.body); f.items = items; const was = f.primed; f.primed = true; await ingestVideos(f.cid, items, 'poll', was); }
    } catch (e) { f.errors++; f.last = e.message; hostFail(f.url, e.message); return blockedUntil(f.url) - Date.now() + 500; }
    return null;
  }
  let running = false;
  function schedule(f, wait) {
    clearTimeout(f.timer);
    f.timer = setTimeout(async () => {
      const w = await pollOne(f).catch(() => null);
      schedule(f, w != null ? Math.max(w, 5000) : f.every[0] + Math.random() * (f.every[1] - f.every[0]));
    }, wait);
    if (f.timer.unref) f.timer.unref();
  }
  function addFeed(o) {
    if (polled.has(o.url)) return polled.get(o.url);
    const f = { items: [], primed: false, polls: 0, n200: 0, n304: 0, same: 0, errors: 0, etag: null, lm: null, hash: null, at: 0, ok: 0, slowUntil: 0, ...o };
    polled.set(f.url, f); return f;
  }
  for (const [sport, list] of Object.entries(NEWS)) for (const [src, url, leagues] of list) addFeed({ url, kind: 'news', src, sport, leagues: leagues || null, every: [30000, 60000] });
  const ytUrl = (cid) => `https://www.youtube.com/feeds/videos.xml?playlist_id=UULF${cid.slice(2)}`;
  for (const cid of new Set(Object.values(CH))) addFeed({ url: ytUrl(cid), kind: 'yt', cid, src: cid, every: [45000, 60000] });
  const kick = (cid, ms) => { const f = polled.get(ytUrl(cid)); if (f && running) schedule(f, ms); };

  // ── YouTube WebSub ────────────────────────────────────────────────────────────────────────────────────────
  const HUB = 'https://pubsubhubbub.appspot.com/subscribe';
  const WEBSUB_BASE = (process.env.WEBSUB_BASE || 'https://i24i.com/srv').replace(/\/+$/, '');
  const topicOf = (cid) => `https://www.youtube.com/xml/feeds/videos.xml?channel_id=${cid}`;
  let secret = null;
  function websubSecret() {
    if (secret) return secret;
    const f = dataDir && path.join(dataDir, 'websub.secret');
    try { if (f && fs.existsSync(f)) secret = fs.readFileSync(f, 'utf8').trim(); } catch {}
    if (!secret) { secret = crypto.randomBytes(24).toString('hex'); try { if (f) fs.writeFileSync(f, secret, { mode: 0o600 }); } catch {} }
    return secret;
  }
  function hubPost(cid, mode = 'subscribe') {
    const body = new URLSearchParams({ 'hub.callback': `${WEBSUB_BASE}/x/websub?c=${cid}`, 'hub.topic': topicOf(cid), 'hub.verify': 'async',
      'hub.mode': mode, 'hub.secret': websubSecret(), 'hub.lease_seconds': '432000' }).toString();
    return new Promise((resolve) => {
      const r = https.request(HUB, { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded', 'Content-Length': Buffer.byteLength(body), 'User-Agent': UA } }, (x) => {
        x.resume(); x.on('end', () => resolve(x.statusCode));
      });
      r.setTimeout(10000, () => r.destroy(new Error('timeout'))); r.on('error', () => resolve(0)); r.end(body);
    });
  }
  async function subscribeAll() {
    for (const cid of new Set(Object.values(CH))) {
      const st = stats.websub.verified[cid];
      if (st && st.expires - Date.now() > 36 * 3600000) continue;
      const code = await hubPost(cid); if (code !== 202 && code !== 204) log('b21 websub subscribe', cid, code);
      await new Promise((r) => setTimeout(r, 300));
    }
  }
  /// Shorts answer 200 on /shorts/<id>; long-form videos redirect to /watch.
  const isShort = (id) => cached('sh:' + id, 7 * 864e5, () => new Promise((resolve) => {
    const r = https.request(`https://www.youtube.com/shorts/${id}`, { method: 'HEAD', headers: { 'User-Agent': UA, Cookie: 'CONSENT=YES+1; SOCS=CAI' } }, (x) => { x.resume(); resolve(x.statusCode === 200 ? true : /\/watch\?/.test(x.headers.location || '') ? false : null); });
    r.setTimeout(6000, () => r.destroy()); r.on('error', () => resolve(null)); r.end();
  }));
  async function onNotify(xml) {
    for (const m of xml.matchAll(/<entry>([\s\S]*?)<\/entry>/g)) {
      const e = m[1];
      const v = { videoId: (e.match(/<yt:videoId>([\w-]+)<\/yt:videoId>/) || [])[1], channelId: (e.match(/<yt:channelId>([\w-]+)<\/yt:channelId>/) || [])[1],
        title: unx((e.match(/<title>([\s\S]*?)<\/title>/) || [])[1]), published: (e.match(/<published>([^<]+)<\/published>/) || [])[1],
        channel: unx((e.match(/<author>\s*<name>([\s\S]*?)<\/name>/) || [])[1]), desc: '', thumb: null, exact: true, via: 'websub' };
      if (!v.videoId || !v.channelId || !Object.values(CH).includes(v.channelId)) continue;
      kick(v.channelId, 20000);   // the cached feed catches up later; it also supplies the description
      const note = (why) => { stats.websub.last.push({ videoId: v.videoId, ch: v.channel, published: v.published, at: new Date().toISOString(), why }); if (stats.websub.last.length > 20) stats.websub.last.shift(); };
      if (seenVid.has(v.videoId)) { note('seen'); continue; }
      if (Date.now() - Date.parse(v.published || 0) > 2 * 864e5) { note('old'); continue; }
      const sh = await isShort(v.videoId); if (sh !== false) { note(sh ? 'short' : 'unknown'); continue; }   // Shorts (or unknown) never reach the lists
      note('new');
      const mp = ytExtra.get(v.channelId) || new Map(); mp.set(v.videoId, v); trim(mp, 30); ytExtra.set(v.channelId, mp);
      await ingestVideos(v.channelId, [v], 'websub', true);
    }
  }
  /// A channel's items: its polled feed (newest 15 long-form) + WebSub arrivals not in it yet.
  function channelItems(cid) {
    const f = polled.get(ytUrl(cid)); const base = (f && f.items) || [];
    const ids = new Set(base.map((v) => v.videoId));
    return [...[...(ytExtra.get(cid) || new Map()).values()].filter((v) => !ids.has(v.videoId)), ...base];
  }

  // ── Google News links → publisher URL ─────────────────────────────────────────────────────────────────────
  const GN_COOKIE = { Cookie: 'CONSENT=YES+1; SOCS=CAI' };
  const gnResolve = (link) => {
    const id = (String(link).match(/^https:\/\/news\.google\.com\/(?:rss\/)?articles\/([\w-]+)/) || [])[1];
    if (!id) return Promise.resolve(link);
    return cached('gn:' + id, 30 * 864e5, async () => {
      if (blockedUntil('https://news.google.com/')) throw new Error('backoff');
      const p = await cget(`https://news.google.com/articles/${id}?hl=en-US&gl=US&ceid=US:en`, {}, 8000, GN_COOKIE);
      if (p.status !== 200) { if (p.status === 429 || p.status >= 500) hostFail('https://news.google.com/', p.status, p.retryAfter); throw new Error('HTTP ' + p.status); }
      const sg = (p.body.match(/data-n-a-sg="([^"]+)"/) || [])[1], ts = (p.body.match(/data-n-a-ts="([^"]+)"/) || [])[1];
      if (!sg || !ts) throw new Error('no sig');
      const inner = `["garturlreq",[["X","X",["X","X"],null,null,1,1,"US:en",null,1,null,null,null,null,null,0,1],"X","X",1,[1,1,1],1,1,null,0,0,null,0],"${id}",${ts},"${sg}"]`;
      const body = 'f.req=' + encodeURIComponent(JSON.stringify([[['Fbv4je', inner, null, 'generic']]]));
      const txt = await new Promise((resolve, reject) => {
        const r = https.request('https://news.google.com/_/DotsSplashUi/data/batchexecute', { method: 'POST', headers: { 'User-Agent': UA,
          'Content-Type': 'application/x-www-form-urlencoded;charset=UTF-8', 'Content-Length': Buffer.byteLength(body), ...GN_COOKIE } }, (x) => {
          let b = ''; x.setEncoding('utf8'); x.on('data', (d) => { b += d; }); x.on('end', () => (x.statusCode === 200 ? resolve(b) : reject(new Error('HTTP ' + x.statusCode))));
        });
        r.setTimeout(8000, () => r.destroy(new Error('timeout'))); r.on('error', reject); r.end(body);
      });
      const j = JSON.parse(txt.split('\n\n')[1]); const u = JSON.parse(j[0][2])[1];
      if (!/^https?:\/\//.test(u)) throw new Error('no url');
      return u.replace(/^http:\/\//, 'https://');
    }, 6 * 3600000).catch(() => link);
  };
  /// Resolve up to `n` Google News links, waiting at most `ms` (the rest stay Google links and resolve in the background).
  async function resolveLinks(items, n = 8, ms = 1500) {
    const todo = items.slice(0, n).filter((x) => /^https:\/\/news\.google\.com\//.test(x.link));
    if (!todo.length) return items;
    const all = Promise.all(todo.map(async (x) => { const u = await gnResolve(x.link); if (u !== x.link) x.link = u; }));
    await Promise.race([all, new Promise((r) => setTimeout(r, ms))]);
    return items;
  }

  // ── videos ────────────────────────────────────────────────────────────────────────────────────────────────
  /// A channel's long-form uploads (UULF playlist: no Shorts), newest 15.
  /// League channels come from the 30–60 s poller (+ WebSub); club channels are read on demand (3 min).
  const feed = (cid) => {
    const f = polled.get(ytUrl(cid));
    if (f && f.primed && Date.now() - f.ok < 15 * 60000) return Promise.resolve(channelItems(cid));
    return cached('yt:' + cid, 3 * 60000, async () => {
      const r = await cget(ytUrl(cid), {}, 9000);
      if (r.status !== 200) throw Object.assign(new Error('HTTP ' + r.status), { status: r.status });
      return parseYT(cid, r.body);
    });
  };
  const ago = (s) => {   // "19h ago", "2 days ago", "Streamed 3w ago" → ISO (approximate)
    const m = String(s || '').match(/(\d+)\s*(second|minute|hour|day|week|month|year|sec|min|mo|s|m|h|d|w|y)s?\b/i); if (!m) return null;
    const u = m[2].toLowerCase(); const n = +m[1];
    const ms = /^(mo|month)/.test(u) ? 30 * 864e5 : /^(y|year)/.test(u) ? 365 * 864e5 : /^(w|week)/.test(u) ? 7 * 864e5 : /^(d|day)/.test(u) ? 864e5
      : /^(h|hour)/.test(u) ? 36e5 : /^(m|min)/.test(u) ? 6e4 : 1e3;
    return new Date(Date.now() - n * ms).toISOString();
  };
  const secs = (s) => String(s || '').split(':').reduce((a, x) => a * 60 + (+x || 0), 0);
  /// YouTube's public search page (no key). sp: EgIIBA%3D%3D = uploaded this month, EgIIAw%3D%3D = this week.
  const search = (query, sp = 'EgIIBA%253D%253D') => cached('ys:' + sp + ':' + query, 45 * 60000, async () => {
    const h = await get(`https://www.youtube.com/results?search_query=${encodeURIComponent(query)}${sp ? '&sp=' + sp : ''}`, 10000, { Cookie: 'CONSENT=YES+1; SOCS=CAI' });
    const m = h.match(/ytInitialData\s*=\s*(\{[\s\S]*?\});\s*<\/script>/); if (!m) throw new Error('no ytInitialData');
    const out = [];
    (function walk(o) {
      if (!o || typeof o !== 'object') return;
      if (o.videoRenderer) {
        const v = o.videoRenderer; const own = (v.ownerText && v.ownerText.runs && v.ownerText.runs[0]) || {};
        out.push({ videoId: v.videoId, title: ((v.title && v.title.runs) || []).map((r) => r.text).join(''), channel: own.text || '',
          channelId: (own.navigationEndpoint && own.navigationEndpoint.browseEndpoint && own.navigationEndpoint.browseEndpoint.browseId) || '',
          verified: JSON.stringify(v.ownerBadges || []).includes('VERIFIED'), published: ago(v.publishedTimeText && v.publishedTimeText.simpleText),
          approx: true, len: secs(v.lengthText && v.lengthText.simpleText), live: !v.lengthText, desc: '', thumb: null });
        return;
      }
      if (o.channelRenderer) {
        const c = o.channelRenderer;
        out.push({ kind: 'channel', channel: (c.title && c.title.simpleText) || '', channelId: c.channelId || '', verified: JSON.stringify(c.ownerBadges || []).includes('VERIFIED') });
        return;
      }
      if (Array.isArray(o)) { for (const x of o) walk(x); return; }
      for (const k in o) walk(o[k]);
    })(JSON.parse(m[1]));
    return out.filter((v) => v.kind === 'channel' ? v.channelId : (v.videoId && v.title && v.published));
  }, 10 * 60000);

  // Club channels found by name in search results (verified + name is the club's own), remembered per club.
  const clubCh = new Map();   // fold(team) → { id, name, at }
  const FANWORD = /\b(fan|fans|nation|news|talk|tv|daily|central|report|network|podcast|highlights?|hq|world|zone|insider|xtra|extra|reels?|clips?|live|media|show|reacts?|official fan|universe|empire|army|family|fam|today|nba|nfl|nhl|mlb|espn|sports?|sky|bein|dazn|tnt|fox|cbs|nbc|bleacher|hoh)\b/;
  function isClubChannel(v, team, league) {
    if (!v.verified || !team) return false;
    const n = fold(v.channel).replace(/\bfootball club\b/g, ' ').replace(/\b(fc|cf|afc|sc|official|oficial|ufficiale|officiel)\b/g, ' ').replace(/\s+/g, ' ').trim();
    if (!n || FANWORD.test(n) || n.split(' ').length > 4) return false;
    const al = aliases(team, league); const f = fold(team).replace(/\b(fc|cf|afc|sc)\b/g, ' ').replace(/\s+/g, ' ').trim();
    if (n === f || al.includes(n)) return true;
    // "SSCNapoli", "ManCity": the same name written as one word, optionally with the club's prefix
    const cm = n.replace(/\s/g, ''); const PFX = /^(ssc|fc|ac|as|ss|us|afc|cf|rc|cd|ud|sl|vfb|vfl|tsg|bsc|sv|ogc|aj)/;
    if (al.some((a) => { const ac = a.replace(/\s/g, ''); return ac.length >= 4 && (cm === ac || cm.replace(PFX, '') === ac); })) return true;
    // "Los Angeles Lakers" channel for team "Lakers": channel ends with the club's nickname and only adds the team's
    // own city, or another of the club's own names ("PSG - Paris Saint-Germain"). Any other prefix is a fan channel
    // ("Royal Blue: Everton FC", 2026-11-30).
    const tm = TA.resolve(team, league); const loc = String(league).split('/')[0] !== 'soccer' && tm && tm.loc || '';
    return al.some((a) => { if (a.length < 4 || !n.endsWith(' ' + a)) return false; const pre = n.slice(0, -(a.length + 1)); return pre === loc || al.includes(pre); });
  }
  /// The club's own channel via YouTube's channel search (verified + name is the club's), remembered a week.
  const clubChannel = (team, league) => cached('cc:' + fold(team), 7 * 864e5, async () => {
    const k = clubCh.get(fold(team)); if (k) return k;
    const sport = { soccer: 'football club', basketball: 'NBA', football: 'NFL', hockey: 'NHL', baseball: 'MLB' }[String(league).split('/')[0]] || '';
    // the common English name first ("Inter Milan" finds Inter's channel, "Internazionale" may not)
    for (const nm of TA.searchNames(team, league).reverse()) {
      const r = await search(`${nm} ${sport}`.trim(), 'EgIQAg%253D%253D');
      const c = r.filter((v) => v.kind === 'channel').slice(0, 6).find((v) => isClubChannel(v, team, league));
      if (c) { rememberClub(c, team); break; }
    }
    return clubCh.get(fold(team)) || null;
  }, 864e5).catch(() => null);
  // 2026-12-01: verified SPL club channels (search can't match Arabic channel names to the ESPN name)
  for (const k of SA.clubChannels()) clubCh.set(fold(k.team), { id: k.id, name: k.name, at: Date.now() });
  function rememberClub(v, team) { const k = fold(team); if (!clubCh.has(k) || clubCh.get(k).id !== v.channelId) { clubCh.set(k, { id: v.channelId, name: v.channel, at: Date.now() }); log('b20m club channel', team, '→', v.channel, v.channelId); } }

  // ── Build 25d (owner IMG_9064, Everton 1-1 Liverpool "plays only on YouTube"): embeddability is checked here, ──
  // before a video is handed out. oEmbed alone said yes to rights-blocked uploads (LALIGA, NFL: "content from X, who
  // has blocked it from display on this website or application"), so the embed page itself is asked, exactly as our
  // /embed page would load it (Referer = our embed page, the app's WKWebView user agent). Its previewPlayabilityStatus
  // matched a real browser on 8/8 test videos (2026-12-01). States: ok | no (blocked / embedding off / gone) |
  // geo (blocked in the VPS's region only — kept, ranked after ok) | unknown (couldn't ask). Cached 24 h (geo 6 h,
  // unknown 10 min; was 12 h before BACKLOG #29) and kept in /data/embedcheck.json across restarts.
  const EMB_UA = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148';
  const EMB_FILE = dataDir && path.join(dataDir, 'embedcheck.json');
  const embMem = new Map();   // id → { s, at }
  try { if (EMB_FILE && fs.existsSync(EMB_FILE)) for (const [k, v] of Object.entries(JSON.parse(fs.readFileSync(EMB_FILE, 'utf8')))) embMem.set(k, v); } catch {}
  let embTimer = null;
  const saveEmb = () => { if (!EMB_FILE || embTimer) return; embTimer = setTimeout(() => { embTimer = null;
    const now = Date.now(); for (const [k, v] of embMem) if (now - v.at > 1.5 * 864e5) embMem.delete(k);
    while (embMem.size > 20000) embMem.delete(embMem.keys().next().value);
    try { fs.writeFileSync(EMB_FILE + '.tmp', JSON.stringify(Object.fromEntries(embMem))); fs.renameSync(EMB_FILE + '.tmp', EMB_FILE); } catch (e) { log('b25d embedcheck save', e.message); } }, 15000); };
  const EMB_TTL = { ok: 24 * 3600000, no: 24 * 3600000, geo: 6 * 3600000, unknown: 10 * 60000 };
  let embActive = 0; const embQueue = [];
  const embSlot = () => new Promise((r) => { if (embActive < 4) { embActive++; r(); } else embQueue.push(r); });
  const embFree = () => { const n = embQueue.shift(); if (n) n(); else embActive--; };
  stats.embed = { checked: 0, ok: 0, no: 0, geo: 0, unknown: 0 };
  // BACKLOG #29: what the game lists handed out (copies kept / blocked copies dropped because a playable copy of the
  // same game was there / games whose only copies are blocked → one kept, embed:false).
  stats.embedLists = { games: 0, kept: 0, droppedBlocked: 0, onlyBlocked: 0 };
  async function askEmbed(id) {
    try { await get(`https://www.youtube.com/oembed?format=json&url=${encodeURIComponent('https://www.youtube.com/watch?v=' + id)}`, 6000); }
    catch (e) { if (e.status === 401 || e.status === 403 || e.status === 404) return 'no'; if (e.status) return 'unknown'; return 'unknown'; }
    let h;
    try { h = await get(`https://www.youtube-nocookie.com/embed/${id}?enablejsapi=1&origin=https://i24i.com`, 8000,
      { 'User-Agent': EMB_UA, Referer: `https://i24i.com/srv/embed?v=${id}`, Cookie: 'CONSENT=YES+1; SOCS=CAI' }); }
    catch (e) { return 'unknown'; }
    const at = h.indexOf('layabilityStatus'); if (at < 0) return 'unknown';
    const seg = h.slice(at, at + 3000).replace(/\\+"/g, '"').replace(/\\u0026/g, '&');
    const st = (seg.match(/"status":"(\w+)"/) || [])[1] || '';
    if (st === 'OK') return /"playableInEmbed":false/.test(seg) ? 'no' : 'ok';
    if (/in your country|not available in your (country|region)|nicht in deinem land|no está disponible en tu país/i.test(seg)) return 'geo';
    if (/not a bot|confirm you.?re not|unusual traffic/i.test(seg)) return 'unknown';
    if (st === 'UNPLAYABLE' || st === 'ERROR' || st === 'LOGIN_REQUIRED' || st === 'CONTENT_CHECK_REQUIRED' || st === 'AGE_CHECK_REQUIRED') return 'no';
    return 'unknown';
  }
  const embInflight = new Map();
  function embedState(id) {
    const c = embMem.get(id); if (c && Date.now() - c.at < (EMB_TTL[c.s] || 0)) return Promise.resolve(c.s);
    if (embInflight.has(id)) return embInflight.get(id);
    const p = (async () => {
      await embSlot();
      try { const s = await askEmbed(id); stats.embed.checked++; stats.embed[s] = (stats.embed[s] || 0) + 1;
        if (s === 'unknown' && c && c.s !== 'unknown') return c.s;   // keep the last real answer while YouTube is unreachable
        embMem.set(id, { s, at: Date.now() }); saveEmb(); return s; }
      finally { embFree(); embInflight.delete(id); }
    })();
    embInflight.set(id, p); return p;
  }
  /// Old callers: true / false / null (couldn't tell).
  const embeddable = (id) => embedState(id).then((s) => (s === 'ok' ? true : s === 'no' ? false : null));
  const EMB_RANK = { ok: 0, geo: 1, unknown: 1, no: 3 };
  const SHORTISH = /#shorts?\b/i;
  const NOT_HL = /\blive\b|pre-?match|press conference|preview|previa|🔴|podcast|countdown|fantasy|fpl|watchalong|reaction|predictions?|picks|betting|odds/i;
  const highlightWord = /highlight|resumen|résumé|resume|resumo|melhores momentos|samenvatting|ملخص|أهداف|özet|faits saillants|zusammenfassung|sintesi|goals|all goals|extended|full game|game highlights|(?<!\d)\d{1,2}\s*[-–]\s*\d{1,2}(?!\d)/i;
  /// "… 2017/18 | Resumen", "Arsenal v Man City 2025/26": a classic re-upload, not this season's game.
  const retro = (t) => { const now = new Date(); const cur = now.getUTCMonth() >= 6 ? now.getUTCFullYear() : now.getUTCFullYear() - 1;
    return [...String(t).matchAll(/(?<!\d)((?:19|20)\d\d)\s*[\/-]\s*(\d\d)(?!\d)/g)].some((m) => +m[1] < cur) || /\b(classic|throwback|on this day|years ago|minimatch)\b/i.test(t); };
  const out = (v) => Object.assign({ videoId: v.videoId, title: v.title, published: v.published, channel: v.channel, thumb: v.thumb || `https://i.ytimg.com/vi/${v.videoId}/hqdefault.jpg` },
    v.fallbackFor ? { fallback: true, fallbackFor: v.fallbackFor } : {}, v.emb === 'no' ? { embed: false } : {},
    // BACKLOG #29: true = the embed page plays it here, false = blocked (101/150: the app opens YouTube), null = not known
    { embeddable: v.emb === 'ok' ? true : v.emb === 'no' ? false : null });

  async function candidates(league, teams, queries, sp, lname = '') {
    const official = new Set(LEAGUE_CH[league] || []);
    const known = (await Promise.all(teams.map((t) => clubChannel(t, league)))).filter(Boolean);
    const [feeds, results] = await Promise.all([
      Promise.all([...official, ...known.map((k) => k.id), ...SA.broadcastFeeds(league)].map((c) => feed(c).catch(() => []))),
      Promise.all(queries.map((qq) => search(qq, sp).catch((e) => { log('b20m search', qq, e.message); return []; }))),
    ]);
    const res = results.flat().filter((v) => v.kind !== 'channel');
    for (const v of res) for (const t of teams) if (isClubChannel(v, t, league)) { rememberClub(v, t); v.club = t; }
    const clubIds = new Set([...clubCh.values()].filter((k) => teams.some((t) => clubCh.get(fold(t)) === k)).map((k) => k.id));
    for (const k of known) clubIds.add(k.id);
    const seen = new Set(); const all = [];
    const women = WOMEN_LG.test(league) || WOMEN_TXT.test(lname || '');
    for (const v of [...feeds.flat(), ...res]) {
      if (seen.has(v.videoId)) continue;
      // b43 (owner 18:40): only official league / club / competition channels. Broadcaster uploads stay behind
      // B43_BROADCAST (default off).
      const bc = process.env.B43_BROADCAST === 'on' && ((v.verified && BROADCAST.test(String(v.channel || '').trim())) || SA.isBroadcastCh(v.channelId));
      if (!(official.has(v.channelId) || clubIds.has(v.channelId) || v.club || bc)) continue;
      // Build 25: a women's league only gets women's videos, a men's league never gets them (same club names).
      const wTxt = WOMEN_TXT.test(v.title + ' ' + (v.channel || ''));
      if (women ? !wTxt : (wTxt && !WOMEN_LG.test(league))) continue;
      v.broadcast = bc && !official.has(v.channelId) && !clubIds.has(v.channelId) && !v.club;
      if (v.len && v.len < 70) continue;          // Shorts / clips under ~a minute
      if (v.live || SHORTISH.test(v.title + ' ' + v.desc) || NOT_HL.test(v.title) || retro(v.title) || SA.notHighlightAr(v.title)) continue;
      seen.add(v.videoId); v.league = official.has(v.channelId); all.push(v);
    }
    return all;
  }

  /// How a game's date is written in titles ("november 29, 2026", "nov 29, 2026", "11.29.2026", "29/11/2026"), in the
  /// zones a game's local date can fall in.
  const MON = ['january', 'february', 'march', 'april', 'may', 'june', 'july', 'august', 'september', 'october', 'november', 'december'];
  function gameDays(ko) {
    const out = new Set();
    for (const tz of ['UTC', 'America/New_York', 'America/Los_Angeles', 'Europe/London']) {
      const p = Object.fromEntries(new Intl.DateTimeFormat('en-US', { timeZone: tz, year: 'numeric', month: 'numeric', day: 'numeric' })
        .formatToParts(new Date(ko)).map((x) => [x.type, x.value]));
      const y = p.year, m = +p.month, d = +p.day, mm = String(m).padStart(2, '0'), dd = String(d).padStart(2, '0');
      out.add(`${MON[m - 1]} ${d}, ${y}`); out.add(`${MON[m - 1].slice(0, 3)} ${d}, ${y}`); out.add(`${MON[m - 1].slice(0, 3)}. ${d}, ${y}`);
      out.add(`${mm}.${dd}.${y}`); out.add(`${dd}/${mm}/${y}`); out.add(`${d} ${MON[m - 1]} ${y}`);
    }
    return [...out];
  }
  async function videosFor(league, home, away, kickoff, team, teamId = '', lname = '') {
    // Build 25: every league (was: only the 14 with an official channel). Leagues without one use club channels and
    // verified broadcasters, found by search with the league's own name.
    const W = LEAGUE_WORD[league] || lname || '';
    let pick;
    if (home && away) {
      const ko = Date.parse(kickoff || '');
      const days = Number.isFinite(ko) ? gameDays(ko) : [];
      const recent = !Number.isFinite(ko) || Date.now() - ko < 25 * 864e5;
      const sp = recent ? 'EgIIBA%253D%253D' : '';
      const sn = (x) => TA.searchNames(x, league).slice(-1)[0];
      const arH = SA.arName(home), arA = SA.arName(away);
      const all = await candidates(league, [home, away], [`${sn(home)} vs ${sn(away)} highlights`, `${W} ${sn(away)} ${sn(home)} highlights`.trim()]
        .concat(arH && arA ? [`ملخص مباراة ${arH} ${arA}`] : []), sp, lname);
      pick = all.filter((v) => {
        const t = Date.parse(v.published); const slack = v.approx ? 1.2 * 864e5 : 0;
        if (Number.isFinite(ko) && (t < ko - 2 * 3600000 - slack || t > ko + 5 * 864e5 + slack)) return false;
        if (!highlightWord.test(v.title)) return false;   // a game's videos are its highlights, not training / interviews
        const hT = mentions(v.title, home, league), aT = mentions(v.title, away, league);
        const clubH = v.club === home || (v.channelId === (clubCh.get(fold(home)) || {}).id);
        const clubA = v.club === away || (v.channelId === (clubCh.get(fold(away)) || {}).id);
        const descBoth = (hT || aT) && mentions(v.title + ' ' + v.desc, home, league) && mentions(v.title + ' ' + v.desc, away, league);
        return (hT && aT) || (clubH && aT) || (clubA && hT) || descBoth;
      }).concat(all.filter((v) => {
        // the league's own channel naming one of the teams + this game's date ("Giannis Drops 36 … Heat Franchise
        // Record | November 29, 2026"): a highlight of this game even when the title names one side only
        if (!v.league || !days.length) return false;
        const t = Date.parse(v.published); if (t < ko - 2 * 3600000 || t > ko + 2 * 864e5) return false;
        const tl = String(v.title).toLowerCase();
        return (mentions(v.title, home, league) || mentions(v.title, away, league)) && days.some((d) => tl.includes(d));
      })).concat(all.filter((v) => {
        // 2026-12-01: the Saudi Pro League channel's per-game recaps name one club and no date ("Samu Costa's strike
        // wins it for Al Nassr"): a recap word, one of the two clubs, published within 3 days of kick-off
        if (!v.league || league !== SA.LEAGUE || !Number.isFinite(ko) || !SA.isRecap(v.title)) return false;
        const t = Date.parse(v.published); if (t < ko - 2 * 3600000 || t > ko + 3 * 864e5) return false;
        return mentions(v.title, home, league) || mentions(v.title, away, league);
      }));
      pick = [...new Map(pick.map((v) => [v.videoId, v])).values()];
      const both = (v) => +(mentions(v.title, home, league) && mentions(v.title, away, league));
      pick.sort((a, b) => (both(b) - both(a)) || (b.league - a.league) || (Date.parse(b.published) - Date.parse(a.published)));
      pick = pick.slice(0, 8);
      // Build 25d: no embeddable copy among them → widen to the clubs' / broadcasters' uploads of this game
      // (club channels, NBC Sports, CBS Sports Golazo, beIN, ESPN, DAZN … — any verified BROADCAST channel).
      const st0 = await Promise.all(pick.map((v) => (isUnpRef(v.videoId) ? 'no' : embedState(v.videoId).catch(() => 'unknown'))));
      if (!st0.includes('ok')) {
        const extra = await candidates(league, [home, away], [`${sn(home)} ${sn(away)} extended highlights`, `${sn(away)} vs ${sn(home)} highlights ${BCAST_HINT[league] || ''}`.trim()], sp, lname).catch(() => []);
        const have = new Set(pick.map((v) => v.videoId));
        // BACKLOG #29: a broadcaster's copy titled in its own language ("Résumé Deportivo La Corogne - FC Barcelone |
        // DAZN") names the clubs with a translated ending: here (and only here) a club also counts as named when a
        // 6+-letter word of its name opens a title word with the same first 6 letters. Both clubs are still required,
        // plus the highlight word and the game's date window.
        const GENERIC_CLUB = /^(united|athletic|athletico|atletico|athletics|sporting|deportivo|deportiva|olympique|olympic|olympiacos|rovers|wanderers|albion|county|borussia|internacional|international|racing|calcio|football|futbol|futebol|hotspur|rangers|clippers|lakers|giants|knicks|thunder|national|nationals|sociedad|stadium|highlights)$/;
        const words = (x) => fold(x).split(/[^a-z0-9]+/).filter(Boolean);
        const loose = (title, tm) => { if (mentions(title, tm, league)) return true; const tw = words(title);
          return TA.searchNames(tm, league).concat(tm).some((n) => words(n).some((w) => w.length >= 6 && !GENERIC_CLUB.test(w) && tw.some((x) => x.length >= 6 && x.slice(0, 6) === w.slice(0, 6)))); };
        for (const v of all.concat(extra)) {
          if (have.has(v.videoId) || !highlightWord.test(v.title)) continue;
          const t = Date.parse(v.published); const slack = v.approx ? 1.2 * 864e5 : 0;
          if (Number.isFinite(ko) && (t < ko - 2 * 3600000 - slack || t > ko + 5 * 864e5 + slack)) continue;
          if (!(loose(v.title, home) && loose(v.title, away))) continue;
          have.add(v.videoId); pick.push(v);
        }
        pick = pick.slice(0, 12);
      }
    } else if (team) {
      const nm = TA.searchNames(team, league).slice(-1)[0];
      const women = WOMEN_LG.test(league) || WOMEN_TXT.test(lname);
      const qs = [`${nm} highlights`, `${nm} ${W} highlights`.trim()];
      if (women && !WOMEN_TXT.test(nm + ' ' + W)) qs.unshift(`${nm} women highlights`);
      if (SA.arName(team)) qs.push(`ملخص مباراة ${SA.arName(team)}`);
      let all = await candidates(league, [team], qs, 'EgIIBA%253D%253D', lname);
      if (!all.some((v) => mentions(v.title, team, league) || v.club === team)) all = all.concat(await candidates(league, [team], qs.slice(0, 2), '', lname));
      const ok = (v) => (mentions(v.title, team, league) || (v.club === team || clubCh.get(fold(team))?.id === v.channelId));
      // Build 25: off-season clubs (WNBA, NWSL in winter) keep their latest uploads (up to ~5 months back)
      const fresh = all.filter((v) => Date.now() - Date.parse(v.published) < 21 * 864e5 && ok(v));
      pick = (fresh.length ? fresh : all.filter((v) => Date.now() - Date.parse(v.published) < 150 * 864e5 && ok(v)))
        // a broadcaster's upload must name the club AND read as a highlight (no unrelated studio shows)
        .filter((v) => !v.broadcast || (mentions(v.title, team, league) && highlightWord.test(v.title)));
      pick.sort((a, b) => (highlightWord.test(b.title) - highlightWord.test(a.title)) || (Date.parse(b.published) - Date.parse(a.published)));
      pick = pick.slice(0, 10);
    } else return [];
    // Build 25d: every candidate is embed-checked; embeddable copies first (relevance order kept within a state).
    // A game's official clip that can't play here stays last (embed:false → "Watch on YouTube"), and the copies
    // that stand in for it are marked fallback (fallbackFor = the official clip).
    const st = await Promise.all(pick.map((v) => embedState(v.videoId).catch(() => 'unknown')));
    // BACKLOG #29: a clip phones reported as refusing to play (outside data-centre bursts) counts as blocked here too
    pick.forEach((v, i) => { v.emb = isUnpRef(v.videoId) ? 'no' : st[i]; });
    const ranked = pick.map((v, i) => ({ v, i })).sort((a, b) => (EMB_RANK[a.v.emb] - EMB_RANK[b.v.emb]) || (a.i - b.i)).map((x) => x.v);
    const max = team && !home ? 6 : 3;
    const good = ranked.filter((v) => v.emb !== 'no');
    // the league's own clip of this game can't play here (and no other league-channel copy can): the club /
    // broadcaster copies stand in for it and are marked fallback; the league clip stays last as "Watch on YouTube"
    const blockedOfficial = home && !good.some((v) => v.league) ? pick.find((v) => v.emb === 'no' && v.league) : null;
    const list = good.slice(0, max);
    // BACKLOG #29: a blocked copy is handed out only when no copy of this game can play here (then ONE is kept,
    // embed:false / embeddable:false, so the app opens YouTube): the league's own clip first, else the best-ranked.
    // When playable copies exist the blocked ones are dropped; the stand-ins keep fallback / fallbackFor (the league's
    // clip exists but plays on YouTube only).
    if (blockedOfficial) for (const v of list) v.fallbackFor = blockedOfficial.videoId;
    if (!list.length) { const b = blockedOfficial || ranked.find((v) => v.emb === 'no'); if (b) list.push(b); }
    if (home) { stats.embedLists.games++; stats.embedLists.kept += list.length; stats.embedLists.droppedBlocked += Math.max(0, ranked.filter((v) => v.emb === 'no').length - list.filter((v) => v.emb === 'no').length);
      if (!good.length && list.length) stats.embedLists.onlyBlocked++; }
    return list.map((v) => { const o = out(v); delete v.fallbackFor; return o; });
  }
  /// Build 25: a team's last finished games (ESPN team schedule, every competition it plays in this league's sport).
  const recentGames = (league, teamId) => cached('rg:' + league + ':' + teamId, 30 * 60000, async () => {
    if (!/^\d{1,8}$/.test(String(teamId || ''))) return [];
    const r = await fetch(`https://site.web.api.espn.com/apis/site/v2/sports/${league}/teams/${teamId}/schedule`, { signal: AbortSignal.timeout(6000), headers: { 'user-agent': 'Mozilla/5.0 i24-relay' } });
    if (!r.ok) throw new Error('HTTP ' + r.status);
    const j = await r.json();
    return (j.events || []).filter((e) => e.competitions?.[0]?.status?.type?.state === 'post' && Date.now() - Date.parse(e.date) < 21 * 864e5)
      .sort((a, b) => Date.parse(b.date) - Date.parse(a.date)).slice(0, 3)
      .map((e) => { const c = e.competitions[0].competitors || []; const h = c.find((x) => x.homeAway === 'home'), a = c.find((x) => x.homeAway === 'away');
        return { home: h?.team?.displayName || '', away: a?.team?.displayName || '', date: e.date }; })
      .filter((g) => g.home && g.away);
  }, 10 * 60000).catch(() => []);
  /// Build 25: team Videos = (1) highlights of its recent finished games, (2) the club / broadcaster uploads naming it.
  /// (ESPN's own clips are not used: ESPN-hosted mp4s, not an official embed, and geo-locked away from the US.)
  /// Build 25c (owner: team videos sat on a skeleton for up to ~90 s on a cold lookup — YouTube search pages, club
  /// channel discovery and oEmbed checks one after another): the answer waits at most ~7.5 s. Every lookup keeps
  /// running and is cached (videosCached / recentGames), so the next poll (the app asks every ~5 s) gets the rest.
  /// `pending: true` = some lookups were still running and nothing was found yet (the app keeps its skeleton).
  async function teamVideos(league, team, teamId, lname, budget = 7500) {
    const t0 = Date.now();
    const games = await within(recentGames(league, teamId), 2500);
    const done = [];
    const ps = [...games.map((g) => videosCached(league, g.home, g.away, g.date, '', lname)), videosCached(league, '', '', '', team, lname)]
      .map((p, i) => p.catch(() => []).then((v) => { done[i] = v; return v; }));
    await Promise.race([Promise.all(ps), new Promise((r) => setTimeout(r, Math.max(1500, budget - (Date.now() - t0))))]);
    const settled = done.filter(Boolean).length;
    const seen = new Set(); const out = [];
    for (const v of done.filter(Boolean).flat()) if (!seen.has(v.videoId)) { seen.add(v.videoId); out.push(v); }
    stats.teamVideos = stats.teamVideos || { asked: 0, partial: 0, slowestMs: 0 };
    stats.teamVideos.asked++; if (settled < ps.length) stats.teamVideos.partial++;
    stats.teamVideos.slowestMs = Math.max(stats.teamVideos.slowestMs, Date.now() - t0);
    // Build 25d: a team list drops clips that can't play here when at least 3 that can are left (embeddable first).
    const playable = out.filter((v) => v.embed !== false && !isUnpRef(v.videoId));   // embeddable first (#29: blocked dropped when ≥3 play)
    const list = (playable.length >= 3 ? playable : out.filter((v) => v.embed !== false).concat(out.filter((v) => v.embed === false))).slice(0, 8);
    list.pending = settled < ps.length;
    return list;
  }
  const videosCached = (league, home, away, kickoff, team, lname = '') => {
    const ko = Date.parse(kickoff || ''); const done = Number.isFinite(ko) && Date.now() - ko > 6 * 3600000;
    return cached(`vf:${league}|${fold(home)}|${fold(away)}|${kickoff}|${fold(team)}`, done ? 60 * 60000 : 20 * 60000,
      () => videosFor(league, home, away, kickoff, team, '', lname), 5 * 60000, gen.yt).then((v) => {
      // an empty answer is retried sooner (uploads land an hour or two after the final whistle)
      const e = cache.get(`vf:${league}|${fold(home)}|${fold(away)}|${kickoff}|${fold(team)}`); if (!v.length && e && !e.empty) { e.at -= (done ? 50 : 10) * 60000; e.empty = true; } return v;
    });
  };

  // ── news ──────────────────────────────────────────────────────────────────────────────────────────────────
  /// Publisher feeds come from the 30–60 s poller; anything else (Google News searches) is read on demand, 5 min,
  /// with its own conditional request.
  const newsFeed = (src, url) => {
    const f = polled.get(url);
    if (f && f.primed && Date.now() - f.ok < 15 * 60000) return Promise.resolve(f.items);
    const prev = {};
    return cached('nf:' + url, f ? 60000 : 5 * 60000, async () => {
      if (blockedUntil(url)) throw new Error('backoff');
      const r = await cget(url, prev, 9000);
      if (r.status === 429 || r.status >= 500) { hostFail(url, r.status, r.retryAfter); throw new Error('HTTP ' + r.status); }
      if (r.status !== 200) throw Object.assign(new Error('HTTP ' + r.status), { status: r.status });
      hostOk(url); const items = parseNews(src, r.body);
      if (f) ingestNews(f, items);
      return items;
    });
  };
  /// A list promise, or [] after `ms` (the fetch keeps going and is cached for the next read).
  const within = (p, ms) => Promise.race([p.catch(() => []), new Promise((r) => setTimeout(() => r([]), ms))]);
  const SPORT_WORD = { soccer: 'football', basketball: 'NBA', football: 'NFL', hockey: 'NHL', baseball: 'MLB' };
  // Build 24 (owner IMG_9046): ESPN's per-league headlines (site API; RSS answers 403) — real publish times and the
  // competition tag ESPN gives each story, so a league screen has today's stories. Video clips ("Media") left out.
  const ESPN_NEWS = /^(soccer\/(eng\.1|esp\.1|ita\.1|ger\.1|fra\.1|usa\.1|ned\.1|por\.1|uefa\.champions|uefa\.europa|uefa\.europa\.conf|ksa\.1|mex\.1)|basketball\/(nba|wnba|mens-college-basketball)|football\/(nfl|college-football)|hockey\/nhl|baseball\/mlb)$/;
  const espnMem = new Map();
  function espnNews(league) {
    if (!ESPN_NEWS.test(league || '')) return Promise.resolve([]);
    const c = espnMem.get(league); if (c && Date.now() - c.at < 90000) return c.p;
    const p = (async () => {
      const r = await fetch(`https://site.web.api.espn.com/apis/site/v2/sports/${league}/news?limit=40`, { signal: AbortSignal.timeout(6000), headers: { 'user-agent': 'Mozilla/5.0 i24-relay' } });
      if (!r.ok) throw new Error('HTTP ' + r.status);
      const j = await r.json();
      return (j.articles || []).filter((a) => a.type !== 'Media' && a.headline && a.links?.web?.href)
        .map((a) => ({ title: String(a.headline).trim(), link: String(a.links.web.href).replace(/^http:/, 'https:'), source: 'ESPN', published: isoZ(a.published),
          thumb: (a.images || []).find((i) => /^https:/.test(i.url || ''))?.url || null, desc: String(a.description || ''), seen: Date.now(), espnLeague: league }));
    })().catch((e) => { log('b24 espn news', league, e.message); espnMem.delete(league); return []; });
    espnMem.set(league, { at: Date.now(), p }); return p;
  }
  // Competition words: a story about another competition never sits under a domestic league (IMG_9046: Atlético v
  // Viking / Bournemouth at Celta under LaLiga). Matched on title + summary.
  const COMP_KW = ['champions league', 'europa league', 'conference league', 'world cup', 'nations league', 'copa del rey', 'fa cup', 'carabao cup', 'league cup', 'coppa italia', 'dfb pokal', 'dfb-pokal', 'coupe de france', 'club world cup', 'qualifier', 'qualifying'];
  const VS_EURO = /\b(viking|bodo|glimt|slavia|sparta prague|slovan|qarabag|ferencvaros|celtic|rangers|olympiacos|fenerbahce|galatasaray|besiktas|brugge|anderlecht|copenhagen|salzburg|sturm|young boys|basel|dinamo zagreb|red star|crvena|shakhtar|dynamo kyiv|ludogorets|legia|lech|malmo|midtjylland|ajax|psv|feyenoord|benfica|porto|sporting cp|braga|bournemouth|nottingham forest|aston villa|tottenham|chelsea|arsenal|liverpool|manchester city|man city|manchester united|newcastle|bayern|dortmund|leverkusen|leipzig|frankfurt|psg|paris saint-germain|monaco|lille|marseille|lyon|inter|milan|juventus|napoli|atalanta|roma|lazio|bologna)\b/;
  function otherComp(league, n) {
    const t = ' ' + fold(n.title + ' ' + (n.desc || '')) + ' ';
    const own = LEAGUE_KW[league] || [];
    if (own.some((k) => t.includes(' ' + k + ' '))) return false;
    if (COMP_KW.some((k) => t.includes(k))) return true;
    // A domestic league's own publisher reporting a European night (opponent from another league, no league words).
    if (/^soccer\/(esp|ita|ger|fra|eng)\.1$/.test(league) && n.source !== 'ESPN') {
      const dom = { 'soccer/esp.1': /\b(madrid|barcelona|barca|atletico|sevilla|betis|villarreal|valencia|sociedad|bilbao|athletic|celta|girona|osasuna|getafe|mallorca|espanyol|alaves|rayo|elche|levante|oviedo)\b/ }[league];
      if (dom && dom.test(t)) { const rest = t.replace(dom, ' '); if (VS_EURO.test(rest) && !/\bla ?liga\b/.test(t)) return true; }
    }
    return false;
  }
  const isDomestic = (lg) => /^soccer\/[a-z]{3}\.1$/.test(lg || '');

  async function newsFor(league, teams, player) {
    const sport = String(league || '').split('/')[0];
    const feeds = NEWS[sport] || []; if (!feeds.length) return [];
    const lists = await Promise.all(feeds.map(([s, u]) => newsFeed(s, u).catch((e) => { log('b20m news', s, e.message); return []; })).concat([within(espnNews(league), 2500)]));
    const fresh = (n) => !n.published || Date.now() - Date.parse(n.published) < 10 * 864e5;
    const match = (n) => { const t = n.title + ' ' + n.desc; return teams.some((tm) => mentions(t, tm, league)) || (player && mentionsPlayer(t, player, teams, league)); };
    let items = lists.flat().filter(fresh);
    if (teams.length || player) {
      items = items.filter(match);
      if (GNEWS_FALLBACK && items.length < 3) {
        const nm = TA.searchNames(teams[0], league);
        const q = player ? `"${player}"` : `${nm.length > 1 ? '(' + nm.map((x) => '"' + x + '"').join(' OR ') + ')' : '"' + teams[0] + '"'} ${SPORT_WORD[sport] || ''}`;
        const g = await within(newsFeed('Google News', `https://news.google.com/rss/search?q=${encodeURIComponent(q.trim() + ' when:10d')}&hl=en-US&gl=US&ceid=US:en`), 2000);
        items = items.concat(g.filter(fresh).filter((n) => GNEWS_OK.test(n.source) && match({ title: n.title, desc: '' })));
      }
    } else if (league) {
      // Build 27: the same relevance rule as the newest-first lists (own feed, league words or one of its teams).
      const own = (NEWS[sport] || []).filter((x) => x[2] && x[2].includes(league)).map((x) => x[0]);
      const hit = (n) => relevant(league, n, { leagues: own.includes(n.source) ? [league] : null }) && !(n.espnLeague && n.espnLeague !== league);
      items = items.filter(hit);
      if (GNEWS_FALLBACK && items.length < 5 && LEAGUE_WORD[league]) {
        const g = await within(newsFeed('Google News', `https://news.google.com/rss/search?q=${encodeURIComponent('"' + LEAGUE_WORD[league] + '" when:3d')}&hl=en-US&gl=US&ceid=US:en`), 2000);
        items = items.concat(g.filter(fresh).filter((n) => GNEWS_OK.test(n.source) && hit(n)));
      }
    }
    const seen = new Set();
    items = items.filter((n) => { const k = fold(n.title).slice(0, 60); if (seen.has(k)) return false; seen.add(k); return true; });
    if (teams.length || player) items.sort((a, b) => Date.parse(b.published || 0) - Date.parse(a.published || 0));
    else {   // league headlines: newest first, but no single publisher fills the screen
      items.sort((a, b) => Date.parse(b.published || 0) - Date.parse(a.published || 0));
      const per = new Map(); items = items.filter((n) => { const c = (per.get(n.source) || 0) + 1; per.set(n.source, c); return c <= 4; });
    }
    items = items.slice(0, 16).map(({ desc, seen, ...n }) => ({ ...n, published: isoZ(n.published) }));
    await resolveLinks(items, 16);
    await enrichAll(items, 1500);
    return items.filter((n) => n.thumb).slice(0, 8);   // owner: no photo-less cards
  }

  // ── newest-first lists (no team needed) ────────────────────────────────────────────────────────────────────
  /// Build 27 (owner IMG_9078 / IMG_9080: Eintracht / Rangers / Man City under MLS, BBC soccer under NCAA basketball):
  /// a league's list holds only stories about that league — from a feed that covers only it, naming the league, or
  /// naming one of its teams — and never a story that names another league's words instead. With nothing relevant
  /// the list is empty (the app hides that section); there is no fallback to the whole sport any more.
  const relMemo = new Map();   // league|link → bool
  function relevant(league, n, f) {
    const k = league + '|' + n.link; if (relMemo.has(k)) return relMemo.get(k);
    const t = ' ' + fold(n.title + ' ' + (n.desc || '')) + ' ';
    const own = LEAGUE_KW[league] || [];
    const ownWord = own.some((w) => t.includes(' ' + w + ' '));
    // a league's own feed counts only for the feed's own stories (Yahoo's NBA feed also syndicates BBC items)
    // Yahoo's league feeds carry general items too (/general/…): only its /nba/ (/nfl/ …) articles are that league's.
    const YSEG = { 'basketball/nba': 'nba', 'football/nfl': 'nfl', 'hockey/nhl': 'nhl', 'baseball/mlb': 'mlb' };
    const ySeg = /^https:\/\/sports\.yahoo\.com\//.test(n.link) && YSEG[league];
    const dedicated = (!!(f && f.leagues && f.leagues.includes(league)) && (!f.src || n.source === f.src) && (!ySeg || n.link.includes('/' + ySeg + '/'))) || n.espnLeague === league;
    let ok = dedicated || ownWord;
    // cups (Champions League, World Cup …): only stories that name the competition. Leagues: also a story whose
    // HEADLINE names one of its teams — not one from another league's own publisher (a Bundesliga site's "Red Bulls").
    const otherFeed = !!(f && f.leagues && !f.leagues.includes(league));
    const offPath = ySeg && !n.link.includes('/' + ySeg + '/');   // Yahoo /general/…: only if it names the league
    if (!ok && !otherFeed && !offPath && !/^soccer\/(uefa|fifa|conmebol|concacaf|afc)\./.test(league)) ok = TA.namesLeagueTeam(n.title, league);
    // another league named, this one not (a Premier League story that mentions an MLS loanee)
    if (ok && !ownWord && !dedicated) {
      const other = Object.entries(LEAGUE_KW).some(([lg, ws]) => lg !== league && lg.split('/')[0] === league.split('/')[0] && !/^soccer\/(uefa|fifa)/.test(lg) && ws.some((w) => t.includes(' ' + w + ' ')));
      if (other) ok = false;
    }
    if (ok && isDomestic(league) && n.espnLeague !== league && otherComp(league, n)) ok = false;
    relMemo.set(k, ok); if (relMemo.size > 40000) relMemo.clear();
    return ok;
  }
  function latestNews(league, limit, since, extra = []) {
    const sport = league ? String(league).split('/')[0] : '';
    const fs_ = [...polled.values()].filter((f) => f.kind === 'news' && (!sport || f.sport === sport));
    let items = fs_.flatMap((f) => f.items.map((n) => ({ n, f })));
    if (league) {
      items = items.concat(extra.map((n) => ({ n, f: { sport, leagues: [league] } })));
      items = items.filter(({ n, f }) => relevant(league, n, f));
    }
    const t = (x) => Date.parse(x.n.published || '') || x.n.seen || 0;
    items.sort((a, b) => t(b) - t(a));
    const seen = new Set(); const sinceT = Date.parse(since || '');
    return items.filter(({ n }) => { const k = newsKey(n); if (seen.has(k)) return false; seen.add(k); return true; })
      .filter((x) => !Number.isFinite(sinceT) || t(x) > sinceT).filter((x) => Date.now() - t(x) < 10 * 864e5)
      .filter(({ n }) => applyCached(n).thumb && /^https:\/\//.test(n.thumb))
      .slice(0, limit).map(({ n, f }) => pubNews(n, f));
  }
  async function latestVideos(league, limit, since) {
    const chs = league ? (LEAGUE_CH[league] || []) : [...new Set(Object.values(CH))];
    const sinceT = Date.parse(since || '');
    const seen = new Set();
    let items = chs.flatMap((c) => channelItems(c)).filter((v) => { if (seen.has(v.videoId)) return false; seen.add(v.videoId); return true; })
      .filter(videoOk).filter((v) => !Number.isFinite(sinceT) || Date.parse(v.published) > sinceT);
    items.sort((a, b) => Date.parse(b.published) - Date.parse(a.published));
    items = items.slice(0, limit + 6);
    const ok = await Promise.race([Promise.all(items.map((v) => embeddable(v.videoId))), new Promise((r) => setTimeout(() => r(null), 4000))]);
    return items.map((v, i) => ({ v, e: ok ? ok[i] : null })).filter((x) => x.e !== false).slice(0, limit)
      .map((x) => Object.assign(pubVid(x.v), { embeddable: x.e === true ? true : null }));
  }

  // Build 25: every thumbnail a news answer hands out is noted (b25thumb serves only these, and makes them ahead).
  const thumbSeen = new Map();
  const noteThumbs = (obj) => { if (obj && Array.isArray(obj.news)) for (const n of obj.news) if (n && n.thumb && !thumbSeen.has(n.thumb)) {
    thumbSeen.set(n.thumb, Date.now()); if (thumbSeen.size > 30000) thumbSeen.delete(thumbSeen.keys().next().value); try { onThumb(n.thumb); } catch {} } };
  const json = (res, code, obj, cache = 'public, max-age=600') => {
    noteThumbs(obj);
    res.writeHead(code, { 'Content-Type': 'application/json', 'Cache-Control': cache }); res.end(JSON.stringify(obj));
  };
  const lastUpdate = (kind) => { const t = Math.max(0, ...[...polled.values()].filter((f) => f.kind === kind).map((f) => f.at)); return t ? isoZ(t) : null; };
  function etagJson(req, res, obj) {
    noteThumbs(obj);
    const body = JSON.stringify(obj); const tag = '"' + sha(body).slice(0, 22) + '"';
    const h = { 'Content-Type': 'application/json', 'Cache-Control': 'public, max-age=5, must-revalidate', ETag: tag, 'Access-Control-Allow-Origin': '*', 'Access-Control-Expose-Headers': 'ETag' };
    const inm = String(req.headers['if-none-match'] || '');
    if (inm && inm.split(',').map((x) => x.trim().replace(/^W\//, '')).includes(tag)) { res.writeHead(304, h); return res.end(); }
    res.writeHead(200, h); res.end(body);
  }
  const q = (url, k, n = 80) => String(url.searchParams.get(k) || '').normalize('NFC').replace(/[^\p{L}\p{N}_\-:.\/#,+ '&]/gu, '').slice(0, n);

  const EMBED = (id) => `<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
<meta name="referrer" content="strict-origin-when-cross-origin"><style>html,body{margin:0;height:100%;background:#000;overflow:hidden}#p{position:absolute;inset:0;width:100%;height:100%}</style></head>
<body><div id="p"></div><script>
function post(m){try{window.webkit.messageHandlers.i20.postMessage(m)}catch(e){}}
(function(){var f=null;try{Object.defineProperty(window,'__i24load',{configurable:false,get:function(){return function(id){if(/^ev\\d+$/.test(id)){location.replace(location.pathname+'?v='+encodeURIComponent(id))}else if(f){f(id)}}},set:function(x){f=x}})}catch(e){}})();
var tag=document.createElement('script');tag.src='https://www.youtube.com/iframe_api';document.head.appendChild(tag);
function onYouTubeIframeAPIReady(){new YT.Player('p',{host:'https://www.youtube-nocookie.com',videoId:'${id}',
playerVars:{playsinline:1,rel:0,modestbranding:1,origin:location.origin},
events:{onReady:function(){post('ready')},onError:function(e){post('error:'+e.data)},onStateChange:function(e){post('state:'+e.data)}}});}
setTimeout(function(){if(!window.YT||!YT.Player)post('error:load')},8000);
</script></body></html>`;

  const canon = (name, league) => { if (!name) return name; const t = TA.resolve(name, league); return t ? t.display : (SA.display(name) || name); };
  // Build 24 (owner IMG_9036): phones report embeds that refuse to play (101/150/152/153 …). Server-side playability
  // checks are refused from the VPS (YouTube answers "unavailable" to datacenter IPs), so real phones are the truth.
  // Reported videos go out with embed:false (the app opens YouTube's watch page in-app) and a match / team list puts
  // the embeddable copies first. Kept 14 days in /data/unplayable.json.
  const UNP_FILE = dataDir && path.join(dataDir, 'unplayable.json');
  const unplay = new Map();
  try { if (UNP_FILE && fs.existsSync(UNP_FILE)) for (const [k, v] of Object.entries(JSON.parse(fs.readFileSync(UNP_FILE, 'utf8')))) unplay.set(k, v); } catch {}
  let unpTimer = null;
  const saveUnp = () => { if (!UNP_FILE || unpTimer) return; unpTimer = setTimeout(() => { unpTimer = null; const now = Date.now();
    for (const [k, v] of unplay) if (now - v.at > 14 * 864e5) unplay.delete(k);
    try { fs.writeFileSync(UNP_FILE + '.tmp', JSON.stringify(Object.fromEntries(unplay))); fs.renameSync(UNP_FILE + '.tmp', UNP_FILE); } catch (e) { log('b24 unplayable save', e.message); } }, 5000); };
  isUnpRef = (id) => isUnp(id);
  const isUnp = (id) => { const u = unplay.get(id); return !!(u && Date.now() - u.at < 14 * 864e5); };
  const decorate = (list, sortOk) => {
    const out = list.map((x) => (isUnp(x.videoId) ? { ...x, embed: false, embeddable: false } : x));
    if (sortOk) out.sort((a, b) => (a.embed === false) - (b.embed === false));   // stable: keeps the relevance order otherwise
    return out;
  };
  stats.unplayable = () => unplay.size;
  const lastRep = new Map();
  /// Data-centre ranges (free, public): AWS ip-ranges.json, Google Cloud cloud.json, GitHub Actions runners (meta).
  /// Refreshed daily, kept in /data/dcranges.json.
  const DC = (() => {
    const net = require('net'); let bl = new net.BlockList(); let n = 0;
    const DC_FILE = dataDir && path.join(dataDir, 'dcranges.json');
    const build = (cidrs) => { const b = new net.BlockList(); let k = 0;
      for (const c of cidrs) { const [a, m] = String(c).split('/'); try { b.addSubnet(a, +m, a.includes(':') ? 'ipv6' : 'ipv4'); k++; } catch {} }
      bl = b; n = k; };
    try { if (DC_FILE && fs.existsSync(DC_FILE)) build(JSON.parse(fs.readFileSync(DC_FILE, 'utf8'))); } catch {}
    async function refresh() {
      const all = [];
      try { const j = JSON.parse(await get('https://ip-ranges.amazonaws.com/ip-ranges.json', 15000)); for (const p of j.prefixes || []) all.push(p.ip_prefix); } catch (e) { log('b25d dc aws', e.message); }
      try { const j = JSON.parse(await get('https://www.gstatic.com/ipranges/cloud.json', 15000)); for (const p of j.prefixes || []) all.push(p.ipv4Prefix || p.ipv6Prefix); } catch (e) { log('b25d dc gcp', e.message); }
      try { const j = JSON.parse(await get('https://api.github.com/meta', 15000, { Accept: 'application/json' })); for (const c of [...(j.actions || []), ...(j.actions_macos || [])]) all.push(c); } catch (e) { log('b25d dc github', e.message); }
      const v4 = [...new Set(all.filter((c) => c && !c.includes(':')))];
      if (v4.length > 1000) { build(v4); try { fs.writeFileSync(DC_FILE + '.tmp', JSON.stringify(v4)); fs.renameSync(DC_FILE + '.tmp', DC_FILE); } catch {} log('b25d dc ranges', v4.length); }
    }
    setTimeout(() => refresh().catch(() => {}), 3000).unref?.(); setInterval(() => refresh().catch(() => {}), 864e5).unref?.();
    return { has: (ip) => { if (!ip) return false; try { return bl.check(ip, ip.includes(':') ? 'ipv6' : 'ipv4'); } catch { return false; } }, size: () => n };
  })();
  stats.dcRanges = () => DC.size();
  const routes = {
    'POST /x/videos/unplayable': (req, res) => {
      // Build 25d: a phone on a data-centre address (cloud VPN / CI runner: AWS, Google Cloud, GitHub Actions) gets
      // YouTube's bot wall in every embed (error 150 on every video), and the app's swap-to-next turned one failure
      // into a burst for the whole list. Those reports are dropped; so is a second report from one phone < 3 s later.
      const ip = String(req.headers['x-real-ip'] || String(req.headers['x-forwarded-for'] || '').split(',')[0] || req.socket.remoteAddress || '').trim().replace(/^::ffff:/, '');
      const dc = DC.has(ip); const last = lastRep.get(ip) || 0; const burst = Date.now() - last < 3000; lastRep.set(ip, Date.now());
      if (lastRep.size > 5000) lastRep.delete(lastRep.keys().next().value);
      if (dc || burst) { stats.unpDropped = stats.unpDropped || { dc: 0, burst: 0 }; stats.unpDropped[dc ? 'dc' : 'burst']++; req.resume(); return json(res, 200, { ok: true }, 'no-store'); }
      let n = 0; const chunks = [];
      req.on('data', (c) => { n += c.length; if (n < 2000) chunks.push(c); });
      req.on('end', () => {
        try {
          const b = JSON.parse(Buffer.concat(chunks).toString('utf8') || '{}');
          const id = String(b.v || ''); const code = String(b.code || '').slice(0, 12); const cc = String(b.cc || '').replace(/[^A-Za-z]/g, '').slice(0, 3).toUpperCase();
          if (!/^[\w-]{6,20}$/.test(id) || code === 'net') return json(res, 400, { ok: false }, 'no-store');
          const u = unplay.get(id) || { codes: [], cc: [], n: 0, at: 0 };
          if (!u.codes.includes(code)) u.codes.push(code); if (cc && !u.cc.includes(cc)) u.cc.push(cc);
          u.n++; u.at = Date.now(); u.ip = sha(ip).slice(0, 10); unplay.set(id, u); saveUnp();
          json(res, 200, { ok: true }, 'no-store');
        } catch { json(res, 400, { ok: false }, 'no-store'); }
      });
    },
    'GET /x/videos/unplayable': (req, res) => json(res, 200, { count: unplay.size, items: Object.fromEntries(unplay) }, 'no-store'),
    'GET /x/videos': async (req, res, url) => {
      try {
        const lg = q(url, 'league', 40);
        // any spelling ("Inter", "Inter Milan", "INT") → the league's own name, so they share one answer
        const home = canon(q(url, 'home'), lg), away = canon(q(url, 'away'), lg), team = canon(q(url, 'team'), lg);
        // no game / team: the league's latest official uploads (same as /x/videos/latest?league=)
        const lname = q(url, 'lname', 60), teamId = q(url, 'teamId', 10);
        // b25c: a game's cold lookup waits at most ~7.5 s too (it keeps running and is cached for the next poll)
        const pend = () => Object.assign([], { pending: true });
        // Build 41 (owner: the game's own clips were never shown): the game summary's clips (full highlight + goal
        // clips, played by the system player through /embed?v=ev…) lead the list, the YouTube uploads follow.
        const cc = String(url.searchParams.get('cc') || '').toUpperCase().slice(0, 2) || null;
        const evP = clips && home && away ? within(clips.gameClips(lg, q(url, 'home'), q(url, 'away'), q(url, 'kickoff', 30), cc), 4500)
          : clips && team && /^\d{1,10}$/.test(teamId) ? within(clips.teamClips(lg, teamId, cc).then((l) => l.map((c) => ({ videoId: c.id, title: c.title, published: c.published, channel: q(url, 'team'), thumb: c.thumb, embeddable: true, dur: c.dur, mp4: c.mp4, hls: c.hls, kind: c.kind, goal: c.goal, event: c.event }))), 4500)
          : Promise.resolve([]);
        let v = home && away ? await Promise.race([videosCached(lg, home, away, q(url, 'kickoff', 30), '', lname).catch(() => []), new Promise((r) => setTimeout(() => r(pend()), 7500))])
          : team ? await teamVideos(lg, team, teamId, lname)
          : (await cached('vl:' + lg, 60000, () => latestVideos(lg, 20), 30000, gen.yt)).map(({ videoId, title, published, channel, thumb, embeddable }) => ({ videoId, title, published, channel, thumb, embeddable: embeddable ?? null }));
        const ev = await evP.catch(() => []);
        if (Array.isArray(ev) && ev.length) {
          const yt = decorate(Array.isArray(v) ? v : [], true);
          return json(res, 200, { videos: [...ev, ...yt] }, 'public, max-age=5');
        }
        const pending = !!(v && v.pending && !v.length);
        json(res, 200, pending ? { videos: [], pending: true } : { videos: decorate(v, !!((home && away) || team)) }, pending ? 'no-store' : 'public, max-age=15');
      } catch (e) { log('b20m videos', e.message); json(res, 200, { videos: [] }, 'no-store'); }
    },
    'GET /x/news': async (req, res, url) => {
      try {
        const teams = ['team', 'team2'].map((k) => canon(q(url, k), q(url, 'league', 40))).filter(Boolean);
        if (!teams.length && !q(url, 'player')) {
          // no team / player: the league's latest (same as /x/news/latest?league=), topped up with league headlines
          const lg = q(url, 'league', 40);
          let n = latestNews(lg, 20).map(({ title, link, source, published, thumb, desc }) => ({ title, link, source, published, thumb, desc }));
          // Build 24: ESPN's own stories for this competition, merged newest first (each story once).
          const es = (await within(espnNews(lg), 2500)).filter((x) => x.thumb && Date.now() - Date.parse(x.published || 0) < 10 * 864e5)
            .map(({ title, link, source, published, thumb, desc }) => ({ title, link, source, published, thumb, desc: cleanDesc(desc, title) }));
          if (es.length) {
            const have = new Set(n.map((x) => fold(x.title).slice(0, 60)));
            n = n.concat(es.filter((x) => !have.has(fold(x.title).slice(0, 60))))
              .sort((a, b) => Date.parse(b.published || 0) - Date.parse(a.published || 0)).slice(0, 20);
          }
          if (n.length < 8) {
            const extra = await cached(`nw:${lg}||`, 10 * 60000, () => newsFor(lg, [], ''), 5 * 60000, gen.news + ':' + gen.thumb).catch(() => []);
            const have = new Set(n.map((x) => fold(x.title).slice(0, 60)));
            n = n.concat(extra.filter((x) => !have.has(fold(x.title).slice(0, 60)))).slice(0, 20);
          }
          n.sort((a, b) => Date.parse(b.published || 0) - Date.parse(a.published || 0));   // newest first, always
          n.forEach(b41Know);
          return json(res, 200, { news: n }, 'public, max-age=15');
        }
        const n = await cached(`nw:${q(url, 'league', 40)}|${teams.map(fold).join(',')}|${fold(q(url, 'player'))}`, 10 * 60000,
          () => newsFor(q(url, 'league', 40), teams, q(url, 'player')), 5 * 60000, gen.news + ':' + gen.thumb);
        n.forEach(b41Know);
        json(res, 200, { news: n.map((x) => ({ ...x, desc: cleanDesc(x.desc, x.title) })) }, 'public, max-age=15');
      } catch (e) { log('b20m news', e.message); json(res, 200, { news: [] }, 'no-store'); }
    },
    // Build 41: one story for the app's article page — the feed's own fields; when the feed's summary is short, the
    // article page's og:description (the publisher's own summary). Only stories our lists handed out.
    'GET /x/article': async (req, res, url) => {
      const link = String(url.searchParams.get('u') || '').slice(0, 800);
      const k = known.get(link);
      if (!k) return json(res, 404, { error: 'unknown story' }, 'max-age=60');
      let desc = cleanDesc(k.desc, k.title), image = k.thumb || null;
      if (desc.length < 140 || !image) {
        const m = await within(pageMeta(link), 5500);
        const md = m && !Array.isArray(m) ? cleanDesc(m.desc, k.title) : '';
        if (md.length > desc.length) desc = md;
        if (!image && m && m.image) image = m.image;
      }
      json(res, 200, { title: k.title, link, source: k.source || '', published: isoZ(k.published), thumb: /^https:\/\//.test(image || '') ? image : null, desc }, 'public, max-age=300');
    },
    'GET /x/news/latest': async (req, res, url) => {
      const lim = Math.max(1, Math.min(50, parseInt(url.searchParams.get('limit'), 10) || 20));
      // Build 27: ESPN's own stories for the competition join the publisher feeds (college / MLS lists had none).
      const lg = q(url, 'league', 40);
      const es = lg ? await within(espnNews(lg), 2000) : [];
      const n = latestNews(lg, lim, q(url, 'since', 40), es);
      etagJson(req, res, { news: n, updated: lastUpdate('news') });
    },
    'GET /x/videos/latest': async (req, res, url) => {
      try {
        const lim = Math.max(1, Math.min(50, parseInt(url.searchParams.get('limit'), 10) || 20));
        const v = await latestVideos(q(url, 'league', 40), lim, q(url, 'since', 40));
        etagJson(req, res, { videos: v, updated: lastUpdate('yt') });
      } catch (e) { log('b21 videos/latest', e.message); json(res, 200, { videos: [] }, 'no-store'); }
    },
    // which team a name means, and the aliases headlines / titles are matched on
    'GET /x/teams/resolve': (req, res, url) => {
      const lg = q(url, 'league', 40), nm = q(url, 'name'); const t = TA.resolve(nm, lg);
      json(res, 200, { name: nm, league: lg, team: t ? t.display : null, leagues: t && t.leagues ? [...t.leagues] : [], aliases: TA.aliases(nm, lg), search: TA.searchNames(nm, lg), index: TA.stats() }, 'public, max-age=60');
    },
    'GET /x/media/stats': (req, res) => {
      const d = stats.delays.map((x) => x.delaySec).sort((a, b) => a - b);
      const med = (arr) => (arr.length ? arr[Math.floor(arr.length / 2)] : null);
      const by = (k) => stats.delays.filter((x) => x.kind === k).map((x) => x.delaySec).sort((a, b) => a - b);
      json(res, 200, { started: stats.started, pushed: stats.pushed, embed: stats.embed, embedLists: stats.embedLists, unpDropped: stats.unpDropped || null, dcRanges: DC.size(), thumbs: { ...tstats, cached: pimg.size, active, waiting: queue.length },
        delay: { all: { n: d.length, medianSec: med(d) }, news: { n: by('news').length, medianSec: med(by('news')) }, video: { n: by('video').length, medianSec: med(by('video')) } },
        recent: stats.delays.slice(-25).reverse(),
        websub: { notes: stats.websub.notes, bad: stats.websub.bad, last: stats.websub.last.slice(-10), verified: Object.keys(stats.websub.verified).length, channels: new Set(Object.values(CH)).size },
        backoff: [...hosts.entries()].map(([h, x]) => ({ host: h, fails: x.fails, last: x.last, untilSec: Math.max(0, Math.round((x.until - Date.now()) / 1000)) })),
        feeds: [...polled.values()].map((f) => ({ src: f.src, kind: f.kind, sport: f.sport, last: f.last, polls: f.polls, n200: f.n200, n304: f.n304, same: f.same, errors: f.errors,
          items: f.items.length, ms: f.ms, agoSec: f.at ? Math.round((Date.now() - f.at) / 1000) : null, validators: !!(f.etag || f.lm) })) }, 'no-store');
    },
    'GET /x/websub': (req, res, url) => {
      const mode = url.searchParams.get('hub.mode'), topic = url.searchParams.get('hub.topic') || '', ch = url.searchParams.get('hub.challenge') || '';
      const cid = (topic.match(/channel_id=([\w-]+)/) || [])[1];
      if (mode === 'subscribe' && cid && Object.values(CH).includes(cid) && /^[\w\-.~]{1,200}$/.test(ch)) {
        const lease = parseInt(url.searchParams.get('hub.lease_seconds'), 10) || 432000;
        stats.websub.verified[cid] = { at: Date.now(), expires: Date.now() + lease * 1000 };
        res.writeHead(200, { 'Content-Type': 'text/plain' }); return res.end(ch);
      }
      res.writeHead(404); res.end();
    },
    'POST /x/websub': (req, res) => {
      const chunks = []; let n = 0;
      req.on('data', (d) => { n += d.length; if (n > 512 * 1024) req.destroy(); else chunks.push(d); });
      req.on('end', () => {
        res.writeHead(204); res.end();
        const body = Buffer.concat(chunks);
        const sig = String(req.headers['x-hub-signature'] || '');
        const want = 'sha1=' + crypto.createHmac('sha1', websubSecret()).update(body).digest('hex');
        if (sig.length !== want.length || !crypto.timingSafeEqual(Buffer.from(sig), Buffer.from(want))) { stats.websub.bad++; return; }
        stats.websub.notes++;
        onNotify(body.toString('utf8')).catch((e) => log('b21 websub', e.message));
      });
    },
    'GET /embed': (req, res, url) => {
      const id = String(url.searchParams.get('v') || ''); if (!/^[\w-]{6,20}$/.test(id)) { res.writeHead(400); return res.end('bad'); }
      // Build 41: a game clip (ev<id>) plays in the system's HTML5 player on our own page (same messages as YouTube's).
      if (/^ev\d{4,14}$/.test(id) && clips && process.env.B43_EV_CLIPS === 'on') {   // b43: off by default
        return clips.clipFile(id).then((k) => {
          if (!k) { res.writeHead(404, { 'Content-Type': 'text/plain' }); return res.end('gone'); }
          res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'public, max-age=3600' }); res.end(clips.embedPage(k));
        }).catch(() => { res.writeHead(502); res.end(); });
      }
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'public, max-age=86400' }); res.end(EMBED(id));
    },
  };
  /// Start polling (staggered over the first ~20 s) and WebSub. Not started on require (tests).
  function start() {
    if (running) return; running = true; TA.start({ dataDir, log }); stats.started = new Date().toISOString();
    let i = 0; for (const f of polled.values()) schedule(f, 500 + (i++) * 900 + Math.random() * 500);
    setTimeout(() => subscribeAll().catch((e) => log('b21 websub', e.message)), 8000).unref?.();
    setInterval(() => subscribeAll().catch(() => {}), 12 * 3600000).unref?.();
  }
  return { routes, videosFor, newsFor, candidates, clubChannel, start, latestNews, latestVideos, stats, thumbKnown: (u) => thumbSeen.has(u) };
}

module.exports = { make, aliases, mentions, feedThumb, pageImage, upgradeImg, isoZ };
