# Real-Time Web Architecture: WebSockets, Persistent Connections and Events

## 1. Project Overview

This project demonstrates a real-time web communication architecture using WebSockets and event-driven messaging.

Traditional HTTP communication follows a request-response model. A client sends a request, and the server returns a response.

WebSockets establish a persistent, bidirectional communication channel between a client and server. Both sides can exchange messages without repeatedly establishing new HTTP connections.

The project implements the fundamental components of a real-time communication system:

- Persistent WebSocket connections.
- Client connection management.
- Event publishing.
- Event broadcasting.
- Channel subscription requests.
- Heartbeat monitoring.
- Message validation.
- Rate limiting.
- Connection cleanup.
- Event persistence using PostgreSQL.
- Delivery tracking.
- Graceful server shutdown.

## 2. Implementations

The project contains six independent deliverables.

| File | Technology | Purpose |
|---|---|---|
| realtime_server.py | Python 3 | Asynchronous WebSocket server |
| realtime-server.js | JavaScript | Event-driven Node.js server |
| realtime_server.cpp | C++17 | Asynchronous Boost.Beast server |
| RealTimeServer.java | Java 17 | Concurrent WebSocket server |
| realtime.sql | PostgreSQL | Persistent event and connection management |
| README.md | Markdown | Documentation |

Each server implements the same core communication protocol.

The implementations are independent. They are not intended to run simultaneously on the same port.

## 3. Understanding WebSockets

### 3.1 HTTP versus WebSockets

| Feature | HTTP | WebSockets |
|---|---|---|
| Communication | Request-response | Bidirectional |
| Connection | Usually request-based | Persistent |
| Server-initiated messages | Requires another mechanism | Supported |
| Protocol | HTTP | WebSocket |
| Typical use | REST APIs | Real-time communication |
| Overhead | Repeated request headers | Lower message overhead after upgrade |

WebSockets begin with an HTTP handshake and upgrade the connection to the WebSocket protocol.

After the handshake, the client and server exchange WebSocket frames over the established connection.

### 3.2 Persistent Connections

A persistent connection remains open until one side closes it or the connection fails.

Advantages:

1. Reduced repeated connection establishment.
2. Lower communication latency.
3. Server-initiated event delivery.
4. Efficient interactive applications.
5. Continuous communication between clients and servers.

Persistent connections require connection monitoring and resource management.

### 3.3 Event-Driven Architecture

An event represents something that happens in an application.

Examples:

- User connected.
- User disconnected.
- New notification created.
- Chat message received.
- Order status changed.
- System alert generated.

Applications publish events, and interested clients receive them.

The project uses JSON messages with an `event` field to identify the operation.

## 4. Communication Protocol

All implementations use JSON messages.

### 4.1 Connection Event

The server sends this event after a successful connection:

    {
      "event": "connected",
      "client_id": "generated-client-id",
      "timestamp": 1730000000
    }

The client receives a unique connection identifier.

### 4.2 Ping Event

Client request:

    {
      "event": "ping"
    }

Server response:

    {
      "event": "pong",
      "timestamp": 1730000000
    }

WebSocket protocol-level ping and pong frames are separate from these application-level JSON messages.

### 4.3 Publish Event

Client request:

    {
      "event": "publish",
      "channel": "notifications",
      "data": {
        "message": "New notification"
      }
    }

Server broadcast:

    {
      "event": "message",
      "channel": "notifications",
      "data": {
        "message": "New notification"
      },
      "sender": "client-id",
      "timestamp": 1730000000
    }

The example servers broadcast published messages to all connected clients.

The PostgreSQL implementation provides the persistent channel and subscription model required for channel-specific routing.

### 4.4 Subscribe Event

Client request:

    {
      "event": "subscribe",
      "channel": "notifications"
    }

Server response:

    {
      "event": "subscribed",
      "channel": "notifications"
    }

Important implementation distinction:

The in-memory Python, JavaScript, C++ and Java examples acknowledge subscription requests but do not yet enforce channel-specific filtering. They demonstrate the event protocol, while PostgreSQL stores subscription relationships.

A production implementation must connect these subscription records to the server's broadcast routing.

### 4.5 Error Event

Example:

    {
      "event": "error",
      "message": "Invalid JSON"
    }

The server returns structured errors for invalid messages and unsupported events.

## 5. Architecture

