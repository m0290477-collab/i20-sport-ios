'use strict';
// Team-name aliases (2026-11-30): /x/news and /x/videos came back empty for "Internazionale" / "Inter" because the
// one-off alias list filtered "inter" out as ambiguous. Now one general index for every team in every league the
// app covers, built from ESPN's own team lists (displayName, shortDisplayName, name/nickname, location + name,
// abbreviation) plus common names (GROUPS below), accent-insensitive.
//
//   resolve(name, league)  → the team a query means ("Inter", "INT", "Inter Milan" → Internazionale), or null
//   aliases(name, league)  → the ways that team is written in a headline / video title
//   mentions(text, name, league)
//
// Rules: a word or phrase another team in the same sport also uses (heuristic ones) is dropped; a short alias that
// sits inside another team's longer name is not counted there ("Inter" in "Inter Miami", "Milan" in "Inter Milan",
// "Wolves" for Wolverhampton is not inside "Timberwolves" since sports differ); common-English single words
// ("Nice", "Heat", "Forest") must be capitalised in the text. Abbreviations only resolve queries, except the few
// in GROUPS that headlines really use (PSG, BVB, OKC, LAFC).

const https = require('https'); const fs = require('fs'); const path = require('path');

const fold = (s) => String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/ø/gi, 'o').replace(/ß/g, 'ss').toLowerCase()
  .replace(/&amp;/g, '&').replace(/[^a-z0-9& ]/g, ' ').replace(/\s+/g, ' ').trim();

// Leagues whose ESPN team lists make the index (the app's leagues; extra soccer ones help disambiguation).
const LEAGUES = ['soccer/eng.1', 'soccer/esp.1', 'soccer/ita.1', 'soccer/ger.1', 'soccer/fra.1', 'soccer/uefa.champions', 'soccer/uefa.europa',
  'soccer/usa.1', 'soccer/eng.2', 'soccer/ned.1', 'soccer/por.1', 'soccer/ksa.1', 'basketball/nba', 'basketball/wnba', 'football/nfl'];
const SITE = 'https://site.api.espn.com/apis/site/v2/sports';

