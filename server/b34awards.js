'use strict';
// Build 34 (owner: "Awards" replaces Legends): football's individual awards by year and by player.
//
// Sources ($0, free licences): the winners tables of English Wikipedia award articles (read with b34wiki.js; Wikidata's
// own award statements were checked first and are far from complete — e.g. no 2016/2017 Ballon d'Or), then Wikidata for
// every winner / club / nation: labels in en · ar · tr · fr · es, ESPN FC player id (P3681), ESPN team id (P13590),
// photo (P18), flag (P41). Trophy pictures are hand-checked Wikimedia Commons photos of the real trophy (an award
// with none has `img: null`; the app draws a neutral placeholder). Nothing is invented: a row the table does not
// state, an id Wikidata does not have, stays out.
//
// Rebuilt once a day in the background (and at start when the saved copy is older), kept on disk (awards.json), so
// the phone always gets the last good snapshot in one small answer:
//   GET /awards/index                  → { updated, years:[2026,…], awards:[meta] }
//   GET /awards/year?y=2025            → { year, rows:[{ a, season, player, clubs:[club], nation }] }
//   GET /awards/player?espn=45843      → { player, rows:[{ a, year, season, clubs, nation }] }   (also ?wd=Q615, ?name=)
// player = { key, wd, espn, name:{en,ar,…}, img }  club = { name:{…}, espn, league }  nation = { code, name:{…}, flag }

const fs = require('fs');
const path = require('path');
const zlib = require('zlib');
const W = require('./b34wiki');

const LANGS = ['en', 'ar', 'tr', 'fr', 'es'];
const crypto = require('crypto');
/// A Commons file as a Wikimedia thumbnail URL (the app's photo mirror on this relay resizes and caches it).
/// Standard thumbnail widths only (120 / 250 / 330 / 500 / 960); SVG files come back as PNG.
const FILE = (f, w = 500) => {
  const n = String(f).replace(/ /g, '_'); const h = crypto.createHash('md5').update(n).digest('hex');
  const e = encodeURIComponent(n);
  return `https://upload.wikimedia.org/wikipedia/commons/thumb/${h[0]}/${h.slice(0, 2)}/${e}/${w}px-${e}${/\.svg$/i.test(n) ? '.png' : ''}`;
};

// Trophy photos, each opened and checked by hand (2026-12-01): the real trophy, free licence on Commons.
const TROPHY = {
  'ballon-dor': '2016 Ballon dOr CR7Museum.jpg',
  'ballon-dor-women': '2016 Ballon dOr CR7Museum.jpg',   // the Féminin is the same golden ball trophy
  'the-best-men': 'Fifa-the-best.png',
  'the-best-women': 'Fifa-the-best.png',                  // one trophy for both The Best awards
  'golden-shoe': '2015 ESM Golden Shoe Award CR7Museum.jpg',
  'uefa-men': 'UEFA Best Player in Europe Trophy CR7Museum.jpg',
  'puskas': 'FIFA Puskas Award 2009 CR7 Museum.jpg',
  'euro-boot': '2020 UEFA Euro Topscorer Award CR7Museum.jpg',
  'pl-boot': 'PremierLeagueGoldenBoot.png',
  'laliga-player': '2012-13 LFP Award MVP CR7Museum.jpg',
  'pichichi': 'Trofeo Pichichi.jpg',
  'seriea-mvp': 'Serie A MVP.jpg',
  'torjaeger': 'Kanone4.jpg',
  'portugal-boot': 'Michel Laurence Bola de Prata.jpg',
  'spl-boot': '2023-24 Saudi Pro League Top Scorer Trophy CR7Museum.jpg',
};

