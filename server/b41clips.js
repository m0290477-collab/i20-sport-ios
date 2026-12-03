'use strict';
// Build 41 (owner 2026-12-02, top priority): a game's own official clips (the game summary's `videos` list: the full
// highlight + one clip per goal), for every sport and league the summary carries them.
//
//   GET /x/clips?league=&event=[&cc=]        one game: { event, state, clips: [...], updated }
//   GET /x/clips?league=&team=<id>[&cc=]     one team: clips of its live / latest games, newest game first
//   GET /x/clips?league=[&cc=]               one league: clips of today's and yesterday's games, newest first
//   GET /x/clips/stats                       poller + push counters
// A clip: { id: 'ev<n>', title, dur, thumb, mp4, hls, published, kind: 'full'|'goal'|'clip', goal?: { minute, scorer,
// team, n } }. `goal` is matched from the summary's scoring events (scorer name + minute / ordinal in the title).
// `cc` (ISO region): clips whose rights list leaves that region out are not handed out; without cc nothing is cut.
//
// gameClips(): the same clips shaped like /x/videos items (videoId / embeddable / channel), so builds <= 40 show them
// in their Highlights card and play them through /embed?v=ev<n> (embedPage: the system's HTML5 video player inside our
// own page, speaking the same ready / state / error messages as the YouTube page).
//
// Push (owner): every 30 s the live and just-finished games of followed teams are checked; a new goal clip pushes
// "Goal video: <scorer> <min>'" with its picture, the full highlight pushes "Highlights: home – away". Once per device
// per clip; quiet hours, spoiler hiding, per-game mute, the Videos switch and the new Goal videos switch respected
// (missing switch = on). Tap = the in-app player (kind 'video', videoId ev<n>).

const fs = require('fs'); const path = require('path');
const SITE = 'https://site.web.api.espn.com/apis/site/v2/sports/';   // site.api.espn.com answers 403 to the VPS (Akamai)
const CLIP_API = 'https://content.core.api.espn.com/v1/video/clips/';
const fold = (s) => String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9 ]+/g, ' ').replace(/\s+/g, ' ').trim();
const isoZ = (v) => { const d = new Date(v || ''); return isNaN(d) ? null : d.toISOString(); };
const ymd = (d) => d.toISOString().slice(0, 10).replace(/-/g, '');
const ORD = { opening: 1, first: 1, second: 2, third: 3, fourth: 4, fifth: 5, hat: 3 };

const T = {
  goal: { en: "Goal video: {p} {m}", ar: 'فيديو الهدف: {p} {m}', tr: 'Gol videosu: {p} {m}', fr: 'Vidéo du but : {p} {m}', es: 'Vídeo del gol: {p} {m}' },
  full: { en: 'Highlights: {h} – {a}', ar: 'ملخص المباراة: {h} – {a}', tr: 'Maç özeti: {h} – {a}', fr: 'Résumé : {h} – {a}', es: 'Resumen: {h} – {a}' },
};
const tr = (k, lang, v) => (T[k][lang] || T[k].en).replace(/\{(\w)\}/g, (_, x) => (v[x] == null ? '' : String(v[x]))).replace(/\s+$/, '');

