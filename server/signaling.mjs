// Introduces co-op players to each other. A host gets a join code, a guest
// sends it, and this passes their WebRTC offers and addresses across. The game
// itself never goes through here.
import { createHmac, randomBytes, randomInt } from "node:crypto";
import { createServer } from "node:http";
import { pathToFileURL } from "node:url";
import { WebSocketServer } from "ws";

// Raise this with PROTOCOL in godot/network/webrtc_transport.gd.
export const PROTOCOL = 1;
// No vowels, so no words. No 0, 1, I, L or O, so nothing to misread.
export const ALPHABET = "BCDFGHJKMNPQRSTVWXZ23456789";
export const CODE_LENGTH = 6;
const RELAYED = new Set(["offer", "answer", "ice"]);
const REFUSALS = new Set(["full"]);

const DEFAULTS = {
  stunUrl: "",
  turnUrl: "",
  turnSecret: "",
  turnSeconds: 4 * 3600,
  helloMs: 10_000,
  guestMs: 60_000,
  roomMs: 12 * 3600_000,
  pingMs: 25_000,
  maxRooms: 500,
  maxGuests: 8,
  maxSocketsPerIp: 20,
  // Failed joins, so nobody can guess their way into a session.
  maxMissesPerMinute: 15,
  maxHostsPerMinute: 20,
  maxMessagesPerTenSeconds: 200,
};

/** Relay credentials that coturn accepts until they expire (use-auth-secret). */
export function relayCredentials(secret, seconds, now = Date.now()) {
  const username = `${Math.floor(now / 1000) + seconds}:${randomBytes(6).toString("hex")}`;
  return { username, credential: createHmac("sha1", secret).update(username).digest("base64") };
}

