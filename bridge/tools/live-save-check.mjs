// Save a live three-human table, verify with a second host, then resume on fresh connections.
import assert from 'node:assert/strict';
import {spawn, spawnSync} from 'node:child_process';
import {createServer} from 'node:net';
import {mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {delimiter, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';

const root = fileURLToPath(new URL('../../', import.meta.url));
const bridge = join(root, 'bridge');
const build = resolve(root, 'bridge/target');
const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
const children = [];
const sockets = [];
let sequence = 0;
let log = '';

async function waitFor(read, name, timeout = 30000) {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    const value = read();
    if (value) return value;
    await pause(40);
  }
  throw new Error(`Timed out waiting for ${name}`);
}

async function reservePort() {
  const server = createServer();
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  return {port: server.address().port, release: () => new Promise(resolve => server.close(resolve))};
}

async function connect(port, token) {
  const socket = new WebSocket(`ws://127.0.0.1:${port}/ws`);
  sockets.push(socket);
  const peer = {socket, messages: [], state: null};
  socket.onmessage = event => {
    const message = JSON.parse(event.data);
    peer.messages.push(message);
    if (message.type === 'state' && !message.loading) peer.state = message;
  };
  await new Promise((resolve, reject) => { socket.onopen = resolve; socket.onerror = reject; });
  if (token) socket.send(JSON.stringify({type: 'auth', token}));
  return peer;
}

async function request(peer, state, message) {
  const requestId = `decision-${++sequence}`;
  peer.socket.send(JSON.stringify({protocolVersion: 2, sessionId: state.sessionId, revision: state.revision, requestId, ...message}));
  return waitFor(() => peer.messages.find(reply => reply.requestId === requestId), message.action || message.type, 5000);
}

async function act(peer, action, extra = {}) {
  for (let attempt = 0; attempt < 10; attempt++) {
    const state = peer.state;
    const reply = await request(peer, state, {type: 'action', action, ...extra});
    if (reply.type === 'ack') return;
    assert.equal(reply.code, 'stale_state', reply.message);
    await waitFor(() => peer.state.revision > state.revision, 'a fresh revision');
  }
  throw new Error(`Could not submit ${action}`);
}

function ownZone(peer, zone) {
  return peer.state.players.find(player => player.id === peer.state.me).zones[zone];
}

async function driveUntil(peers, ready, name) {
  return waitFor(() => {
    if (ready()) return true;
    for (const peer of peers) {
      const state = peer.state;
      if (!state || state.asks.length || state.revision === peer.lastDriven) continue;
      const draw = state.pendingDraws?.[0];
      const portrait = state.prompt.inputKind === 'InputSelectEntitiesFromList' && state.prompt.entities[0];
      const action = draw !== undefined ? {action: 'draw_ack', id: draw.id ?? draw}
        : portrait ? {action: 'player', id: portrait.id}
        : state.prompt.okEnabled ? {action: 'ok'} : null;
      if (!action) continue;
      peer.lastDriven = state.revision;
      peer.socket.send(JSON.stringify({protocolVersion: 2, sessionId: state.sessionId, revision: state.revision,
        requestId: `drive-${++sequence}`, type: 'action', ...action}));
    }
    return false;
  }, name, 60000);
}


const fixture = mkdtempSync(join(build, 'live-save-'));
const file = join(fixture, 'disk.json');
const info = spawnSync('java', ['-XshowSettings:properties', '-version'], {encoding:'utf8', windowsHide:true});
const home = info.stderr.match(/^\s*java.home = (.+)$/m)[1].trim();
async function launch(load, wrongSeat = false) {
  const local = await reservePort(), remote = await reservePort();
  const deckFile = join(fixture, 'test.dck'), setup = join(fixture, 'setup.json');
  if (!load) writeFileSync(deckFile, '[metadata]\nName=Save Test\n[Commander]\n1 Isamaru, Hound of Konda\n[Main]\n99 Plains\n');
  const profile = name => ({name, avatar:0, portrait:''});
  const remotes = ['Two','Three'].map((name,i) => {
    const other = join(fixture, name + '.dck');
    if (!load) writeFileSync(other, '[metadata]\nName=' + name + '\n[Commander]\n1 ' +
      (i ? 'Krenko, Mob Boss\n[Main]\n99 Mountain' : 'Talrand, Sky Summoner\n[Main]\n99 Island') + '\n');
    return {...profile(name), deckFile:load ? undefined : other, token: String(i + (load ? 3 : 1)).repeat(64)};
  });
  if (wrongSeat) remotes.reverse();
  writeFileSync(setup, JSON.stringify({human:profile('One'), bots:[], remotePort:remote.port, remotes}));
  await local.release();
  await remote.release();
  const child = spawn(join(home, 'bin', process.platform === 'win32' ? 'java.exe' : 'java'),
    ['-Xmx2g', '-cp', ['target/classes','target/lib/*'].join(delimiter), 'forgeui.bridge.BridgeMain',
      '--assets','../forge/forge-gui','--port',String(local.port),'--opponents','0','--setup-file',setup,
      ...(load ? ['--disk-test-load'] : ['--deck-file',deckFile,'--disk-test-save']),file], {cwd:bridge, windowsHide:true});
  children.push(child);
  let started = false;
  for (const pipe of [child.stdout,child.stderr]) pipe.on('data', chunk => {
    log = (log + chunk).slice(-6000);
    if (chunk.toString().includes('Bridge ready:')) started = true;
  });
  await waitFor(() => started || child.exitCode !== null, 'startup', 120000);
  if (wrongSeat) {
    await waitFor(() => child.exitCode !== null, 'incompatible seats refused');
    assert.equal(child.exitCode,1);
    assert.match(log,/Seat order changed/);
    return;
  }
  assert.equal(child.exitCode,null);
  const peers = [await connect(local.port)];
  const joinSeat = index => connect(remote.port,remotes[index].token);
  peers.push(await joinSeat(0), await joinSeat(1));
  await waitFor(() => peers.every(p => p.state) || child.exitCode !== null, 'first snapshots', 75000);
  assert.equal(child.exitCode,null);
  return {child,peers,joinSeat};
}

async function disk(peer,type,expected='ack') {
  for (let i=0;i<12;i++) {
    const reply = await request(peer,peer.state,{type});
    if (reply.code === 'stale_state') { await pause(150); continue; }
    assert.equal(reply.type,expected,type + ' ' + reply.message);
    return;
  }
  throw new Error('Unstable input for ' + type);
}

function priority(peers) {
  return peers.find(p => p.state.prompt.inputKind === 'InputPassPriority' && p.state.prompt.okEnabled);
}
function verifyHands(peers) {
  return peers.map(p => {
    for (const other of p.state.players.filter(player => player.id !== p.state.me))
      assert.ok(other.zones.Hand.every(c => !c.name), 'private hands stay hidden');
    return ownZone(p,'Hand').map(c => c.name);
  });
}
try {
  const original = await launch(false);
  const seats = original.peers;
  async function landDrop(turn) {
    await driveUntil(seats, () => priority(seats)?.state.game.phaseKey === 'MAIN1'
      && priority(seats).state.game.turn === turn && !priority(seats).state.pendingDraws?.length, 'main ' + turn);
    const player = priority(seats);
    await act(player,'card',{id:ownZone(player,'Hand')[0].id});
    await waitFor(() => priority(seats) && ownZone(player,'Battlefield').length === 1, 'land play');
    await pause(500);
  }
  await landDrop(1);
  writeFileSync(file,'existing save');
  await disk(seats[0],'diskSave','error');
  assert.equal(readFileSync(file,'utf8'),'existing save');
  rmSync(file);
  await landDrop(2);
  console.log('Failed write preserved the previous file. Original table reached turn two.');
  const active = priority(seats);
  const lands = seats.map(p => ownZone(p,'Battlefield').map(c => c.name));
  const hands = verifyHands(seats);
  await disk(seats[1],'diskSave','error');
  await disk(seats[0],'diskSave');
  await waitFor(() => seats.every(p => p.state.diskStatus === 'saved'), 'paused original');
  assert.equal((await request(active,active.state,{type:'action',action:'ok'})).type,'error');
  console.log('Live position captured after a land play. Original host remains paused.');
  for (const name of ['test','Two','Three']) rmSync(join(fixture,name + '.dck'));
  await launch(true,true);
  assert.equal(original.child.exitCode,null);
  assert.ok(seats.every(p => p.state.diskStatus === 'saved'));
  console.log('Mismatched seat order refused while the original host stayed paused.');
  const {peers,joinSeat} = await launch(true);
  assert.ok(peers.every(p => p.state.diskStatus === 'waiting' && !p.state.asks.length));
  assert.notEqual(peers[0].state.sessionId,seats[0].state.sessionId);
  assert.deepEqual(verifyHands(peers),hands);
  assert.deepEqual(peers.map(p => ownZone(p,'Battlefield').map(c => c.name)),lands);
  assert.ok(peers.every(p => p.state.game.turn === 2));
  original.child.kill();
  await disk(peers[0],'diskReady');
  await disk(peers[1],'diskReady');
  await waitFor(() => peers[0].state.diskReady === 2, 'two ready');
  peers[1].socket.close();
  await waitFor(() => peers[0].state.diskReady === 1, 'disconnect clears ready');
  await disk(peers[2],'diskReady');
  peers[1] = await joinSeat(0);
  await waitFor(() => peers[1].state?.diskReady === 2, 'friend returns unready');
  assert.equal((await request(peers[0],seats[0].state,{type:'diskReady'})).code,'stale_session');
  assert.equal((await request(peers[2],peers[2].state,{type:'action',action:'ok'})).type,'error');
  await disk(peers[1],'diskReady');
  await waitFor(() => priority(peers), 'priority restored');
  assert.equal(peers.indexOf(priority(peers)),seats.indexOf(active));
  await act(priority(peers),'ok');
  await waitFor(() => peers.every(p => p.state.game.phaseKey !== 'MAIN1'), 'live play advances');
  await driveUntil(peers, () => priority(peers)?.state.game.turn === 3, 'next turn after restore');
  assert.equal(ownZone(priority(peers),'Battlefield').length,0);
  console.log('PASS: new session, private hands, readiness reset, restored priority and live phase advance');
} catch (error) {
  console.error(log);
  throw error;
} finally {
  for (const socket of sockets) socket.close();
  for (const child of children) if (child.exitCode === null && !child.killed) child.kill();
  rmSync(fixture,{recursive:true,force:true});
}