// One row per award: the article, which table, which columns. `first` = one winner a year (rank tables),
// `multi` = shared awards keep every name in the cell. Order = display order inside each group.
const AWARDS = [
  { id: 'ballon-dor', name: "Ballon d'Or", page: "Ballon d'Or", group: 'global', t: { hdr: [/Rank/, /Player/] }, year: /Year/, player: /Player/, club: /Team|Club/, rank: /Rank/, first: true },
  { id: 'ballon-dor-women', name: "Ballon d'Or Féminin", page: "Ballon d'Or Féminin", group: 'global', women: true, t: { hdr: [/Rank/, /Player/] }, year: /Year/, player: /Player/, club: /Club/, rank: /Rank/, first: true },
  { id: 'the-best-men', name: "The Best FIFA Men's Player", page: "The Best FIFA Men's Player", group: 'global', t: { hdr: [/Rank/, /Player/] }, year: /Year/, player: /Player/, club: /Team/, rank: /Rank/, first: true },
  { id: 'the-best-women', name: "The Best FIFA Women's Player", page: "The Best FIFA Women's Player", group: 'global', women: true, t: { hdr: [/Rank/, /Player/] }, year: /Year/, player: /Player/, club: /Team/, rank: /Rank/, first: true },
  { id: 'golden-shoe', name: 'European Golden Shoe', page: 'European Golden Shoe', group: 'global', t: { hdr: [/Season/, /Player/, /Points/], section: /Winners$/, all: true }, year: /Season/, player: /Player/, club: /Club/, multi: true },
  { id: 'uefa-men', name: "UEFA Men's Player of the Year", page: "UEFA Men's Player of the Year Award", group: 'global', t: { hdr: [/Season/, /Player/, /Club/], nth: 0 }, year: /Season/, player: /Player/, club: /Club/ },
  { id: 'uefa-women', name: "UEFA Women's Player of the Year", page: "UEFA Women's Player of the Year Award", group: 'global', women: true, t: { hdr: [/Season/, /1st/], nth: 0 }, year: /Season/, player: /1st/ },
  { id: 'golden-boy', name: 'Golden Boy', page: 'Golden Boy (award)', group: 'global', t: { hdr: [/Year/, /Winner/] }, year: /Year/, player: /Winner/, club: /Club/ },
  { id: 'kopa', name: 'Kopa Trophy', page: 'Kopa Trophy', group: 'global', t: { hdr: [/Rank/, /Player/], nth: 0 }, year: /Year/, player: /Player/, club: /Club/, rank: /Rank/, first: true },
  { id: 'yashin', name: 'Yashin Trophy', page: 'Yashin Trophy', group: 'global', t: { hdr: [/Rank/, /Player/], nth: 0 }, year: /Year/, player: /Player/, club: /Club/, rank: /Rank/, first: true },
  { id: 'gerd-muller', name: 'Gerd Müller Trophy', page: 'Gerd Müller Trophy', group: 'global', t: { hdr: [/Year/, /Player/, /Club/], nth: 0 }, year: /Year/, player: /Player/, club: /Club/, nation: /Nationality/, multi: true },
  { id: 'puskas', name: 'FIFA Puskás Award', page: 'FIFA Puskás Award', group: 'global', t: { hdr: [/Rank/, /Player/, /Opponent/], all: true }, yearFromSection: true, player: /Player/, club: /Team/, rank: /Rank/, first: true },
  // national-team tournaments (rows only in the years they were held)
  { id: 'wc-golden-ball', name: 'World Cup Golden Ball', page: 'FIFA World Cup awards', group: 'nations', t: { hdr: [/World Cup/, /Golden Ball/, /Silver Ball/], nth: 0 }, year: /World Cup/, player: /Golden Ball/ },
  { id: 'wc-golden-boot', name: 'World Cup Golden Boot', page: 'FIFA World Cup awards', group: 'nations', t: { hdr: [/World Cup/, /Top goal/], nth: 0 }, year: /World Cup/, player: /^Top goalscorer$/, multi: true },
  { id: 'wc-golden-glove', name: 'World Cup Golden Glove', page: 'FIFA World Cup awards', group: 'nations', t: { hdr: [/World Cup/, /Lev Yashin|Golden Glove/], nth: 0 }, year: /World Cup/, player: /Lev Yashin Award|Golden Glove/, multiCols: true },
  { id: 'wc-young', name: 'World Cup Best Young Player', page: 'FIFA World Cup awards', group: 'nations', t: { hdr: [/World Cup/, /Young/], nth: 0 }, year: /World Cup/, player: /Young/ },
  { id: 'euro-player', name: 'Euro Player of the Tournament', page: 'UEFA European Championship awards', group: 'nations', t: { section: /Player of the Tournament$/, hdr: [/Edition/, /Player/], nth: 0 }, year: /Edition/, player: /Player/ },
  { id: 'euro-boot', name: 'Euro Golden Boot', page: 'UEFA European Championship awards', group: 'nations', t: { section: /Top goalscorer$/, hdr: [/Edition/, /Golden Boot/] }, year: /Edition/, player: /Golden Boot/, multi: true },
  { id: 'copa-ball', name: 'Copa América Best Player', page: 'Copa América awards', group: 'nations', t: { section: /Official$/, hdr: [/Year/, /Winner/] }, year: /Year/, player: /Winner/ },
  { id: 'copa-boot', name: 'Copa América Top Scorer', page: 'Copa América awards', group: 'nations', t: { section: /Golden Boot$/, hdr: [/Year/, /Winner/] }, year: /Year/, player: /Winner/, multi: true },
  { id: 'afcon-player', name: 'AFCON Best Player', page: 'Africa Cup of Nations awards', group: 'nations', t: { section: /Best Player$/, hdr: [/Year/, /Best Pl/] }, year: /Year/, player: /Best Pl/ },
  { id: 'afcon-boot', name: 'AFCON Top Scorer', page: 'Africa Cup of Nations awards', group: 'nations', t: { section: /Top Goalscorer$/, hdr: [/Year/, /Top Goa/] }, year: /Year/, player: /Top Goa/, multi: true },
  { id: 'asian-mvp', name: 'Asian Cup Most Valuable Player', page: 'AFC Asian Cup awards', group: 'nations', t: { section: /Most Valuable Player$/, hdr: [/Year/, /Most Valuable/] }, year: /Year/, player: /Most Valuable/ },
  { id: 'asian-boot', name: 'Asian Cup Top Scorer', page: 'AFC Asian Cup awards', group: 'nations', t: { section: /Top Goalscorer$/, hdr: [/Year/, /Top Goal/] }, year: /Year/, player: /Top Goal/, multi: true },
  // leagues the app carries
  { id: 'pl-player', name: 'Premier League Player of the Season', page: 'Premier League Player of the Season', group: 'league', league: 'soccer/eng.1', t: { hdr: [/Season/, /Player/, /Club/] }, year: /Season/, player: /Player/, club: /Club/, nation: /Nationality/ },
  { id: 'pl-boot', name: 'Premier League Golden Boot', page: 'Premier League Golden Boot', group: 'league', league: 'soccer/eng.1', t: { hdr: [/Season/, /Player/, /Club/, /Goals/] }, year: /Season/, player: /Player/, club: /Club/, nation: /Nationality/, multi: true },
  { id: 'laliga-player', name: 'LaLiga Player of the Season', page: 'La Liga Awards', group: 'league', league: 'soccer/esp.1', t: { section: /Player of the season$/, hdr: [/Season/, /Recipient/] }, year: /Season/, player: /Recipient/, club: /Club/ },
  { id: 'pichichi', name: 'Pichichi Trophy', page: 'Pichichi Trophy', group: 'league', league: 'soccer/esp.1', t: { section: /Men$/, hdr: [/Season/, /Player/] }, year: /Season/, player: /Player/, club: /Club/, multi: true },
  { id: 'seriea-mvp', name: 'Serie A Most Valuable Player', page: 'Serie A Awards', group: 'league', league: 'soccer/ita.1', t: { hdr: [/Season/, /Most Valuable Player/], nth: 0 }, year: /Season/, player: /Most Valuable Player/ },
  { id: 'capocannoniere', name: 'Capocannoniere', page: 'Capocannoniere', group: 'league', league: 'soccer/ita.1', t: { hdr: [/Season/, /Player/, /Club/], nth: 0 }, year: /Season/, player: /Player/, club: /Club/, nation: /Nationality/, multi: true },
  { id: 'bundesliga-player', name: 'Bundesliga Player of the Season', page: 'Bundesliga Awards', group: 'league', league: 'soccer/ger.1', t: { hdr: [/Season/, /Player of the Season/], nth: 0 }, year: /Season/, player: /Player of the Season/ },
  { id: 'torjaeger', name: 'Torjägerkanone', page: 'Torjägerkanone', group: 'league', league: 'soccer/ger.1', t: { hdr: [/Season/, /Player/, /Club/], nth: 0 }, year: /Season/, player: /Player/, club: /Club/, multi: true },
  { id: 'ligue1-player', name: 'Ligue 1 Player of the Year', page: 'Ligue 1 Player of the Year', group: 'league', league: 'soccer/fra.1', t: { hdr: [/Season/, /Player/, /Club/], nth: 0 }, year: /Season/, player: /Player/, club: /Club/, nation: /Nationality/ },
  { id: 'ligue1-boot', name: 'Ligue 1 Top Scorer', page: 'List of Ligue 1 top scorers', group: 'league', league: 'soccer/fra.1', t: { section: /Top scorers by season$/, hdr: [/Season/, /Player/] }, year: /Season/, player: /Player/, club: /Club/, nation: /National/, multi: true },
  { id: 'portugal-boot', name: 'Bola de Prata', page: 'Bola de Prata (Portugal)', group: 'league', league: 'soccer/por.1', t: { hdr: [/Season/, /Player/, /Club/, /Goals/], nth: 0 }, year: /Season/, player: /Player/, club: /Club/, nation: /National/, multi: true },
  { id: 'superlig-boot', name: 'Süper Lig Top Scorer', page: 'List of Süper Lig top scorers', group: 'league', league: 'soccer/tur.1', t: { section: /Top scorers by season$/, hdr: [/Season/, /Top scorer/] }, year: /Season/, player: /Top scorer/, club: /Club/, multi: true },
  { id: 'spl-boot', name: 'Saudi Pro League Top Scorer', page: 'Saudi Pro League', group: 'league', league: 'soccer/ksa.1', t: { section: /Top scorers by season$/, hdr: [/Season/, /Top scorer/] }, year: /Season/, player: /Top scorer/, club: /Club/, nation: /Nat/, multi: true },
  { id: 'mls-mvp', name: 'MLS Most Valuable Player', page: 'MLS Most Valuable Player Award', group: 'league', league: 'soccer/usa.1', t: { hdr: [/Season/, /Player/, /Club/, /Other/] }, year: /Season/, player: /Player/, club: /Club/ },
  { id: 'mls-boot', name: 'MLS Golden Boot', page: 'MLS Golden Boot', group: 'league', league: 'soccer/usa.1', t: { hdr: [/Season/, /Player/, /Club/], all: true }, year: /Season/, player: /Player/, club: /Club/, multi: true },
];