// Common names. Each group is one club; any member resolves to it and every member is a text alias.
const GROUPS = {
  soccer: [
    // England
    ['manchester united', 'man utd', 'man united', 'manchester utd', 'man u'], ['manchester city', 'man city'],
    ['tottenham hotspur', 'tottenham', 'spurs'], ['wolverhampton wanderers', 'wolverhampton', 'wolves'],
    ['brighton & hove albion', 'brighton and hove albion', 'brighton'], ['nottingham forest', 'nottm forest', 'nott m forest', 'forest'],
    ['west ham united', 'west ham'], ['newcastle united', 'newcastle'], ['leeds united', 'leeds'], ['aston villa', 'villa'],
    ['crystal palace', 'c palace', 'palace'], ['afc bournemouth', 'bournemouth'], ['leicester city', 'leicester'], ['ipswich town', 'ipswich'],
    ['sheffield united', 'sheff utd', 'sheffield utd'], ['sheffield wednesday', 'sheff wed'], ['west bromwich albion', 'west brom'],
    ['queens park rangers', 'qpr'], ['hull city', 'hull'], ['coventry city', 'coventry'], ['norwich city', 'norwich'], ['stoke city', 'stoke'],
    ['swansea city', 'swansea'], ['cardiff city', 'cardiff'], ['luton town', 'luton'], ['burnley'], ['sunderland'], ['everton'], ['liverpool'],
    // Spain
    ['atletico madrid', 'atletico de madrid', 'atletico', 'atleti'], ['athletic club', 'athletic bilbao', 'athletic club bilbao'],
    ['real sociedad', 'la real'], ['real betis', 'betis'], ['barcelona', 'fc barcelona', 'barca'], ['real madrid'], ['celta vigo', 'celta', 'rc celta'],
    ['rayo vallecano', 'rayo'], ['deportivo alaves', 'alaves'], ['rcd espanyol', 'espanyol'], ['rcd mallorca', 'mallorca'], ['ud las palmas', 'las palmas'],
    ['real valladolid', 'valladolid'], ['cd leganes', 'leganes'], ['sevilla', 'sevilla fc'], ['villarreal', 'villarreal cf'], ['valencia', 'valencia cf'],
    ['deportivo', 'deportivo la coruna', 'depor'], ['racing santander', 'racing de santander'], ['real oviedo', 'oviedo'], ['girona', 'girona fc'],
    ['osasuna', 'ca osasuna'], ['getafe', 'getafe cf'], ['elche', 'elche cf'], ['levante', 'levante ud'], ['malaga', 'malaga cf'],
    // Italy
    ['internazionale', 'inter', 'inter milan', 'fc internazionale', 'internazionale milano', 'fc inter'], ['ac milan', 'milan'],
    ['juventus', 'juve'], ['as roma', 'roma'], ['ss lazio', 'lazio'], ['napoli', 'ssc napoli'], ['atalanta', 'atalanta bc'], ['fiorentina', 'acf fiorentina'],
    ['torino', 'torino fc'], ['bologna', 'bologna fc'], ['genoa', 'genoa cfc'], ['udinese'], ['cagliari'], ['lecce', 'us lecce'], ['como', 'como 1907'],
    ['parma'], ['sassuolo', 'us sassuolo'], ['hellas verona', 'verona'], ['empoli'], ['monza'], ['venezia'], ['pisa'], ['cremonese'], ['frosinone'],
    // Germany
    ['bayern munich', 'bayern munchen', 'bayern muenchen', 'fc bayern', 'bayern'], ['borussia dortmund', 'dortmund', 'bvb'],
    ['bayer leverkusen', 'leverkusen', 'bayer 04 leverkusen'], ['borussia monchengladbach', 'borussia moenchengladbach', 'monchengladbach', 'gladbach'],
    ['eintracht frankfurt', 'frankfurt'], ['fc cologne', 'cologne', 'fc koln', 'koln', '1 fc koln'], ['rb leipzig', 'leipzig'], ['vfb stuttgart', 'stuttgart'],
    ['werder bremen', 'bremen', 'werder'], ['1 fc union berlin', 'union berlin'], ['tsg hoffenheim', 'hoffenheim'], ['sc freiburg', 'freiburg'],
    ['vfl wolfsburg', 'wolfsburg'], ['mainz', 'mainz 05', 'fsv mainz'], ['fc augsburg', 'augsburg'], ['1 fc heidenheim', 'heidenheim'], ['vfl bochum', 'bochum'],
    ['st pauli', 'fc st pauli'], ['hamburg sv', 'hamburger sv', 'hamburg', 'hsv'], ['schalke 04', 'schalke'], ['holstein kiel'],
    // France
    ['paris saint germain', 'psg', 'paris sg', 'paris st germain'], ['marseille', 'olympique de marseille', 'olympique marseille'],
    ['lyon', 'olympique lyonnais', 'olympique lyon'], ['as monaco', 'monaco'], ['lille', 'losc', 'losc lille'], ['stade rennais', 'rennes'],
    ['nice', 'ogc nice'], ['lens', 'rc lens'], ['nantes', 'fc nantes'], ['strasbourg', 'rc strasbourg'], ['toulouse', 'toulouse fc'],
    ['brest', 'stade brestois'], ['aj auxerre', 'auxerre'], ['angers', 'angers sco'], ['le havre ac', 'le havre'], ['lorient', 'fc lorient'],
    ['metz', 'fc metz'], ['paris fc'], ['saint etienne', 'st etienne', 'as saint etienne'],
    // Europe
    ['sporting cp', 'sporting lisbon', 'sporting clube de portugal'], ['benfica', 'sl benfica'], ['fc porto', 'porto'], ['psv eindhoven', 'psv'],
    ['feyenoord rotterdam', 'feyenoord'], ['ajax', 'ajax amsterdam', 'afc ajax'], ['club brugge', 'brugge', 'club bruges'], ['celtic'], ['rangers'],
    ['galatasaray'], ['fenerbahce'], ['besiktas'], ['shakhtar donetsk', 'shakhtar'], ['slavia prague', 'slavia praha'], ['sparta prague', 'sparta praha'],
    ['bodo glimt', 'bodoe glimt', 'bodo'], ['olympiacos', 'olympiakos'], ['red star belgrade', 'crvena zvezda'], ['red bull salzburg', 'salzburg', 'rb salzburg'],
    ['young boys', 'bsc young boys'], ['dinamo zagreb', 'gnk dinamo'], ['qarabag'], ['union saint gilloise', 'union sg'], ['copenhagen', 'fc copenhagen'],
    ['slovan bratislava', 's bratislava'], ['sabah fk', 'sabah'], ['aek athens'], ['lask linz', 'lask'],
    // MLS (so "Inter" never means Inter Miami and vice versa)
    ['inter miami cf', 'inter miami'], ['la galaxy', 'galaxy'], ['los angeles fc', 'lafc'], ['new york red bulls', 'red bulls'], ['new york city fc', 'nycfc'],
  ],
  basketball: [
    ['la clippers', 'los angeles clippers', 'clippers'], ['los angeles lakers', 'la lakers', 'lakers'], ['cleveland cavaliers', 'cavaliers', 'cavs'],
    ['philadelphia 76ers', '76ers', 'sixers'], ['portland trail blazers', 'trail blazers', 'blazers'], ['minnesota timberwolves', 'timberwolves', 't wolves', 'wolves'],
    ['dallas mavericks', 'mavericks', 'mavs'], ['oklahoma city thunder', 'thunder', 'okc'], ['new orleans pelicans', 'pelicans', 'pels'],
    ['golden state warriors', 'warriors', 'golden state'], ['san antonio spurs', 'spurs'], ['miami heat', 'heat'], ['new york knicks', 'knicks'],
  ],
  football: [
    ['san francisco 49ers', '49ers', 'niners'], ['new england patriots', 'patriots', 'pats'], ['tampa bay buccaneers', 'buccaneers', 'bucs'],
    ['jacksonville jaguars', 'jaguars', 'jags'], ['washington commanders', 'commanders'], ['los angeles rams', 'la rams', 'rams'],
    ['los angeles chargers', 'la chargers', 'chargers'], ['new york giants', 'ny giants', 'giants'], ['new york jets', 'ny jets', 'jets'],
  ],
};
// Saudi Pro League spellings ("AlHilal", "Diriyah Club", "Al Qadisiyah"), b30saudi.js, 2026-12-01.
for (const g of require('./b30saudi').groups()) GROUPS.soccer.push(g);
// Single words that are also everyday English (or a publisher): only count when written with a capital.
const COMMON = new Set(['nice', 'lens', 'forest', 'villa', 'palace', 'heat', 'magic', 'jazz', 'thunder', 'kings', 'suns', 'nets', 'bulls', 'bucks', 'spurs',
  'wolves', 'giants', 'jets', 'eagles', 'bears', 'lions', 'saints', 'chiefs', 'rams', 'bills', 'colts', 'titans', 'browns', 'packers', 'cardinals',
  'rockets', 'hornets', 'warriors', 'pistons', 'pacers', 'raptors', 'celtics', 'hawks', 'panthers', 'dolphins', 'ravens', 'falcons', 'chargers', 'raiders',
  'commanders', 'texans', 'vikings', 'steelers', 'bengals', 'broncos', 'seahawks', 'patriots', 'cowboys', 'jaguars', 'galaxy', 'inter', 'milan', 'roma',
  'como', 'pisa', 'parma', 'brest', 'metz', 'bodo', 'hull', 'stoke', 'depor', 'rayo', 'celta', 'bremen', 'werder', 'sky', 'storm', 'fever', 'sparks',
  'wings', 'sun', 'mercury', 'liberty', 'lynx', 'aces', 'dream', 'mystics', 'valkyries', 'sabah', 'lask', 'bvb', 'hsv', 'psv', 'losc', 'qpr', 'juve', 'barca']);