export function start(port, options = {}) {
  const config = { ...DEFAULTS, ...options };
  const rooms = new Map();
  const sockets = new Map();
  const counts = new Map();

  const http = createServer((request, response) => {
    const ok = request.url === "/health";
    response.writeHead(ok ? 200 : 404, { "content-type": "text/plain" });
    response.end(ok ? "ok" : "not found");
  });
  const wss = new WebSocketServer({ server: http, maxPayload: 16 * 1024, perMessageDeflate: false });

  const send = (socket, message) => {
    if (socket.readyState === socket.OPEN) socket.send(JSON.stringify(message));
  };
  const fail = (socket, reason) => {
    send(socket, { type: "error", reason });
    socket.close(1000, reason);
  };
  const tooMany = (kind, ip, limit) => (counts.get(`${kind} ${ip}`) ?? 0) >= limit;
  const count = (kind, ip) => counts.set(`${kind} ${ip}`, (counts.get(`${kind} ${ip}`) ?? 0) + 1);

  // Fresh for each introduction. The secret never leaves the server.
  const iceServers = () => {
    const list = [];
    if (config.stunUrl) list.push({ urls: [config.stunUrl] });
    if (config.turnUrl && config.turnSecret) {
      list.push({ urls: [config.turnUrl], ...relayCredentials(config.turnSecret, config.turnSeconds) });
    }
    return list;
  };

  const newCode = () => {
    for (;;) {
      let code = "";
      for (let i = 0; i < CODE_LENGTH; i++) code += ALPHABET[randomInt(ALPHABET.length)];
      if (!rooms.has(code)) return code;
    }
  };

  const host = (socket) => {
    if (tooMany("host", socket.ip, config.maxHostsPerMinute) || rooms.size >= config.maxRooms) {
      return fail(socket, "busy");
    }
    count("host", socket.ip);
    const code = newCode();
    const room = { code, host: socket, guests: new Map(), locked: false };
    room.timer = setTimeout(() => socket.close(1000, "expired"), config.roomMs);
    rooms.set(code, room);
    socket.room = room;
    socket.role = "host";
    clearTimeout(socket.deadline);
    send(socket, { type: "code", code });
  };

  const join = (socket, message) => {
    if (tooMany("miss", socket.ip, config.maxMissesPerMinute)) return fail(socket, "busy");
    const { id } = message;
    if (!Number.isInteger(id) || id < 2 || id > 0x7fffffff) return fail(socket, "bad");
    const room = typeof message.code === "string" ? rooms.get(message.code) : undefined;
    if (!room) {
      count("miss", socket.ip);
      return fail(socket, "unknown");
    }
    if (room.locked) return fail(socket, "started");
    if (room.guests.size >= config.maxGuests) return fail(socket, "full");
    if (room.guests.has(id)) return fail(socket, "bad");
    socket.room = room;
    socket.role = "guest";
    socket.guestId = id;
    room.guests.set(id, socket);
    clearTimeout(socket.deadline);
    // Long enough to connect. After that a guest has no reason to stay.
    socket.deadline = setTimeout(() => socket.close(1000, "done"), config.guestMs);
    send(socket, { type: "joined", ice: iceServers() });
    send(room.host, { type: "guest", id, ice: iceServers() });
  };

  // Only the fields the game uses, and only between a host and their guest.
  const relay = (socket, message) => {
    const { room } = socket;
    const { type, sdp, mid, index } = message;
    if (typeof sdp !== "string") return fail(socket, "bad");
    const id = socket.role === "host" ? message.id : socket.guestId;
    const target = socket.role === "host" ? room.guests.get(id) : room.host;
    if (!target) return;
    const out = { type, id, sdp };
    if (type === "ice") {
      if (typeof mid !== "string" || !Number.isInteger(index)) return fail(socket, "bad");
      out.mid = mid;
      out.index = index;
    }
    send(target, out);
  };

  const receive = (socket, data, binary) => {
    if (++socket.messages > config.maxMessagesPerTenSeconds) return fail(socket, "busy");
    let message;
    try {
      message = binary ? null : JSON.parse(data.toString());
    } catch {
      message = null;
    }
    if (typeof message !== "object" || message === null) return fail(socket, "bad");
    if (!socket.role) {
      if (message.protocol !== PROTOCOL) return fail(socket, "version");
      if (message.type === "host") return host(socket);
      if (message.type === "join") return join(socket, message);
      return fail(socket, "bad");
    }
    if (RELAYED.has(message.type)) return relay(socket, message);
    if (socket.role !== "host") return fail(socket, "bad");
    if (message.type === "lock") {
      socket.room.locked = true;
    } else if (message.type === "refuse" && REFUSALS.has(message.reason)) {
      const guest = socket.room.guests.get(message.id);
      if (guest) fail(guest, message.reason);
    } else {
      fail(socket, "bad");
    }
  };

  const leave = (socket) => {
    clearTimeout(socket.deadline);
    const { room } = socket;
    if (!room) return;
    if (socket.role === "guest") {
      room.guests.delete(socket.guestId);
      send(room.host, { type: "left", id: socket.guestId });
      return;
    }
    clearTimeout(room.timer);
    rooms.delete(room.code);
    for (const guest of room.guests.values()) fail(guest, "gone");
  };

  wss.on("connection", (socket, request) => {
    // The proxy in front adds the real address last.
    const forwarded = request.headers["x-forwarded-for"]?.split(",").at(-1).trim();
    socket.ip = forwarded || request.socket.remoteAddress;
    socket.messages = 0;
    socket.alive = true;
    socket.on("error", () => {});
    const open = (sockets.get(socket.ip) ?? 0) + 1;
    sockets.set(socket.ip, open);
    socket.on("close", () => {
      const left = sockets.get(socket.ip) - 1;
      if (left > 0) sockets.set(socket.ip, left);
      else sockets.delete(socket.ip);
      leave(socket);
    });
    if (open > config.maxSocketsPerIp) return fail(socket, "busy");
    socket.deadline = setTimeout(() => socket.close(1000, "silent"), config.helloMs);
    socket.on("pong", () => (socket.alive = true));
    socket.on("message", (data, binary) => {
      if (socket.readyState === socket.OPEN) receive(socket, data, binary);
    });
  });

  const timers = [
    setInterval(() => counts.clear(), 60_000),
    setInterval(() => wss.clients.forEach((socket) => (socket.messages = 0)), 10_000),
    setInterval(() => {
      for (const socket of wss.clients) {
        if (!socket.alive) {
          socket.terminate();
          continue;
        }
        socket.alive = false;
        socket.ping();
      }
    }, config.pingMs),
  ];

  return new Promise((resolve, reject) => {
    http.once("error", reject);
    http.listen(port, () => {
      resolve({
        port: http.address().port,
        rooms,
        stop: () =>
          new Promise((done) => {
            timers.forEach(clearInterval);
            wss.clients.forEach((socket) => socket.terminate());
            wss.close();
            http.close(done);
          }),
      });
    });
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { PORT = "8080", STUN_URL = "", TURN_URL = "", TURN_SECRET = "" } = process.env;
  const server = await start(Number(PORT), { stunUrl: STUN_URL, turnUrl: TURN_URL, turnSecret: TURN_SECRET });
  console.log(`Listening on ${server.port}. Relay ${TURN_URL && TURN_SECRET ? "on" : "off"}.`);
  for (const signal of ["SIGINT", "SIGTERM"]) {
    process.on(signal, () => server.stop().then(() => process.exit(0)));
  }
}
