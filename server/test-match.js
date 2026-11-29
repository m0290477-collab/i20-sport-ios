// Match-centre matching rate, legacy vs new matcher, over a list of scoreboard games.
// Usage: node test-match.js games.json   (games: [{league,id,date(ISO UTC),home,away}])
process.env.PORT = '0';
const fs = require('fs');
const r = require('./relay');
const games = JSON.parse(fs.readFileSync(process.argv[2] || 'games.json', 'utf8'));
const sleep = (ms) => new Promise((ok) => setTimeout(ok, ms));
(async () => {
  let old = 0, neu = 0; const rows = [];
  for (const g of games) {
    const day = g.date.slice(0, 10).replace(/-/g, '');
    let a = null, b = null;
    for (let k = 0; k < 5; k++) { try { a = await r.findMatchLegacy(day, g.home, g.away); break; } catch (e) { if (e.message !== 'busy') break; await sleep(400); } }
    for (let k = 0; k < 5; k++) { try { b = await r.findMatch(day, g.home, g.away, g.date); break; } catch (e) { if (e.message !== 'busy') break; await sleep(400); } }
    if (a) old++; if (b) neu++;
    rows.push({ league: g.league, game: `${g.home} – ${g.away}`, legacy: a ? a.matchId : null, now: b ? b.matchId : null });
  }
  fs.writeFileSync(process.argv[3] || 'match-report.json', JSON.stringify(rows, null, 1));
  console.log(`games ${games.length}  legacy ${old} (${(100 * old / games.length).toFixed(1)}%)  new ${neu} (${(100 * neu / games.length).toFixed(1)}%)`);
  for (const x of rows.filter((x) => !x.now)) console.log('MISS', x.league, x.game);
  for (const x of rows.filter((x) => x.legacy && x.now && x.legacy !== x.now)) console.log('DIFF', x.league, x.game, x.legacy, '->', x.now);
  process.exit(0);
})();