// Never an alias on its own (a city, a common club word, a publisher).
const BAN = new Set(['manchester', 'madrid', 'los', 'angeles', 'la', 'new', 'york', 'san', 'st', 'saint', 'bay', 'golden', 'state', 'paris', 'olympique',
  'borussia', 'bayer', 'west', 'north', 'south', 'city', 'united', 'real', 'athletic', 'sporting', 'racing', 'club', 'fc', 'cf', 'afc', 'sc', 'ac', 'the',
  'de', 'and', 'town', 'county', 'albion', 'rovers', 'wanderers', 'deportivo', 'sport', 'sports', 'dynamo', 'dinamo', 'red', 'star', 'young', 'union', 'boys',
  'tampa', 'kansas', 'green', 'las', 'vegas', 'sheffield', 'bristol', 'inter miami', 'miami', 'hamburg', 'frankfurt', 'stuttgart', 'cologne', 'leipzig',
  'toronto', 'chicago', 'boston', 'texas', 'washington', 'florida', 'carolina', 'arizona', 'philadelphia', 'detroit', 'houston', 'dallas', 'atlanta',
  'denver', 'seattle', 'minnesota', 'utah', 'portland', 'cleveland', 'phoenix', 'oklahoma', 'memphis', 'orlando', 'indiana', 'sacramento', 'charlotte',
  'milwaukee', 'brooklyn', 'pittsburgh', 'baltimore', 'cincinnati', 'buffalo', 'jacksonville', 'nashville', 'colorado', 'columbus', 'tennessee', 'jersey',
  'england', 'golden state', 'los angeles', 'new york', 'new orleans', 'san antonio', 'oklahoma city', 'kansas city', 'green bay', 'new england', 'las vegas', 'tampa bay', 'san francisco']);
