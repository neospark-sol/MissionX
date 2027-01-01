# MissionX

**Phone your machine.** MissionX is a Mac menu bar app that finds and organises your windows by voice or keyboard, and lets a chat app you approve ask your Mac to do things while you are away from it.

![MissionX: phone your machine. Ask from a chat app, keep the agent on your Mac, approve with care. Tap to approve on the phone is planned, not built.](docs/images/poster.png)

> The last panel of the picture, approving a step with a tap on your phone, is **planned**. It is not built yet.

## What it does today

- **Finds your work.** Search open windows, files and browser tabs from one box.
- **Organises windows.** Group windows from any apps into a set and bring them forward with one key, look through them as slides, or move an app to another desktop.
- **Takes spoken or typed requests.** “Show Chrome”, “Find a PDF for Alex in Downloads”, “Open the Marketing channel in Teams”.
- **Works inside apps, with your approval.** It can press menu items and buttons for a task you describe. Apart from known navigation and a few Calculator buttons, it waits for your approval.
- **Answers a chat app from anywhere, if you set that up.** You run a small server in your own Cloudflare account. Connected chats can check the Mac, find files and windows and open apps. Stronger abilities, such as saving new Office files or working inside an app, stay off until you switch them on.

The app is useful on its own. The remote part is optional.

## Download

You need a Mac running macOS 14 or later.

1. Download the `.dmg` file from the [latest release](https://github.com/neospark-sol/MissionX/releases/latest).
2. Open it and drag **MissionX** to **Applications**.
3. Open MissionX from Applications. It lives in the menu bar and has no Dock icon.
4. Choose **Open Accessibility Settings** and switch MissionX on.

Then press **Control-Option-X** to see your apps and windows, or **Control-Option-Space** to speak. The download is signed and checked by Apple. It has been tested on Apple silicon only. [Getting started](docs/getting-started.md) explains each permission.

## Build it yourself

You need Xcode as well. MissionX was last built and tested with Xcode 27.3 on macOS 27.3. Older versions of Xcode have not been checked.

```bash
git clone https://github.com/neospark-sol/MissionX.git
cd MissionX
./build.sh
open build/MissionX.app
```

Then allow MissionX in **System Settings → Privacy & Security → Accessibility**. The default build is signed ad hoc, so macOS may ask for permissions again after you rebuild. [Getting started](docs/getting-started.md#build-it-yourself) shows how to sign it with your own identity.

## How it stays safe

- It runs on your Mac. Nothing listens on your network: the remote bridge accepts connections only on `127.0.0.1`.
- Only the one Google account you name can connect a chat, and each sign-in lasts at most 24 hours.
- Window pictures, WARP control, advanced features and App Control are each off until you turn them on in the menu.
- In App Control, payments, passwords and sign-in steps are refused, and steps named as sending, deleting or sharing wait for a click at the Mac. Typing and deleting inside a text box run without asking, so a chat can change what you are writing.

Read the [safety model](docs/safety.md) for what a connected chat can and cannot do, what leaves your Mac, and the limits of these protections.

## MissionX and cloud screen-driving agents

Some tools stream your live screen to a cloud model that drives it. MissionX keeps the agent on your Mac, and the chat only asks.

When a chat asks, the reply still travels to the chat provider: names, titles and results, and, only for the features you switch on, window text and pictures. See [what leaves the Mac](docs/safety.md#what-leaves-the-mac).

## Features

The pictures in the guides show sample content.

| Guide | What is in it |
| --- | --- |
| [Floating assistant](docs/assistant.md) | Speak or type a request |
| [Windows and desktops](docs/windows.md) | The app palette and Mission Control |
| [Window Sets and Slides](docs/window-sets-and-slides.md) | Bring a group forward, or page through it |
| [Search](docs/search.md) | Windows, files and tabs |
| [Websites and places](docs/websites-and-places.md) | Open a site, or a saved Teams, Slack, SharePoint or OneDrive place |
| [Screen tasks](docs/screen-tasks.md) | Press controls for a task, one at a time |
| [Command chains](docs/command-chains.md) | Several menu steps from one sentence (experimental) |
| [App Library and Office](docs/app-library-and-office.md) | App guides, help search and simple Office files |
| [Choose a model](docs/models.md) | Apple on-device, a local server such as llama.cpp, or a cloud model |
| [Remote access](docs/remote-access.md) | Connect a chat app and use the everyday tools |
| [Advanced features](docs/advanced-features.md) | Websites, places and chains from a chat |
| [App Control](docs/app-control.md) | Let a chat work in one app you allow |
| [Away Mode](docs/away-mode.md) | A phone page for when the Mac is locked |
| [Deploy your own server](docs/deploy.md) | Step by step: Cloudflare, Google sign-in and a setup script |

Also: [getting started](docs/getting-started.md), [architecture](docs/architecture.md), [build and test](docs/build-and-test.md), [FAQ](docs/faq.md) and the [change log](CHANGELOG.md).

## Status and roadmap

Version 0.21.1. MissionX is a young project and some parts are marked experimental.

- **Planned, not built:** approving a risky step from your phone. Today those steps wait for a click at the Mac.
- Voice recognition, command chains and App Control expect English.
- Moving windows between desktops and reading Mission Control rely on undocumented macOS behaviour, so a macOS update can break them.
- The built-in list of well-known websites leans towards Australian sites.

## Licence and credit

MIT, see [LICENSE](LICENSE).

MissionX is derived from [MissionClose v0.4.1](https://github.com/beqaabu/MissionClose/tree/4f5ee30c3174b98869228677e4e1f344e192e446) by Beqa Abuladze. Its MIT licence is preserved in LICENSE and in the application bundle. MissionX adds the app palette, verified desktop gathering, middle-click support and point-based targeting. The desktop implementation references the research in [MoveItHere](https://github.com/davidgeller/moveithere/tree/56468d7e0fb9270e43cfea229bad933f53ab5cf1).

To report a security problem, see [SECURITY.md](SECURITY.md). To contribute, see [CONTRIBUTING.md](CONTRIBUTING.md).