// FIFA trigram → IOC code where they differ (country items carry the IOC code, P984).
const FIFA_IOC = { NGA: 'NGR', IRN: 'IRI', TRI: 'TTO', EQG: 'GEQ', SVN: 'SLO', KVX: 'KOS', IDN: 'INA', LBN: 'LIB', CRC: 'CRC', SUI: 'SUI', GRE: 'GRE' };
// Codes / names with no IOC code: the home nations and countries that no longer exist.
const NATION_EXTRA = { ENG: 'Q21', SCO: 'Q22', WAL: 'Q25', NIR: 'Q26', FRG: 'Q713750', GDR: 'Q16957', URS: 'Q15180', TCH: 'Q33946', YUG: 'Q83286', SCG: 'Q37024', UAR: 'Q170468', ZAI: 'Q974', CIS: 'Q756108' };

// The leagues whose current club lists are read to give a club its ESPN id when Wikidata has none (exact name only).
const CLUB_LEAGUES = ['eng.1', 'esp.1', 'ita.1', 'ger.1', 'fra.1', 'por.1', 'ned.1', 'usa.1', 'ksa.1', 'tur.1', 'eng.2', 'sco.1', 'bel.1', 'bra.1', 'arg.1', 'mex.1'];

const fold = (s) => String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()
  .replace(/\b(fc|cf|afc|sc|ac|club|de|the|cd|ss|ssc|as|sv|vfl|vfb|bv)\b/g, ' ').replace(/[^a-z0-9]/g, '');
