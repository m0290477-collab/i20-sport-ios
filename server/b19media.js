'use strict';
// Build 19 (owner 2026-11-30): official match highlight videos + publisher headlines, $0, no keys.
//   GET /x/videos?league=&home=&away=&kickoff=<ISO>   official league/club YouTube uploads for one game (channel RSS,
//                                                     matched by both team names + date); embeddable ones only
//   GET /x/videos?league=&team=                       recent official uploads that name one club
//   GET /x/news?league=&team=&player=&q=              publisher RSS headlines naming the team / player
//   GET /embed?v=<id>                                 the official YouTube embed player, served from our own https
//                                                     page (a real origin + Referer, so embeds play inside the app);
//                                                     posts "error" to the app when the video can't play (geo, removed)
// Nothing is downloaded or re-hosted: the app plays YouTube's own player with its branding; news opens the
// publisher's page in the in-app browser. Every list is empty (never guessed) when nothing matches.

const UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15';

// Official channels per league (channel RSS needs no API key).
const CH = {
  PL: 'UCG5qGWdu8nIRZqJ_GgDwQ-w', LALIGA: 'UCTv-XvfzLX3i4IGWAm4sbmA', SERIEA: 'UCBJeMCIeLQos7wacox4hmLQ',
  LIGUE1: 'UCQsH5XtIc9hONE1BQjucM0g', MLS: 'UCSZbXT5TLLW_i-5W8FZpFsg', UEFA: 'UCyGa1YEx9ST66rYrJTGIKOw',
  FIFA: 'UCpcTrCXblq78GZrTUTLWeBw', NBA: 'UCWJ2lWNubArHWmf3FIHbfcQ', NFL: 'UCDVYQ4Zhbm3S2dlz7P1GBDg',
  NHL: 'UCqFMzb-4AUf6WAIbl132QKA', MLB: 'UCoLrcjPV5PbUrUyXq5mjc_A',
};
const LEAGUE_CH = {
  'soccer/eng.1': [CH.PL], 'soccer/esp.1': [CH.LALIGA], 'soccer/ita.1': [CH.SERIEA], 'soccer/fra.1': [CH.LIGUE1],
  'soccer/usa.1': [CH.MLS], 'soccer/uefa.champions': [CH.UEFA], 'soccer/uefa.europa': [CH.UEFA], 'soccer/uefa.europa.conf': [CH.UEFA],
  'soccer/fifa.world': [CH.FIFA], 'basketball/nba': [CH.NBA], 'football/nfl': [CH.NFL], 'hockey/nhl': [CH.NHL], 'baseball/mlb': [CH.MLB],
};
// Publisher feeds per sport (free syndication; headline + link + feed thumbnail only).
const NEWS = {
  soccer: [['BBC Sport', 'https://feeds.bbci.co.uk/sport/football/rss.xml'], ['ESPN', 'https://www.espn.com/espn/rss/soccer/news']],
  basketball: [['ESPN', 'https://www.espn.com/espn/rss/nba/news'], ['BBC Sport', 'https://feeds.bbci.co.uk/sport/basketball/rss.xml']],
  football: [['ESPN', 'https://www.espn.com/espn/rss/nfl/news'], ['BBC Sport', 'https://feeds.bbci.co.uk/sport/american-football/rss.xml']],
  hockey: [['ESPN', 'https://www.espn.com/espn/rss/nhl/news']],
  baseball: [['ESPN', 'https://www.espn.com/espn/rss/mlb/news']],
};

const fold = (s) => String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()
  .replace(/&amp;/g, '&').replace(/[^a-z0-9& ]/g, ' ').replace(/\s+/g, ' ').trim();
const STOP = new Set(['fc', 'cf', 'afc', 'sc', 'ac', 'club', 'de', 'the', 'city', 'united', 'real', 'athletic', 'sporting', 'and', '&']);
/// Ways a club is written in a title: full name, without FC etc., its last distinctive word ("Wolverhampton
/// Wanderers" → "wolverhampton", "wanderers"; "Los Angeles Lakers" → "lakers").
function aliases(name) {
  const f = fold(name); if (!f) return [];
  const words = f.split(' ').filter((w) => !STOP.has(w));
  const out = new Set([f, words.join(' ')]);
  if (words.length) { out.add(words[words.length - 1]); if (words[0].length >= 5) out.add(words[0]); }
  const known = { 'manchester united': ['man utd', 'man united'], 'manchester city': ['man city'], 'tottenham hotspur': ['spurs', 'tottenham'],
    'paris saint germain': ['psg'], 'internazionale': ['inter'], 'inter milan': ['inter'], 'ac milan': ['milan'], 'atletico madrid': ['atletico', 'atleti'],
    'brighton & hove albion': ['brighton'], 'wolverhampton wanderers': ['wolves'], 'nottingham forest': ['forest', "nott'm forest"], 'west ham united': ['west ham'],
    'newcastle united': ['newcastle'], 'real madrid': ['real madrid'], 'real sociedad': ['real sociedad'], 'real betis': ['betis'] };
  for (const a of (known[f] || [])) out.add(a);
  return [...out].filter((a) => a.length >= 3);
}
const mentions = (text, name) => { const t = ' ' + fold(text) + ' '; return aliases(name).some((a) => t.includes(' ' + a + ' ')); };
const unx = (s) => String(s || '').replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, '$1').replace(/&amp;/g, '&').replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>').trim();