The application follows this communication flow:

    Web Browser
        |
        | WebSocket Handshake
        |
        v
    WebSocket Server
        |
        +---- Connection Manager
        |
        +---- Message Validator
        |
        +---- Rate Limiter
        |
        +---- Event Processor
        |
        +---- Broadcast Manager
        |
        v
    PostgreSQL
        |
        +---- Client Registry
        |
        +---- Channel Registry
        |
        +---- Subscriptions
        |
        +---- Event History
        |
        +---- Delivery Records

A production architecture can extend this design with:

- Redis Pub/Sub.
- Apache Kafka.
- RabbitMQ.
- Distributed WebSocket gateways.
- API gateways.
- Authentication services.
- Load balancers.
- Observability platforms.

## 6. Python Implementation

### Technology

- Python 3.
- asyncio.
- websockets.
- JSON.
- UUID.

### Installation

    python -m pip install websockets

### Execution

    python realtime_server.py

Server address:

    ws://127.0.0.1:8765

### Implementation Details

The Python implementation uses asynchronous programming to handle multiple connections without creating a dedicated operating-system thread for each client.

Important components:

- `RealtimeServer`: Manages the server.
- `register`: Registers incoming clients.
- `unregister`: Removes disconnected clients.
- `send`: Sends JSON events.
- `broadcast`: Distributes messages.
- `validate_rate`: Applies message rate limits.
- `handle_message`: Processes incoming events.
- `shutdown`: Closes connections gracefully.

The asyncio lock protects shared client-registry operations.

The WebSocket library provides protocol-level heartbeat support.

## 7. JavaScript Implementation

### Technology

- Node.js 20 or newer.
- ws.
- HTTP.
- Crypto.
- JavaScript event handlers.

### Installation

    npm init -y
    npm install ws

### Execution

    node realtime-server.js

Server address:

    ws://127.0.0.1:8766

Health endpoint:

    http://127.0.0.1:8766/health

### Implementation Details

The JavaScript implementation uses Node.js's event-driven execution model.

Important components:

- HTTP server.
- WebSocket server.
- Connection registry.
- Event processor.
- Message rate limiter.
- Heartbeat scheduler.
- Graceful shutdown handler.

The `Map` data structure stores connected clients.

`crypto.randomUUID()` generates unique connection identifiers.

The heartbeat mechanism detects connections that no longer respond to protocol-level ping messages.

## 8. C++17 Implementation

### Technology

- C++17.
- Boost.Asio.
- Boost.Beast.
- nlohmann/json.

### Dependencies

Install Boost development libraries and the nlohmann JSON library using your operating system's package manager.

Ubuntu example:

    sudo apt update
    sudo apt install g++ libboost-all-dev nlohmann-json3-dev

### Compilation

    g++ -std=c++17 -O2 realtime_server.cpp -o realtime_server -lboost_system -lpthread

### Execution

    ./realtime_server

Server address:

    ws://127.0.0.1:8767

### Implementation Details

The C++ implementation uses asynchronous networking through Boost.Asio and Boost.Beast.

Important components:

- `Session`: Represents an individual connection.
- `Listener`: Accepts incoming connections.
- `read`: Processes incoming messages asynchronously.
- `send_json`: Sends JSON events.
- `broadcast`: Distributes events.
- `process_message`: Validates and handles events.

The application uses shared ownership for connection sessions and a mutex-protected global registry.

## 9. Java 17 Implementation

### Technology

- Java 17.
- Java-WebSocket.
- Jackson JSON.

### Dependencies

The implementation requires:

- Java-WebSocket 1.5.7.
- Jackson Databind 2.x.

Maven dependencies:

    org.java-websocket:Java-WebSocket:1.5.7

    com.fasterxml.jackson.core:jackson-databind:2.18.3

### Compilation

After downloading the dependency JAR files:

    javac -cp "Java-WebSocket-1.5.7.jar;jackson-databind-2.18.3.jar" RealTimeServer.java

On Linux, use a colon instead of a semicolon in the classpath.

### Execution

    java -cp ".;Java-WebSocket-1.5.7.jar;jackson-databind-2.18.3.jar" RealTimeServer

Server address:

    ws://127.0.0.1:8768

### Implementation Details

The Java implementation uses Java-WebSocket to manage connections.

Important components:

