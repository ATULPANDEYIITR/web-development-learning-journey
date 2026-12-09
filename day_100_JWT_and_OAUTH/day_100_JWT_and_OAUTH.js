'use strict';

/**
 * JWT AND OAUTH 2.0 EVENT-DRIVEN SECURITY ENGINE
 *
 * Node.js 18+
 * Standard library only.
 *
 * Engineering focus:
 * - Asynchronous authorization processing
 * - OAuth authorization-code flow
 * - PKCE S256
 * - JWT HS256 signing and verification
 * - Refresh-token rotation
 * - Replay detection
 * - Event-driven security auditing
 * - Client registration and scope policies
 * - Social identity federation
 */

const crypto = require('node:crypto');
const { EventEmitter } = require('node:events');

// ============================================================
// CONFIGURATION
// ============================================================

const CONFIG = Object.freeze({
    issuer: 'https://identity.example.com',
    accessTokenTTL: 900,
    refreshTokenTTL: 604800,
    authorizationCodeTTL: 300,
    stateTTL: 600,
    clockSkew: 30,
    maxTokenLength: 16384
});

// ============================================================
// ERRORS
// ============================================================

class SecurityError extends Error {
    constructor(message, code = 'SECURITY_ERROR') {
        super(message);
        this.name = this.constructor.name;
        this.code = code;
    }
}

class InvalidTokenError extends SecurityError {
    constructor(message) {
        super(message, 'INVALID_TOKEN');
    }
}

class InvalidGrantError extends SecurityError {
    constructor(message) {
        super(message, 'INVALID_GRANT');
    }
}

class AuthorizationError extends SecurityError {
    constructor(message) {
        super(message, 'ACCESS_DENIED');
    }
}

class ReplayError extends SecurityError {
    constructor(message) {
        super(message, 'TOKEN_REPLAY');
    }
}

// ============================================================
// CRYPTOGRAPHIC UTILITIES
// ============================================================

function base64urlEncode(buffer) {
    return Buffer.from(buffer).toString('base64url');
}

function base64urlDecode(value) {
    if (
        typeof value !== 'string' ||
        value.length > CONFIG.maxTokenLength ||
        !/^[A-Za-z0-9_-]*$/.test(value)
    ) {
        throw new InvalidTokenError('Invalid Base64URL input');
    }

    return Buffer.from(value, 'base64url');
}

function sha256(value) {
    return crypto.createHash('sha256').update(value).digest();
}

function sha256Hex(value) {
    return crypto.createHash('sha256').update(value).digest('hex');
}

function randomCredential(bytes = 32) {
    return crypto.randomBytes(bytes).toString('base64url');
}

function constantTimeEqual(a, b) {
    const left = Buffer.from(a);
    const right = Buffer.from(b);

    return left.length === right.length &&
        crypto.timingSafeEqual(left, right);
}

function nowSeconds() {
    return Math.floor(Date.now() / 1000);
}

// ============================================================
// SECURITY EVENT BUS
// ============================================================

class SecurityEventBus extends EventEmitter {

    publish(type, metadata = {}) {
        // Never publish passwords, raw tokens, authorization codes,
        // client secrets, or PKCE verifiers.
        this.emit('security-event', Object.freeze({
            type,
            timestamp: new Date().toISOString(),
            ...metadata
        }));
    }
}

// ============================================================
// JWT SERVICE
// ============================================================

class JWTService {

    constructor(secret, issuer = CONFIG.issuer) {
        if (!Buffer.isBuffer(secret) || secret.length < 32) {
            throw new TypeError('Signing secret must contain 32 bytes');
        }

        this.secret = Buffer.from(secret);
        this.issuer = issuer;
    }

    sign(payload) {
        const header = {
            alg: 'HS256',
            typ: 'JWT'
        };

        const encodedHeader = base64urlEncode(
            Buffer.from(JSON.stringify(header))
        );

        const encodedPayload = base64urlEncode(
            Buffer.from(JSON.stringify(payload))
        );

        const input = `${encodedHeader}.${encodedPayload}`;

        const signature = crypto
            .createHmac('sha256', this.secret)
            .update(input)
            .digest();

        return `${input}.${base64urlEncode(signature)}`;
    }

