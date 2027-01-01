# Remote access

An optional remote [MCP](https://modelcontextprotocol.io) server lets a chat client you approve ask your Mac for things. It is not needed for anything you do at the Mac. First [deploy your own server](deploy.md), then connect a chat client to it.

## Connect a chat client

You need the address of your server with `/mcp` at the end, such as `https://mac.example.com/mcp`. Opening it in a browser shows an error. That is expected: only a chat app can use it.

The screen names below were checked on 1 January 2027.

### Claude

1. On a computer, open [claude.ai/customize/connectors](https://claude.ai/customize/connectors).
2. Choose **+ Add**, then **Add custom connector**.
3. Paste your address, ending in `/mcp`, and choose **Continue**. Name it `MissionX`.
4. For **Sign-in method**, choose **OAuth**. Leave the rest as Claude suggests. If Claude cannot sign in later, remove the connector and add it again with **Automatic registration (DCR)**.
5. Choose **Add**, then **Connect** if Claude asks.
6. Your own server’s page opens: **Connect this app for 24 hours?** Check that access will go to a Claude address. Sign in with Google and choose **Allow for 24 hours**.
7. In a chat, choose **+**, then **Connectors**, and switch MissionX on. Ask “Check MissionX status.”

Claude’s free plan allows one custom connector. In a Team or Enterprise account, an owner adds it in **Organization settings**, then you choose **Connect**. Your colleagues may see MissionX in the list, but your server lets in only the one Google account you named. Claude uses the same connectors in its phone apps.

### ChatGPT

OpenAI’s help page offers custom servers to **Business, Enterprise and Edu** accounts, on the ChatGPT website. It does not list Plus, Pro or the free plan. In those accounts an owner or admin may have to do this.

1. Open [chatgpt.com/plugins](https://chatgpt.com/plugins).
2. Choose the plus button, then **Add custom MCP server**.
3. Type `MissionX` as the name. Under **Connection**, paste your address ending in `/mcp`. Choose OAuth if it asks how to sign in.
4. Read the warning, tick **I understand and want to continue**, and choose **Create as a plugin**.
5. When your server’s page opens, check where access will go, sign in with Google and choose **Allow for 24 hours**.
6. Start a new chat, type **@**, choose MissionX and ask “Check MissionX status.”

### Another chat app

It must support remote MCP over Streamable HTTP, with OAuth and S256 PKCE. Give it the same address.

### After you connect

- Only the Google account you named can allow a chat app. MissionX never asks for access to your Gmail.
- Each sign-in lasts 24 hours at most. After that, connect again from the chat app.
- To disconnect one app, remove MissionX in that app: in Claude, from the connector’s menu, and in ChatGPT, in **Settings**, **Plugins**. To cut off every app at once, choose **Pause Remote Control** in the MissionX menu.
- If it does not connect, see [Troubleshooting](deploy.md#troubleshooting).

## Talking to your Mac

In a voice conversation, four tools keep the exchange short. Most replies carry a `spoken` sentence written to be read aloud. It restates only what the Mac reported.

| Say something like | Tool | What happens |
| --- | --- | --- |
| “Open Teams.” “In Teams, open my calendar.” “In Calculator, switch to scientific and show the sidebar.” | `missionx_do` with `app` and an optional `request` | The Mac finds the app by its everyday name and picks the route: open it, run one built-in navigation action, or start a screen task. A request that says more than one known action always takes the screen route, so nothing is skipped. If two apps match the name, it asks which one. |
| “What happened?” “Did that finish?” “What is waiting?” | `missionx_activity` | Lists the orders from the last 24 hours with their current state, newest first, and any queued requests. No IDs are needed. Works on a locked Mac in Away Mode, where it shows only the order text and last state. The list lives in memory and resets when MissionX restarts. |
| “Is my Mac OK?” | `missionx_status`, `missionx_health` | Reachability, lock state, battery, storage, temperature and uptime. |
| “Find the Maple Yard budget.” “Open it.” | `missionx_find`, then `missionx_open_found` or `missionx_focus` | Searches open windows by app name and title, and file names through Spotlight. Results expire after five minutes. Familiar document and media types open in their default app. Anything else is shown in Finder. |
| “How is my Mac doing?” | `missionx_health` | Adds processor load, memory used and memory pressure, and network state to the power, disk and thermal summary. On an unlocked Mac it also names the busiest apps. Needs Away Mode health checks, as before. |
| “Is my Mac online? Is WARP on?” | `missionx_network` | Reports what macOS says about the connection and whether Cloudflare WARP is connected. It is not a speed or reachability test. |
| “Turn WARP on.” | `missionx_warp` | Asks Cloudflare WARP to connect or disconnect. Off until you choose **Allow WARP Control from Chats**. The link to the Mac may drop for a few seconds, so the chat is told to check the network afterwards. |
| “Show me the Calculator window.” | `missionx_list_windows` or `missionx_find`, then `missionx_window_image` | Sends one picture of one window you name. Off until you choose **Allow Window Screenshots to Chats**. |
| “Unlock advanced features”, with your two values. “Lock them again.” | `missionx_unlock`, `missionx_lock` | Unlocks the tools below for a short time, or locks them again. Off until you choose **Allow Advanced Features from Chats**. |
| “Open OzBargain in Chrome and search for Hisense TV.” | `missionx_open_website`, then `missionx_approve_step` | The chat gets the checked address and browser, reads them to you, and opens the site after you say yes. |
| “Open the Marketing channel in Teams.” | `missionx_open_place`, then `missionx_approve_step` | The same two steps, for a place you saved in **My Places**. |
| “In TextEdit, select all then make it bold.” | `missionx_chain`, `missionx_step_status`, then `missionx_approve_step` | The chat gets the list of steps, reads it to you, and runs it after you say yes. |
| “Which places have I saved?” | `missionx_list_places` | Lists the names in **My Places**, with the kind and app of each. Never an address. |
| “How far is it?” “Stop that.” | `missionx_step_status`, `missionx_cancel_step` | Reports the state of a step, or cancels it. Steps already pressed are not undone. |

A screen task that is still running returns its `id`. `missionx_screen_status` accepts `waitSeconds` up to 10, so the Mac holds the reply until the task settles instead of being polled. A step that needs **Press once** still waits for someone at the Mac, even while advanced features are unlocked.

File search from chats sends matching file names and folders to the chat provider. File contents are never searched for a chat, and no chat can supply a path. Switch it off with **Allow File Search from Chats** in the menu bar. Open windows are still searched when it is off.

## Everyday remote tools

Start with “Check MissionX status.” Then try “List my open apps”, “List the windows in Safari” or “Focus the second Safari window you just listed.” If a window changes or its ID expires, list the windows again. Window IDs last five minutes at most and refresh when you list that app again.

| Available remotely | What happens |
| --- | --- |
| Orders by voice | `missionx_do`, `missionx_activity`, `missionx_find` and `missionx_open_found`, described in [Talking to your Mac](#talking-to-your-mac). All but `missionx_activity` require an unlocked Mac. |
| Advanced features | `missionx_unlock`, `missionx_lock`, `missionx_open_website`, `missionx_open_place`, `missionx_list_places`, `missionx_chain`, `missionx_step_status`, `missionx_approve_step` and `missionx_cancel_step`, described in [Advanced features from a chat](advanced-features.md). Off by default. All require an unlocked Mac (locking the Mac already ends an unlock), and the website, place, chain and step tools also need advanced features unlocked for that chat app. |
| App Control | `missionx_control_start`, `missionx_look`, `missionx_act`, `missionx_choose_file` and `missionx_control_stop`, described in [App Control from chats](app-control.md). Off by default. All need an unlocked Mac, advanced features unlocked for that chat app, and an app you ticked. |
| App Library | Search by name or identifier with `missionx_app_catalog`. Use a specific query to see actions. An empty query returns an inventory of up to 300 apps. |
| App Help | Ask `missionx_app_help` for a task with an exact app ID. Inspect the excerpts and supported navigation actions. Search is read-only. |
| Open and navigate | Use `missionx_launch_app` with the app ID or `missionx_app_action` with the app ID and a supported action ID. Both may bring an app forward. All four App Library tools require an unlocked Mac. |
| Screen tasks | Use `missionx_screen_task` with `appId` and a single-line `task` up to 300 UTF-8 bytes. Poll `missionx_screen_status` with the returned `id`, passing `waitSeconds` 10 or waiting about three seconds between polls. Check individual step results. A pending review requires someone on the Mac. Both tools require an unlocked Mac. |
| Office guides, review Office | Search the guide index with `missionx_office_guides`. Use a returned ID with `missionx_review_office` to display the guide on an unlocked Mac. Only create guides take optional draft title and content. This review tool cannot save files or send clicks. |
| Save new Office files | Use `missionx_save_office` with a create guide ID, title and content. Send plain text for Word, CSV or TSV for Excel (literal values), or one heading and subtitle separated by a vertical bar per line for PowerPoint. Titles are limited to 160 UTF-8 bytes and content to 10,000. MissionX chooses the extension and numbers duplicates. A successful response includes the new file path. |
| Health, queue, cancel queued | Ask for system health or queue one named app or set (workspace) for review. Use the returned request ID to cancel. The MCP client cannot approve queued requests. |
| Status, list apps, list windows | Shows the version and Accessibility status, app names and counts, or titles for a single named app. |
| Focus, minimise, maximise | Acts on one current window ID. A request may fail if the app or desktop has changed. |
| List workspaces, review a workspace, request a close | A workspace is a window set. Returns set names and counts. Restoration and closing require confirmation on the Mac. |

**Remote on** or **Away on** means the Mac is listening for authorised tool requests. It does not indicate that a particular client is connected. To disconnect the Mac, choose **Pause Remote Control** in the MissionX menu. This persists across restarts. Pausing does not revoke existing chat authorisations. Disconnect the integration in your chat client to revoke its grant. Grants expire 24 hours after Google sign-in, including when the client refreshes tokens. Start a fresh sign-in to reconnect.

The chat provider and Cloudflare process requested tool arguments and results. These can include installed app names and identifiers, help searches and excerpts, saved AI tips, window titles, saved set names, names in My Places while advanced features are unlocked, Office guide queries and draft text you choose to send through chat. Treat names as potentially sensitive and untrusted. Screen requests can initiate a local window scan and share the task, filtered choices and help with the AI model chosen on the Mac. The chat receives step results. The remote tools can never use the microphone or run shell commands. They cannot open a website, or approve a website, saved place or command chain, unless you turn on **Allow Advanced Features from Chats** and unlock it. They can never approve any other local review. When you use advanced features, your two values, the requests and the checked plans also pass through the chat provider and Cloudflare. They cannot retrieve screenshots unless you turn on **Allow Window Screenshots to Chats**, or **Allow App Control from Chats** for the apps you ticked. App Control also sends the text and field contents of the window it works in. Pausing Remote Control leaves the local assistant available.

## What you see on the Mac, and what a chat may see

Each order from a connected chat shows a short notice in the top right corner of the Mac: what was asked and how it ended. It never takes focus and hides after a few seconds. Turn it off with **Show Chat Orders on Screen**.

Four abilities are off until you turn them on in the menu bar:

<img src="images/menu-chat-switches.png" alt="The lines of the MissionX menu that control what a chat may do, with the four chat permissions off" width="344">

- **Allow Window Screenshots to Chats.** When you ask, MissionX sends one picture of one window you name to the chat. The picture travels through Cloudflare to the chat provider with whatever that window shows, so leave this off when sensitive work is on screen. The whole screen is never sent, nothing is sent from a locked Mac, known password managers and system security apps are refused, and a notice appears on the Mac every time, even if order notices are off. Screen tasks and Office scans are unchanged: their screenshots still stay on the Mac.
- **Allow WARP Control from Chats.** Lets a chat ask Cloudflare WARP to connect or disconnect. Changing WARP changes how this Mac reaches the internet, so the chat's own link can drop for a few seconds. MissionX replies before it makes the change and records the outcome in the activity list.
- **Allow Advanced Features from Chats.** Lets a chat that you unlock open a website, open a saved place or run a command chain with no one at the Mac. The switch alone unlocks nothing. See [Advanced features from a chat](advanced-features.md).
- **Allow App Control from Chats.** Lets a chat that you unlock see the windows of the apps you tick, and click and type in them. See [App Control from chats](app-control.md).
