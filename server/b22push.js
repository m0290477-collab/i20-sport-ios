'use strict';
// Build 22 (owner 2026-11-30 15:42): push alerts for NEWS and VIDEOS about what each device follows.
//
// Source: every new item b19media puts out on /events ({type:'news'} publisher headline, {type:'video'} official
// upload). For each registered device that sent build-22 media prefs (`media` on /register/device; older builds
// never get these pushes):
//   • team    — the headline / video title names a followed team (teamalias.mentions: ESPN names + common names,
//               accent-insensitive). A game highlight names both clubs, so it reaches followers of either team.
//   • player  — the title names a followed player (full name, or surname + one of the player's team names).
//   • league  — news: the title names the league (or the feed is that league's own: NBA / NFL / NHL / MLB feeds);
//               video: an upload of the league's official channel.
// One push per device per item (best match: team > player > league), only when that target + type is on:
// master News / Videos switches, then per target (`media[id] = {n, v}`; missing = default: team & player News+Videos
// on, league News off / Videos on). Anti-spam: items older than 30 min are never pushed; each item is pushed once
// per device; at most one push per device × target × type per hour, the rest are counted and the next push says
// "+N more" (a pending bundle is flushed after the hour with the newest held headline); quiet hours respected;
// spoiler mode respected too (notif-fix B1: a headline naming a spoiler-hidden team is never pushed);
// system default sound only. Tap: news → publisher page, video → in-app player (`kind`, `url`, `videoId`).
// Rich thumbnail: `image` (https) is in the payload + mutable-content, for a notification service extension; the
// app has none yet, so iOS shows a plain alert.
//
//   GET  /x/push/media/stats      counters + the last 40 decisions (tokens by last 4 chars only)
//   POST /x/push/media/dryrun     loopback only: {items:[{type,title,league,published?}], devices:[{teams:[...], ...}]}
//                                 → what would be sent (nothing is sent)
// B22_MEDIA_PUSH=off|dry|on (default on): dry logs every decision as "b22push DRY" and sends nothing.

const fs = require('fs'); const path = require('path');

const fold = (s) => String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9\u0600-\u06ff ]/g, ' ').replace(/\s+/g, ' ').trim();
const HOUR = 3600000, MAX_AGE = 30 * 60000;
const THUMB = process.env.PUBLIC_BASE || 'https://i24i.com/srv/';   // build 41: public base of /x/thumb
const SPORT_FEED_LEAGUE = { basketball: 'basketball/nba', football: 'football/nfl', hockey: 'hockey/nhl', baseball: 'baseball/mlb' };
// Words that name a league in a headline (besides the league name the app sent).
const LEAGUE_KW = {
  'soccer/eng.1': ['premier league'], 'soccer/esp.1': ['la liga', 'laliga'], 'soccer/ita.1': ['serie a'], 'soccer/fra.1': ['ligue 1'],
  'soccer/ger.1': ['bundesliga'], 'soccer/usa.1': ['mls'], 'soccer/uefa.champions': ['champions league'], 'soccer/uefa.europa': ['europa league'],
  'soccer/uefa.europa.conf': ['conference league'], 'soccer/fifa.world': ['world cup'], 'soccer/ksa.1': ['saudi pro league'],
  'soccer/afc.champions': ['afc champions league'], 'basketball/nba': ['nba'], 'football/nfl': ['nfl'],
};

