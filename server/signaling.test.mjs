import assert from "node:assert/strict";
import { createHmac } from "node:crypto";
import { once } from "node:events";
import { afterEach, test } from "node:test";
import WebSocket from "ws";
import { ALPHABET, CODE_LENGTH, PROTOCOL, relayCredentials, start } from "./signaling.mjs";

let server;
const open = [];
afterEach(async () => {
  open.splice(0).forEach((client) => client.socket.terminate());
  await server?.stop();
  server = undefined;
});

async function connect(headers = {}) {
  const socket = new WebSocket(`ws://127.0.0.1:${server.port}`, { headers });
  const inbox = [];
  const waiting = [];
  socket.on("message", (data) => {
    const message = JSON.parse(data);
    waiting.length ? waiting.shift()(message) : inbox.push(message);
  });
  const client = {
    socket,
    inbox,
    closed: once(socket, "close"),
    send: (message) => socket.send(JSON.stringify({ protocol: PROTOCOL, ...message })),
    next: () => (inbox.length ? Promise.resolve(inbox.shift()) : new Promise((done) => waiting.push(done))),
  };
  open.push(client);
  await once(socket, "open");
  return client;
}

async function hosting() {
  const host = await connect();
  host.send({ type: "host" });
  const { type, code } = await host.next();
  assert.equal(type, "code");
  return { host, code };
}

async function joining(code, id = 7) {
  const guest = await connect();
  guest.send({ type: "join", code, id });
  return guest;
}

test("a host gets a readable code", async () => {
  server = await start(0);
  const { code } = await hosting();
  assert.equal(code.length, CODE_LENGTH);
  assert.ok([...code].every((letter) => ALPHABET.includes(letter)));
});

test("host and guest exchange offers, answers and addresses", async () => {
  server = await start(0, { stunUrl: "stun:x:1", turnUrl: "turn:x:1", turnSecret: "s" });
  const { host, code } = await hosting();
  const guest = await joining(code);
  const joined = await guest.next();
  const arrival = await host.next();
  assert.equal(joined.type, "joined");
  assert.equal(arrival.type, "guest");
  assert.equal(arrival.id, 7);
  assert.deepEqual(joined.ice[0], { urls: ["stun:x:1"] });
  assert.ok(joined.ice[1].username && joined.ice[1].credential);
  assert.notEqual(joined.ice[1].username, arrival.ice[1].username);
  host.send({ type: "offer", id: 7, sdp: "o", extra: "dropped" });
  assert.deepEqual(await guest.next(), { type: "offer", id: 7, sdp: "o" });
  // A guest cannot pass itself off as another one.
  guest.send({ type: "answer", id: 99, sdp: "a" });
  assert.deepEqual(await host.next(), { type: "answer", id: 7, sdp: "a" });
  guest.send({ type: "ice", sdp: "c", mid: "0", index: 0 });
  assert.deepEqual(await host.next(), { type: "ice", id: 7, sdp: "c", mid: "0", index: 0 });
  guest.socket.close();
  assert.deepEqual(await host.next(), { type: "left", id: 7 });
});

test("wrong, started, full and closed sessions say so", async () => {
  server = await start(0);
  assert.equal((await (await joining("BBBBBB")).next()).reason, "unknown");
  const { host, code } = await hosting();
  const extra = await joining(code);
  await extra.next();
  await host.next();
  host.send({ type: "refuse", id: 7, reason: "full" });
  assert.equal((await extra.next()).reason, "full");
  assert.equal((await host.next()).type, "left");
  const waiting = await joining(code, 8);
  await waiting.next();
  host.send({ type: "lock" });
  host.send({ type: "offer", id: 8, sdp: "o" });
  assert.equal((await waiting.next()).type, "offer");
  assert.equal((await (await joining(code, 9)).next()).reason, "started");
  host.socket.close();
  assert.equal((await waiting.next()).reason, "gone");
  assert.equal((await (await joining(code, 9)).next()).reason, "unknown");
  assert.equal(server.rooms.size, 0);
});

