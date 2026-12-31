# Safety model

This page says what a connected chat can do, what leaves your Mac, where a person has to approve, and what these protections do not cover.

## Who can connect

- Nothing remote runs until you set it up. MissionX listens only when a `remote.key` file exists, and then only on `127.0.0.1:18741`. Once it exists, MissionX starts listening at launch unless you chose **Pause Remote Control**.
- The only way in from outside is your own Cloudflare Worker and tunnel. See [Deploy your own server](deploy.md).
- Only the one Google account named in the server settings can approve a chat app. A sign-in lasts at most 24 hours.
- Each request from the server to the Mac is signed with the shared key, and the Mac refuses old, repeated or badly signed requests.
- The Mac has to be awake. Most tools also need it unlocked. No tool can unlock or wake it.

## What a connected chat can do

**As soon as it is connected**, while the Mac is unlocked, a chat can:

- list your apps and window titles, and focus, minimise or maximise a window;
- search open windows and file names, and open a found document or show it in Finder. Turn file search off with **Allow File Search from Chats**;
- open installed apps and run their built-in navigation actions;
- start a screen task. Known navigation and some Calculator buttons run on their own. Other presses wait for **Press once** on the Mac;
- show an Office guide, and ask you to review closing a window or restoring a set;
- read the shared order history: up to 30 recent orders from **every** connected chat, including task text and Office file titles. With Away Mode on, order text and last state can be read while the Mac is locked;
- check the Mac's status and network, and, with Away Mode health checks on, its health.

**Only after you turn something on:**

| Switch | What it adds |
| --- | --- |
| Allow Window Screenshots to Chats | Pictures of single windows. It stays on until you turn it off, and a connected chat can then ask for any listed window, again and again, with a notice on the Mac each time but no click from you. Unlike App Control, it does not check whether a password is showing |
| Allow WARP Control from Chats | Connect or disconnect Cloudflare WARP |
| Automatic Office saves (in the Away Mode panel) | Save new Office files to `~/MissionX Inbox` with no prompt |
| Away Mode | Health checks and a request inbox, also while the Mac is locked |
| Allow Advanced Features from Chats, then unlock in the chat | Open a website or saved place, or run a command chain, after your yes in the chat |
| Allow App Control from Chats, plus the apps you tick, plus an unlock | See and work in one allowed app at a time |

**Never:** use the microphone, run shell commands, read file contents when searching, choose a file by path, approve a request that waits for you at the Mac, or change which apps App Control may use.

## Approval steps

| Step | Who approves |
| --- | --- |
| Close, restart, force quit or act on a whole app's windows from a request | You, at the Mac |
| A screen task press outside known navigation | **Press once** at the Mac |
| A command chain you start at the Mac | **Do These Steps** at the Mac |
| A website or saved place you ask for at the Mac | **Open** at the Mac |
| Website, place or chain from an unlocked chat | Your yes in the chat. MissionX cannot check that the chat really asked you |
| App Control step that could send, delete, close, share, submit, upload, install or change something | **Press once** at the Mac |

Approving from your phone is **planned**, not built.

Not every change waits. In an allowed app, ordinary clicks, scrolling, typing into a text box and pressing Delete there run at once, so a chat can add to, replace or erase text in a document without asking. What waits is chosen by the step and by the names on screen. Allow only apps where that is acceptable.

## What is always refused

- In App Control: payments, passwords, passkeys, sign-in and anything named after them, password boxes, and the Apple menu.
- App Control cannot be given MissionX itself, or the terminals, script and shortcut runners, code editors, System Settings, password managers, other AI agent apps and remote desktop apps that it knows. It knows them by their bundle IDs, so a less common app of one of these kinds can be ticked. Do not allow one.
- In command chains: commands whose names say they quit, delete, erase, send, reply, buy, reset, revert, install, update, sign out or change an account. Chains from a chat refuse more words, listed in [Advanced features](advanced-features.md).

The full rules are in [App Control](app-control.md), [Advanced features](advanced-features.md) and the code: `Sources/ControlPolicy.swift`, `Sources/CommandIndex.swift` and `Sources/UnlockGate.swift`.

## What leaves the Mac

| Goes to | What | When |
| --- | --- | --- |
| Nowhere | Microphone audio, speech recognition, screen task screenshots | Always |
| The AI model in use | The request, a matched app name and navigation IDs | When plain rules cannot decide |
| The AI model in use | The task, filtered control names, earlier presses and app help excerpts | During a screen task |
| The AI model in use | Search words and an unknown site name, to check spelling | As soon as a website panel appears, before you choose **Open** or **Cancel** |
| The AI model in use | An app's name and bundle ID | When you choose **Learn with AI** |
| Your browser and the site | A website or saved place you approve | When you choose **Open** |
| Your chat provider, through Cloudflare | Tool requests and results: app names, window titles, set names, file names and folders, help excerpts | When a connected chat asks |
| Your chat provider, through Cloudflare | Window pictures, window text and field contents | Only with the screenshot or App Control switches on |

With a local server or Apple's model, what goes to the model stays on the Mac. **If you have never chosen a model and no local server is answering, the model in use is GPT-6 Luna through Codex, in the cloud**, when a signed-in Codex CLI is installed. Choose a local model or Apple's model if nothing may leave the Mac this way.

MissionX has no telemetry and no network updater.

## What stays on disk

MissionX saves no audio or search history. It saves no images, with one exception: App Control keeps a record of each step with a small picture of the window, for about 7 days, in a private folder. Sets store names, app and display identifiers, positions, salted hashes of window titles, window and process numbers and start times, but no titles. Saved places store a name and checked values such as a channel ID. MissionX also keeps your settings, the menu command lists it read from apps, any AI app tips you asked for, the encrypted Away Mode inbox, and, if you create them, Office files you asked it to save. A Jev API key, if you add one, is kept in a private file.

## Limits you should know

- **The unlock is not a strong lock.** It takes two values: a word you choose, kept in a private file, and a second value that is a simple check written in `Sources/UnlockGate.swift`. Anyone who reads the source can work out the second one. Both values pass through the chat provider and stay in your chat history. The real protection is the Google sign-in.
- **A chat can be misled.** A web page, message or document can contain text written to steer a chat. Reading each plan before you approve lowers the risk and does not remove it.
- **Word checks go by names.** An app chooses the names of its own menus and buttons. A command that loses work but does not say so in its name is not caught. Allow only apps you trust, and watch the banner.
- **English.** The refused words are English, so App Control and chains from a chat need a Mac whose first language is English.
- **Your own server is yours to protect.** Keep the Worker secrets and `remote.key` private. Anyone with the bridge key and a route to the Mac can call its tools.

Found a problem? See [SECURITY.md](../SECURITY.md).