- `RealTimeServer`: Main server class.
- `Client`: Client connection information.
- `onOpen`: Handles new connections.
- `onMessage`: Processes incoming events.
- `handlePublish`: Processes publishing requests.
- `handleSubscribe`: Handles subscription requests.
- `broadcastJson`: Sends events to connected clients.
- `onClose`: Removes disconnected clients.

ConcurrentHashMap provides thread-safe client registration and lookup.

## 10. PostgreSQL Implementation

### Technology

- PostgreSQL 14 or newer.
- PL/pgSQL.
- JSONB.
- UUID.
- Sequences.
- LISTEN and NOTIFY.

### Database Setup

Create a database:

    CREATE DATABASE realtime_db;

Execute the SQL file:

    psql -U postgres -d realtime_db -f realtime.sql

### Database Tables

| Table | Purpose |
|---|---|
| clients | Stores connection information |
| channels | Stores communication channels |
| subscriptions | Maps clients to channels |
| events | Stores published events |
| deliveries | Tracks delivery attempts |

### Database Functions

| Function | Purpose |
|---|---|
| register_client | Registers a client |
| create_channel | Creates or retrieves a channel |
| subscribe_client | Subscribes a connected client |
| publish_event | Persists and announces an event |
| record_delivery | Records delivery status |
| disconnect_client | Disconnects a client |
| heartbeat | Updates client activity |
| get_channel_subscribers | Retrieves active subscribers |
| get_events | Retrieves event history |
| cleanup_stale_clients | Removes stale subscriptions |

### Event Persistence

PostgreSQL stores published events in the `events` table.

This provides an event history that can be queried after a client reconnects.

The `sequence_number` field supports ordered retrieval within a channel.

### LISTEN and NOTIFY

PostgreSQL provides a notification mechanism for communicating changes to connected application workers.

Example:

    LISTEN realtime_events;

A worker receives notifications when transactions publishing events commit.

The notification payload contains an event identifier, sequence number and channel identifier.

The worker can retrieve the complete event from the database.

Important considerations:

- NOTIFY is not a durable message queue.
- Notifications are delivered after transaction commit.
- Notifications can be missed while a worker is disconnected.
- Persistent event records should be used for recovery.
- A production consumer should track sequence positions and handle duplicate processing.

## 11. Validation and Security

The implementations incorporate several basic safeguards.

### Message Validation

- Validate JSON syntax.
- Require JSON objects.
- Validate event names.
- Validate channel names.
- Reject unsupported events.
- Limit message sizes.

### Connection Management

- Limit concurrent connections.
- Track client identifiers.
- Remove disconnected clients.
- Monitor connection health.
- Close connections during shutdown.

### Rate Limiting

The example servers permit up to 20 messages within a rolling 10-second window per connection.

This reduces basic message flooding.

### Production Security Requirements

The examples bind to localhost and are intended for development and learning.

A production deployment should implement:

1. WSS using TLS certificates.
2. Authentication during the connection handshake.
3. Authorization for publishing and subscribing.
4. Per-user and per-IP rate limits.
5. Origin validation.
6. Secure session management.
7. Message schema validation.
8. Connection quotas.
9. Payload limits.
10. Audit logging.
11. Database access controls.
12. Secret management.

Do not expose an unauthenticated WebSocket endpoint to the public internet.

The PostgreSQL SQL functions provide data validation but do not constitute a complete authorization system. Production deployments must enforce permissions and user-to-channel access policies.

## 12. Testing

### Test Using a Browser

Open the browser developer console and execute:

    const socket = new WebSocket("ws://127.0.0.1:8765");

    socket.onopen = () => {
        console.log("Connected");

        socket.send(JSON.stringify({
            event: "ping"
        }));
    };

    socket.onmessage = event => {
        console.log("Received:", JSON.parse(event.data));
    };

    socket.onclose = () => {
        console.log("Connection closed");
    };

### Test Publishing

After the connection opens:

    socket.send(JSON.stringify({
        event: "publish",
        channel: "notifications",
        data: {
            message: "Real-time event test"
        }
    }));

Connect a second browser client to observe the broadcast.

### Test Subscription

    socket.send(JSON.stringify({
        event: "subscribe",
        channel: "notifications"
    }));

### Test Invalid JSON

    socket.send("{invalid-json");

The server should return an error event.

### Test Unsupported Events

    socket.send(JSON.stringify({
        event: "unknown"
    }));

The server should return an unsupported-event error.

### Test Connection Closure

    socket.close();

The server should remove the connection and notify other clients.

## 13. Complexity Analysis