function make({ log = () => {}, dataDir = null, tokens = null, apnsPush = null, apnsEnabled = () => false, APNS = {}, inQuiet = () => false, gameMuted = () => false, mode = process.env.B41_CLIP_PUSH || 'dry' } = {}) {   // b42: goal-video pushes stay dry-run unless B41_CLIP_PUSH=on
  const cache = new Map();
  const memo = (key, ttl, fn) => {
    const c = cache.get(key); if (c && Date.now() - c.at < ttl) return c.p;
    const p = fn(); cache.set(key, { at: Date.now(), p }); p.catch(() => cache.delete(key));
    if (cache.size > 900) for (const [k, v] of cache) if (Date.now() - v.at > 30 * 60000) cache.delete(k);
    return p;
  };
  const getJSON = async (u, ms = 7000) => {
    const r = await fetch(u, { signal: AbortSignal.timeout(ms), headers: { 'user-agent': 'Mozilla/5.0 i24-relay', accept: 'application/json' }, redirect: 'follow' });
    if (!r.ok) throw new Error('HTTP ' + r.status); return r.json();
  };
  const stats = { started: new Date().toISOString(), lookups: 0, summaries: 0, errors: 0, ticks: 0, checked: 0, newClips: 0, pushed: 0, dry: 0, skipped: {}, last: [] };
  const skip = (k) => { stats.skipped[k] = (stats.skipped[k] || 0) + 1; };
  const note = (o) => { stats.last.unshift({ at: new Date().toISOString(), ...o }); stats.last.length = Math.min(stats.last.length, 40); };

  // Clips we handed out (the embed page and the push need the file by id), kept across restarts.
  const KF = dataDir && path.join(dataDir, 'b41clips.json');
  const known = new Map();
  try { if (KF && fs.existsSync(KF)) for (const [k, v] of Object.entries(JSON.parse(fs.readFileSync(KF, 'utf8')))) known.set(k, v); } catch {}
  let kt = null;
  const saveKnown = () => { if (!KF || kt) return; kt = setTimeout(() => { kt = null;
    while (known.size > 3000) known.delete(known.keys().next().value);
    try { fs.writeFileSync(KF + '.tmp', JSON.stringify(Object.fromEntries(known))); fs.renameSync(KF + '.tmp', KF); } catch (e) { log('b41clips save', e.message); } }, 4000); };
  const remember = (c) => { const k = known.get(c.id); if (k && k.mp4 === c.mp4 && k.hls === c.hls) return; known.delete(c.id); known.set(c.id, { mp4: c.mp4, hls: c.hls, thumb: c.thumb, title: c.title, at: Date.now() }); saveKnown(); };

  // ── parsing ────────────────────────────────────────────────────────────────────────────────────────────────
  const href = (x) => (x && typeof x.href === 'string' && /^https:\/\//.test(x.href) ? x.href : null);
  function clipOf(v) {
    if (!v || v.id == null || !v.headline) return null;
    const L = v.links || {}, S = L.source || {};
    const mp4 = href(L.mobile && L.mobile.source) || href(S.HD) || href(S) || href(S.full);
    const hls = href(S.HLS) || href(S.HLS && S.HLS.HD);
    if (!mp4 && !hls) return null;
    return { id: 'ev' + String(v.id).replace(/\D/g, ''), title: String(v.headline).slice(0, 200), dur: +v.duration || null,
      thumb: /^https:\/\//.test(v.thumbnail || '') ? v.thumbnail : null, mp4, hls, published: isoZ(v.originalPublishDate || v.lastModified),
      geo: v.geoRestrictions && Array.isArray(v.geoRestrictions.countries) ? { t: v.geoRestrictions.type, c: v.geoRestrictions.countries.map((x) => String(x).toUpperCase()) } : null };
  }
  const geoOk = (c, cc) => {
    if (!cc || !c.geo || !c.geo.c.length) return true;
    const has = c.geo.c.includes(cc) || (cc === 'GB' && c.geo.c.includes('UK'));
    return c.geo.t === 'blacklist' ? !has : has;
  };
  const isFull = (t) => /\bhighlights?\b/i.test(t) && (/\b(game|match|extended|full)\s+highlights?\b/i.test(t) || /\bvs?\.?\s|\bv\s|\bat\s/i.test(t) || /\bhighlights?\s*[:|-]/i.test(t));
  /// Scoring events of a summary, in order: { minute, scorer, team, n (scorer's n-th goal) }.
  function goalsOf(s) {
    const out = []; const per = {};
    for (const e of s.keyEvents || s.scoringPlays || []) {
      if (!(e && (e.scoringPlay === true || /goal/i.test(e.type && e.type.text || '')))) continue;
      if (/disallowed|no goal|missed|saved/i.test(e.type && e.type.text || '')) continue;
      const a = (e.participants || [])[0]; const nm = a && a.athlete && (a.athlete.displayName || a.athlete.shortName);
      if (!nm) continue;
      const k = fold(nm); per[k] = (per[k] || 0) + 1;
      out.push({ minute: String(e.clock && e.clock.displayValue || '').trim() || null, scorer: nm, short: a.athlete.shortName || null, team: e.team && e.team.id != null ? String(e.team.id) : null,
        athlete: a.athlete.id != null ? String(a.athlete.id) : null, n: per[k], own: /own goal/i.test(e.type && e.type.text || '') });
    }
    return out;
  }
  function matchGoal(c, goals, used) {
    const t = ' ' + fold(c.title) + ' ';
    const cand = goals.filter((g) => { const f = fold(g.scorer); const sur = f.split(' ').slice(-1)[0];
      return t.includes(' ' + f + ' ') || (sur.length >= 3 && t.includes(' ' + sur + ' ')) || (g.short && t.includes(' ' + fold(g.short) + ' ')); });
    if (!cand.length) return null;
    // b42 (Barcelona–Atlético 401882700: the recap "Yamal and Raphinha give Barcelona win" and "Has Yamal become
    // 'inevitable'…" were both read as goal clips): a title naming two different scorers is a recap, and a goal
    // already matched to a clip is never matched twice.
    if (new Set(cand.map((g) => fold(g.scorer))).size >= 2) return null;
    // b42 (IMG_9211: "Moreno: Güler is crucial…", "Has Yamal become 'inevitable'…" tagged as goals): a goal clip's title
    // describes a goal; interviews / analysis that only name the scorer stay plain clips.
    if (!/\b(goal|goals|scores?|scored|nets?|netted|heads?|headed|header|strikes?|struck|finish(es)?|free[- ]kick|penalty|pen|equali[sz]er|back of the net|brace|hat[- ]trick|volley|seals?|doubles?|extends?|curls?|fires?|slots?|taps?|lob|chip|opener|winner|stunner|rocket|screamer|own goal|levels?|leveller|leads?)\b/i.test(c.title)) return null;
    if (/^[^:]{2,40}:\s/.test(c.title) && !/\bgoal\b/i.test(c.title)) return null;   // "Moreno: …" quote titles
    const free = cand.filter((x) => !used.has(x)); if (!free.length) return null;
    const mm = c.title.match(/(\d{1,3})(?:st|nd|rd|th)?\s*(?:minute|min\b|')/i);
    if (mm) { const g = free.find((x) => parseInt(x.minute, 10) === +mm[1]); if (g) return g; }
    const ow = Object.keys(ORD).find((w) => new RegExp('\\b' + w + '\\b').test(t));
    if (ow) { const n = ORD[ow]; const g = free.find((x) => x.n === n) || (ow === 'opening' && goals[0] && free.includes(goals[0]) ? goals[0] : null); if (g) return g; }
    return free[0];
  }
  /// One summary → clips, ordered: full highlight, goals by minute, the rest newest first.
  function parse(s) {
    const goals = goalsOf(s); const used = new Set(); const seen = new Set(); const out = [];
    const vids = (s.videos || []).map(clipOf).filter(Boolean).sort((a, b) => Date.parse(a.published || 0) - Date.parse(b.published || 0));
    for (const c of vids) {
      if (seen.has(c.id) || seen.has(c.mp4 || c.hls)) continue; seen.add(c.id); seen.add(c.mp4 || c.hls);
      if (isFull(c.title)) c.kind = 'full';
      else { const g = matchGoal(c, goals, used); if (g) { used.add(g); c.kind = 'goal'; c.goal = { minute: g.minute, scorer: g.scorer, team: g.team, athlete: g.athlete, n: g.n }; } else c.kind = 'clip'; }
      out.push(c); remember(c);
    }
    // b42: no full highlight but a recap ("X and Y give Barcelona win over …") → that recap leads as the highlight.
    // b43 (owner IMG_9215: "Burley: Man United are in a relegation battle after defeat vs. Newcastle" led as the Full
    // highlights): a quote / pundit / interview / analysis title is never the highlight — it stays a plain clip, and with
    // no real highlight the app shows its "Video soon" slot.
    const talk = (t) => /^[^:]{2,40}:\s/.test(t) || /\?|\b(reacts?|reaction|analysis|analy[sz]es?|explains?|says|said|insists?|admits?|interview|press conference|presser|pundit|debate|verdict|discuss(es|ion)?|breaks? down|relegation battle|title race|sack|future|why|how|what|should|could|would|must|crisis|blasts?|slams?|praises?|hails?|warns?)\b/i.test(t);
    if (!out.some((c) => c.kind === 'full')) { const r = out.find((c) => c.kind === 'clip' && !talk(c.title) && /\b(win|beat|beats|draw|held|edge|thrash|rout|stun|victory|defeat)s?\b/i.test(c.title)); if (r) r.kind = 'full'; }
    const mins = (c) => parseInt(c.goal && c.goal.minute, 10) || 999;
    return [...out.filter((c) => c.kind === 'full'), ...out.filter((c) => c.kind === 'goal').sort((a, b) => mins(a) - mins(b)),
      ...out.filter((c) => c.kind === 'clip').sort((a, b) => Date.parse(b.published || 0) - Date.parse(a.published || 0))];
  }

  // ── lookups ────────────────────────────────────────────────────────────────────────────────────────────────
  const okLeague = (lg) => /^[a-z\-]+\/[a-z0-9.\-]+$/.test(lg || '');
  const stateOf = (e) => (e && ((e.competitions && e.competitions[0] && e.competitions[0].status) || e.status || {}).type || {}).state || null;
  function board(lg, day) {
    const today = !day || day === ymd(new Date());
    return memo(`sb:${lg}:${day || ''}`, today ? 10000 : 5 * 60000, () => { stats.lookups++; return getJSON(`${SITE}${lg}/scoreboard${day ? '?dates=' + day + '&limit=300' : ''}`); });
  }
  function summary(lg, ev, state, endedAgoMs) {
    // b42 (owner IMG_9195: late goal clips): finished games are re-checked every 30 s for 4 h, then every 5 min up to 24 h.
    const ttl = state === 'in' ? 8000 : state === 'post' && endedAgoMs < 4 * 3600000 ? 30000 : state === 'post' && endedAgoMs < 24 * 3600000 ? 5 * 60000 : state === 'pre' ? 5 * 60000 : 30 * 60000;
    return memo(`su:${lg}:${ev}`, ttl, () => { stats.summaries++; return getJSON(`${SITE}${lg}/summary?event=${encodeURIComponent(ev)}`, 8000); });
  }
  const sumState = (s) => (((s.header || {}).competitions || [])[0] || {}).status;
  async function eventClips(lg, ev, cc) {
    if (!okLeague(lg) || !/^\d{3,14}$/.test(String(ev))) return { event: String(ev), state: null, clips: [] };
    const prev = cache.get(`st:${lg}:${ev}`);
    const s = await summary(lg, ev, prev ? prev.state : 'in', prev ? Date.now() - prev.end : 0);
    const st = sumState(s) || {}; const state = (st.type || {}).state || null;
    const comp = ((((s.header || {}).competitions || [])[0] || {}).competitors) || [];
    const kick = Date.parse((((s.header || {}).competitions || [])[0] || {}).date || '') || Date.now();
    if (state) cache.set(`st:${lg}:${ev}`, { at: Date.now(), end: kick + 2.5 * 3600000, state, p: Promise.resolve() });
    const clips = parse(s).filter((c) => geoOk(c, cc));
    return { event: String(ev), state, home: (comp.find((c) => c.homeAway === 'home') || {}).team, away: (comp.find((c) => c.homeAway === 'away') || {}).team, comp, clips };
  }
  const names = (t) => [t.displayName, t.shortDisplayName, t.name, t.location, t.nickname, t.abbreviation].filter(Boolean).map(fold);
  const nameHit = (want, t) => { const w = fold(want); if (!w) return false; const n = names(t || {}); return n.includes(w) || n.some((x) => x.length >= 5 && (x.includes(w) || w.includes(x))); };
  /// The event of a game the app knows by league + team names + kick-off (builds <= 40 send no event id).
  async function findEvent(lg, home, away, kickoff) {
    const k = Date.parse(kickoff || '') || Date.now();
    const days = [...new Set([0, -1, 1].map((d) => ymd(new Date(k + d * 864e5))))];
    for (const day of days) {
      const sb = await board(lg, day).catch(() => null); if (!sb) continue;
      for (const e of sb.events || []) {
        const comp = (e.competitions && e.competitions[0] && e.competitions[0].competitors) || [];
        const h = comp.find((c) => c.homeAway === 'home'), a = comp.find((c) => c.homeAway === 'away');
        if (!h || !a) continue;
        const both = (nameHit(home, h.team) && nameHit(away, a.team)) || (nameHit(home, a.team) && nameHit(away, h.team));
        if (both && Math.abs(Date.parse(e.date) - k) < 30 * 3600000) return { id: String(e.id), state: stateOf(e) };
      }
    }
    return null;
  }
  /// For /x/videos (builds <= 40): the game's clips as video items.
  // b43 (owner 18:40, App Store 5.2.2/5.2.3): the scores feed's own video files are not an official embed. They are
  // switched off behind B43_EV_CLIPS (default off — set B43_EV_CLIPS=on to bring them back); the code stays.
  const evOn = () => process.env.B43_EV_CLIPS === 'on';
  async function gameClips(lg, home, away, kickoff, cc) {
    if (!evOn()) return [];
    if (!okLeague(lg) || !home || !away) return [];
    const ev = await memo(`fe:${lg}:${fold(home)}:${fold(away)}:${String(kickoff).slice(0, 13)}`, 10 * 60000, () => findEvent(lg, home, away, kickoff));
    if (!ev || ev.state === 'pre') return [];
    const r = await eventClips(lg, ev.id, cc);
    return r.clips.map((c) => ({ videoId: c.id, title: c.title, published: c.published, channel: `${home} ${away}`, thumb: c.thumb, embeddable: true,
      dur: c.dur, mp4: c.mp4, hls: c.hls, kind: c.kind, goal: c.goal, event: ev.id }));
  }
  async function teamClips(lg, team, cc) {
    if (!evOn()) return [];
    const sc = await memo(`ts:${lg}:${team}`, 10 * 60000, () => getJSON(`${SITE}${lg}/teams/${encodeURIComponent(team)}/schedule`));
    const evs = (sc.events || []).filter((e) => ['in', 'post'].includes(stateOf(e))).sort((a, b) => Date.parse(b.date) - Date.parse(a.date)).slice(0, 3);
    const out = [];
    for (const e of evs) { const r = await eventClips(lg, e.id, cc).catch(() => null); if (r) for (const c of r.clips) out.push({ ...c, event: String(e.id) }); }
    return out.slice(0, 24);
  }
  async function leagueClips(lg, cc) {
    const out = [];
    for (const day of [ymd(new Date()), ymd(new Date(Date.now() - 864e5))]) {
      const sb = await board(lg, day).catch(() => null); if (!sb) continue;
      const evs = (sb.events || []).filter((e) => ['in', 'post'].includes(stateOf(e))).slice(0, 12);
      for (const e of evs) { const r = await eventClips(lg, e.id, cc).catch(() => null); if (r) for (const c of r.clips) out.push({ ...c, event: String(e.id) }); }
    }
    return out.sort((a, b) => Date.parse(b.published || 0) - Date.parse(a.published || 0)).slice(0, 30);
  }

  // ── embed page (builds <= 40 play clips through the same web player slot) ───────────────────────────────────
  async function clipFile(id) {
    const k = known.get(id); if (k) return k;
    const n = id.slice(2);
    const j = await memo('ca:' + n, 3600000, () => getJSON(CLIP_API + n, 6000)).catch(() => null);
    const c = j && j.videos && clipOf(j.videos[0]);
    if (c) { remember(c); return known.get(id); }
    return null;
  }
  const esc = (s) => String(s || '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const embedPage = (k) => `<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}video{position:absolute;inset:0;width:100%;height:100%;background:#000;object-fit:contain}</style></head>
<body><video id="v" playsinline webkit-playsinline controls autoplay preload="auto"${k.thumb ? ` poster="${esc(k.thumb)}"` : ''}>${k.hls ? `<source src="${esc(k.hls)}" type="application/x-mpegURL">` : ''}${k.mp4 ? `<source src="${esc(k.mp4)}" type="video/mp4">` : ''}</video>
<script>
(function(){
function post(m){try{window.webkit.messageHandlers.i20.postMessage(m)}catch(e){}}
var v=document.getElementById('v'),ready=false;
function fix(n,f){try{Object.defineProperty(window,n,{value:f,writable:false,configurable:false})}catch(e){}}
fix('__i24play',function(){var p=v.play();if(p&&p.catch)p.catch(function(){})});
fix('__i24pause',function(){v.pause()});
fix('__i24stop',function(){v.pause()});
fix('__i24load',function(id){location.replace(location.pathname+'?v='+encodeURIComponent(id))});
function rd(){if(!ready){ready=true;post('ready')}}
v.addEventListener('loadedmetadata',rd);v.addEventListener('canplay',rd);
v.addEventListener('playing',function(){post('state:1')});
v.addEventListener('pause',function(){if(!v.ended)post('state:2')});
v.addEventListener('ended',function(){post('state:0')});
v.addEventListener('waiting',function(){post('state:3')});
var errs=0;v.addEventListener('error',function(){},true);
var srcs=v.getElementsByTagName('source');if(srcs.length)srcs[srcs.length-1].addEventListener('error',function(){post('error:net')});
setTimeout(function(){if(!ready)post('error:load')},15000);
})();
</script></body></html>`;

  // ── push ───────────────────────────────────────────────────────────────────────────────────────────────────
  const PF = dataDir && path.join(dataDir, 'b41clippush.json');
  let ps = { seen: {}, sent: {} };   // seen: "lg#ev" → { clipId: firstSeenMs }, sent: "tok|clip" → ms
  try { if (PF && fs.existsSync(PF)) ps = Object.assign(ps, JSON.parse(fs.readFileSync(PF, 'utf8'))); } catch {}
  let pt = null;
  const savePs = () => { if (!PF || pt) return; pt = setTimeout(() => { pt = null; const now = Date.now();
    for (const [k, t] of Object.entries(ps.sent)) if (now - t > 2 * 864e5) delete ps.sent[k];
    for (const [k, m] of Object.entries(ps.seen)) if (Object.values(m).every((t) => now - t > 2 * 864e5)) delete ps.seen[k];
    try { fs.writeFileSync(PF + '.tmp', JSON.stringify(ps)); fs.renameSync(PF + '.tmp', PF); } catch (e) { log('b41clips push save', e.message); } }, 3000); };
  const last4 = (t) => String(t).slice(-4);
  const wantsClips = (d) => d && d.master !== false && d.media && d.media.videos !== false && d.media.goalVideos !== false;
  const spoiler = (d, keys) => d.spoilerAll === true || (Array.isArray(d.spoilerTeams) && keys.some((k) => d.spoilerTeams.includes(k)));
  const shortName = (g) => { const p = String(g.scorer).split(' ');
    if (p.length < 2 || /^(j[uú]nior|jr\.?|filho|neto|sobrinho|ii|iii)$/i.test(p[p.length - 1])) return g.scorer;
    return p.slice(-1)[0]; };

  async function sendClip(tok, d, lg, ev, c, game) {
    const lang = ['en', 'ar', 'tr', 'fr', 'es'].includes(d.lang) ? d.lang : 'en';
    const h = game.home ? (game.home.shortDisplayName || game.home.displayName) : '', a = game.away ? (game.away.shortDisplayName || game.away.displayName) : '';
    const title = c.kind === 'goal' ? tr('goal', lang, { p: shortName(c.goal), m: c.goal.minute || '' }) : tr('full', lang, { h, a });
    const sc = (x) => { const y = game.comp.find((q) => q.homeAway === x); return y && y.score != null ? String(y.score) : null; };
    const body = sc('home') != null && sc('away') != null ? `${h} ${sc('home')}–${sc('away')} ${a}` : `${h} – ${a}`;
    const pl = { aps: { alert: { title, body }, sound: 'default', 'thread-id': 'clips-' + ev, 'interruption-level': 'active', 'mutable-content': 1 },
      kind: 'video', videoId: c.id, title: c.title, league: lg, eventId: ev, image: c.thumb || undefined,
      clip: { mp4: c.mp4 || undefined, hls: c.hls || undefined, dur: c.dur || undefined, kind: c.kind } };
    const what = `clip ${c.kind} ${lg} ${ev} ${c.id}`;
    if (mode === 'dry' || !apnsEnabled() || !apnsPush) { stats.dry++; log('b41clips DRY', '…' + last4(tok), what, JSON.stringify(pl.aps.alert)); note({ tok: last4(tok), dry: true, what, title }); return; }
    const r = await apnsPush(tok, pl, { 'apns-topic': APNS.topic, 'apns-push-type': 'alert', 'apns-priority': '10', 'apns-collapse-id': c.id.slice(0, 60) }, what);
    stats.pushed++; note({ tok: last4(tok), code: r && r.status, what, title });
  }

  const slowSeen = new Map();
  async function tick() {
    if (mode === 'off' || !tokens) return;
    stats.ticks++;
    const devices = tokens.get().devices || {};
    const follow = new Map();   // "lg#team" → [tok]
    for (const [tok, d] of Object.entries(devices)) { if (!wantsClips(d)) continue; for (const k of d.teams || []) { if (!follow.has(k)) follow.set(k, []); follow.get(k).push(tok); } }
    const leagues = [...new Set([...follow.keys()].map((k) => k.split('#')[0]))].filter(okLeague).slice(0, 30);
    for (const lg of leagues) {
      const sb = await board(lg, '').catch(() => null); if (!sb) continue;
      for (const e of sb.events || []) {
        const st = stateOf(e); const ageMs = Date.now() - Date.parse(e.date || 0);
        // b42: live + finished up to 24 h after kick-off; after 6 h a game is looked at every 5 min only.
        if (!(st === 'in' || (st === 'post' && ageMs < 24 * 3600000))) continue;
        if (st === 'post' && ageMs > 6 * 3600000) { const lk = 'slow:' + lg + ':' + e.id; const lt = slowSeen.get(lk) || 0; if (Date.now() - lt < 5 * 60000) continue; slowSeen.set(lk, Date.now()); if (slowSeen.size > 500) slowSeen.clear(); }
        const comp = (e.competitions && e.competitions[0] && e.competitions[0].competitors) || [];
        const keys = comp.map((c) => lg + '#' + String(c.id || (c.team && c.team.id)));
        const toks = [...new Set(keys.flatMap((k) => follow.get(k) || []))];
        if (!toks.length) continue;
        stats.checked++;
        const r = await eventClips(lg, String(e.id), null).catch((x) => { stats.errors++; return null; });
        if (!r || !r.clips.length) continue;
        const gk = lg + '#' + e.id; const fresh = !ps.seen[gk]; const seen = ps.seen[gk] || (ps.seen[gk] = {});
        const fresh_ = [];
        for (const c of r.clips) {
          if (seen[c.id]) continue;
          seen[c.id] = Date.now(); savePs();
          // first look at a game (relay restart, game just followed): only clips published in the last 15 min go out
          if (fresh && Date.now() - Date.parse(c.published || 0) > 15 * 60000) { skip('old on first look'); continue; }
          if (Date.now() - Date.parse(c.published || 0) > 90 * 60000) { skip('older than 90 min'); continue; }
          if (c.kind === 'clip') { skip('not goal / highlight'); continue; }
          stats.newClips++; fresh_.push(c);
        }
        if (!fresh_.length) continue;
        // several new at once (late uploads): one alert per device — the full highlight, else the newest goal clip
        const pick = fresh_.length > 2 ? [fresh_.find((c) => c.kind === 'full') || fresh_[fresh_.length - 1]] : fresh_;
        for (const tok of toks) {
          const d = devices[tok];
          if (inQuiet(d)) { skip('quiet'); continue; }
          if (spoiler(d, keys)) { skip('spoiler'); continue; }
          if (gameMuted(d, lg, String(e.id))) { skip('muted game'); continue; }
          if (Array.isArray(d.muted) && keys.some((k) => d.muted.includes(k))) { skip('muted team'); continue; }
          for (const c of pick) {
            const dk = tok + '|' + c.id;
            if (ps.sent[dk]) continue; ps.sent[dk] = Date.now();
            await sendClip(tok, d, lg, String(e.id), c, r).catch((x) => log('b41clips push', x.message));
          }
        }
        savePs();
      }
    }
  }
  let running = false, timer = null;
  function start() {
    if (timer) return;
    const run = async () => { if (running) return; running = true; try { await tick(); } catch (e) { stats.errors++; log('b41clips tick', e.message); } finally { running = false; } };
    setTimeout(run, 15000).unref?.(); timer = setInterval(run, 15000); timer.unref && timer.unref();
  }

  const q = (url, k, n = 60) => String(url.searchParams.get(k) || '').replace(/[^\w.\-\/ ]/g, '').slice(0, n);
  const ccOf = (url) => { const c = q(url, 'cc', 2).toUpperCase(); return /^[A-Z]{2}$/.test(c) ? c : null; };
  const json = (res, code, obj, cc) => { const b = JSON.stringify(obj); res.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': cc || 'no-store', 'Content-Length': Buffer.byteLength(b) }); res.end(b); };
  const pub = (c) => { const { geo, ...x } = c; return x; };
  const routes = {
    'GET /x/clips': async (req, res, url) => {
      if (!evOn()) { json(res, 200, { event: url.searchParams.get('event') || undefined, team: url.searchParams.get('team') || undefined, state: null, clips: [], off: true }, 'public, max-age=60'); return; }
      // b42: "league=esp.1" (no sport) answered clips:[] state:null — a bare league key is a football league.
      let lg = q(url, 'league', 40); if (lg && !lg.includes('/') && /^[a-z0-9.\-]+$/.test(lg)) lg = 'soccer/' + lg;
      const ev = q(url, 'event', 14), team = q(url, 'team', 14), cc = ccOf(url);
      try {
        let body;
        if (ev) { const r = await eventClips(lg, ev, cc); body = { event: r.event, state: r.state, clips: r.clips.map(pub) }; }
        else if (team && okLeague(lg)) body = { team, clips: (await teamClips(lg, team, cc)).map(pub) };
        else if (okLeague(lg)) body = { league: lg, clips: (await leagueClips(lg, cc)).map(pub) };
        else body = { clips: [] };
        body.updated = new Date().toISOString();
        json(res, 200, body, body.state === 'in' ? 'public, max-age=5' : 'public, max-age=10');
      } catch (e) { stats.errors++; log('b41clips', lg, ev || team, e.message); json(res, 200, { clips: [], error: 'unavailable' }, 'no-store'); }
    },
    'GET /x/clips/stats': (req, res, url) => json(res, 200, { ...stats, mode, known: known.size, gamesWatched: Object.keys(ps.seen).length }, 'no-store'),
  };
  return { gameClips, eventClips, teamClips, leagueClips, clipFile, embedPage, routes, start, tick, parse, stats, _known: known };
}

module.exports = { make, fold };
