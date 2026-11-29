// Smoke test: starts the relay on a random port and hits the main routes.
process.env.PORT = '0';
const { server, soundFor, teamSim, EVENT_SOUND } = require('./relay');
const assert = require('assert');
server.listen(0, '127.0.0.1', async () => {
  const base = `http://127.0.0.1:${server.address().port}/i20`;
  const j = async (p, o) => { const r = await fetch(base + p, o); return [r.status, await r.json().catch(() => null)]; };
  let [s, b] = await j('/health'); assert.equal(s, 200); assert.equal(b.ok, true);
  [s, b] = await j('/vote', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ game: 'soccer/eng.1:1', device: 'dev1', pick: 'home' }) });
  assert.equal(s, 200); assert.equal(b.home, 1); assert.equal(b.mine, 'home');
  [s, b] = await j('/vote', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ game: 'soccer/eng.1:1', device: 'dev1', pick: 'away' }) });
  assert.equal(b.home, 1); assert.equal(b.away, 0); // one vote per device
  [s, b] = await j('/react', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ party: 'ABC123', emoji: '🔥', device: 'dev1' }) });
  assert.equal(s, 200);
  [s] = await j('/nope'); assert.equal(s, 404);
  // Fixed per-event sounds + the one Sounds switch; builds <= 7 keep their picks.
  assert.equal(soundFor({ soundMode: 'on' }, 'soccer.goal'), 'i20_goal.caf');
  assert.equal(soundFor({ soundMode: 'on' }, 'hockey.goal'), 'i20_puck.caf');
  assert.equal(soundFor({ soundMode: 'default' }, 'soccer.goal'), 'default');
  assert.equal(soundFor({ soundMode: 'off' }, 'soccer.goal'), undefined);
  assert.equal(soundFor({ sounds: { 'soccer.goal': 'i20_airhorn.caf' } }, 'soccer.goal'), 'i20_airhorn.caf');
  assert.ok(Object.values(EVENT_SOUND).every((f) => require('fs').existsSync(__dirname + '/../App/Resources/Sounds/' + f)));
  // Team-name matching
  assert.ok(teamSim('Athletic Bilbao', 'Athletic Club') >= 0.9);
  assert.ok(teamSim('Málaga CF', 'Malaga') >= 0.9);
  assert.ok(teamSim('Hamburg SV', 'Hamburger SV') >= 0.9);
  assert.ok(teamSim('Real Sociedad II', 'Real Sociedad B') >= 0.9);
  assert.equal(teamSim('Real Sociedad', 'Real Sociedad B'), 0);
  assert.ok(teamSim('Real Madrid', 'Real Sociedad') < 0.5);
  console.log('relay smoke test OK');
  server.close(); process.exit(0);
});
