/*
 * PostgreSQL Real-Time WebSocket Event Architecture
 *
 * Implements:
 * 1. Client connection registry.
 * 2. Event persistence.
 * 3. Channel subscriptions.
 * 4. Event sequencing.
 * 5. Event delivery tracking.
 * 6. Notification-based real-time integration.
 * 7. Connection cleanup.
 *
 * PostgreSQL 14+
 *
 * Execute:
 * psql -U postgres -d realtime_db -f realtime.sql
 *
 * PostgreSQL NOTIFY is a signaling mechanism, not a replacement
 * for a persistent WebSocket server or durable message queue.
 */

BEGIN;

CREATE SCHEMA IF NOT EXISTS realtime;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TABLE IF NOT EXISTS realtime.clients (
    client_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    client_name VARCHAR(100) NOT NULL,

    connected_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    disconnected_at TIMESTAMPTZ,

    is_connected BOOLEAN NOT NULL DEFAULT TRUE,

    metadata JSONB NOT NULL DEFAULT '{}'::JSONB,

    CONSTRAINT valid_client_name
        CHECK (
            char_length(client_name) BETWEEN 1 AND 100
        ),

    CONSTRAINT valid_metadata
        CHECK (jsonb_typeof(metadata) = 'object'),

    CONSTRAINT valid_connection_state
        CHECK (
            (is_connected AND disconnected_at IS NULL)
            OR
            (NOT is_connected AND disconnected_at IS NOT NULL)
        )
);

CREATE INDEX IF NOT EXISTS idx_clients_connected
ON realtime.clients (connected_at DESC)
WHERE is_connected = TRUE;


CREATE TABLE IF NOT EXISTS realtime.channels (
    channel_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    channel_name VARCHAR(100) NOT NULL UNIQUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    metadata JSONB NOT NULL DEFAULT '{}'::JSONB,

    CONSTRAINT valid_channel_name
        CHECK (
            char_length(channel_name) BETWEEN 1 AND 100
        ),

    CONSTRAINT valid_channel_metadata
        CHECK (jsonb_typeof(metadata) = 'object')
);


CREATE TABLE IF NOT EXISTS realtime.subscriptions (
    subscription_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    client_id UUID NOT NULL
        REFERENCES realtime.clients(client_id)
        ON DELETE CASCADE,

    channel_id UUID NOT NULL
        REFERENCES realtime.channels(channel_id)
        ON DELETE CASCADE,

    subscribed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT unique_subscription
        UNIQUE (client_id, channel_id)
);

CREATE INDEX IF NOT EXISTS idx_subscriptions_channel
ON realtime.subscriptions (channel_id);

CREATE INDEX IF NOT EXISTS idx_subscriptions_client
ON realtime.subscriptions (client_id);


CREATE SEQUENCE IF NOT EXISTS realtime.event_sequence;


CREATE TABLE IF NOT EXISTS realtime.events (
    event_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    sequence_number BIGINT NOT NULL UNIQUE
        DEFAULT nextval('realtime.event_sequence'),

    channel_id UUID NOT NULL
        REFERENCES realtime.channels(channel_id),

    sender_id UUID
        REFERENCES realtime.clients(client_id)
        ON DELETE SET NULL,

    event_type VARCHAR(100) NOT NULL,

    payload JSONB NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_event_type
        CHECK (
            char_length(event_type) BETWEEN 1 AND 100
        ),

    CONSTRAINT valid_payload
        CHECK (
            jsonb_typeof(payload) IN (
                'object', 'array', 'string',
                'number', 'boolean', 'null'
            )
        )
);

CREATE INDEX IF NOT EXISTS idx_events_channel_sequence
ON realtime.events (channel_id, sequence_number DESC);

CREATE INDEX IF NOT EXISTS idx_events_created
ON realtime.events (created_at DESC);

CREATE INDEX IF NOT EXISTS idx_events_payload
ON realtime.events USING GIN (payload);


