// Релей на Cloudflare Workers: одна комната = один Durable Object.
//   wss://<релей>/create       — создать комнату (становишься хостом)
//   wss://<релей>/join/KMRX    — войти в комнату по коду
//   https://<релей>/health     — проверка, что релей жив
import { Room, makeCode, normCode } from "./room.js";

export default {
  async fetch(req, env) {
    const url = new URL(req.url);
    if (url.pathname === "/health") return new Response("ok");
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