    issueAccessToken({ subject, audience, scopes }) {
        if (
            typeof subject !== 'string' ||
            !subject.trim() ||
            typeof audience !== 'string' ||
            !audience.trim()
        ) {
            throw new TypeError('Invalid subject or audience');
        }

        if (
            !Array.isArray(scopes) ||
            !scopes.every(scope =>
                typeof scope === 'string' &&
                /^[a-z][a-z0-9:_-]{0,63}$/.test(scope)
            )
        ) {
            throw new TypeError('Invalid scopes');
        }

        const now = nowSeconds();

        return this.sign({
            iss: this.issuer,
            sub: subject,
            aud: audience,
            iat: now,
            nbf: now,
            exp: now + CONFIG.accessTokenTTL,
            jti: randomCredential(18),
            scope: [...new Set(scopes)].sort().join(' ')
        });
    }

    verify(token, { audience, requiredScopes = [] }) {
        if (
            typeof token !== 'string' ||
            token.length > CONFIG.maxTokenLength
        ) {
            throw new InvalidTokenError('Invalid token length');
        }

        const parts = token.split('.');

        if (parts.length !== 3) {
            throw new InvalidTokenError('Malformed JWT');
        }

        const [headerPart, payloadPart, signaturePart] = parts;

        let header;
        let claims;

        try {
            header = JSON.parse(base64urlDecode(headerPart).toString());
            claims = JSON.parse(base64urlDecode(payloadPart).toString());
        } catch {
            throw new InvalidTokenError('Invalid JWT serialization');
        }

        if (
            !header ||
            header.alg !== 'HS256' ||
            header.typ !== 'JWT' ||
            !claims ||
            Array.isArray(claims)
        ) {
            throw new InvalidTokenError('Unsupported JWT structure');
        }

        const input = `${headerPart}.${payloadPart}`;

        const expected = crypto
            .createHmac('sha256', this.secret)
            .update(input)
            .digest();

        const supplied = base64urlDecode(signaturePart);

        if (
            expected.length !== supplied.length ||
            !crypto.timingSafeEqual(expected, supplied)
        ) {
            throw new InvalidTokenError('Signature verification failed');
        }

        const required = [
            'iss', 'sub', 'aud', 'iat', 'nbf', 'exp', 'jti'
        ];

        for (const claim of required) {
            if (!(claim in claims)) {
                throw new InvalidTokenError(`Missing ${claim}`);
            }
        }

        for (const claim of ['iat', 'nbf', 'exp']) {
            if (
                !Number.isSafeInteger(claims[claim]) ||
                claims[claim] < 0
            ) {
                throw new InvalidTokenError(`Invalid ${claim}`);
            }
        }

        const now = nowSeconds();

        if (claims.iss !== this.issuer) {
            throw new InvalidTokenError('Issuer mismatch');
        }

        if (claims.aud !== audience) {
            throw new InvalidTokenError('Audience mismatch');
        }

        if (claims.iat > now + CONFIG.clockSkew) {
            throw new InvalidTokenError('Future issued-at time');
        }

        if (claims.nbf > now + CONFIG.clockSkew) {
            throw new InvalidTokenError('Token not yet valid');
        }

        if (claims.exp <= now - CONFIG.clockSkew) {
            throw new InvalidTokenError('Token expired');
        }

        if (
            typeof claims.sub !== 'string' ||
            !claims.sub ||
            typeof claims.jti !== 'string' ||
            !claims.jti
        ) {
            throw new InvalidTokenError('Invalid identity claims');
        }

        const granted = new Set(
            typeof claims.scope === 'string'
                ? claims.scope.split(/\s+/).filter(Boolean)
                : []
        );

        for (const scope of requiredScopes) {
            if (!granted.has(scope)) {
                throw new AuthorizationError(
                    `Missing required scope: ${scope}`
                );
            }
        }

        return Object.freeze({
            ...claims,
            scopes: granted
        });
    }
}

// ============================================================
// OAUTH CLIENT REGISTRY
// ============================================================

class OAuthClientRegistry {

    constructor() {
        this.clients = new Map();
    }

