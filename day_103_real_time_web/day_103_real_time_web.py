#!/usr/bin/env python3
"""
Real-Time WebSocket Server
Demonstrates persistent connections, event broadcasting, heartbeat monitoring,
client management, message validation, and graceful shutdown.

Python 3.10+
Install: pip install websockets
Run: python realtime_server.py
"""

import asyncio
import json
import logging
import signal
import time
import uuid
from dataclasses import dataclass, field
from typing import Any

import websockets
from websockets.exceptions import ConnectionClosed

HOST = "127.0.0.1"
PORT = 8765
MAX_MESSAGE_SIZE = 16_384
MAX_CLIENTS = 500
HEARTBEAT_INTERVAL = 30
MESSAGE_RATE_LIMIT = 20
RATE_WINDOW = 10

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s"
)
logger = logging.getLogger("realtime-web")


@dataclass
class Client:
    client_id: str
    websocket: Any
    connected_at: float = field(default_factory=time.time)
    message_times: list[float] = field(default_factory=list)


class RealtimeServer:
    def __init__(self):
        self.clients: dict[str, Client] = {}
        self.lock = asyncio.Lock()
        self.server = None
        self.running = True

    async def register(self, websocket):
        async with self.lock:
            if len(self.clients) >= MAX_CLIENTS:
                await websocket.close(1013, "Server capacity reached")
                return None

            client_id = str(uuid.uuid4())
            client = Client(client_id, websocket)
            self.clients[client_id] = client

        logger.info("Client connected: %s", client_id)

        await self.send(client, {
            "event": "connected",
            "client_id": client_id,
            "timestamp": time.time()
        })

        await self.broadcast({
            "event": "user_joined",
            "client_id": client_id
        }, exclude=client_id)

        return client

    async def unregister(self, client):
        if client is None:
            return

        async with self.lock:
            removed = self.clients.pop(client.client_id, None)

        if removed:
            logger.info("Client disconnected: %s", client.client_id)
            await self.broadcast({
                "event": "user_left",
                "client_id": client.client_id
            })

    async def send(self, client, payload):
        try:
            await client.websocket.send(json.dumps(payload))
            return True
        except (ConnectionClosed, OSError):
            return False

    async def broadcast(self, payload, exclude=None):
        async with self.lock:
            recipients = [
                client for client_id, client in self.clients.items()
                if client_id != exclude
            ]

        if recipients:
            results = await asyncio.gather(
                *(self.send(client, payload) for client in recipients),
                return_exceptions=True
            )

            disconnected = [
                client for client, result in zip(recipients, results)
                if result is False or isinstance(result, Exception)
            ]

            for client in disconnected:
                await self.unregister(client)

    def validate_rate(self, client):
        now = time.monotonic()

        client.message_times = [
            timestamp for timestamp in client.message_times
            if now - timestamp < RATE_WINDOW
        ]

        if len(client.message_times) >= MESSAGE_RATE_LIMIT:
            return False

        client.message_times.append(now)
        return True

    async def handle_message(self, client, raw_message):
        if not self.validate_rate(client):
            await self.send(client, {
                "event": "error",
                "message": "Message rate limit exceeded"
            })
            return

        try:
            message = json.loads(raw_message)
        except (json.JSONDecodeError, TypeError):
            await self.send(client, {
                "event": "error",
                "message": "Invalid JSON"
            })
            return

        if not isinstance(message, dict):
            await self.send(client, {
                "event": "error",
                "message": "Message must be a JSON object"
            })
            return

        event = message.get("event")

        if not isinstance(event, str):
            await self.send(client, {
                "event": "error",
                "message": "Event must be a string"
            })
            return

        if event == "ping":
            await self.send(client, {
                "event": "pong",
                "timestamp": time.time()
            })

        elif event == "publish":
            channel = message.get("channel")
            data = message.get("data")

            if not isinstance(channel, str) or not 1 <= len(channel) <= 100:
                await self.send(client, {
                    "event": "error",
                    "message": "Invalid channel"
                })
                return

            if not isinstance(data, (dict, list, str, int, float, bool, type(None))):
                await self.send(client, {
                    "event": "error",
                    "message": "Invalid event data"
                })
                return

            await self.broadcast({
                "event": "message",
                "channel": channel,
                "data": data,
                "sender": client.client_id,
                "timestamp": time.time()
            })

        elif event == "subscribe":
            channel = message.get("channel")

            if not isinstance(channel, str) or not 1 <= len(channel) <= 100:
                await self.send(client, {
                    "event": "error",
                    "message": "Invalid channel"
                })
                return

            await self.send(client, {
                "event": "subscribed",
                "channel": channel
            })

        else:
            await self.send(client, {
                "event": "error",
                "message": "Unsupported event"
            })

    async def handler(self, websocket):
        client = await self.register(websocket)

        if client is None:
            return

        try:
            async for raw_message in websocket:
                await self.handle_message(client, raw_message)
        except ConnectionClosed:
            pass
        finally:
            await self.unregister(client)

    async def start(self):
        self.server = await websockets.serve(
            self.handler,
            HOST,
            PORT,
            max_size=MAX_MESSAGE_SIZE,
            ping_interval=HEARTBEAT_INTERVAL,
            ping_timeout=HEARTBEAT_INTERVAL,
            close_timeout=5
        )

        logger.info("WebSocket server running at ws://%s:%d", HOST, PORT)

        await self.server.wait_closed()

    async def shutdown(self):
        self.running = False

        if self.server:
            self.server.close()

        async with self.lock:
            clients = list(self.clients.values())

        await asyncio.gather(
            *(client.websocket.close(1001, "Server shutting down")
              for client in clients),
            return_exceptions=True
        )


async def main():
    server = RealtimeServer()
    loop = asyncio.get_running_loop()

    for sig in (signal.SIGINT, signal.SIGTERM):
        try:
            loop.add_signal_handler(
                sig,
                lambda: asyncio.create_task(server.shutdown())
            )
        except NotImplementedError:
            pass

    try:
        await server.start()
    finally:
        await server.shutdown()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
