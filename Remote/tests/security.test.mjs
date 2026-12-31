import test from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { SignJWT, generateKeyPair, exportJWK, createLocalJWKSet } from 'jose';
import { verifyGoogle, validSession, bridgeHeaders } from '../src/security.mjs';

const env = Object.freeze({ GOOGLE_CLIENT_ID: 'synthetic-client.apps.googleusercontent.com', OWNER_EMAIL: 'owner@example.test' });
const nonce = 'synthetic-login-nonce';
const now = Math.floor(Date.now() / 1000);
const pair = await generateKeyPair('RS256');
const jwk = await exportJWK(pair.publicKey);
const keys = createLocalJWKSet({ keys: [{ ...jwk, kid: 'fixture', alg: 'RS256', use: 'sig' }] });
const baseline = { iss: 'https://accounts.google.com', aud: env.GOOGLE_CLIENT_ID, sub: 'fictional-google-subject', email: env.OWNER_EMAIL, email_verified: true, nonce, iat: now, exp: now + 300 };
async function token(overrides = {}, signingKey = pair.privateKey) {
  return new SignJWT({ ...baseline, ...overrides }).setProtectedHeader({ alg: 'RS256', kid: 'fixture' }).sign(signingKey);
}
async function rejects(overrides, message) {
  await assert.rejects(async () => verifyGoogle(await token(overrides), nonce, env, keys), message);
}

for (const issuer of ['https://accounts.google.com', 'accounts.google.com']) {
  test(`Google verification accepts the documented issuer ${issuer}`, async () => {
    const before = Math.floor(Date.now() / 1000);
    const result = await verifyGoogle(await token({ iss: issuer }), nonce, env, keys);
    assert.equal(result.subject, baseline.sub);
    assert.equal(result.email.toLowerCase(), env.OWNER_EMAIL);
    assert.ok(result.expiresAt > before);
    assert.ok(result.expiresAt <= Math.floor(Date.now() / 1000) + 86400);
    assert.ok(result.expiresAt >= now + 86398, 'session lasts approximately 24 hours');
  });
}
test('Google identity compares the verified owner email without case sensitivity', async () => {
  const result = await verifyGoogle(await token({ email: 'OWNER@EXAMPLE.TEST' }), nonce, env, keys);
  assert.equal(result.email.toLowerCase(), env.OWNER_EMAIL);
});
const badClaims = [
  ['another issuer', { iss: 'https://issuer.example.test' }],
  ['another audience', { aud: 'another-client' }],
  ['another owner email', { email: 'someone-else@example.test' }],
  ['a domain-only match', { email: 'owner@example.test.attacker.invalid' }],
  ['an unverified email', { email_verified: false }],
  ['string true instead of verified boolean', { email_verified: 'true' }],
  ['a missing email', { email: undefined }],
  ['a missing subject', { sub: undefined }],
  ['an empty subject', { sub: '' }],
  ['a different nonce', { nonce: 'other-login-nonce' }],
  ['a missing nonce', { nonce: undefined }],
  ['an expired token', { exp: now - 60 }],
  ['an old login token', { iat: now - 420, exp: now + 300 }],
  ['a token issued in the future', { iat: now + 120, exp: now + 600 }],
];
for (const [name, claims] of badClaims) test(`Google verification rejects ${name}`, () => rejects(claims));
test('Google verification rejects a valid-looking token signed by an unrelated key', async () => {
  const other = await generateKeyPair('RS256');
  await assert.rejects(async () => verifyGoogle(await token({}, other.privateKey), nonce, env, keys));
});
test('Google verification rejects an unsigned token', async () => {
  const header = Buffer.from(JSON.stringify({ alg: 'none' })).toString('base64url');
  const payload = Buffer.from(JSON.stringify(baseline)).toString('base64url');
  await assert.rejects(() => verifyGoogle(`${header}.${payload}.`, nonce, env, keys));
});
test('Google verification rejects HMAC substitution with equivalent identity claims', async () => {
  const jwt = await new SignJWT(baseline).setProtectedHeader({ alg: 'HS256' }).sign(new TextEncoder().encode('synthetic-signing-secret-fixture-32bytes'));
  await assert.rejects(() => verifyGoogle(jwt, nonce, env, keys));
});
test('Google verification rejects malformed JWT input', () => assert.rejects(() => verifyGoogle('not-a-token', nonce, env, keys)));

const session = { email: env.OWNER_EMAIL, subject: 'fictional-google-subject', expiresAt: now + 3600 };
test('Session remains valid within its fixed 24-hour grant', () => assert.equal(validSession(session, env, now), true));
test('Session permits the exact 24-hour upper boundary', () => assert.equal(validSession({ ...session, expiresAt: now + 86400 }, env, now), true));
for (const [name, props] of [
  ['absent identity', undefined],
  ['null identity', null],
  ['missing owner', { subject: session.subject, expiresAt: session.expiresAt }],
  ['another email', { ...session, email: 'other@example.test' }],
  ['empty subject', { ...session, subject: '' }],
  ['missing subject', { email: env.OWNER_EMAIL, expiresAt: session.expiresAt }],
  ['expiration at the current second', { ...session, expiresAt: now }],
  ['past expiration', { ...session, expiresAt: now - 1 }],
  ['expiration beyond 24 hours', { ...session, expiresAt: now + 86401 }],
  ['string expiration', { ...session, expiresAt: String(now + 3600) }],
  ['infinite expiration', { ...session, expiresAt: Infinity }],
  ['NaN expiration', { ...session, expiresAt: NaN }],
]) test(`Session rejects ${name}`, () => assert.equal(validSession(props, env, now), false));

test('Bridge HMAC authenticates the exact request bytes with a UTF-8 secret', async () => {
  const secret = 'a'.repeat(64);
  const body = JSON.stringify({ name: 'missionx_status', arguments: {}, fixture: '庭 🌿' });
  const before = Math.floor(Date.now() / 1000);
  const headers = await bridgeHeaders(secret, body);
  const timestamp = headers['x-missionx-time'];
  const requestNonce = headers['x-missionx-nonce'];
  assert.match(timestamp, /^\d+$/);
  assert.ok(Number(timestamp) >= before && Number(timestamp) <= Math.floor(Date.now() / 1000));
  assert.match(requestNonce, /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/);
  const signed = `${timestamp}\n${requestNonce}\n${body}`;
  const expected = createHmac('sha256', secret).update(signed, 'utf8').digest('hex');
  assert.equal(headers['x-missionx-signature'], expected);
  assert.notEqual(expected, createHmac('sha256', Buffer.from(secret, 'hex')).update(signed).digest('hex'), 'hex characters are key bytes, not decoded hex');
  assert.notEqual(expected, createHmac('sha256', secret).update(signed + ' ').digest('hex'));
  assert.notEqual(expected, createHmac('sha256', 'b'.repeat(64)).update(signed).digest('hex'));
});
test('Bridge signatures give every call a fresh nonce', async () => {
  const secret = 'c'.repeat(64);
  const body = '{"name":"missionx_status","arguments":{}}';
  const a = await bridgeHeaders(secret, body);
  const b = await bridgeHeaders(secret, body);
  assert.notEqual(a['x-missionx-nonce'], b['x-missionx-nonce']);
  assert.notEqual(a['x-missionx-signature'], b['x-missionx-signature']);
});