    register({
        clientId,
        redirectUris,
        allowedScopes,
        confidential = false,
        clientSecret = null
    }) {
        if (this.clients.has(clientId)) {
            throw new Error('Client already registered');
        }

        if (
            typeof clientId !== 'string' ||
            !/^[A-Za-z0-9_-]{3,100}$/.test(clientId)
        ) {
            throw new TypeError('Invalid client ID');
        }

        if (
            !Array.isArray(redirectUris) ||
            redirectUris.length === 0
        ) {
            throw new TypeError('At least one redirect URI is required');
        }

        const normalizedUris = redirectUris.map(uri => {
            const parsed = new URL(uri);

            if (
                parsed.protocol !== 'https:' &&
                parsed.hostname !== 'localhost'
            ) {
                throw new TypeError('Redirect URI must use HTTPS');
            }

            if (parsed.hash) {
                throw new TypeError('Redirect URI fragments are forbidden');
            }

            return parsed.toString();
        });

        if (new Set(normalizedUris).size !== normalizedUris.length) {
            throw new TypeError('Duplicate redirect URI');
        }

        if (
            confidential &&
            (typeof clientSecret !== 'string' || clientSecret.length < 32)
        ) {
            throw new TypeError('Confidential clients require a strong secret');
        }

        this.clients.set(clientId, Object.freeze({
            clientId,
            redirectUris: new Set(normalizedUris),
            allowedScopes: new Set(allowedScopes),
            confidential,
            secretHash: confidential ? sha256Hex(clientSecret) : null
        }));
    }

    get(clientId) {
        return this.clients.get(clientId);
    }

    authenticate(clientId, secret) {
        const client = this.get(clientId);

        if (!client) {
            throw new InvalidGrantError('Unknown client');
        }

        if (!client.confidential) {
            return true;
        }

        if (
            typeof secret !== 'string' ||
            !constantTimeEqual(
                Buffer.from(sha256Hex(secret), 'hex'),
                Buffer.from(client.secretHash, 'hex')
            )
        ) {
            throw new InvalidGrantError('Client authentication failed');
        }

        return true;
    }
}

// ============================================================
// PKCE
// ============================================================

class PKCE {

    static validateVerifier(verifier) {
        return (
            typeof verifier === 'string' &&
            verifier.length >= 43 &&
            verifier.length <= 128 &&
            /^[A-Za-z0-9._~-]+$/.test(verifier)
        );
    }

    static challenge(verifier) {
        if (!this.validateVerifier(verifier)) {
            throw new TypeError('Invalid PKCE verifier');
        }

        return base64urlEncode(sha256(verifier));
    }

    static verify(verifier, challenge) {
        return (
            this.validateVerifier(verifier) &&
            typeof challenge === 'string' &&
            constantTimeEqual(
                Buffer.from(this.challenge(verifier)),
                Buffer.from(challenge)
            )
        );
    }
}

// ============================================================
// REFRESH TOKEN STORE
// ============================================================

class RefreshTokenStore {

    constructor(events) {
        this.tokens = new Map();
        this.families = new Map();
        this.events = events;
    }

    issue(subject, scopes, familyId = randomCredential(18)) {
        const token = randomCredential(48);
        const hash = sha256Hex(token);

        const record = {
            hash,
            familyId,
            subject,
            scopes: Object.freeze([...scopes]),
            expiresAt: nowSeconds() + CONFIG.refreshTokenTTL,
            active: true,
            replacementHash: null
        };

        this.tokens.set(hash, record);

        if (!this.families.has(familyId)) {
            this.families.set(familyId, new Set());
        }

        this.families.get(familyId).add(hash);

        return token;
    }

    revokeFamily(familyId) {
        const family = this.families.get(familyId);

        if (!family) return;

        for (const hash of family) {
            this.tokens.get(hash).active = false;
        }

        this.events.publish('refresh_family_revoked', {
            familyId
        });
    }

    async rotate(token) {
        const hash = sha256Hex(token);
        const record = this.tokens.get(hash);

        if (!record) {
            throw new InvalidGrantError('Unknown refresh token');
        }

        if (!record.active) {
            this.revokeFamily(record.familyId);
            this.events.publish('refresh_replay_detected', {
                familyId: record.familyId
            });

            throw new ReplayError('Refresh-token replay detected');
        }

        if (record.expiresAt <= nowSeconds()) {
            record.active = false;
            throw new InvalidGrantError('Refresh token expired');
        }

        const replacement = this.issue(
            record.subject,
            record.scopes,
            record.familyId
        );

        record.active = false;
        record.replacementHash = sha256Hex(replacement);

        this.events.publish('refresh_token_rotated', {
            familyId: record.familyId,
            subject: record.subject
        });

        return {
            refreshToken: replacement,
            subject: record.subject,
            scopes: [...record.scopes]
        };
    }

    revoke(token) {
        const record = this.tokens.get(sha256Hex(token));

        if (record) {
            this.revokeFamily(record.familyId);
        }
    }
}

// ============================================================
// OAUTH AUTHORIZATION SERVICE
// ============================================================

class OAuthAuthorizationService {

