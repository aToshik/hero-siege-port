// Релей на Cloudflare Workers: одна комната = один Durable Object.
//   wss://<релей>/create       — создать комнату (становишься хостом)
//   wss://<релей>/join/KMRX    — войти в комнату по коду
//   https://<релей>/health     — проверка, что релей жив
import { Room, makeCode, normCode } from "./room.js";

// Статистика забегов: POST /stat (JSON-событие, без личных данных) копится в StatsDO.
// Выгрузка одним файлом: GET /stats  (JSONL, по строке на забег). Если задан секрет
// STATS_KEY (wrangler secret put STATS_KEY), нужен ?key=...
const CORS = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Methods": "POST, GET", "Access-Control-Allow-Headers": "*" };
async function stat(req, env) {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
  const stub = env.STATS.get(env.STATS.idFromName("all"));
  if (req.method === "POST") {
    const body = (await req.text()).slice(0, 6000);
    return stub.fetch("https://stats/add", { method: "POST", body });
  }
  const key = new URL(req.url).searchParams.get("key");
  if (env.STATS_KEY && key !== env.STATS_KEY) return new Response("forbidden", { status: 403 });
  return stub.fetch("https://stats/all");
}

export class StatsDO {
  constructor(state) {
    this.sql = state.storage.sql;
    this.sql.exec("CREATE TABLE IF NOT EXISTS runs (id INTEGER PRIMARY KEY AUTOINCREMENT, ts INTEGER, data TEXT)");
  }
  async fetch(req) {
    const path = new URL(req.url).pathname;
    if (path === "/add") {
      let o;
      try { o = JSON.parse(await req.text()); } catch (_) { return new Response("bad", { status: 400, headers: CORS }); }
      if (typeof o !== "object" || !o) return new Response("bad", { status: 400, headers: CORS });
      this.sql.exec("DELETE FROM runs WHERE ts < ?", Date.now() - 90 * 86400000);   // храним 90 дней
      this.sql.exec("INSERT INTO runs (ts, data) VALUES (?, ?)", Date.now(), JSON.stringify({ ts: new Date().toISOString(), ...o }));
      return new Response("ok", { headers: CORS });
    }
    const rows = [...this.sql.exec("SELECT data FROM runs ORDER BY id")].map((r) => r.data);
    return new Response(rows.join("\n") + (rows.length ? "\n" : ""), { headers: { ...CORS, "Content-Type": "application/x-ndjson; charset=utf-8" } });
  }
}

export default {
  async fetch(req, env) {
    const url = new URL(req.url);
    if (url.pathname === "/health") return new Response("ok");
    if (url.pathname === "/stat" || url.pathname === "/stats") return stat(req, env);
    if (req.headers.get("Upgrade") !== "websocket") {
      return new Response("Последний Маяк: релей комнат. Нужен WebSocket.", { status: 426 });
    }
    if (url.pathname === "/create") {
      // код случайный; если комната с таким кодом занята, пробуем другой
      for (let i = 0; i < 6; i++) {
        const code = makeCode();
        const stub = env.ROOMS.get(env.ROOMS.idFromName(code));
        const res = await stub.fetch(`https://room/host?code=${code}`, req);
        if (res.status !== 409) return res;
      }
      return new Response("busy", { status: 503 });
    }
    const m = url.pathname.match(/^\/join\/([A-Za-z]{4})$/);
    if (m) {
      const code = normCode(m[1]);
      const stub = env.ROOMS.get(env.ROOMS.idFromName(code));
      return stub.fetch(`https://room/peer?code=${code}`, req);
    }
    return new Response("not found", { status: 404 });
  },
};

function wrap(ws) {
  return {
    ws,
    sendText(o) {
      try { ws.send(JSON.stringify(o)); } catch (_) {}
    },
    sendBin(b) {
      try { ws.send(b); } catch (_) {}
    },
    close(code, reason) {
      try { ws.close(code, reason); } catch (_) {}
    },
  };
}

export class RoomDO {
  constructor(state, env) {
    this.state = state;
    this.room = null;
  }

  async fetch(req) {
    const url = new URL(req.url);
    const code = url.searchParams.get("code");
    if (!this.room) this.room = new Room(code);
    const isHost = url.pathname === "/host";
    if (isHost && this.room.host) return new Response("taken", { status: 409 });

    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);
    server.accept();
    const sock = wrap(server);
    const room = this.room;
    // порядок пакетов важен, а Blob читается асинхронно — ставим в цепочку
    let chain = Promise.resolve();
    server.addEventListener("message", (e) => {
      const d = e.data;
      chain = chain.then(async () => {
        if (typeof d === "string") return room.onMessage(sock, d);
        const buf = d instanceof ArrayBuffer ? d : await d.arrayBuffer();
        room.onMessage(sock, new Uint8Array(buf));
      });
    });
    const gone = () => room.onClose(sock);
    server.addEventListener("close", gone);
    server.addEventListener("error", gone);
    if (isHost) room.addHost(sock);
    else room.addPeer(sock);
    return new Response(null, { status: 101, webSocket: client });
  }
}