CREATE TABLE IF NOT EXISTS realtime.deliveries (
    delivery_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    event_id UUID NOT NULL
        REFERENCES realtime.events(event_id)
        ON DELETE CASCADE,

    client_id UUID NOT NULL
        REFERENCES realtime.clients(client_id)
        ON DELETE CASCADE,

    delivery_status VARCHAR(20) NOT NULL DEFAULT 'pending',

    attempted_at TIMESTAMPTZ,

    delivered_at TIMESTAMPTZ,

    error_message TEXT,

    CONSTRAINT valid_delivery_status
        CHECK (
            delivery_status IN (
                'pending',
                'delivered',
                'failed'
            )
        ),

    CONSTRAINT unique_event_delivery
        UNIQUE (event_id, client_id)
);

CREATE INDEX IF NOT EXISTS idx_deliveries_pending
ON realtime.deliveries (attempted_at)
WHERE delivery_status = 'pending';


/*
 * Register a client.
 */
CREATE OR REPLACE FUNCTION realtime.register_client(
    p_client_name VARCHAR(100),
    p_metadata JSONB DEFAULT '{}'::JSONB
)
RETURNS UUID
LANGUAGE plpgsql
AS $$
DECLARE
    v_client_id UUID;
BEGIN
    IF p_client_name IS NULL
       OR char_length(trim(p_client_name)) NOT BETWEEN 1 AND 100 THEN
        RAISE EXCEPTION 'Invalid client name';
    END IF;

    IF p_metadata IS NULL
       OR jsonb_typeof(p_metadata) <> 'object' THEN
        RAISE EXCEPTION 'Metadata must be a JSON object';
    END IF;

    INSERT INTO realtime.clients (
        client_name,
        metadata
    )
    VALUES (
        trim(p_client_name),
        p_metadata
    )
    RETURNING client_id INTO v_client_id;

    RETURN v_client_id;
END;
$$;


/*
 * Register or retrieve a channel.
 */
CREATE OR REPLACE FUNCTION realtime.create_channel(
    p_channel_name VARCHAR(100)
)
RETURNS UUID
LANGUAGE plpgsql
AS $$
DECLARE
    v_channel_id UUID;
BEGIN
    IF p_channel_name IS NULL
       OR char_length(trim(p_channel_name)) NOT BETWEEN 1 AND 100 THEN
        RAISE EXCEPTION 'Invalid channel name';
    END IF;

    INSERT INTO realtime.channels (channel_name)
    VALUES (trim(p_channel_name))
    ON CONFLICT (channel_name)
    DO UPDATE SET channel_name = EXCLUDED.channel_name
    RETURNING channel_id INTO v_channel_id;

    RETURN v_channel_id;
END;
$$;


/*
 * Subscribe a connected client to a channel.
 */
CREATE OR REPLACE FUNCTION realtime.subscribe_client(
    p_client_id UUID,
    p_channel_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
AS $$
DECLARE
    v_subscription_id UUID;
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM realtime.clients
        WHERE client_id = p_client_id
          AND is_connected = TRUE
    ) THEN
        RAISE EXCEPTION 'Client is not connected';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM realtime.channels
        WHERE channel_id = p_channel_id
    ) THEN
        RAISE EXCEPTION 'Channel does not exist';
    END IF;

    INSERT INTO realtime.subscriptions (
        client_id,
        channel_id
    )
    VALUES (
        p_client_id,
        p_channel_id
    )
    ON CONFLICT (client_id, channel_id)
    DO UPDATE SET subscribed_at = NOW()
    RETURNING subscription_id INTO v_subscription_id;

    RETURN v_subscription_id;
END;
$$;


/*
 * Publish an event and notify listening application workers.
 */
CREATE OR REPLACE FUNCTION realtime.publish_event(
    p_channel_id UUID,
    p_sender_id UUID,
    p_event_type VARCHAR(100),
    p_payload JSONB
)
RETURNS UUID
LANGUAGE plpgsql
AS $$
DECLARE
    v_event_id UUID;
    v_sequence BIGINT;
    v_notification JSONB;