const foldName = (s) => String(s || '').replace(/\s*\(.*?\)\s*/g, ' ').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9]/g, '');

function make({ log, dataDir, UA, UA_WEB }) {
  const ua = UA || 'i20Sport/1.0 (https://i20i.com; m0290477@gmail.com) relay';   // Wikimedia asks for a contact UA
  const uaWeb = UA_WEB || 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15';   // ESPN refuses bot UAs
  const file = path.join(dataDir || '.', 'awards.json');
  const leagueFile = path.join(dataDir || '.', 'awards_club_leagues.json');
  const espnFile = path.join(dataDir || '.', 'awards_espn_ids.json');
  let snap = null;
  let byEspn = new Map(), byWd = new Map(), byName = new Map(), years = [];
  let building = false;

  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  async function getJSON(url, tries = 3) {
    const espn = /espn\.com\//.test(url);
    for (let i = 0; i < tries; i++) {
      try {
        const r = await fetch(url, { headers: { 'User-Agent': espn ? uaWeb : ua, Accept: espn ? 'application/json' : 'application/json, application/sparql-results+json' }, signal: AbortSignal.timeout(60000) });
        if (r.ok) return await r.json();
        if (r.status === 404) return null;
      } catch (e) { /* retry */ }
      await sleep(1500 * (i + 1));
    }
    return null;
  }
  const sparql = (q) => getJSON('https://query.wikidata.org/sparql?format=json&query=' + encodeURIComponent(q)).then((d) => (d && d.results ? d.results.bindings : null));
  const v = (b, k) => (b[k] ? b[k].value : null);
  const qid = (u) => (u ? u.replace(/^.*\/entity\//, '') : null);
  const fileOf = (u) => (u ? decodeURIComponent(u.replace(/^.*\/Special:FilePath\//, '')) : null);

  // ---- extraction (one table → rows), exactly as checked against the articles
  function extract(c, text) {
    const ok = W.tables(text).map((t) => ({ t, g: W.grid(t.body) }))
      .filter(({ t, g }) => (!c.t.section || c.t.section.test(t.section)) && c.t.hdr.every((r) => g.labels.some((l) => r.test(l || ''))));
    const use = c.t.all ? ok : ok.slice(c.t.nth || 0, (c.t.nth || 0) + 1);
    const rows = [];
    for (const { t, g } of use) {
      const col = (re) => (re ? g.labels.findIndex((l) => re.test(l || '')) : -1);
      const cols = (re) => g.labels.map((l, i) => (re.test(l || '') ? i : -1)).filter((i) => i >= 0);
      const yc = c.yearFromSection ? -1 : col(c.year);
      const pcs = c.multiCols ? cols(c.player) : [col(c.player)];
      const ycs = c.multiCols ? cols(c.year) : [yc];
      const cc = col(c.club), nc = col(c.nation), rc = col(c.rank);
      const secYear = c.yearFromSection ? W.yearOf(t.section.split(' / ').pop()) : null;
      const seen = new Set();
      pcs.forEach((pc, k) => {
        if (pc < 0) return;
        const ycol = ycs[k] != null ? ycs[k] : yc;
        for (const r of g.data) {
          const y = secYear || (ycol >= 0 ? W.yearOf(r[ycol] || '') : null);
          if (!y) continue;
          if (rc >= 0 && c.rank) { const rv = W.visible(r[rc] || ''); if (!/^(1st|1|winner)$/i.test(rv)) continue; }
          if (c.first && seen.has(y.year)) continue;
          let people = W.peopleIn(r[pc] || '').filter((p) => !/^\d{4}\b/.test(p.title) && !/national (football|soccer) team/i.test(p.title));
          if (!people.length) continue;
          if (!c.multi) people = people.slice(0, 1);
          const clubs = cc >= 0 ? W.linksIn((r[cc] || '').replace(/\u0001[^\u0001]*\u0001/g, '')).filter((x) => !/^\d{4}/.test(x.title)).map((x) => ({ title: x.title, text: x.text })) : [];
          const nat = nc >= 0 ? ((/\u0001([^\u0001]*)\u0001/.exec(r[nc] || '') || [])[1] || null) : null;
          for (const p of people) rows.push({ a: c.id, y: y.year, s: y.season, title: p.title, text: p.text, nation: (p.nation || nat || '').trim() || null, clubs: p.clubs.length ? p.clubs : clubs });
          seen.add(y.year);
        }
      });
    }
    return rows;
  }

  async function wikitext(title) {
    const d = await getJSON('https://en.wikipedia.org/w/api.php?action=parse&prop=wikitext&format=json&formatversion=2&redirects=1&page=' + encodeURIComponent(title));
    return d && d.parse ? d.parse.wikitext : null;
  }

  /** Wikipedia titles → Wikidata ids (redirects followed). */
  async function titlesToQ(titles) {
    const out = new Map();
    const list = [...new Set(titles)];
    for (let i = 0; i < list.length; i += 50) {
      const chunk = list.slice(i, i + 50);
      const d = await getJSON('https://en.wikipedia.org/w/api.php?action=query&prop=pageprops&ppprop=wikibase_item&redirects=1&format=json&formatversion=2&titles=' + encodeURIComponent(chunk.join('|')));
      if (!d || !d.query) continue;
      const norm = new Map((d.query.normalized || []).map((x) => [x.from, x.to]));
      const red = new Map((d.query.redirects || []).map((x) => [x.from, x.to]));
      const page = new Map((d.query.pages || []).map((p) => [p.title, p.pageprops && p.pageprops.wikibase_item]));
      for (const t of chunk) {
        let x = norm.get(t) || t; x = red.get(x) || x;
        const q = page.get(x); if (q) out.set(t, q);
      }
      await sleep(250);
    }
    return out;
  }

  async function labels(ids, extra) {
    const out = new Map();
    const list = [...new Set(ids)];
    for (let i = 0; i < list.length; i += 120) {
      const vals = list.slice(i, i + 120).map((q) => 'wd:' + q).join(' ');
      const rows = await sparql(`SELECT ?x ?l ${extra.vars} WHERE { VALUES ?x { ${vals} } OPTIONAL { ?x rdfs:label ?l FILTER(LANG(?l) IN ("en","ar","tr","fr","es")) } ${extra.where} }`);
      for (const b of rows || []) {
        const id = qid(v(b, 'x')); const o = out.get(id) || { name: {} };
        if (b.l) o.name[b.l['xml:lang']] = b.l.value;
        extra.take(o, b);
        out.set(id, o);
      }
      await sleep(400);
    }
    return out;
  }

  async function nations() {
    const rows = await sparql(`SELECT ?c ?ioc ?l ?flag WHERE {
      { ?c wdt:P984 ?ioc . ?c wdt:P31/wdt:P279* wd:Q6256 . } UNION { VALUES (?c ?ioc) { ${Object.entries(NATION_EXTRA).map(([k, q]) => `(wd:${q} "${k}")`).join(' ')} } }
      OPTIONAL { ?c rdfs:label ?l FILTER(LANG(?l) IN ("en","ar","tr","fr","es")) } OPTIONAL { ?c wdt:P41 ?flag } }`);
    const byCode = new Map();
    for (const b of rows || []) {
      const code = v(b, 'ioc'); const o = byCode.get(code) || { code, name: {}, flag: null };
      if (b.l) o.name[b.l['xml:lang']] = b.l.value;
      if (!o.flag && b.flag) o.flag = fileOf(b.flag.value);
      byCode.set(code, o);
    }
    const byEn = new Map();
    for (const o of byCode.values()) if (o.name.en) byEn.set(foldName(o.name.en), o);
    return { byCode, byEn };
  }

  async function espnClubs() {
    const out = new Map();   // fold(name) → { espn, league }
    for (const l of CLUB_LEAGUES) {
      const d = await getJSON(`https://site.api.espn.com/apis/site/v2/sports/soccer/${l}/teams`);
      const teams = (((d || {}).sports || [])[0] || {}).leagues;
      for (const t of ((teams && teams[0] && teams[0].teams) || [])) {
        const x = t.team || {}; if (!x.id) continue;
        for (const n of [x.displayName, x.shortDisplayName, x.name, x.location]) { const f = fold(n); if (f && !out.has(f)) out.set(f, { espn: String(x.id), league: 'soccer/' + l }); }
      }
      await sleep(200);
    }
    return out;
  }

  /** ESPN id for a winner Wikidata has none for: ESPN's search by exact name, then each candidate's ESPN bio must
   *  agree with what the sources state — the same date of birth when both have one (mononyms like "Rodri" name
   *  several players), else (no date on one side) his nationality or one of the award's clubs. Nothing agrees → no
   *  id (the row stays plain text). Answers are kept on disk. */
  async function espnByName(names, hint, cache, key) {
    const hit = cache[key];
    if (hit && hit.v === 2 && (hit.id || Date.now() - hit.at < 30 * 86400000)) return hit.id || null;
    let found = null;
    const want = new Set(names.map(foldName).filter(Boolean));
    const clubs = new Set((hint.clubs || []).map(fold).filter((x) => x.length >= 3));
    const nats = new Set((hint.nations || []).map(foldName).filter(Boolean));
    for (const n of names.slice(0, 2)) {
      const d = await getJSON('https://site.web.api.espn.com/apis/search/v2?limit=8&type=player&query=' + encodeURIComponent(n), 2);
      const cands = ((d && d.results) || []).flatMap((r) => r.contents || [])
        .filter((c) => c.sport === 'soccer' && want.has(foldName(c.displayName)) && /~a:(\d+)/.test(c.uid || ''));
      for (const c of cands.slice(0, 3)) {
        const id = /~a:(\d+)/.exec(c.uid)[1];
        const bio = await getJSON(`https://site.web.api.espn.com/apis/common/v3/sports/soccer/all/athletes/${id}`, 2);
        await sleep(120);
        const a = bio && bio.athlete; if (!a) continue;
        const b = String(a.dateOfBirth || '').slice(0, 10);
        let ok;
        if (hint.dob && b) ok = b === hint.dob;
        else {
          const nat = [a.citizenship, a.citizenshipCountry && a.citizenshipCountry.name, a.birthPlace && a.birthPlace.country].filter(Boolean).map(foldName);
          const tm = [a.team && a.team.displayName, a.team && a.team.name, ...((a.teams || []).map((t) => t && t.displayName))].filter(Boolean).map(fold);
          ok = nat.some((x) => nats.has(x)) || tm.some((x) => clubs.has(x));
        }
        if (ok) { found = id; break; }
      }
      await sleep(150);
      if (found) break;
    }
    cache[key] = { id: found, at: Date.now(), v: 2 };
    return found;
  }

  async function clubLeague(id, cache) {
    if (cache[id] !== undefined) return cache[id];
    const d = await getJSON(`https://site.api.espn.com/apis/site/v2/sports/soccer/all/teams/${id}`, 2);
    const slug = d && d.team && d.team.defaultLeague && d.team.defaultLeague.slug;
    cache[id] = slug ? 'soccer/' + slug : null;
    await sleep(150);
    return cache[id];
  }

  async function build() {
    if (building) return; building = true;
    const t0 = Date.now();
    try {
      const pages = [...new Set(AWARDS.map((a) => a.page))];
      const texts = new Map();
      for (const p of pages) { const t = await wikitext(p); if (t) texts.set(p, t); await sleep(300); }
      const rows = []; const perAward = {};
      for (const a of AWARDS) {
        const t = texts.get(a.page);
        let r = t ? extract(a, t) : [];
        // a page that failed today keeps yesterday's rows for that award
        if (!r.length && snap) r = snap.rows.filter((x) => x.a === a.id).map((x) => ({ ...x, keep: true }));
        perAward[a.id] = r.length;
        rows.push(...r);
      }
      const fresh = rows.filter((r) => !r.keep);
      log && log('b34awards', `pages ${texts.size}/${pages.length}, rows ${rows.length}`);
      const q = await titlesToQ([...fresh.map((r) => r.title), ...fresh.flatMap((r) => r.clubs.map((c) => c.title))]);
      const pIds = [...new Set(fresh.map((r) => q.get(r.title)).filter(Boolean))];
      const cIds = [...new Set(fresh.flatMap((r) => r.clubs.map((c) => q.get(c.title))).filter(Boolean))];
      log && log('b34awards', `ids: ${pIds.length} players, ${cIds.length} clubs`);
      const P = await labels(pIds, { vars: '?espn ?img ?sex ?dob', where: 'OPTIONAL { ?x wdt:P3681 ?espn } OPTIONAL { ?x wdt:P18 ?img } OPTIONAL { ?x wdt:P21 ?sex } OPTIONAL { ?x wdt:P569 ?dob }',
        take: (o, b) => { if (b.dob && !o.dob) o.dob = String(b.dob.value).slice(0, 10); if (b.espn && !o.espn) o.espn = b.espn.value; if (b.img && !o.img) o.img = fileOf(b.img.value); if (b.sex && !o.sex) o.sex = qid(b.sex.value) === 'Q6581072' ? 'f' : 'm'; } });
      const C = await labels(cIds, { vars: '?espn', where: 'OPTIONAL { ?x wdt:P13590 ?espn }', take: (o, b) => { if (b.espn && !o.espn) o.espn = b.espn.value; } });
      const N = await nations();
      const E = await espnClubs();
      log && log('b34awards', `wikidata + espn lists done (${E.size} club names)`);
      let lgCache = {}; try { lgCache = JSON.parse(fs.readFileSync(leagueFile, 'utf8')); } catch (e) { /* first run */ }
      let idCache = {}; try { idCache = JSON.parse(fs.readFileSync(espnFile, 'utf8')); } catch (e) { /* first run */ }
      // winners from 1980 on without an ESPN id: looked up by name + date of birth (cached, so only new names cost)
      const need = new Map();
      const hints = new Map();   // qid → { clubs, nations } from every row he won
      for (const r of fresh) {
        const k = q.get(r.title); const w = k && P.get(k);
        if (!w || w.espn || r.y < 1980) continue;
        const l = need.get(k) || new Set(); l.add(r.text); l.add(w.name.en || ''); need.set(k, l);
        const h = hints.get(k) || { clubs: [], nations: [] };
        for (const c of r.clubs) { h.clubs.push(c.text, c.title.replace(/\s*\(.*\)$/, '')); const cw = C.get(q.get(c.title)); if (cw && cw.name.en) h.clubs.push(cw.name.en); }
        if (r.nation) { const code = r.nation.toUpperCase(); const nh = (/^[A-Z]{3}$/.test(code) && (N.byCode.get(FIFA_IOC[code] || code) || N.byCode.get(code))) || N.byEn.get(foldName(r.nation)); h.nations.push(nh && nh.name.en ? nh.name.en : r.nation); }
        hints.set(k, h);
      }
      let looked = 0;
      for (const [k, names] of need) {
        const w = P.get(k);
        const id = await espnByName([...names].filter(Boolean), { dob: w.dob, ...(hints.get(k) || {}) }, idCache, k);
        if (id) { w.espn = id; w.espnBy = 'search'; }
        if (++looked % 50 === 0) { try { fs.writeFileSync(espnFile, JSON.stringify(idCache)); } catch (e) { /* ignore */ } }
      }
      try { fs.writeFileSync(espnFile, JSON.stringify(idCache)); } catch (e) { /* ignore */ }
      log && log('b34awards', `espn by name: ${[...need.keys()].filter((k) => P.get(k).espn).length}/${need.size}`);
      const players = {}, clubs = {}, nationsOut = {};
      const pKey = (r) => q.get(r.title) || 't:' + r.title;
      const cKey = (c) => q.get(c.title) || 't:' + c.title;
      const out = [];
      for (const r of rows) {
        if (r.keep) { out.push({ a: r.a, y: r.y, s: r.s, p: r.p, c: r.c, n: r.n }); continue; }
        const pk = pKey(r);
        if (!players[pk]) {
          const w = P.get(q.get(r.title)) || { name: {} };
          const name = { ...w.name }; if (!name.en) name.en = r.text || r.title.replace(/\s*\(.*\)$/, '');
          players[pk] = { wd: q.get(r.title) || null, espn: w.espn || null, name, img: w.img || null, sex: w.sex || null, alt: [...new Set([r.text, r.title.replace(/\s*\(.*\)$/, '')])] };
        } else if (r.text && !players[pk].alt.includes(r.text)) players[pk].alt.push(r.text);
        const cks = [];
        for (const c of r.clubs) {
          const ck = cKey(c); cks.push(ck);
          if (clubs[ck]) continue;
          const w = C.get(q.get(c.title)) || { name: {} };
          const name = { ...w.name }; if (!name.en) name.en = c.text || c.title;
          let espn = w.espn || null, league = null;
          if (!espn) { const hit = E.get(fold(c.text)) || E.get(fold(name.en)) || E.get(fold(c.title)); if (hit) { espn = hit.espn; league = hit.league; } }
          if (espn && !league) league = await clubLeague(espn, lgCache);
          clubs[ck] = { wd: q.get(c.title) || null, name, espn: espn && league ? espn : null, league: espn && league ? league : null };
        }
        let n = null;
        if (r.nation) {
          const code = r.nation.toUpperCase();
          const hit = (/^[A-Z]{3}$/.test(code) && (N.byCode.get(FIFA_IOC[code] || code) || N.byCode.get(code))) || N.byEn.get(foldName(r.nation));
          if (hit) { n = hit.code; nationsOut[n] = { name: hit.name, flag: hit.flag }; }
        }
        out.push({ a: r.a, y: r.y, s: r.s, p: pk, c: cks, n });
      }
      if (snap) {   // kept rows keep their objects
        for (const r of out) {
          if (!players[r.p] && snap.players[r.p]) players[r.p] = snap.players[r.p];
          for (const c of r.c || []) if (!clubs[c] && snap.clubs[c]) clubs[c] = snap.clubs[c];
          if (r.n && !nationsOut[r.n] && snap.nations[r.n]) nationsOut[r.n] = snap.nations[r.n];
        }
      }
      try { fs.writeFileSync(leagueFile, JSON.stringify(lgCache)); } catch (e) { /* read-only */ }
      if (out.length < 500) throw new Error('too few rows ' + out.length);
      const next = {
        at: new Date().toISOString(),
        awards: AWARDS.map((a) => ({ id: a.id, name: a.name, group: a.group, league: a.league || null, women: !!a.women, img: TROPHY[a.id] ? FILE(TROPHY[a.id]) : null, source: 'https://en.wikipedia.org/wiki/' + encodeURIComponent(a.page.replace(/ /g, '_')) })),
        rows: out, players, clubs, nations: nationsOut, perAward,
      };
      snap = next; index();
      try { fs.writeFileSync(file, JSON.stringify(next)); } catch (e) { log && log('b34awards', 'save', e.message); }
      const withEspn = Object.values(players).filter((p) => p.espn).length;
      log && log('b34awards', `built ${out.length} rows, ${Object.keys(players).length} players (${withEspn} with ESPN id), ${Object.keys(clubs).length} clubs in ${Math.round((Date.now() - t0) / 1000)} s`);
    } catch (e) {
      log && log('b34awards', 'build failed', e.message);
    } finally { building = false; }
  }

  function index() {
    byEspn = new Map(); byWd = new Map(); byName = new Map();
    for (const [k, p] of Object.entries(snap.players)) {
      if (p.espn) byEspn.set(String(p.espn), k);
      if (p.wd) byWd.set(p.wd, k);
      for (const n of [...Object.values(p.name || {}), ...(p.alt || [])]) {
        const f = foldName(n); if (!f || f.length < 5) continue;
        const l = byName.get(f) || new Set(); l.add(k); byName.set(f, l);
      }
    }
    years = [...new Set(snap.rows.map((r) => r.y))].filter((y) => y <= new Date().getUTCFullYear()).sort((a, b) => b - a);
  }

  const photo = (p) => (p && p.img ? FILE(p.img) : null);
  const playerOut = (k) => { const p = snap.players[k]; if (!p) return null; return { key: k, wd: p.wd, espn: p.espn, name: p.name, img: photo(p), sex: p.sex }; };
  const clubOut = (k) => { const c = snap.clubs[k]; return c ? { name: c.name, espn: c.espn, league: c.league } : null; };
  const nationOut = (n) => (n && snap.nations[n] ? { code: n, name: snap.nations[n].name, flag: snap.nations[n].flag ? FILE(snap.nations[n].flag, 120) : null } : null);

  function reply(req, res, code, obj) {
    const body = Buffer.from(JSON.stringify(obj));
    const gz = /\bgzip\b/.test(req.headers['accept-encoding'] || '') && body.length > 1024;
    res.writeHead(code, { 'Content-Type': 'application/json', 'Cache-Control': code === 200 ? 'public, max-age=3600' : 'no-store', ...(gz ? { 'Content-Encoding': 'gzip' } : {}) });
    res.end(gz ? zlib.gzipSync(body) : body);
  }

  const routes = {
    'GET /awards/index': async (req, res) => {
      if (!snap) return reply(req, res, 503, { error: 'building' });
      const count = {}; for (const r of snap.rows) count[r.y] = (count[r.y] || 0) + 1;
      reply(req, res, 200, { updated: snap.at, years, count, awards: snap.awards });
    },
    'GET /awards/year': async (req, res, url) => {
      if (!snap) return reply(req, res, 503, { error: 'building' });
      const y = parseInt(url.searchParams.get('y'), 10);
      if (!isFinite(y)) return reply(req, res, 400, { error: 'y' });
      const rows = snap.rows.filter((r) => r.y === y).map((r) => ({ a: r.a, season: r.s, player: playerOut(r.p), clubs: (r.c || []).map(clubOut).filter(Boolean), nation: nationOut(r.n) }));
      reply(req, res, 200, { year: y, rows });
    },
    'GET /awards/player': async (req, res, url) => {
      if (!snap) return reply(req, res, 503, { error: 'building' });
      const espn = (url.searchParams.get('espn') || '').replace(/\D/g, '');
      const wd = (url.searchParams.get('wd') || '').replace(/[^Q0-9]/g, '');
      const name = String(url.searchParams.get('name') || '').slice(0, 80);
      let k = (espn && byEspn.get(espn)) || (wd && byWd.get(wd)) || null;
      if (!k && name) { const l = byName.get(foldName(name)); if (l && l.size === 1) k = [...l][0]; }   // a name only when it is one player
      if (!k) return reply(req, res, 200, { player: null, rows: [] });
      const rows = snap.rows.filter((r) => r.p === k).sort((a, b) => b.y - a.y).map((r) => ({ a: r.a, year: r.y, season: r.s, clubs: (r.c || []).map(clubOut).filter(Boolean), nation: nationOut(r.n) }));
      reply(req, res, 200, { player: playerOut(k), rows });
    },
  };

  // start: the saved snapshot answers at once; a fresh build runs when it is older than a day, then daily.
  try { snap = JSON.parse(fs.readFileSync(file, 'utf8')); index(); } catch (e) { snap = null; }
  const age = snap ? Date.now() - Date.parse(snap.at) : Infinity;
  setTimeout(() => build(), age > 20 * 3600 * 1000 ? 45 * 1000 : Math.max(60 * 1000, 24 * 3600 * 1000 - age));
  setInterval(() => build(), 24 * 3600 * 1000).unref();

  return { routes, build, get snapshot() { return snap; }, AWARDS, extract };
}

module.exports = { make, AWARDS };