    constructor({
        clients,
        jwt,
        refresh,
        events
    }) {
        this.clients = clients;
        this.jwt = jwt;
        this.refresh = refresh;
        this.events = events;

        this.pendingStates = new Map();
        this.authorizationCodes = new Map();
    }

    async beginAuthorization({
        clientId,
        redirectUri,
        scopes,
        state,
        codeChallenge
    }) {
        const client = this.clients.get(clientId);

        if (!client) {
            throw new InvalidGrantError('Unknown client');
        }

        if (!client.redirectUris.has(redirectUri)) {
            throw new AuthorizationError('Invalid redirect URI');
        }

        if (
            !Array.isArray(scopes) ||
            scopes.some(scope => !client.allowedScopes.has(scope))
        ) {
            throw new AuthorizationError('Invalid requested scope');
        }

        if (
            typeof state !== 'string' ||
            state.length < 16 ||
            state.length > 512
        ) {
            throw new TypeError('Invalid OAuth state');
        }

        if (
            typeof codeChallenge !== 'string' ||
            !/^[A-Za-z0-9_-]{43}$/.test(codeChallenge)
        ) {
            throw new TypeError('Invalid PKCE challenge');
        }

        if (this.pendingStates.has(state)) {
            throw new Error('OAuth state collision');
        }

        this.pendingStates.set(state, {
            clientId,
            redirectUri,
            scopes: [...new Set(scopes)],
            codeChallenge,
            expiresAt: nowSeconds() + CONFIG.stateTTL
        });

        this.events.publish('authorization_started', {
            clientId
        });

        return {
            authorizationRequired: true,
            state
        };
    }

    async authorize({ state, authenticatedSubject, approved }) {
        const session = this.pendingStates.get(state);

        // Delete the state before continuing to prevent reuse.
        this.pendingStates.delete(state);

        if (!session || session.expiresAt <= nowSeconds()) {
            throw new InvalidGrantError('Invalid or expired state');
        }

        if (!approved) {
            this.events.publish('authorization_denied', {
                clientId: session.clientId
            });

            throw new AuthorizationError('User denied consent');
        }

        if (
            typeof authenticatedSubject !== 'string' ||
            !authenticatedSubject
        ) {
            throw new AuthorizationError('Authenticated identity required');
        }

        const rawCode = randomCredential(32);
        const codeHash = sha256Hex(rawCode);

        this.authorizationCodes.set(codeHash, {
            ...session,
            subject: authenticatedSubject,
            consumed: false,
            expiresAt: nowSeconds() + CONFIG.authorizationCodeTTL
        });

        this.events.publish('authorization_code_issued', {
            clientId: session.clientId,
            subject: authenticatedSubject
        });

        return rawCode;
    }

    async exchange({
        code,
        clientId,
        redirectUri,
        verifier,
        clientSecret
    }) {
        const client = this.clients.get(clientId);

        if (!client) {
            throw new InvalidGrantError('Unknown client');
        }

        this.clients.authenticate(clientId, clientSecret);

        const codeHash = sha256Hex(code);
        const record = this.authorizationCodes.get(codeHash);

        if (!record) {
            throw new InvalidGrantError('Unknown authorization code');
        }

        if (record.consumed) {
            throw new InvalidGrantError('Authorization code already used');
        }

        if (record.expiresAt <= nowSeconds()) {
            throw new InvalidGrantError('Authorization code expired');
        }

        if (record.clientId !== clientId) {
            throw new InvalidGrantError('Client mismatch');
        }

        if (record.redirectUri !== redirectUri) {
            throw new InvalidGrantError('Redirect URI mismatch');
        }

        if (!PKCE.verify(verifier, record.codeChallenge)) {
            throw new InvalidGrantError('PKCE verification failed');
        }

        // A production implementation performs this transition atomically
        // in persistent storage, using a row lock or conditional update.
        record.consumed = true;

        const accessToken = this.jwt.issueAccessToken({
            subject: record.subject,
            audience: clientId,
            scopes: record.scopes
        });

        const refreshToken = this.refresh.issue(
            record.subject,
            record.scopes
        );

        this.events.publish('token_exchange_completed', {
            clientId,
            subject: record.subject
        });

        return Object.freeze({
            tokenType: 'Bearer',
            accessToken,
            refreshToken,
            expiresIn: CONFIG.accessTokenTTL,
            scope: record.scopes.join(' ')
        });
    }
}

// ============================================================
// RESOURCE SERVER
// ============================================================

class ResourceServer {

    constructor(jwt, audience) {
        this.jwt = jwt;
        this.audience = audience;
    }

