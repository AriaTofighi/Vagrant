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
  maxJoinsPerMinute: 30,
  maxRoomJoinsPerMinute: 24,
  maxMessagesPerTenSeconds: 200,
  maxHostMessagesPerTenSeconds: 800,
  // undefined trusts loopback/private reverse proxies only.
  trustProxy: undefined,
};

function isLocalProxy(address = "") {
  const ip = address.startsWith("::ffff:") ? address.slice(7) : address;
  if (ip === "127.0.0.1" || ip === "::1" || ip.startsWith("10.") || ip.startsWith("192.168.")) return true;
  if (ip.startsWith("172.")) {
    const second = Number(ip.split(".")[1]);
    if (second >= 16 && second <= 31) return true;
  }
  const lower = ip.toLowerCase();
  return lower.startsWith("fc") || lower.startsWith("fd") || lower.startsWith("fe80:");
}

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
  const closeSoon = (socket, reason) => {
    socket.close(1000, reason);
    setTimeout(() => {
      if (socket.readyState !== socket.CLOSED) socket.terminate();
    }, 2_000).unref();
  };
  const release = (socket) => {
    if (!socket.released) {
      socket.released = true;
      const left = (sockets.get(socket.ip) ?? 1) - 1;
      if (left > 0) sockets.set(socket.ip, left);
      else sockets.delete(socket.ip);
    }
    leave(socket);
  };
  const fail = (socket, reason) => {
    send(socket, { type: "error", reason });
    release(socket);
    closeSoon(socket, reason);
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
    room.timer = setTimeout(() => {
      release(socket);
      closeSoon(socket, "expired");
    }, config.roomMs);
    room.timer.unref?.();
    rooms.set(code, room);
    socket.room = room;
    socket.role = "host";
    clearTimeout(socket.deadline);
    send(socket, { type: "code", code });
  };

  const join = (socket, message) => {
    if (tooMany("miss", socket.ip, config.maxMissesPerMinute) || tooMany("join", socket.ip, config.maxJoinsPerMinute)) {
      return fail(socket, "busy");
    }
    const { id } = message;
    if (!Number.isInteger(id) || id < 2 || id > 0x7fffffff) return fail(socket, "bad");
    const room = typeof message.code === "string" ? rooms.get(message.code) : undefined;
    if (!room) {
      count("miss", socket.ip);
      return fail(socket, "unknown");
    }
    if (room.locked) return fail(socket, "started");
    if (tooMany("room", room.code, config.maxRoomJoinsPerMinute)) return fail(socket, "busy");
    if (room.guests.size >= config.maxGuests) return fail(socket, "full");
    if (room.guests.has(id)) return fail(socket, "bad");
    count("join", socket.ip);
    count("room", room.code);
    socket.room = room;
    socket.role = "guest";
    socket.guestId = id;
    room.guests.set(id, socket);
    clearTimeout(socket.deadline);
    // Long enough to connect. After that a guest has no reason to stay.
    socket.deadline = setTimeout(() => {
      release(socket);
      closeSoon(socket, "done");
    }, config.guestMs);
    socket.deadline.unref?.();
    send(socket, { type: "joined", ice: iceServers() });
    send(room.host, { type: "guest", id, ice: iceServers() });
  };

  // Only the fields the game uses, and only between a host and their guest.
  const relay = (socket, message) => {
    const { room } = socket;
    const { type, sdp, mid, index } = message;
    if ((socket.role === "host" && type === "answer") || (socket.role === "guest" && type === "offer")) {
      return fail(socket, "bad");
    }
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
    let message;
    try {
      message = binary ? null : JSON.parse(data.toString());
    } catch {
      message = null;
    }
    if (typeof message !== "object" || message === null) {
      if (++socket.messages > config.maxMessagesPerTenSeconds) return fail(socket, "busy");
      return fail(socket, "bad");
    }
    const isHostRelay = socket.role === "host" && RELAYED.has(message.type);
    if (isHostRelay) {
      if (++socket.relayMessages > config.maxHostMessagesPerTenSeconds) return fail(socket, "busy");
    } else if (++socket.messages > config.maxMessagesPerTenSeconds) {
      return fail(socket, "busy");
    }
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
    if (socket.left) return;
    socket.left = true;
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
    // Only honor X-Forwarded-For from a trusted reverse proxy.
    const remote = request.socket.remoteAddress || "";
    const trust = config.trustProxy ?? isLocalProxy(remote);
    const forwarded = trust ? request.headers["x-forwarded-for"]?.split(",").at(-1).trim() : "";
    socket.ip = forwarded || remote;
    socket.messages = 0;
    socket.relayMessages = 0;
    socket.alive = true;
    socket.left = false;
    socket.released = false;
    socket.on("error", () => {});
    const open = (sockets.get(socket.ip) ?? 0) + 1;
    sockets.set(socket.ip, open);
    socket.on("close", () => release(socket));
    if (open > config.maxSocketsPerIp) return fail(socket, "busy");
    socket.deadline = setTimeout(() => {
      release(socket);
      closeSoon(socket, "silent");
    }, config.helloMs);
    socket.deadline.unref?.();
    socket.on("pong", () => (socket.alive = true));
    socket.on("message", (data, binary) => {
      if (socket.readyState === socket.OPEN && !socket.left) receive(socket, data, binary);
    });
  });

  const timers = [
    setInterval(() => counts.clear(), 60_000),
    setInterval(() => {
      for (const socket of wss.clients) {
        socket.messages = 0;
        socket.relayMessages = 0;
      }
    }, 10_000),
    setInterval(() => {
      for (const socket of wss.clients) {
        if (!socket.alive) {
          release(socket);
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
            for (const room of rooms.values()) clearTimeout(room.timer);
            wss.clients.forEach((socket) => {
              release(socket);
              socket.terminate();
            });
            wss.close();
            http.close(done);
          }),
      });
    });
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { PORT = "8080", STUN_URL = "", TURN_URL = "", TURN_SECRET = "", TRUST_PROXY = "" } = process.env;
  const trustProxy = TRUST_PROXY === "true" ? true : TRUST_PROXY === "false" ? false : undefined;
  const server = await start(Number(PORT), { stunUrl: STUN_URL, turnUrl: TURN_URL, turnSecret: TURN_SECRET, trustProxy });
  console.log(`Listening on ${server.port}. Relay ${TURN_URL && TURN_SECRET ? "on" : "off"}.`);
  for (const signal of ["SIGINT", "SIGTERM"]) {
    process.on(signal, () => server.stop().then(() => process.exit(0)));
  }
}