BEGIN
    IF p_event_type IS NULL
       OR char_length(trim(p_event_type)) NOT BETWEEN 1 AND 100 THEN
        RAISE EXCEPTION 'Invalid event type';
    END IF;

    IF p_payload IS NULL THEN
        RAISE EXCEPTION 'Payload cannot be SQL NULL';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM realtime.channels
        WHERE channel_id = p_channel_id
    ) THEN
        RAISE EXCEPTION 'Channel does not exist';
    END IF;

    IF p_sender_id IS NOT NULL AND NOT EXISTS (
        SELECT 1
        FROM realtime.clients
        WHERE client_id = p_sender_id
          AND is_connected = TRUE
    ) THEN
        RAISE EXCEPTION 'Sender is not connected';
    END IF;

    INSERT INTO realtime.events (
        channel_id,
        sender_id,
        event_type,
        payload
    )
    VALUES (
        p_channel_id,
        p_sender_id,
        trim(p_event_type),
        p_payload
    )
    RETURNING event_id, sequence_number
    INTO v_event_id, v_sequence;

    /*
     * NOTIFY payloads are deliberately compact.
     * Workers retrieve complete events using event_id.
     */
    v_notification := jsonb_build_object(
        'event_id', v_event_id,
        'sequence_number', v_sequence,
        'channel_id', p_channel_id
    );

    PERFORM pg_notify(
        'realtime_events',
        v_notification::TEXT
    );

    RETURN v_event_id;
END;
$$;


/*
 * Record successful or failed event delivery.
 */
CREATE OR REPLACE FUNCTION realtime.record_delivery(
    p_event_id UUID,
    p_client_id UUID,
    p_status VARCHAR(20),
    p_error TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_status NOT IN ('pending', 'delivered', 'failed') THEN
        RAISE EXCEPTION 'Invalid delivery status';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM realtime.events
        WHERE event_id = p_event_id
    ) THEN
        RAISE EXCEPTION 'Event does not exist';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM realtime.clients
        WHERE client_id = p_client_id
    ) THEN
        RAISE EXCEPTION 'Client does not exist';
    END IF;

    INSERT INTO realtime.deliveries (
        event_id,
        client_id,
        delivery_status,
        attempted_at,
        delivered_at,
        error_message
    )
    VALUES (
        p_event_id,
        p_client_id,
        p_status,
        CASE WHEN p_status = 'pending' THEN NULL ELSE NOW() END,
        CASE WHEN p_status = 'delivered' THEN NOW() ELSE NULL END,
        CASE WHEN p_status = 'failed' THEN p_error ELSE NULL END
    )
    ON CONFLICT (event_id, client_id)
    DO UPDATE SET
        delivery_status = EXCLUDED.delivery_status,
        attempted_at = EXCLUDED.attempted_at,
        delivered_at = EXCLUDED.delivered_at,
        error_message = EXCLUDED.error_message;
END;
$$;


/*
 * Disconnect a client and remove subscriptions.
 */