// Phrases for heuristic word picks (never added as single words from a long name).
const STOPW = new Set(['fc', 'cf', 'afc', 'sc', 'ac', 'as', 'ss', 'ssc', 'us', 'rc', 'cd', 'ud', 'rcd', 'sl', 'club', 'de', 'the', 'city', 'united', 'real', 'athletic',
  'sporting', 'and', '&', '1', '04', '05', '07', 'fk', 'sv', 'vfb', 'vfl', 'tsg', 'bsc', 'cp', 'ca', 'ogc', 'aj', 'sco']);

function sportOf(league) { return String(league || '').split('/')[0] || ''; }
const GROUP_BY = {};   // sport → Map(fold(name) → group array)
for (const s in GROUPS) { const m = new Map(); for (const g of GROUPS[s]) { const fg = g.map(fold); for (const n of fg) m.set(n, fg); } GROUP_BY[s] = m; }

// ── index ───────────────────────────────────────────────────────────────────────────────────────────────────────
let teams = [];          // { id, league, sport, display, forms:Set (resolve), text:Set (aliases) }
let byForm = new Map();  // fold(form) → [team]
let contains = new Map(); // `${sport}|${alias}` → [longer phrases of other teams containing it]
let builtAt = 0;

function groupFor(sport, forms) {
  const m = GROUP_BY[sport]; if (!m) return null;
  for (const f of forms) if (m.has(f)) return m.get(f);
  return null;
}
/// Soccer: the name without FC etc. + a distinctive first word ("Tottenham", "Bayern"). US sports: + the nickname
/// ("Chiefs", "Trail Blazers"). Nicknames like "Red Devils" stay whole.
function heuristic(f, sport) {
  const out = new Set(); const words = f.split(' ').filter((w) => !STOPW.has(w));
  if (words.length) {
    out.add(words.join(' '));
    if (sport === 'soccer') { if (words.length > 1 && words[0].length >= 5) out.add(words[0]); }
    else {
      const last = words[words.length - 1]; if (words.length > 1 && last.length >= 4) out.add(last);
      if (words.length >= 3) out.add(words.slice(-2).join(' '));
    }
  }
  return out;
}
function makeTeam(t, league) {
  const sport = sportOf(league);
  const explicit = [t.displayName, t.shortDisplayName, t.name, t.nickname, t.location && t.name && t.location !== t.name ? t.location + ' ' + t.name : null]
    .map(fold).filter(Boolean);
  const abbr = fold(t.abbreviation);
  const grp = groupFor(sport, explicit) || [];
  const forms = new Set([...explicit, ...grp]); if (abbr) forms.add(abbr);
  return { id: String(t.id || ''), league, sport, display: t.displayName || t.name, short: t.shortDisplayName || null, loc: fold(t.location) || null, explicit: new Set(explicit), group: new Set(grp),
    heur: heuristic(fold(t.displayName || t.name), sport), forms };
}
function finish(list) {
  // heuristic words used by 2+ different clubs of a sport are dropped (e.g. "palace" is fine, "manchester" isn't)
  const use = new Map();
  const key = (t) => t.sport + '|' + fold(t.display);
  for (const t of list) for (const a of t.heur) { const k = t.sport + '|' + a; if (!use.has(k)) use.set(k, new Set()); use.get(k).add(key(t)); }
  // the same club appears in several leagues (Arsenal in eng.1 + UCL): merge by sport + display
  const merged = new Map();
  for (const t of list) {
    const k = key(t); const m = merged.get(k);
    if (!m) { merged.set(k, { ...t, leagues: new Set([t.league]), ids: new Set([t.id]) }); continue; }
    m.leagues.add(t.league); m.ids.add(t.id); for (const s of ['explicit', 'group', 'heur', 'forms']) for (const v of t[s]) m[s].add(v);
  }
  const out = [...merged.values()];
  for (const t of out) {
    const text = new Set();
    for (const a of t.group) text.add(a);
    for (const a of t.explicit) if (!BAN.has(a)) text.add(a);
    for (const a of t.heur) if (!BAN.has(a) && use.get(t.sport + '|' + a).size === 1) text.add(a);
    t.text = new Set([...text].filter((a) => a.length >= 3));
    for (const a of t.text) t.forms.add(a);
  }
  const bf = new Map(); for (const t of out) for (const f of t.forms) { if (!bf.has(f)) bf.set(f, []); bf.get(f).push(t); }
  // a short alias inside another club's longer alias (same sport): not counted where it is part of that name
  const cont = new Map();
  for (const t of out) for (const a of t.text) {
    const longer = [];
    for (const u of out) if (u !== t && u.sport === t.sport) for (const b of u.text) if (b !== a && !t.text.has(b) && (' ' + b + ' ').includes(' ' + a + ' ')) longer.push(b);
    if (longer.length) cont.set(t.sport + '|' + fold(t.display) + '|' + a, [...new Set(longer)].sort((x, y) => y.length - x.length));
  }
  return { out, bf, cont };
}
function install(raw) {
  const list = []; for (const [league, arr] of Object.entries(raw)) for (const t of arr || []) list.push(makeTeam(t, league));
  // clubs from GROUPS ESPN doesn't list right now (promoted / other comps) still resolve
  for (const s in GROUPS) for (const g of GROUPS[s]) {
    const fg = g.map(fold); if (list.some((t) => t.sport === s && fg.some((f) => t.forms.has(f)))) continue;
    list.push({ id: '', league: s + '/*', sport: s, display: g[0], explicit: new Set([fg[0]]), group: new Set(fg), heur: heuristic(fg[0], s), forms: new Set(fg) });
  }
  const { out, bf, cont } = finish(list);
  teams = out; byForm = bf; contains = cont; builtAt = Date.now();
}

