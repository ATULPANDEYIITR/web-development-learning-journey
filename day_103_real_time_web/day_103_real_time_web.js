/**
 * Real-Time WebSocket Server
 * Node.js 20+
 *
 * Install: npm install ws
 * Run: node realtime-server.js
 */

"use strict";

const http = require("node:http");
const crypto = require("node:crypto");
const WebSocket = require("ws");

const HOST = "127.0.0.1";
const PORT = 8766;
const MAX_CLIENTS = 500;
const MAX_MESSAGE_SIZE = 16 * 1024;
const RATE_LIMIT = 20;
const RATE_WINDOW = 10_000;
const HEARTBEAT_INTERVAL = 30_000;

const clients = new Map();
let shuttingDown = false;

const server = http.createServer((req, res) => {
    if (req.url === "/health" && req.method === "GET") {
        res.writeHead(200, { "Content-Type": "application/json" });
        res.end(JSON.stringify({
            status: "healthy",
            connections: clients.size
        }));
        return;
    }

    res.writeHead(404);
    res.end("Not Found");
});

const wss = new WebSocket.Server({
    server,
    maxPayload: MAX_MESSAGE_SIZE,
    perMessageDeflate: false
});

function send(client, payload) {
    if (client.readyState !== WebSocket.OPEN) {
        return false;
    }

    try {
        client.send(JSON.stringify(payload));
        return true;
    } catch {
        return false;
    }
}

function broadcast(payload, excludeId = null) {
    const serialized = JSON.stringify(payload);

    for (const [id, client] of clients) {
        if (id === excludeId) continue;

        if (client.readyState === WebSocket.OPEN) {
            client.send(serialized, error => {
                if (error) client.terminate();
            });
        }
    }
}

function register(ws) {
    if (shuttingDown || clients.size >= MAX_CLIENTS) {
        ws.close(1013, "Server capacity reached");
        return null;
    }

    const id = crypto.randomUUID();

    const client = {
        id,
        socket: ws,
        messageTimes: [],
        connectedAt: Date.now(),
        alive: true
    };

    clients.set(id, ws);

    ws.client = client;

    send(ws, {
        event: "connected",
        client_id: id,
        timestamp: Date.now()
    });

    broadcast({
        event: "user_joined",
        client_id: id
    }, id);

    return client;
}

function unregister(ws) {
    const client = ws.client;

    if (!client || !clients.has(client.id)) return;

    clients.delete(client.id);

    broadcast({
        event: "user_left",
        client_id: client.id
    });

    console.log("Disconnected:", client.id);
}

function validateRate(client) {
    const now = Date.now();

    client.messageTimes = client.messageTimes.filter(
        timestamp => now - timestamp < RATE_WINDOW
    );

    if (client.messageTimes.length >= RATE_LIMIT) {
        return false;
    }

    client.messageTimes.push(now);
    return true;
}

function processMessage(ws, rawData, isBinary) {
    if (isBinary) {
        send(ws, {
            event: "error",
            message: "Binary messages are not supported"
        });
        return;
    }

    const client = ws.client;

    if (!client || !validateRate(client)) {
        send(ws, {
            event: "error",
            message: "Message rate limit exceeded"
        });
        return;
    }

    let message;

    try {
        message = JSON.parse(rawData.toString("utf8"));
    } catch {
        send(ws, {
            event: "error",
            message: "Invalid JSON"
        });
        return;
    }

    if (
        message === null ||
        typeof message !== "object" ||
        Array.isArray(message)
    ) {
        send(ws, {
            event: "error",
            message: "Expected a JSON object"
        });
        return;
    }

    switch (message.event) {
        case "ping":
            send(ws, {
                event: "pong",
                timestamp: Date.now()
            });
            break;

        case "publish": {
            const { channel, data } = message;

            if (
                typeof channel !== "string" ||
                channel.length < 1 ||
                channel.length > 100
            ) {
                send(ws, {
                    event: "error",
                    message: "Invalid channel"
                });
                return;
            }

            broadcast({
                event: "message",
                channel,
                data,
                sender: client.id,
                timestamp: Date.now()
            });
            break;
        }

        case "subscribe": {
            if (
                typeof message.channel !== "string" ||
                message.channel.length < 1 ||
                message.channel.length > 100
            ) {
                send(ws, {
                    event: "error",
                    message: "Invalid channel"
                });
                return;
            }

            send(ws, {
                event: "subscribed",
                channel: message.channel
            });
            break;
        }

        default:
            send(ws, {
                event: "error",
                message: "Unsupported event"
            });
    }
}

wss.on("connection", ws => {
    const client = register(ws);

    if (!client) return;

    console.log("Connected:", client.id);

    ws.on("message", (data, isBinary) => {
        processMessage(ws, data, isBinary);
    });

    ws.on("pong", () => {
        client.alive = true;
    });

    ws.on("close", () => unregister(ws));

    ws.on("error", error => {
        console.error("WebSocket error:", error.message);
    });
});

const heartbeat = setInterval(() => {
    for (const ws of wss.clients) {
        if (ws.readyState !== WebSocket.OPEN) continue;

        if (!ws.client.alive) {
            ws.terminate();
            continue;
        }

        ws.client.alive = false;
        ws.ping();
    }
}, HEARTBEAT_INTERVAL);

heartbeat.unref();

server.listen(PORT, HOST, () => {
    console.log(`WebSocket server running at ws://${HOST}:${PORT}`);
});

function shutdown() {
    if (shuttingDown) return;

    shuttingDown = true;
    clearInterval(heartbeat);

    for (const ws of wss.clients) {
        ws.close(1001, "Server shutting down");
    }

    wss.close(() => {
        server.close(() => process.exit(0));
    });

    setTimeout(() => process.exit(1), 5000).unref();
}

process.on("SIGINT", shutdown);
process.on("SIGTERM", shutdown);
