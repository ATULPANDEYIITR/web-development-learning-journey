/*
 * Real-Time WebSocket Event Server
 * Java 17
 *
 * Uses the built-in Java WebSocket server API through
 * the Java HTTP client API for client connectivity.
 *
 * Server implementation uses the JDK HTTP Server API
 * and a WebSocket-compatible server library.
 *
 * Dependency:
 * Maven: org.java-websocket:Java-WebSocket:1.5.7
 *
 * Compile:
 * javac -cp Java-WebSocket-1.5.7.jar RealTimeServer.java
 *
 * Run:
 * java -cp .:Java-WebSocket-1.5.7.jar RealTimeServer
 */

import org.java_websocket.WebSocket;
import org.java_websocket.handshake.ClientHandshake;
import org.java_websocket.server.WebSocketServer;

import java.net.InetSocketAddress;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.atomic.AtomicBoolean;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;

public class RealTimeServer extends WebSocketServer {

    private static final int PORT = 8768;
    private static final int MAX_CLIENTS = 500;
    private static final int MAX_MESSAGE_SIZE = 16_384;
    private static final int RATE_LIMIT = 20;
    private static final long RATE_WINDOW = 10_000;

    private final ObjectMapper mapper = new ObjectMapper();

    private final ConcurrentHashMap<WebSocket, Client> clients =
            new ConcurrentHashMap<>();

    private final AtomicBoolean shuttingDown = new AtomicBoolean(false);

    private static class Client {
        final String id;
        final List<Long> messageTimes = new ArrayList<>();

        Client(String id) {
            this.id = id;
        }

        synchronized boolean checkRate() {
            long now = System.currentTimeMillis();

            messageTimes.removeIf(
                    timestamp -> now - timestamp >= RATE_WINDOW
            );

            if (messageTimes.size() >= RATE_LIMIT) {
                return false;
            }

            messageTimes.add(now);
            return true;
        }
    }

    public RealTimeServer(InetSocketAddress address) {
        super(address);
        setConnectionLostTimeout(30);
    }

    @Override
    public void onOpen(WebSocket connection, ClientHandshake handshake) {
        if (shuttingDown.get() || clients.size() >= MAX_CLIENTS) {
            connection.close(1013, "Server capacity reached");
            return;
        }

        String id = UUID.randomUUID().toString();
        Client client = new Client(id);

        clients.put(connection, client);

        sendEvent(connection, "connected", Map.of(
                "client_id", id,
                "timestamp", System.currentTimeMillis()
        ));

        broadcast(Map.of(
                "event", "user_joined",
                "client_id", id
        ), connection);

        System.out.println("Connected: " + id);
    }

    @Override
    public void onMessage(WebSocket connection, String rawMessage) {
        Client client = clients.get(connection);

        if (client == null) return;

        if (rawMessage == null ||
                rawMessage.length() > MAX_MESSAGE_SIZE) {
            sendError(connection, "Message too large");
            connection.close(1009, "Message too large");
            return;
        }

        if (!client.checkRate()) {
            sendError(connection, "Rate limit exceeded");
            return;
        }

        JsonNode message;

        try {
            message = mapper.readTree(rawMessage);
        } catch (Exception ex) {
            sendError(connection, "Invalid JSON");
            return;
        }

        if (message == null || !message.isObject()) {
            sendError(connection, "Expected a JSON object");
            return;
        }

        JsonNode eventNode = message.get("event");

        if (eventNode == null || !eventNode.isTextual()) {
            sendError(connection, "Missing event");
            return;
        }

        String event = eventNode.asText();

        switch (event) {
            case "ping":
                sendEvent(connection, "pong", Map.of(
                        "timestamp", System.currentTimeMillis()
                ));
                break;

            case "publish":
                handlePublish(connection, client, message);
                break;

            case "subscribe":
                handleSubscribe(connection, message);
                break;

            default:
                sendError(connection, "Unsupported event");
        }
    }