/// The team a query means. Prefers the requested league, then the same sport.
function resolve(name, league) {
  const f = fold(name); if (!f) return null;
  const sport = sportOf(league);
  let c = byForm.get(f) || [];
  if (!c.length) { const stripped = f.split(' ').filter((w) => !['fc', 'cf', 'afc', 'sc'].includes(w)).join(' '); c = byForm.get(stripped) || []; }
  if (!c.length) return null;
  const inLeague = c.filter((t) => t.leagues && t.leagues.has(league));
  const inSport = c.filter((t) => !sport || t.sport === sport);
  const pick = inLeague.length ? inLeague : inSport.length ? inSport : (sport ? [] : c);
  if (!pick.length) return null;
  // the exact display / explicit form wins over a group alias shared by two (e.g. "wolves")
  return pick.find((t) => t.explicit.has(f)) || pick[0];
}
/// Old behaviour for names nobody lists: full name, without FC etc., distinctive last / first word.
function fallbackAliases(name, sport) {
  const f = fold(name); if (!f) return [];
  const out = new Set([f]); for (const a of heuristic(f, sport)) out.add(a);
  const g = (GROUP_BY[sport] && GROUP_BY[sport].get(f)) || null; if (g) for (const a of g) out.add(a);
  return [...out].filter((a) => a.length >= 3 && (!BAN.has(a) || (g && g.includes(a))));
}
function aliases(name, league) {
  const t = resolve(name, league);
  if (t) { const a = new Set(t.text); const q = fold(name); if (q.length >= 5 || a.has(q)) a.add(q); return [...a].filter((x) => x.length >= 3 && !BAN.has(x) || t.group.has(x)); }
  return fallbackAliases(name, sportOf(league));
}
const capRe = (a) => new RegExp('(^|[^\\p{L}\\p{N}])' + a.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '(?![\\p{L}\\p{N}])', 'u');
/// Does `text` name the team? Accent-insensitive, word-bounded, with the containment + capital rules above.
function mentions(text, name, league) {
  const t = resolve(name, league);
  const al = t ? aliases(name, league) : fallbackAliases(name, sportOf(league));
  if (!al.length) return false;
  return named(text, t, al);
}
function named(text, t, al) {
  const raw = String(text || ''); const ft = ' ' + fold(raw) + ' ';
  const folded = raw.normalize('NFD').replace(/[\u0300-\u036f]/g, '');
  for (const a of al) {
    if (!ft.includes(' ' + a + ' ')) continue;
    let s = ft;
    if (t) { const longer = contains.get(t.sport + '|' + fold(t.display) + '|' + a); if (longer) for (const b of longer) s = s.split(' ' + b + ' ').join(' # '); }
    if (!s.includes(' ' + a + ' ')) continue;
    if (!a.includes(' ') && COMMON.has(a)) {
      // must appear capitalised (Title-case "Inter", "INTER") somewhere in the original
      const re = new RegExp('(^|[^A-Za-z0-9])' + a.replace(/[^a-z0-9]/g, '.') + '(?![A-Za-z0-9])', 'gi'); let m, ok = false;
      while ((m = re.exec(folded))) { const w = m[0].slice(m[1].length); if (/^[A-Z0-9]/.test(w)) { ok = true; break; } }
      if (!ok) continue;
    }
    return true;
  }
  return false;
}
/// Build 27 (news relevance): does `text` name a team of `league`, by a name no club outside that league also goes
/// by ("Inter" is Inter Milan's as much as Inter Miami's, so it never puts a Serie A story under MLS)?
const exclMemo = new Map();
function exclusive(league) {
  const c = exclMemo.get(league); if (c && c.at === builtAt) return c.list;
  const sport = sportOf(league);
  const inL = teams.filter((t) => t.leagues && t.leagues.has(league));
  const outside = new Set(); for (const u of teams) if (u.sport === sport && !(u.leagues && u.leagues.has(league))) for (const a of u.text) outside.add(a);
  const list = inL.map((t) => ({ t, al: [...t.text].filter((a) => !outside.has(a) && ![...outside].some((o) => (' ' + o + ' ').includes(' ' + a + ' ') || (' ' + a + ' ').includes(' ' + o + ' '))) })).filter((x) => x.al.length);
  exclMemo.set(league, { at: builtAt, list }); return list;
}
function namesLeagueTeam(text, league) { return exclusive(league).some(({ t, al }) => named(text, t, al)); }
/// Best search name ("Internazionale" → also "Inter Milan") for YouTube / Google News queries.
function searchNames(name, league) {
  const t = resolve(name, league); if (!t) return [name];
  const out = [t.display];
  const short = t.short && fold(t.short) !== fold(t.display) && t.short.includes(' ') ? t.short : null;   // ESPN's "Inter Milan", "Man City"
  if (short) out.push(short);
  return out;
}