test("a different protocol is turned away", async () => {
  server = await start(0);
  const old = await connect();
  old.socket.send(JSON.stringify({ type: "host", protocol: 0 }));
  assert.equal((await old.next()).reason, "version");
});

test("rubbish, guessing, crowds and silence are cut off", async () => {
  server = await start(0, { helloMs: 150, maxMissesPerMinute: 2, maxSocketsPerIp: 3 });
  for (const rubbish of ["{", "null", "[]", '"x"', "5"]) {
    const client = await connect({ "x-forwarded-for": `9.9.9.${rubbish.length}` });
    client.socket.send(rubbish);
    assert.equal((await client.next()).type, "error");
    await client.closed;
  }
  const large = await connect({ "x-forwarded-for": "8.8.8.8" });
  large.socket.send("x".repeat(20_000));
  assert.equal((await large.closed)[0], 1009);
  for (const wanted of ["unknown", "unknown", "busy"]) {
    const guest = await joining("BBBBBB");
    assert.equal((await guest.next()).reason, wanted);
    await guest.closed;
  }
  const from = { "x-forwarded-for": "spoofed, 7.7.7.7" };
  for (let i = 0; i < 3; i++) await connect(from);
  assert.equal((await (await connect(from)).next()).reason, "busy");
  const silent = await connect({ "x-forwarded-for": "6.6.6.6" });
  await silent.closed;
});

test("a flood of messages is cut off", async () => {
  server = await start(0, { maxMessagesPerTenSeconds: 5 });
  const { host } = await hosting();
  for (let i = 0; i < 6; i++) host.send({ type: "lock" });
  assert.equal((await host.next()).reason, "busy");
});

test("relay credentials follow coturn's shared secret scheme", () => {
  const { username, credential } = relayCredentials("secret", 60, 1_000_000);
  assert.match(username, /^1060:[0-9a-f]{12}$/);
  assert.equal(credential, createHmac("sha1", "secret").update(username).digest("base64"));
});

test("health check answers", async () => {
  server = await start(0);
  const reply = await fetch(`http://127.0.0.1:${server.port}/health`);
  assert.equal(await reply.text(), "ok");
});

test("invalid SDP directions are rejected and relay quota stays separate", async () => {
  server = await start(0, { maxMessagesPerTenSeconds: 5, maxHostMessagesPerTenSeconds: 20 });
  const { host, code } = await hosting();
  const guest = await joining(code, 7);
  await guest.next();
  await host.next();
  for (let i = 0; i < 8; i++) host.send({ type: "ice", id: 7, sdp: "c", mid: "0", index: i });
  for (let i = 0; i < 8; i++) assert.equal((await guest.next()).type, "ice");
  host.send({ type: "answer", id: 7, sdp: "wrong" });
  assert.equal((await host.next()).reason, "bad");
  assert.equal(server.rooms.size, 0);
  assert.equal((await guest.next()).reason, "gone");

  const next = await hosting();
  const rogue = await joining(next.code, 8);
  await rogue.next();
  await next.host.next();
  rogue.send({ type: "offer", sdp: "wrong" });
  assert.equal((await rogue.next()).reason, "bad");
  assert.equal((await next.host.next()).type, "left");
});

test("join churn is rate limited and trustProxy false ignores forwarded headers", async () => {
  server = await start(0, { maxJoinsPerMinute: 2, maxRoomJoinsPerMinute: 2, maxSocketsPerIp: 2, trustProxy: false });
  const { code } = await hosting();
  const g1 = await joining(code, 10);
  assert.equal((await g1.next()).type, "joined");
  const g2 = await connect({ "x-forwarded-for": "1.2.3.4" });
  assert.equal((await g2.next()).reason, "busy");
  g1.socket.close();
  await g1.closed;
  const g3 = await connect({ "x-forwarded-for": "5.6.7.8" });
  g3.send({ type: "join", code, id: 11 });
  assert.equal((await g3.next()).type, "joined");
  const g4 = await connect({ "x-forwarded-for": "9.9.9.9" });
  assert.equal((await g4.next()).reason, "busy");
});