    authorize(header, requiredScopes) {
        if (
            typeof header !== 'string' ||
            !header.startsWith('Bearer ')
        ) {
            throw new InvalidTokenError('Bearer token required');
        }

        const token = header.slice(7).trim();

        return this.jwt.verify(token, {
            audience: this.audience,
            requiredScopes
        });
    }

    getProfile(header) {
        const claims = this.authorize(
            header,
            ['profile:read']
        );

        return {
            subject: claims.sub,
            issuer: claims.iss,
            scopes: [...claims.scopes]
        };
    }
}

// ============================================================
// SOCIAL LOGIN FEDERATION
// ============================================================

class SocialIdentityRegistry {

    constructor(events) {
        this.identities = new Map();
        this.events = events;
    }

    link({
        provider,
        providerSubject,
        internalSubject,
        emailVerified
    }) {
        if (!['google', 'github', 'microsoft'].includes(provider)) {
            throw new TypeError('Unsupported identity provider');
        }

        if (
            !providerSubject ||
            !internalSubject ||
            emailVerified !== true
        ) {
            throw new AuthorizationError('Invalid federated identity');
        }

        const key = `${provider}:${providerSubject}`;
        const existing = this.identities.get(key);

        if (existing && existing !== internalSubject) {
            throw new AuthorizationError('Identity already linked');
        }

        this.identities.set(key, internalSubject);

        this.events.publish('social_identity_linked', {
            provider,
            internalSubject
        });
    }

    authenticate(provider, providerSubject) {
        const subject = this.identities.get(
            `${provider}:${providerSubject}`
        );

        if (!subject) {
            throw new AuthorizationError('Unknown social identity');
        }

        return subject;
    }
}

// ============================================================
// APPLICATION AND INTEGRATION TESTS
// ============================================================

async function main() {
    const events = new SecurityEventBus();

    events.on('security-event', event => {
        console.log('[AUDIT]', event.type);
    });

    const jwt = new JWTService(
        crypto.randomBytes(32)
    );

    const clients = new OAuthClientRegistry();

    clients.register({
        clientId: 'enterprise-web',
        redirectUris: [
            'https://portal.example.com/callback'
        ],
        allowedScopes: [
            'profile:read',
            'orders:read',
            'orders:write'
        ]
    });

    const refresh = new RefreshTokenStore(events);

    const oauth = new OAuthAuthorizationService({
        clients,
        jwt,
        refresh,
        events
    });

    const verifier = randomCredential(48);
    const state = randomCredential(32);

    const challenge = PKCE.challenge(verifier);

    const authorization = await oauth.beginAuthorization({
        clientId: 'enterprise-web',
        redirectUri: 'https://portal.example.com/callback',
        scopes: ['profile:read', 'orders:read'],
        state,
        codeChallenge: challenge
    });

    console.log('Authorization initiated:', authorization.authorizationRequired);

    const code = await oauth.authorize({
        state,
        authenticatedSubject: 'employee-2026',
        approved: true
    });

    const tokenResponse = await oauth.exchange({
        code,
        clientId: 'enterprise-web',
        redirectUri: 'https://portal.example.com/callback',
        verifier
    });

    const resourceServer = new ResourceServer(
        jwt,
        'enterprise-web'
    );

    const profile = resourceServer.getProfile(
        `Bearer ${tokenResponse.accessToken}`
    );

    console.log('Authenticated profile:', profile);

    const rotated = await refresh.rotate(
        tokenResponse.refreshToken
    );

    console.log('Refresh rotation successful:', Boolean(rotated.refreshToken));

    // Reuse of the previous refresh token triggers family revocation.
    try {
        await refresh.rotate(tokenResponse.refreshToken);
    } catch (error) {
        console.log('Expected replay protection:', error.code);
    }

    const social = new SocialIdentityRegistry(events);

    social.link({
        provider: 'google',
        providerSubject: 'google-sub-123',
        internalSubject: 'employee-2026',
        emailVerified: true
    });

    console.log(
        'Social identity resolved:',
        social.authenticate('google', 'google-sub-123')
    );

    // Negative authorization test.
    try {
        resourceServer.authorize(
            `Bearer ${tokenResponse.accessToken}`,
            ['admin:write']
        );
    } catch (error) {
        console.log('Expected scope rejection:', error.code);
    }

    console.log('\nAll demonstrations completed.');
}

main().catch(error => {
    console.error('Application failure:', error.message);
    process.exitCode = 1;
});
