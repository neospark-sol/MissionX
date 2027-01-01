# Deploy your own server

This guide connects your Mac to a chat app such as Claude. You need it only if you want to ask your Mac for things from somewhere else. Everything MissionX does at the Mac works without it.

You do not need to have used Cloudflare or Google Cloud before. Follow the steps in order, and check what you see after each one. Commands go in the Terminal app: paste one, press Return, and wait for it to finish.

The screen names below were checked against the Cloudflare, Google, Claude and ChatGPT help pages on 1 January 2027. These companies rename buttons now and then, so look for the nearest match.

## How it fits together

```text
Chat app  →  your server (a Cloudflare Worker)  →  your Cloudflare Tunnel  →  MissionX on your Mac
```

- The **Worker** is a small program that runs in your own Cloudflare account. It checks who is asking.
- The **tunnel** is a private line from Cloudflare to your Mac. Your Mac opens it from the inside, so you do not change your router.
- **Google sign-in** proves that it is you. Only the one Google account you name can connect a chat app.
- A **private key**, kept on the Mac and in the Worker, signs every request between the two.

## What you need

- MissionX installed in your Applications folder and working. See [Getting started](getting-started.md).
- A domain name, such as `example.com`, that you own. Your server gets an address on it, such as `mac.example.com`.
- A free [Cloudflare account](https://dash.cloudflare.com/sign-up).
- A Google account.
- [Node.js](https://nodejs.org) 22 or newer. Check with `node --version`.
- [Homebrew](https://brew.sh), which Cloudflare’s own instructions use to install the tunnel program.
- A copy of this repository. The server code is in it, even if you downloaded the app:

  ```sh
  cd ~
  git clone https://github.com/neospark-sol/MissionX.git
  cd MissionX
  ```

  This puts a folder named `MissionX` in your home folder. This guide calls it “the `MissionX` folder”. To go back to it later, run `cd ~/MissionX`.

  If the Mac offers to install the command line developer tools, accept, then run the two lines again.

### What it costs

| Part | Price on 1 January 2027 |
| --- | --- |
| Domain name | **You pay for this**, usually once a year. The price depends on the name and the seller |
| Cloudflare Worker | Free plan: [100,000 requests a day, 10 milliseconds of processor time each](https://developers.cloudflare.com/workers/platform/pricing/) |
| Cloudflare KV, which stores sign-ins | Free plan: [100,000 reads and 1,000 writes a day, and 1 GB](https://developers.cloudflare.com/kv/platform/pricing/) |
| Cloudflare Tunnel | [Included in the $0 plan](https://www.cloudflare.com/plans/zero-trust-services/) |
| Cloudflare Workers VPC, which joins the Worker to the tunnel | [Free while it is in beta](https://developers.cloudflare.com/workers-vpc/reference/pricing/). Cloudflare can change this when the beta ends |
| Google sign-in | Google’s set-up pages list no charge for it |
| MissionX | Free |

On the free plan, going over a daily limit gives errors until the next day (midnight UTC). It does not start a bill. Your chat app may need a paid plan of its own.

## 1. Make the private key

In the `MissionX` folder you cloned, run:

```sh
./scripts/setup-remote.sh key
```

You should see “Made a new private key”. The key itself is never shown, and you never need to read it. The script does not replace a key that is already there.

Quit MissionX from its menu bar icon and open it again. Then run:

```sh
lsof -nP -iTCP:18741 -sTCP:LISTEN
```

You should see a line with `MissionX` and `127.0.0.1:18741`. That address can be reached only from this Mac. The MissionX menu now also shows **Away Mode…** and **Pause Remote Control**.

**Nothing printed?** Open the MissionX menu. If it says **Start Remote Control**, choose it. If neither line is there, MissionX found no key for its bundle ID: see [Troubleshooting](#troubleshooting).

## 2. Put your domain on Cloudflare

Skip this if your domain is already in your Cloudflare account and marked **Active**.

- **To buy a new domain:** in the [Cloudflare dashboard](https://dash.cloudflare.com), open **Register domains**, search for a name and complete the purchase. It is ready to use on Cloudflare straight away. Auto-renew is on by default.
- **To use a domain you bought elsewhere:** open **Domains**, choose **Onboard a domain**, type the domain, and choose the **Free** plan. Check that the list of DNS records matches what you have today, especially those for email. Cloudflare then shows two nameservers. Sign in to the company that sold you the domain and replace its nameservers with those two. If DNSSEC is on there, turn it off first. Wait until Cloudflare shows the domain as **Active**. This can take some hours.

Now pick an address on the domain that nothing uses yet, such as `mac.example.com`. Do not create a DNS record for it. Cloudflare makes one when you deploy.

## 3. Make the tunnel

1. Open the [Workers VPC tunnels page](https://dash.cloudflare.com/?to=/:account/workers/vpc/tunnels) in the Cloudflare dashboard and choose the **Tunnels** tab.
2. Choose **Create**, type a name such as `missionx-mac`, and choose **Save tunnel**.
3. Choose **macOS** and your Mac’s chip. The page shows the commands for your Mac. They install a program called `cloudflared` and start it with a long code that belongs to your tunnel. They look like this:

   ```sh
   brew install cloudflared
   sudo cloudflared service install <the long code from the page>
   ```

4. Run them in Terminal. `sudo` asks for your Mac password, and nothing appears while you type it. Treat the long code like a password: anyone who has it can run your tunnel. Terminal keeps the line in its history, in the file `~/.zsh_history`, so delete it from there if other people can use your account on this Mac. If the code is ever seen by someone else, [replace it](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/configure-tunnels/remote-tunnel-permissions/).
5. Go back to the page and wait until it says the tunnel is connected, or **Healthy**.

With `sudo`, the tunnel starts by itself whenever the Mac starts. You do not need to add a public hostname, a route or a published application to it.

**Already run a tunnel on this Mac?** You can use it again. It needs `cloudflared` 2025.7.0 or newer (`cloudflared --version`).

## 4. Connect Terminal to Cloudflare

Cloudflare’s command line tool is called Wrangler. `npx` downloads it for you, and may ask “Ok to proceed?” the first time. Press Return.

```sh
npx wrangler@4 login
```

A browser page opens. Approve the request. Then check:

```sh
npx wrangler@4 whoami
```

You should see your account’s name.

## 5. Make the two Cloudflare parts

Run these in the `MissionX` folder. Keep a note of the two IDs they print. You need them in step 7.

**The VPC service**, which points at MissionX through the tunnel. First find the tunnel’s ID:

```sh
npx wrangler@4 tunnel list
```

Then put that ID in place of `<tunnel-id>`:

```sh
npx wrangler@4 vpc service create missionx-mac --type http --tunnel-id <tunnel-id> --ipv4 127.0.0.1 --http-port 18741
```

It prints the **service ID**: five groups of letters and numbers joined by hyphens. To see it again later, run `npx wrangler@4 vpc service list`. The line should show `HTTP:18741` and `127.0.0.1`.

**The KV namespace**, where the server keeps sign-ins:

```sh
npx wrangler@4 kv namespace create missionx-oauth
```

It prints an **id** of 32 letters and numbers. If it offers to add it to a configuration file, answer no. To see it again, run `npx wrangler@4 kv namespace list`.

## 6. Set up Google sign-in

This makes the “Sign in with Google” button work on your server. Google tells the server only your name, email address and picture. It gives no access to your Gmail or files.

**Make a project**

1. Open [Create a project](https://console.cloud.google.com/projectcreate) and sign in.
2. In **Project name**, type `MissionX`. Leave **Location** as it is.
3. Choose **Create**, and wait until the project is ready. Check that `MissionX` is the project named at the top of the page.

**Fill in the consent screen**

4. Open [Google Auth Platform](https://console.cloud.google.com/auth/overview) and choose **Get started**.
5. **App information:** type `MissionX` as the app name and choose your own address as the support email. Choose **Next**.
6. **Audience:** choose **External**. Choose **Next**. (**Internal** works only for a Google Workspace organisation.)
7. **Contact information:** type your email address. Choose **Next**.
8. **Finish:** read and tick the policy agreement, choose **Continue**, then **Create**.

**Add yourself as a test user**

9. Choose **Audience** on the left. Leave the publishing status as **Testing**.
10. Under **Test users**, choose **Add users**, type the Google address you will sign in with, and choose **Save**.

**Make the web client**

11. Choose **Clients** on the left, then **Create client**.
12. For **Application type**, choose **Web application**. Type any name, such as `MissionX server`.
13. Under **Authorised JavaScript origins**, add your server’s address with `https://` and nothing after it:

    ```text
    https://mac.example.com
    ```

    No slash at the end, no `/mcp`. Leave **Authorised redirect URIs** empty.
14. Choose **Create**.
15. Copy the **Client ID**. It ends in `.apps.googleusercontent.com`. You can find it again by opening the client from the **Clients** list.

If Google also shows a **client secret**, ignore it. MissionX does not use one, so do not copy it anywhere.

Google says changes here can take from five minutes to a few hours to work.

## 7. Write your settings

In the `MissionX` folder, run:

```sh
./scripts/setup-remote.sh config
```

It asks for six things:

| Question | Where it comes from |
| --- | --- |
| A name for your server | You choose, such as `missionx-remote` |
| Its web address | Step 2, such as `mac.example.com`, without `https://` |
| The KV namespace ID | Step 5 |
| The VPC service ID | Step 5 |
| The Google client ID | Step 6 |
| The one Google account that may connect | The address you added as a test user |

It writes three files to a private folder outside the source code, `~/Library/Application Support/<bundle-id>/`, and prints the commands for the next step with your own folder in them. Nothing is sent anywhere yet.

## 8. Deploy

First install and test the server code:

```sh
cd ~/MissionX/Remote
npm ci --ignore-scripts
npm test
```

The last lines should say `fail 0`. Then run the two lines that the script printed. For the downloaded app they are:

```sh
cd "$HOME/Library/Application Support/au.com.neospark.MissionX"
npx wrangler@4 deploy --config wrangler.jsonc --secrets-file secrets.json --no-autoconfig && rm secrets.json
```

You should see `Uploaded`, `Deployed` and your own address. The end of the second line deletes the temporary copy of the secrets, and only after the deploy has worked. If the deploy fails, fix the problem and run the same line again.

## 9. Check that it works

Put your own address in place of `mac.example.com`. Cloudflare may need a few minutes to make the certificate for a new address.

1. The server refuses strangers:

   ```sh
   curl -s -o /dev/null -w '%{http_code}\n' -X POST https://mac.example.com/mcp
   ```

   You should see `401`.

2. The server knows its own address:

   ```sh
   curl -s https://mac.example.com/.well-known/oauth-protected-resource/mcp
   ```

   You should see your address, followed by `/mcp`, in the reply.

3. Google sign-in and the line to your Mac both work: open `https://mac.example.com/away` in a browser and sign in with your Google account. You should see **Your Mac, within reach.** and the state of your Mac. If Away Mode is off, the page says so. That is fine.

Now [connect your chat app](remote-access.md#connect-a-chat-client).

To use the phone page as well, choose **Away Mode…** in the MissionX menu and switch it on. The panel shows a QR code for your phone. The code holds only the web address and gives no access by itself. See [Away Mode](away-mode.md).

## Troubleshooting

| What you see | What to do |
| --- | --- |
| The `lsof` command prints nothing | Quit and reopen MissionX. Check that the menu does not say **Start Remote Control**. Check that the key is in the folder for your app’s bundle ID. The downloaded app uses `au.com.neospark.MissionX`. An app you built uses `org.missionx.MissionX` unless you chose another. Add `--bundle-id <id>` to the script to name it yourself |
| “a key already exists” or “server settings already exist” | The script never replaces them. To start again, move the old file out of the folder first. A new key must also go to the server: see [Change the key](#change-the-key) |
| `npx: command not found` | Install Node.js, then open a new Terminal window |
| The tunnel is **Inactive** or **Down** | Run the install command from the tunnel’s page again. Some office and hotel networks block it: it needs outgoing UDP on port 7844 |
| Deploy error `10196` | Your Cloudflare sign-in may not use VPC services. Run `npx wrangler@4 logout`, then `npx wrangler@4 login`. In a shared account, ask its owner for the **Connectivity Directory Admin** role |
| Deploy says the address already has a DNS record | Choose another address, or delete that record in Cloudflare under **DNS** if nothing uses it. Then, in the private folder, run `rm wrangler.jsonc secrets.json away.url`, run `config` again and change the address in Google as well. Leave `remote.key` where it is |
| `404` instead of `401` | The address you typed is not the one in your settings. Check for a spelling mistake or a missing part |
| `curl` reports a certificate or host error | The address is new. Wait a few minutes and try again |
| The Google button does not appear, or Google says the origin is not allowed | The address in **Authorised JavaScript origins** must match yours exactly, with `https://` and no slash at the end. Then allow time for Google’s change to work |
| Google says access is blocked | Add your address under **Audience**, **Test users** |
| “MissionX could not authorize this request” | Sign in with the same Google account you gave the script, and start again from the chat app |
| The server answers but the Mac is not available | Is the Mac awake, with MissionX open and not paused? Is the tunnel **Healthy**? Does the `lsof` command show a line? If all three are right, the two keys may differ: see [Change the key](#change-the-key) |
| Error 1102 | The Worker used more processor time than the free plan allows. Try again. If it keeps happening, see Cloudflare’s [Workers prices](https://developers.cloudflare.com/workers/platform/pricing/) |

The tunnel’s own messages are in `/Library/Logs/com.cloudflare.cloudflared.err.log`.

## Update the server

When a new version changes the server, get the new code and deploy it again. Your settings and secrets are kept.

```sh
cd ~/MissionX
git pull
cd Remote
npm ci --ignore-scripts
cd "$HOME/Library/Application Support/au.com.neospark.MissionX"
npx wrangler@4 deploy --config wrangler.jsonc --no-autoconfig
```

If you cloned the code somewhere else, use that folder in the first line. If you built the app yourself, use its bundle ID in place of `au.com.neospark.MissionX`.

## Change the key

Do this if the key may have been seen by someone else. Clear the Away Mode inbox first, because it is locked with the old key.

```sh
cd "$HOME/Library/Application Support/au.com.neospark.MissionX"
mv remote.key old-key
```

Run `./scripts/setup-remote.sh key` in the `MissionX` folder. Then, back in the private folder, give the new key to the server:

```sh
npx wrangler@4 secret put BRIDGE_KEY --config wrangler.jsonc < remote.key
rm old-key
```

Quit MissionX and open it again. The old key works until you do.

## Remove the server

1. In the MissionX menu, choose **Pause Remote Control**.
2. Remove MissionX from each chat app you connected.
3. In the private folder, run `npx wrangler@4 delete --config wrangler.jsonc`.
4. In the Cloudflare dashboard, delete the VPC service and the KV namespace. If you made the tunnel only for MissionX, delete it too, and run `sudo cloudflared service uninstall` to remove it from the Mac. If anything else uses that tunnel, leave both alone.
5. In Google Auth Platform, delete the client, or shut down the project.
6. Delete `remote.key`, `wrangler.jsonc` and `away.url` from the private folder, then quit and reopen MissionX.

## Without the script

The script only saves typing. To do the same by hand, use the bundle ID of your app:

```sh
folder="$HOME/Library/Application Support/au.com.neospark.MissionX"
mkdir -p "$folder" && chmod 700 "$folder" && cd "$folder" &&
  (umask 077; set -o noclobber; openssl rand -hex 32 > remote.key)
```

Each part runs only if the one before it worked. `noclobber` makes the last one fail if a key is already there. MissionX ignores a key file that other people can read, so its mode must be 0600.

Copy [`Remote/wrangler.example.jsonc`](../Remote/wrangler.example.jsonc) into the same folder as `wrangler.jsonc`, never into the source code, and replace each value that starts with `your`. Then make `secrets.json` beside it, also with mode 0600:

```json
{
  "ORIGIN": "https://mac.example.com",
  "OWNER_EMAIL": "you@example.com",
  "GOOGLE_CLIENT_ID": "1234567890-abc123.apps.googleusercontent.com",
  "BRIDGE_KEY": "the 64 characters in remote.key"
}
```

Put `https://mac.example.com/away` in a file named `away.url` if you want the QR code for your phone. Then go on from [Deploy](#8-deploy).

---

Next: [connect a chat app](remote-access.md#connect-a-chat-client). Read the [safety model](safety.md) before you turn on anything that is off by default.
