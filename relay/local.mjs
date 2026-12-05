// Тот же релей локально, для проверки по Wi-Fi и в тестах:
//   node relay/local.mjs [порт]      (по умолчанию 8787)
// В игре адрес релея: ws://<ip компьютера>:8787
import { WebSocketServer } from "ws";
import { Room, makeCode, normCode } from "./src/room.js";

const port = Number(process.argv[2] || process.env.PORT || 8787);
const rooms = new Map();
const wss = new WebSocketServer({ port });

function wrap(ws) {
  return {
    sendText(o) { if (ws.readyState === 1) ws.send(JSON.stringify(o)); },
    sendBin(b) { if (ws.readyState === 1) ws.send(b); },
    close(code, reason) { ws.close(code, reason); },
  };
}

wss.on("connection", (ws, req) => {
  const path = new URL(req.url, "http://x").pathname;
  const sock = wrap(ws);
  let room;
  if (path === "/create") {
    let code;
    do code = makeCode(); while (rooms.has(code));
    room = new Room(code);
    rooms.set(code, room);
    room.addHost(sock);
  } else {
    const m = path.match(/^\/join\/([A-Za-z]{4})$/);
    const code = m && normCode(m[1]);
    room = (code && rooms.get(code)) || new Room(code || "????");
    room.addPeer(sock);
  }
  ws.on("message", (data, isBinary) => room.onMessage(sock, isBinary ? new Uint8Array(data) : data.toString()));
  ws.on("close", () => {
    room.onClose(sock);
    if (room.empty) rooms.delete(room.code);
  });
});

console.log(`relay on ws://0.0.0.0:${port}`);