function make({ apnsPush, apnsEnabled, APNS, tokens, inQuiet, aliases, send, readBody, log = () => {}, dataDir = null, mode = process.env.B22_MEDIA_PUSH || 'on' }) {
  const file = dataDir ? path.join(dataDir, 'b22push.json') : null;
  let st = { sent: {}, rate: {} };
  try { if (file && fs.existsSync(file)) st = Object.assign(st, JSON.parse(fs.readFileSync(file, 'utf8'))); } catch {}
  let saveT = null;
  const save = () => { if (!file || saveT) return; saveT = setTimeout(() => { saveT = null; try { fs.writeFileSync(file, JSON.stringify(st)); } catch (e) { log('b22push save', e.message); } }, 3000); };
  const stats = { mode, items: 0, tooOld: 0, matched: 0, sent: 0, held: 0, flushed: 0, quiet: 0, spoiler: 0, dry: 0, last: [] };
  const note = (o) => { stats.last.unshift({ at: new Date().toISOString(), ...o }); stats.last.length = Math.min(stats.last.length, 40); };
  const last4 = (t) => String(t).slice(-4);

  function itemOf(m) {
    const it = m.item || {};
    if (m.type === 'news') return { type: 'news', id: 'n' + (it.id || fold(it.title).slice(0, 40)), title: it.title, url: it.link, source: it.source,
      image: /^https:\/\//.test(it.thumb || '') ? it.thumb : null, published: Date.parse(it.published || it.seen || ''), sport: it.sport || m.sport,
      leagues: m.leagues || [], feedLeague: SPORT_FEED_LEAGUE[it.sport || m.sport] || null, desc: String(it.desc || '').slice(0, 300), pubIso: it.published || null };
    if (m.type === 'video') return { type: 'video', id: 'v' + it.videoId, title: it.title, videoId: it.videoId, url: `https://www.youtube.com/watch?v=${it.videoId}`,
      image: /^https:\/\//.test(it.thumb || '') ? it.thumb : null, published: Date.parse(it.published || it.seen || ''), leagues: m.leagues || it.leagues || [], channel: it.channel };
    return null;
  }
  const sportOf = (l) => String(l).split('/')[0];
  const leagueOfTeam = (id) => String(id).split('#')[0];

  /// Followed targets that this item is about, best first: [{ id, kind:'team'|'player'|'league', name }].
  function matches(it, d) {
    const out = [];
    const names = d.teamNames || {};
    for (const id of d.teams || []) {
      const lg = leagueOfTeam(id), nm = names[id]; if (!nm) continue;
      if (it.type === 'news' && it.sport && sportOf(lg) !== it.sport) continue;
      if (it.type === 'video' && it.leagues.length && !it.leagues.includes(lg) && !it.leagues.some((l) => sportOf(l) === sportOf(lg))) continue;
      if (aliases.mentions(it.title, nm, lg)) out.push({ id, kind: 'team', name: (d.teamTitles || {})[id] || nm, league: lg });
    }
    const ft = fold(it.title);
    for (const p of d.players || []) {
      if (!p || !p.name) continue;
      const full = fold(p.name), sur = full.split(' ').slice(-1)[0];
      const hit = (' ' + ft + ' ').includes(' ' + full + ' ') || (sur.length >= 4 && (' ' + ft + ' ').includes(' ' + sur + ' ') && p.team && ft.includes(fold(p.team)));
      if (hit) out.push({ id: 'p:' + (p.id || full), kind: 'player', name: p.name, league: null });
    }
    for (const lg of d.leagues || []) {
      let hit = false;
      if (it.type === 'video') hit = it.leagues.includes(lg);
      else {
        if (it.sport && sportOf(lg) !== it.sport) continue;
        const kw = [...(LEAGUE_KW[lg] || []), (d.leagueNames || {})[lg]].filter(Boolean).map(fold).filter((k) => k.length >= 3);
        hit = kw.some((k) => (' ' + ft + ' ').includes(' ' + k + ' ')) || it.feedLeague === lg || (it.leagues.length === 1 && it.leagues[0] === lg);
      }
      if (hit) out.push({ id: lg, kind: 'league', name: (d.leagueNames || {})[lg] || lg, league: lg });
    }
    return out;
  }

  // Notif-fix B1: spoiler mode — a media push's headline can itself be the result. Blocked when the device
  // hides all scores, when the matched target is one of its spoiler teams, or when the headline names any
  // team the device spoiler-hides (an item can match via its league yet name the hidden club). Devices from
  // old apps carry neither field → never blocked, exactly the pre-fix behaviour.
  function spoilerBlocked(d, it, t) {
    if (!d || !it) return false;
    if (d.spoilerAll === true) return true;
    const st = Array.isArray(d.spoilerTeams) ? d.spoilerTeams : [];
    if (!st.length) return false;
    if (t && t.kind === 'team' && st.includes(t.id)) return true;
    const names = d.teamNames || {};
    return st.some((id) => names[id] && aliases.mentions(it.title, names[id], leagueOfTeam(id)));
  }

  /// Whether this device wants this type for this target (master switch, then per target, then the defaults).
  function wants(d, t, type) {
    const m = d.media; if (!m) return false;
    if (type === 'news' && m.news === false) return false;
    if (type === 'video' && m.videos === false) return false;
    const k = type === 'news' ? 'n' : 'v';
    const per = m.items && m.items[t.id];
    if (per && typeof per[k] === 'boolean') return per[k];
    return t.kind === 'league' ? type === 'video' : true;
  }

  function payload(d, t, it, more) {
    const ar = d.lang === 'ar';
    let body = String(it.title || '').slice(0, 180);
    if (more > 0) body += require('./b24i18n').t('more', d.lang, { k: more });
    const aps = { alert: { title: t.name, ...(it.type === 'news' && it.source ? { subtitle: it.source } : {}), body }, sound: 'default',
      'thread-id': 'media-' + t.id, 'interruption-level': 'active' };
    if (it.image) aps['mutable-content'] = 1;
    // Build 41: the picture rides as our own small copy (480 px, https) with the original as the fallback; a news tap
    // opens the app's own article page, drawn at once from these fields (source, time, the feed's summary).
    const small = it.image ? THUMB + 'x/thumb?w=480&u=' + encodeURIComponent(it.image) : undefined;
    return { aps, kind: it.type, target: t.id, league: t.league || undefined, url: it.url, videoId: it.videoId || undefined, image: small, image2: it.image || undefined, title: it.title,
      ...(it.type === 'news' ? { source: it.source || undefined, published: it.pubIso || undefined, desc: it.desc || undefined, thumb: it.image || undefined } : {}) };
  }

  async function deliver(tok, d, t, it, more, why) {
    const pl = payload(d, t, it, more);
    const what = `media ${it.type} ${t.kind} ${t.id} ${it.id}${more ? ' +' + more : ''}`;
    if (mode === 'dry' || !apnsEnabled()) { stats.dry++; log('b22push DRY', '…' + last4(tok), what, JSON.stringify(pl.aps.alert)); note({ tok: last4(tok), dry: true, why, what, title: pl.aps.alert.title, body: pl.aps.alert.body }); return { status: 0 }; }
    const r = await apnsPush(tok, pl, { 'apns-topic': APNS.topic, 'apns-push-type': 'alert', 'apns-priority': '5', 'apns-collapse-id': (it.id + t.id).slice(0, 60) }, what);
    stats.sent++; note({ tok: last4(tok), code: r.status, why, what, title: pl.aps.alert.title });
    return r;
  }

  /// One new item → decisions for every device (or only `devs` for the dry run). Returns the decisions.
  async function onItem(it, devs, dry = false) {
    const out = [];
    if (!it || !it.title) return out;
    const now = Date.now();
    if (!dry) stats.items++;
    if (!Number.isFinite(it.published) || now - it.published > MAX_AGE) { if (!dry) stats.tooOld++; out.push({ skip: 'older than 30 min', item: it.id }); return out; }
    const devices = devs || tokens.get().devices;
    for (const [tok, d] of Object.entries(devices)) {
      if (!d || d.master === false || !d.media) continue;
      const dk = tok + '|' + it.id;
      if (!dry && st.sent[dk]) continue;
      const t = matches(it, d).find((x) => wants(d, x, it.type));
      if (!t) continue;
      if (!dry) { stats.matched++; st.sent[dk] = now; }
      if (inQuiet(d)) { if (!dry) stats.quiet++; out.push({ tok: last4(tok), target: t.id, decision: 'quiet hours' }); continue; }
      if (spoilerBlocked(d, it, t)) { if (!dry) stats.spoiler++; out.push({ tok: last4(tok), target: t.id, decision: 'spoiler hidden' }); continue; }
      const rk = tok + '|' + t.id + '|' + it.type;
      const r = (dry ? null : st.rate[rk]) || { at: 0, held: 0, item: null };
      if (now - r.at < HOUR) {
        if (!dry) { r.held++; r.item = { ...it, tName: t.name, tKind: t.kind, tLeague: t.league }; st.rate[rk] = r; stats.held++; note({ tok: last4(tok), held: true, what: `${it.type} ${t.id} ${it.id}` }); }
        out.push({ tok: last4(tok), target: t.id, decision: 'held (1 per hour)' });
        continue;
      }
      const more = r.held;
      if (!dry) st.rate[rk] = { at: now, held: 0, item: null };
      if (dry) { out.push({ tok: last4(tok), target: t.id, kind: t.kind, decision: 'send', alert: payload(d, t, it, 0).aps.alert, tap: it.type === 'news' ? it.url : 'player ' + it.videoId }); continue; }
      out.push({ tok: last4(tok), target: t.id, decision: 'send' });
      await deliver(tok, d, t, it, more, 'new');
    }
    if (!dry) { prune(); save(); }
    return out;
  }

  /// After the hour: a held bundle goes out with its newest headline and "+N more".
  async function flush() {
    const now = Date.now(); const devices = tokens.get().devices;
    for (const [rk, r] of Object.entries(st.rate)) {
      if (!r.held || !r.item || now - r.at < HOUR) continue;
      const [tok, id] = rk.split('|'); const d = devices[tok];
      st.rate[rk] = { at: now, held: 0, item: null };
      if (!d || d.master === false || !d.media || now - r.item.published > 3 * HOUR) continue;
      const t = { id, kind: r.item.tKind, name: r.item.tName, league: r.item.tLeague };
      if (!wants(d, t, r.item.type) || inQuiet(d) || spoilerBlocked(d, r.item, t)) continue;
      stats.flushed++;
      await deliver(tok, d, t, r.item, r.held - 1, 'bundle');
    }
    save();
  }
  function prune() {
    const now = Date.now();
    for (const [k, t] of Object.entries(st.sent)) if (now - t > 2 * 864e5) delete st.sent[k];
    for (const [k, r] of Object.entries(st.rate)) if (now - r.at > 6 * HOUR && !r.held) delete st.rate[k];
  }

  function onMedia(m) {
    if (mode === 'off' || !m || (m.type !== 'news' && m.type !== 'video')) return;
    onItem(itemOf(m)).catch((e) => log('b22push', e.message));
  }
  const tm = setInterval(() => { flush().catch((e) => log('b22push flush', e.message)); }, 5 * 60000); tm.unref && tm.unref();

  const local = (req) => !req.headers['x-real-ip'] && !req.headers['x-forwarded-for'];
  const routes = {
    'GET /x/push/media/stats': (req, res) => send(res, 200, { ...stats, devicesWithMedia: Object.values(tokens.get().devices).filter((d) => d.media).length, held: Object.values(st.rate).reduce((a, r) => a + (r.held || 0), 0) }),
    'POST /x/push/media/dryrun': async (req, res) => {
      if (!local(req)) return send(res, 403, { error: 'loopback only' });
      const b = await readBody(req, 64 * 1024);
      const devs = {}; (b.devices || []).forEach((d, i) => { devs['dry' + String(i).padStart(4, '0')] = { master: true, lang: 'en', ...d }; });
      const results = [];
      for (const x of b.items || []) {
        const m = { type: x.type, sport: x.sport || sportOf(x.league), leagues: x.leagues || [x.league],
          item: x.type === 'video' ? { videoId: x.videoId || 'dryrun' + results.length, title: x.title, published: x.published || new Date().toISOString(), thumb: x.thumb }
            : { id: 'dry' + results.length, title: x.title, link: x.link || 'https://example.com/a', source: x.source || 'Dry run', published: x.published || new Date().toISOString(), thumb: x.thumb, sport: x.sport || sportOf(x.league) } };
        const it = itemOf(m);
        const r = await onItem(it, devs, true);
        log('b22push DRYRUN', x.type, x.league, JSON.stringify(x.title).slice(0, 80), '→', JSON.stringify(r));
        results.push({ item: x.title, type: x.type, league: x.league, decisions: r });
      }
      send(res, 200, { ok: true, results });
    },
  };
  return { onMedia, onItem, itemOf, matches, wants, spoilerBlocked, flush, routes, stats };
}

module.exports = { make };
