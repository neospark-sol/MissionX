# Deploy your own server

The server is a small Cloudflare Worker that reaches your Mac through your own Cloudflare Tunnel. You run it in your own Cloudflare account. You need a domain in that account, a Google account to sign in with, Node.js 22 or newer and Wrangler 4. Check Cloudflare’s current plans and prices for Workers, KV, Tunnel and VPC services before you start.

1. Install the app with your chosen bundle ID. Use a private directory outside your checkout for deployment settings and secrets. Under `~/Library/Application Support/<bundle-id>/`, create a new `remote.key` file containing a cryptographically random 32-byte value encoded as 64 lowercase hexadecimal characters. Use an owner-only directory and file mode 0600 for the key. Never overwrite an existing key unless rotating it on both sides. Quit and reopen MissionX. Check that only `127.0.0.1:18741` is listening.
2. Configure a [Cloudflare VPC service](https://developers.cloudflare.com/workers-vpc/configuration/vpc-services/) on a Cloudflare Tunnel running on that Mac, with a fixed HTTP target of `127.0.0.1:18741`. Leave the local port private. Create a dedicated Workers KV namespace for OAuth. Choose an unused HTTPS hostname in a zone you control.
3. Set up a [Google Identity web client](https://developers.google.com/identity/gsi/web/guides/get-google-api-clientid). Use the exact HTTPS origin as its authorised JavaScript origin. For a private test app, add only your intended account as a test user. This flow uses the Google sign-in button and checks a signed identity token, with no Google client secret on the Mac.
4. In `Remote/`, run `npm ci --ignore-scripts` and `npm test` with Node.js 22 or newer. Use authenticated Wrangler 4 with Workers VPC support. Copy [`Remote/wrangler.example.jsonc`](../Remote/wrangler.example.jsonc) to a file named `wrangler.jsonc` **outside** the checkout and replace the placeholders. The entry path is relative to that configuration file. It looks like this:

```json
{
  "name": "your-worker-name",
  "main": "relative/path/to/Remote/src/index.mjs",
  "compatibility_date": "2026-11-15",
  "compatibility_flags": ["nodejs_compat", "global_fetch_strictly_public"],
  "workers_dev": false,
  "preview_urls": false,
  "routes": [{"pattern": "your-host.example", "custom_domain": true}],
  "kv_namespaces": [{"binding": "OAUTH_KV", "id": "your-kv-id"}],
  "vpc_services": [{"binding": "MAC", "service_id": "your-vpc-service-id", "remote": true}],
  "observability": {"enabled": false}
}
```

5. Use a temporary owner-only JSON file outside the checkout for Wrangler secrets. Set `ORIGIN` to your HTTPS origin with no trailing slash, `OWNER_EMAIL` to one exact Google email address, `GOOGLE_CLIENT_ID` to the web client ID, and `BRIDGE_KEY` to the same 64 characters as the Mac key without any newline. From the private directory, run `wrangler deploy --config wrangler.jsonc --secrets-file secrets.json --no-autoconfig`. Remove the temporary secrets file after deployment. Keep the live Mac key private.
6. For a local QR code, save only the full HTTPS dashboard URL ending in `/away` in `away.url` beside the key file. Enable Away Mode in the Mac menu after linking the server. The QR code grants no access by itself.
7. Confirm that a `POST` to `/mcp` without a token receives 401 and that `/.well-known/oauth-protected-resource/mcp`, which is public, names your HTTPS endpoint. `/away` shows a sign-in page. Connect a trusted client and call `missionx_status`. If unavailable, check the Mac is unlocked, MissionX is running, the tunnel is healthy and both keys match. To retire a deployment, pause Remote Control, revoke clients, remove its Worker, dedicated bindings and Google client, then remove its local key. Preserve any shared tunnel.

---

Next: [connect a chat client](remote-access.md#connect-a-chat-client). Read the [safety model](safety.md) before you turn on anything that is off by default.
