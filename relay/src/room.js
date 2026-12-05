// Комната релея: один хост и до MAX_PEERS гостей.
// Релей ничего не знает об игре, он только пересылает двоичные пакеты.
//
// Протокол
//   Текст (JSON) шлёт только релей:
//     {"t":"room","code":"KMRX","id":0}   хосту после создания комнаты
//     {"t":"joined","code":"KMRX","id":N} гостю после входа
//     {"t":"peer_join","id":N}            хосту: пришёл гость N
//     {"t":"peer_leave","id":N}           хосту: гость N ушёл
//     {"t":"error","reason":"..."}        перед закрытием: no_room, full, taken
//   Двоичные кадры:
//     гость → хост:  [данные]            хост получает [id гостя][данные]
//     хост → гости:  [кому][данные]      кому = 0 — всем гостям, иначе id гостя

export const MAX_PEERS = 7; // 3 игрока + запас на переподключения

export class Room {
  constructor(code) {
    this.code = code;
    this.host = null;
    this.peers = new Map(); // id -> sock
    this.nextId = 1;
  }

  get empty() {
    return !this.host && this.peers.size === 0;
  }

  addHost(sock) {
    if (this.host) {
      sock.sendText({ t: "error", reason: "taken" });
      sock.close(4001, "taken");
      return false;
    }
    this.host = sock;
    sock.role = "host";
    sock.sendText({ t: "room", code: this.code, id: 0 });
    return true;
  }

  addPeer(sock) {
    if (!this.host) {
      sock.sendText({ t: "error", reason: "no_room" });
      sock.close(4004, "no_room");
      return false;
    }
    if (this.peers.size >= MAX_PEERS) {
      sock.sendText({ t: "error", reason: "full" });
      sock.close(4003, "full");
      return false;
    }
    let id = this.nextId;
    while (this.peers.has(id)) id = (id % 250) + 1;
    this.nextId = (id % 250) + 1;
    sock.role = "peer";
    sock.peerId = id;
    this.peers.set(id, sock);
    sock.sendText({ t: "joined", code: this.code, id });
    this.host.sendText({ t: "peer_join", id });
    return true;
  }

  onMessage(sock, data) {
    if (typeof data === "string") return; // текст от игроков не нужен
    const buf = data instanceof Uint8Array ? data : new Uint8Array(data);
    if (sock.role === "host") {
      if (buf.length < 1) return;
      const to = buf[0];
      const payload = buf.subarray(1);
      if (to === 0) {
        for (const p of this.peers.values()) p.sendBin(payload);
      } else {
        const p = this.peers.get(to);
        if (p) p.sendBin(payload);
      }
    } else if (sock.role === "peer" && this.host) {
      const out = new Uint8Array(buf.length + 1);
      out[0] = sock.peerId;
      out.set(buf, 1);
      this.host.sendBin(out);
    }
  }

  onClose(sock) {
    if (sock.role === "host" && this.host === sock) {
      this.host = null;
      for (const p of this.peers.values()) {
        p.sendText({ t: "error", reason: "host_left" });
        p.close(4000, "host_left");
      }
      this.peers.clear();
    } else if (sock.role === "peer" && this.peers.get(sock.peerId) === sock) {
      this.peers.delete(sock.peerId);
      if (this.host) this.host.sendText({ t: "peer_leave", id: sock.peerId });
    }
    sock.role = "closed";
  }
}

// Код комнаты: 4 буквы без похожих (нет I, O, 0, 1).
const ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ";
export function makeCode() {
  let s = "";
  const r = new Uint8Array(4);
  crypto.getRandomValues(r);
  for (const b of r) s += ALPHABET[b % ALPHABET.length];
  return s;
}

export function normCode(s) {
  s = (s || "").toUpperCase().replace(/[^A-Z]/g, "");
  return s.length === 4 ? s : null;
}