Let:

- N = number of connected clients.
- M = number of messages.
- S = message payload size.
- E = number of stored events.
- K = number of subscribers to a channel.

| Operation | Time Complexity |
|---|---|
| Register client | O(1) average |
| Remove client | O(1) average |
| Client lookup | O(1) average |
| Broadcast to all clients | O(N + S) |
| Message validation | O(S) |
| Publish event | O(N + S) for the example broadcast servers |
| Retrieve indexed event history | O(log E + K) approximately |
| Channel subscriber lookup | O(log N + K) approximately |

The broadcast implementations iterate through connected clients.

This is suitable for smaller deployments but becomes expensive as the number of clients increases.

The database uses indexes to improve channel, event and subscription lookups.

Rate limiting in the examples uses a rolling timestamp list. Its maintenance cost depends on the number of messages in the configured rate window.

## 14. Performance Considerations

For production deployments:

- Use asynchronous I/O.
- Avoid blocking operations in event handlers.
- Apply bounded outbound queues.
- Implement backpressure.
- Limit message sizes.
- Batch database operations when appropriate.
- Use connection pooling.
- Avoid unnecessary JSON serialization.
- Monitor memory usage.
- Apply connection quotas.
- Use Redis or a message broker for multi-instance event distribution.
- Partition large event histories where appropriate.
- Configure retention and archival policies.

A single WebSocket server can maintain many connections, but actual capacity depends on memory, network throughput, event frequency and message size.

## 15. Real-World Applications

### Chat Applications

WebSockets deliver messages immediately without requiring continuous HTTP polling.

### Financial Applications

Market updates and portfolio notifications can be pushed to connected clients.

### Cybersecurity Monitoring

Security monitoring systems can distribute alerts, suspicious activity notifications and incident updates.

### Logistics

Fleet tracking applications can transmit location and delivery status updates.

### Industrial IoT

Sensors and monitoring gateways can transmit equipment status and operational events.

### Collaborative Applications

Multiple users can receive document updates and editing notifications.

### Online Gaming

Real-time connections support player presence and game-state updates.

## 16. Technical Limitations

This project is an educational implementation of core real-time architecture concepts.

It does not implement a complete production messaging platform.

Important limitations:

- Subscription filtering is acknowledged but not enforced in the in-memory servers.
- Authentication is not implemented.
- TLS is not configured.
- Cross-server event distribution is not implemented.
- Delivery acknowledgement is not fully integrated with WebSocket transmission.
- Reconnection and replay are not implemented in the example servers.
- PostgreSQL NOTIFY does not guarantee durable delivery.
- The C++ implementation demonstrates asynchronous connection handling but requires further write-queue and lifecycle hardening for high-concurrency production use.
- The PostgreSQL schema requires appropriate role permissions and operational retention policies before deployment.

## 17. Future Enhancements

1. Implement JWT authentication.
2. Enforce channel-level subscriptions.
3. Add Redis Pub/Sub.
4. Introduce Kafka-based event streaming.
5. Implement message acknowledgements.
6. Add automatic reconnection.
7. Support event replay using sequence numbers.
8. Implement distributed connection management.
9. Add Prometheus metrics.
10. Integrate OpenTelemetry.
11. Add Docker-based deployment.
12. Implement Kubernetes horizontal scaling.
13. Add integration and load testing.
14. Introduce message deduplication and idempotency keys.
15. Implement dead-letter handling for failed deliveries.

## 18. Learning Outcomes

After completing this project, developers should understand:

- How WebSocket connections work.
- How HTTP upgrades to WebSockets.
- How persistent connections differ from HTTP requests.
- How asynchronous servers manage connections.
- How event-driven applications communicate.
- How JSON messages define an application protocol.
- How broadcasting distributes events.
- How heartbeat monitoring detects inactive connections.
- How rate limiting protects real-time services.
- How PostgreSQL persists events.
- How LISTEN and NOTIFY integrate database events with application workers.
- How real-time architectures scale across multiple servers.

## 19. Conclusion

Real-time web architecture provides the foundation for applications that require immediate communication between clients and servers.

WebSockets provide persistent bidirectional connections, event-driven architecture organizes communication, and PostgreSQL provides durable event storage and subscription management.

The five executable implementations demonstrate the same core problem through Python, JavaScript, C++17, Java 17 and PostgreSQL.

Together, they provide a practical foundation for developing scalable real-time applications.