    private void handlePublish(
            WebSocket connection,
            Client client,
            JsonNode message
    ) {
        JsonNode channelNode = message.get("channel");

        if (channelNode == null || !channelNode.isTextual()) {
            sendError(connection, "Invalid channel");
            return;
        }

        String channel = channelNode.asText();

        if (channel.isBlank() || channel.length() > 100) {
            sendError(connection, "Invalid channel length");
            return;
        }

        JsonNode data = message.get("data");

        ObjectNode payload = mapper.createObjectNode();

        payload.put("event", "message");
        payload.put("channel", channel);
        payload.put("sender", client.id);
        payload.put("timestamp", System.currentTimeMillis());

        if (data != null) {
            payload.set("data", data.deepCopy());
        } else {
            payload.putNull("data");
        }

        broadcastJson(payload, null);
    }

    private void handleSubscribe(
            WebSocket connection,
            JsonNode message
    ) {
        JsonNode channelNode = message.get("channel");

        if (channelNode == null || !channelNode.isTextual()) {
            sendError(connection, "Invalid channel");
            return;
        }

        String channel = channelNode.asText();

        if (channel.isBlank() || channel.length() > 100) {
            sendError(connection, "Invalid channel");
            return;
        }

        sendEvent(connection, "subscribed", Map.of(
                "channel", channel
        ));
    }

    private void sendEvent(
            WebSocket connection,
            String event,
            Map<String, Object> values
    ) {
        ObjectNode payload = mapper.createObjectNode();
        payload.put("event", event);

        values.forEach((key, value) ->
                payload.putPOJO(key, value)
        );

        sendJson(connection, payload);
    }

    private void sendError(WebSocket connection, String message) {
        sendEvent(connection, "error", Map.of(
                "message", message
        ));
    }

    private void sendJson(WebSocket connection, JsonNode payload) {
        if (connection == null || !connection.isOpen()) return;

        try {
            connection.send(mapper.writeValueAsString(payload));
        } catch (Exception ex) {
            connection.close();
        }
    }

    private void broadcast(
            Map<String, Object> payload,
            WebSocket excluded
    ) {
        ObjectNode node = mapper.valueToTree(payload);
        broadcastJson(node, excluded);
    }

    private void broadcastJson(JsonNode payload, WebSocket excluded) {
        String serialized;

        try {
            serialized = mapper.writeValueAsString(payload);
        } catch (Exception ex) {
            return;
        }

        for (WebSocket connection : clients.keySet()) {
            if (connection == excluded || !connection.isOpen()) {
                continue;
            }

            try {
                connection.send(serialized);
            } catch (Exception ex) {
                connection.close();
            }
        }
    }

    @Override
    public void onClose(
            WebSocket connection,
            int code,
            String reason,
            boolean remote
    ) {
        Client client = clients.remove(connection);

        if (client != null) {
            broadcast(Map.of(
                    "event", "user_left",
                    "client_id", client.id
            ), connection);

            System.out.println("Disconnected: " + client.id);
        }
    }

    @Override
    public void onError(WebSocket connection, Exception ex) {
        System.err.println("WebSocket error: " + ex.getMessage());
    }

    @Override
    public void onStart() {
        System.out.println(
                "WebSocket server running at ws://127.0.0.1:" + PORT
        );
    }

    public void shutdownGracefully() {
        if (!shuttingDown.compareAndSet(false, true)) return;

        for (WebSocket connection : clients.keySet()) {
            connection.close(1001, "Server shutting down");
        }

        try {
            stop(5000);
        } catch (InterruptedException ex) {
            Thread.currentThread().interrupt();
        }
    }

    public static void main(String[] args) {
        RealTimeServer server = new RealTimeServer(
                new InetSocketAddress("127.0.0.1", PORT)
        );

        Runtime.getRuntime().addShutdownHook(
                new Thread(server::shutdownGracefully)
        );

        server.start();
    }
}
