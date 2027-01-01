# Questions

**Do I need the cloud?**
No. The window features, search, sets and clear voice requests run on the Mac. A model is asked about unclear requests, screen tasks, some chains, website spelling and app tips, and it can be a server on your Mac or Apple's own model. Check which one is in use: see the next question. The remote part is optional.

**If I have never chosen a model, where do unclear requests go?**
To a model server on this Mac while one answers with a single model, and to GPT-6 Luna through Codex at any other time. Choose **Local model** or **Apple on-device model** in the menu if requests must never go to the cloud. See [Choose a model](models.md).

**Is my screen streamed anywhere?**
No. There is no live screen stream. A chat can get one picture of a window, or the picture and text of an allowed app's window at each App Control look, and only when you have switched that on.

**Can a chat unlock my Mac?**
No. No tool unlocks or wakes it. With Away Mode on, **Keep awake for 1 hour** in its panel stops idle sleep for a while.

**Can I approve steps from my phone?**
Not yet. That is planned. Today risky steps wait for a click at the Mac.

**Which chat apps work?**
Claude, and ChatGPT on the plans where OpenAI allows custom servers. See [Connect a chat client](remote-access.md#connect-a-chat-client). Any other app must support remote MCP over Streamable HTTP with OAuth and S256 PKCE.

**Is it in the Mac App Store?**
No. The App Store’s sandbox blocks the Accessibility control that MissionX needs. Download it from the [releases page](https://github.com/neospark-sol/MissionX/releases/latest) instead.

**What does it cost?**
MissionX is free under the MIT licence. Using it at the Mac costs nothing, unless you choose a paid cloud model. Remote access needs a domain name, which you pay for. The Cloudflare parts fit in its free plan for one person’s use. See [What it costs](deploy.md#what-it-costs).

**macOS keeps asking for permissions after I rebuild.**
Sign with your own identity and keep the same bundle ID. See [Getting started](getting-started.md#keep-your-permissions-across-rebuilds).

**Does it work on an Intel Mac?**
`UNIVERSAL=1 ./build.sh` builds for both Apple silicon and Intel. It has been tested on Apple silicon only.

**A request stopped for review. Why?**
MissionX stops when a request is risky, unfinished or unclear, or when the model cannot be reached or answers in the wrong shape. Edit the text and send it again.

**Can I use it in a language other than English?**
The menu bar window tools work with any window titles. Voice recognition, the Office guides, command chains and App Control expect English.

**Where do I report a bug?**
Open an issue. For a security problem, follow [SECURITY.md](../SECURITY.md) instead.