CREATE OR REPLACE FUNCTION realtime.disconnect_client(
    p_client_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_updated BOOLEAN;
BEGIN
    UPDATE realtime.clients
    SET
        is_connected = FALSE,
        disconnected_at = NOW(),
        last_seen_at = NOW()
    WHERE client_id = p_client_id
      AND is_connected = TRUE;

    v_updated := FOUND;

    DELETE FROM realtime.subscriptions
    WHERE client_id = p_client_id;

    RETURN v_updated;
END;
$$;


/*
 * Update last-seen timestamp.
 */
CREATE OR REPLACE FUNCTION realtime.heartbeat(
    p_client_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_updated BOOLEAN;
BEGIN
    UPDATE realtime.clients
    SET last_seen_at = NOW()
    WHERE client_id = p_client_id
      AND is_connected = TRUE;

    v_updated := FOUND;

    RETURN v_updated;
END;
$$;


/*
 * Retrieve channel subscribers.
 */
CREATE OR REPLACE FUNCTION realtime.get_channel_subscribers(
    p_channel_id UUID
)
RETURNS TABLE (
    client_id UUID,
    client_name VARCHAR(100),
    connected_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
AS $$
    SELECT
        c.client_id,
        c.client_name,
        c.connected_at
    FROM realtime.subscriptions s
    JOIN realtime.clients c
      ON c.client_id = s.client_id
    WHERE s.channel_id = p_channel_id
      AND c.is_connected = TRUE
    ORDER BY c.connected_at;
$$;


/*
 * Retrieve events after a sequence number.
 */
CREATE OR REPLACE FUNCTION realtime.get_events(
    p_channel_id UUID,
    p_after_sequence BIGINT DEFAULT 0,
    p_limit INTEGER DEFAULT 100
)
RETURNS TABLE (
    event_id UUID,
    sequence_number BIGINT,
    event_type VARCHAR(100),
    payload JSONB,
    created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    IF p_after_sequence < 0 THEN
        RAISE EXCEPTION 'Sequence cannot be negative';
    END IF;

    IF p_limit NOT BETWEEN 1 AND 1000 THEN
        RAISE EXCEPTION 'Limit must be between 1 and 1000';
    END IF;

    RETURN QUERY
    SELECT
        e.event_id,
        e.sequence_number,
        e.event_type,
        e.payload,
        e.created_at
    FROM realtime.events e
    WHERE e.channel_id = p_channel_id
      AND e.sequence_number > p_after_sequence
    ORDER BY e.sequence_number
    LIMIT p_limit;
END;
$$;


/*
 * Mark stale clients disconnected.
 * Run periodically through a scheduler.
 */
CREATE OR REPLACE FUNCTION realtime.cleanup_stale_clients(
    p_timeout_seconds INTEGER DEFAULT 90
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    IF p_timeout_seconds NOT BETWEEN 30 AND 86400 THEN
        RAISE EXCEPTION 'Invalid timeout';
    END IF;

    UPDATE realtime.clients
    SET
        is_connected = FALSE,
        disconnected_at = NOW()
    WHERE is_connected = TRUE
      AND last_seen_at <
          NOW() - make_interval(secs => p_timeout_seconds);

    GET DIAGNOSTICS v_count = ROW_COUNT;

    DELETE FROM realtime.subscriptions s
    USING realtime.clients c
    WHERE s.client_id = c.client_id
      AND c.is_connected = FALSE;

    RETURN v_count;
END;
$$;


/*
 * Connection and event statistics.
 */
CREATE OR REPLACE VIEW realtime.server_statistics AS
SELECT
    (SELECT COUNT(*)
     FROM realtime.clients
     WHERE is_connected = TRUE) AS active_connections,

    (SELECT COUNT(*)
     FROM realtime.channels) AS total_channels,

    (SELECT COUNT(*)
     FROM realtime.events) AS total_events,

    (SELECT COUNT(*)
     FROM realtime.subscriptions) AS active_subscriptions,

    (SELECT COUNT(*)
     FROM realtime.deliveries
     WHERE delivery_status = 'failed') AS failed_deliveries;


COMMIT;


/*
 * Example operations:

 * Register:
 * SELECT realtime.register_client('browser-client');

 * Create channel:
 * SELECT realtime.create_channel('notifications');

 * Subscribe:
 * SELECT realtime.subscribe_client(
 *     'CLIENT_UUID',
 *     'CHANNEL_UUID'
 * );

 * Publish:
 * SELECT realtime.publish_event(
 *     'CHANNEL_UUID',
 *     'CLIENT_UUID',
 *     'notification',
 *     '{"message":"Hello real-time world"}'::JSONB
 * );

 * Heartbeat:
 * SELECT realtime.heartbeat('CLIENT_UUID');

 * Retrieve events:
 * SELECT * FROM realtime.get_events(
 *     'CHANNEL_UUID',
 *     0,
 *     100
 * );

 * Statistics:
 * SELECT * FROM realtime.server_statistics;

 * Listen from a PostgreSQL client:
 * LISTEN realtime_events;

 * Important:
 * PostgreSQL NOTIFY is transactional and its notifications are
 * delivered only after transaction commit. Notifications are
 * not durable. The events table provides persistent event storage.
 */