// ── loading ─────────────────────────────────────────────────────────────────────────────────────────────────────
function getJSON(url, ms = 12000) {
  return new Promise((ok, no) => {
    const r = https.get(url, { headers: { 'User-Agent': 'Mozilla/5.0', Accept: 'application/json' }, timeout: ms }, (res) => {
      if (res.statusCode !== 200) { res.resume(); return no(new Error('HTTP ' + res.statusCode)); }
      let b = ''; res.setEncoding('utf8'); res.on('data', (d) => { b += d; }); res.on('end', () => { try { ok(JSON.parse(b)); } catch (e) { no(e); } });
    });
    r.on('timeout', () => r.destroy(new Error('timeout'))); r.on('error', no);
  });
}
async function load({ dataDir, log = () => {} } = {}) {
  const file = dataDir ? path.join(dataDir, 'team-index.json') : null;
  let raw = {};
  if (file) { try { raw = JSON.parse(fs.readFileSync(file, 'utf8')); install(raw); } catch {} }
  if (!teams.length) install({});
  const fresh = {};
  await Promise.all(LEAGUES.map(async (lg) => {
    try {
      const j = await getJSON(`${SITE}/${lg}/teams?limit=100`);
      fresh[lg] = (j.sports?.[0]?.leagues?.[0]?.teams || []).map((x) => x.team).filter(Boolean)
        .map(({ id, displayName, shortDisplayName, name, nickname, location, abbreviation }) => ({ id, displayName, shortDisplayName, name, nickname, location, abbreviation }));
    } catch (e) { log('teamalias', lg, e.message); if (raw[lg]) fresh[lg] = raw[lg]; }
  }));
  if (Object.keys(fresh).length) {
    install(fresh);
    if (file) { try { fs.writeFileSync(file + '.tmp', JSON.stringify(fresh)); fs.renameSync(file + '.tmp', file); } catch {} }
  }
  log('teamalias index', teams.length, 'teams');
  return teams.length;
}
function start(opts) { load(opts).catch(() => {}); const t = setInterval(() => load(opts).catch(() => {}), 864e5); t.unref && t.unref(); }
install({});

/// Build 27: the display names of every team the index lists for a league (news relevance).
function teamsOf(league) { return teams.filter((t) => t.leagues && t.leagues.has(league)).map((t) => t.display); }
module.exports = { fold, resolve, aliases, mentions, namesLeagueTeam, searchNames, teamsOf, load, install, start, stats: () => ({ teams: teams.length, builtAt }) };