function make({ log }) {
  const cache = new Map();
  async function cached(key, ttl, fn) {
    const c = cache.get(key); if (c && Date.now() - c.at < ttl) return c.v;
    try { const v = await fn(); cache.set(key, { at: Date.now(), v }); if (cache.size > 800) cache.delete(cache.keys().next().value); return v; }
    catch (e) { if (c) return c.v; throw e; }
  }
  async function text(url, ms = 9000) {
    const ac = new AbortController(); const to = setTimeout(() => ac.abort(), ms);
    try { const r = await fetch(url, { headers: { 'User-Agent': UA }, signal: ac.signal }); if (!r.ok) { const e = new Error('HTTP ' + r.status); e.status = r.status; throw e; } return await r.text(); }
    finally { clearTimeout(to); }
  }
  const feed = (cid) => cached('yt:' + cid, 15 * 60000, async () => {
    const x = await text(`https://www.youtube.com/feeds/videos.xml?channel_id=${cid}`);
    const channel = unx((x.match(/<author>\s*<name>([\s\S]*?)<\/name>/) || [])[1]);
    return [...x.matchAll(/<entry>([\s\S]*?)<\/entry>/g)].map((m) => {
      const e = m[1];
      return { videoId: (e.match(/<yt:videoId>([\w-]+)<\/yt:videoId>/) || [])[1], title: unx((e.match(/<title>([\s\S]*?)<\/title>/) || [])[1]),
        published: (e.match(/<published>([^<]+)<\/published>/) || [])[1], channel,
        thumb: (e.match(/<media:thumbnail url="([^"]+)"/) || [])[1] || null, desc: unx((e.match(/<media:description>([\s\S]*?)<\/media:description>/) || [])[1]).slice(0, 400) };
    }).filter((v) => v.videoId && v.title);
  });
  /// oEmbed answers 401 when the uploader disabled embedding; those never reach the app.
  const embeddable = (id) => cached('oe:' + id, 12 * 3600000, async () => {
    try { const r = await fetch(`https://www.youtube.com/oembed?format=json&url=${encodeURIComponent('https://www.youtube.com/watch?v=' + id)}`, { headers: { 'User-Agent': UA } }); return r.ok; }
    catch { return false; }
  });
  const isShort = (v) => /#shorts?\b/i.test(v.title + ' ' + v.desc);
  const highlightWord = /highlight|resumen|résumé|sintesi|goals|all goals|extended|recap|game highlights/i;
  const out = (v) => ({ videoId: v.videoId, title: v.title, published: v.published, channel: v.channel, thumb: v.thumb || `https://i.ytimg.com/vi/${v.videoId}/hqdefault.jpg` });

  async function videosFor(league, home, away, kickoff, team) {
    const chans = LEAGUE_CH[league] || []; if (!chans.length) return [];
    const lists = await Promise.all(chans.map((c) => feed(c).catch(() => [])));
    const all = lists.flat();
    const ko = Date.parse(kickoff || '');
    let pick;
    if (home && away) {
      pick = all.filter((v) => {
        if (isShort(v) || /\blive\b|pre-?match|press conference|preview|🔴/i.test(v.title)) return false;
        const t = Date.parse(v.published);
        if (Number.isFinite(ko) && (t < ko - 2 * 3600000 || t > ko + 4 * 86400000)) return false;
        const txt = v.title + ' ' + v.desc;
        return mentions(v.title, home) && mentions(v.title, away) || (mentions(txt, home) && mentions(txt, away) && highlightWord.test(v.title));
      });
      pick.sort((a, b) => (highlightWord.test(b.title) - highlightWord.test(a.title)) || (Date.parse(b.published) - Date.parse(a.published)));
      pick = pick.slice(0, 3);
    } else if (team) {
      pick = all.filter((v) => !isShort(v) && Date.now() - Date.parse(v.published) < 14 * 86400000 && mentions(v.title, team)).slice(0, 6);
    } else pick = [];
    const ok = await Promise.all(pick.map((v) => embeddable(v.videoId)));
    return pick.filter((_, i) => ok[i]).map(out);
  }

  const newsFeed = (src, url) => cached('nf:' + url, 15 * 60000, async () => {
    const x = await text(url);
    return [...x.matchAll(/<item>([\s\S]*?)<\/item>/g)].map((m) => {
      const i = m[1];
      const link = unx((i.match(/<link>([\s\S]*?)<\/link>/) || [])[1]);
      return { title: unx((i.match(/<title>([\s\S]*?)<\/title>/) || [])[1]), desc: unx((i.match(/<description>([\s\S]*?)<\/description>/) || [])[1]).replace(/<[^>]+>/g, '').slice(0, 300),
        link, source: src, published: (() => { const d = new Date(unx((i.match(/<pubDate>([\s\S]*?)<\/pubDate>/) || [])[1])); return isNaN(d) ? null : d.toISOString(); })(),
        thumb: (i.match(/<media:thumbnail[^>]*url="([^"]+)"/) || i.match(/<media:content[^>]*url="([^"]+)"/) || i.match(/<enclosure[^>]*url="([^"]+)"/) || [])[1] || null };
    }).filter((n) => n.title && /^https:\/\//.test(n.link) && !/\/(sounds|iplayer|programmes)\//.test(n.link));
  });
  async function newsFor(league, names) {
    const sport = String(league || '').split('/')[0];
    const feeds = NEWS[sport] || []; if (!feeds.length || !names.length) return [];
    const lists = await Promise.all(feeds.map(([s, u]) => newsFeed(s, u).catch(() => [])));
    const seen = new Set();
    return lists.flat()
      .filter((n) => names.some((nm) => mentions(n.title + ' ' + n.desc, nm)))
      .filter((n) => { const k = fold(n.title).slice(0, 60); if (seen.has(k)) return false; seen.add(k); return true; })
      .filter((n) => !n.published || Date.now() - Date.parse(n.published) < 10 * 86400000)
      .sort((a, b) => Date.parse(b.published || 0) - Date.parse(a.published || 0))
      .slice(0, 6).map(({ desc, ...n }) => n);
  }

  const json = (res, code, obj, cache = 'public, max-age=600') => {
    res.writeHead(code, { 'Content-Type': 'application/json', 'Cache-Control': cache }); res.end(JSON.stringify(obj));
  };
  const q = (url, k, n = 80) => String(url.searchParams.get(k) || '').normalize('NFC').replace(/[^\p{L}\p{N}_\-:.\/#,+ '&]/gu, '').slice(0, n);

  const EMBED = (id) => `<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
<meta name="referrer" content="strict-origin-when-cross-origin"><style>html,body{margin:0;height:100%;background:#000;overflow:hidden}#p{position:absolute;inset:0;width:100%;height:100%}</style></head>
<body><div id="p"></div><script>
function post(m){try{window.webkit.messageHandlers.i20.postMessage(m)}catch(e){}}
var tag=document.createElement('script');tag.src='https://www.youtube.com/iframe_api';document.head.appendChild(tag);
function onYouTubeIframeAPIReady(){new YT.Player('p',{host:'https://www.youtube-nocookie.com',videoId:'${id}',
playerVars:{playsinline:1,rel:0,modestbranding:1,origin:location.origin},
events:{onReady:function(){post('ready')},onError:function(e){post('error:'+e.data)},onStateChange:function(e){post('state:'+e.data)}}});}
setTimeout(function(){if(!window.YT||!YT.Player)post('error:load')},8000);
</script></body></html>`;

  const routes = {
    'GET /x/videos': async (req, res, url) => {
      try {
        const v = await videosFor(q(url, 'league', 40), q(url, 'home'), q(url, 'away'), q(url, 'kickoff', 30), q(url, 'team'));
        json(res, 200, { videos: v });
      } catch (e) { json(res, 200, { videos: [] }, 'no-store'); }
    },
    'GET /x/news': async (req, res, url) => {
      try {
        const names = ['team', 'team2', 'player'].map((k) => q(url, k)).filter(Boolean);
        json(res, 200, { news: await newsFor(q(url, 'league', 40), names) });
      } catch (e) { json(res, 200, { news: [] }, 'no-store'); }
    },
    'GET /embed': (req, res, url) => {
      const id = String(url.searchParams.get('v') || ''); if (!/^[\w-]{6,20}$/.test(id)) { res.writeHead(400); return res.end('bad'); }
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'public, max-age=86400' }); res.end(EMBED(id));
    },
  };
  return { routes, videosFor, newsFor };
}

module.exports = { make, aliases, mentions };
