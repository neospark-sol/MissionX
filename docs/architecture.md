# Architecture

MissionX is one Swift app with no third party Swift packages, plus an optional Cloudflare Worker in `Remote/`.

```mermaid
flowchart LR
  subgraph Phone_or_browser["Phone or browser"]
    Chat["Chat app with remote MCP"]
    Page["/away page"]
  end
  subgraph Cloudflare["Your Cloudflare account"]
    Worker["Worker: OAuth, Google sign-in, tools"]
    Tunnel["Cloudflare Tunnel"]
  end
  Model["AI model in use: on the Mac or in the cloud"]
  subgraph Mac["Your Mac"]
    Bridge["Bridge on 127.0.0.1:18741"]
    Gate["Tool handling, switches and unlock"]
    Local["Menu bar, voice and keyboard"]
    Rules["Plain rules"]
    Act["Windows, apps and controls via Accessibility"]
  end
  Chat -->|HTTPS| Worker
  Page -->|HTTPS| Worker
  Worker -->|signed request| Tunnel --> Bridge --> Gate
  Gate --> Act
  Local --> Rules
  Rules -->|unclear| Model
  Rules --> Act
  Model --> Act
```

The diagram is simplified: several actions stop for your approval before they reach Accessibility. See the [safety model](safety.md).

## The two ways in

**At the Mac.** Voice, the keyboard and the menu. Plain code reads the request first. Only an unclear request, a screen task choice, a chain or a spelling check goes to the AI model, and the model picks from a list MissionX gives it. It does not write commands or addresses.

**From a chat.** The chat calls a tool on your Worker. The Worker checks the sign-in, checks the arguments against a schema, signs the request and sends it through the tunnel. The Mac checks the signature, the time and that it has not seen the request before, then applies its own switches and lock state. The Worker writes no logs and its sample settings turn observability off.

## Where things are

| Area | Files in `Sources/` |
| --- | --- |
| Start up and menu | `main.swift`, `Welcome.swift`, `Settings.swift`, `MenuBarIcon.swift` |
| Mission Control and windows | `MissionControl.swift`, `Controller.swift`, `WindowIndex.swift`, `Desktops.swift`, `Palette*.swift` |
| Sets and slides | `WindowSets.swift`, `SetActions.swift`, `SetsView.swift`, `SlideDeck.swift`, `SlideShow.swift` |
| Voice and requests | `VoiceInput.swift`, `VoiceIntent.swift`, `AssistantRoute.swift`, `FloatingAssistant.swift` |
| Models | `LunaGuide.swift` (model choice and providers), `AppleModel.swift` |
| Search | `WorkFinder.swift`, `WorkSearch.swift`, `BrowserTabs.swift` |
| Websites and places | `WebRequest.swift`, `WebAssist.swift`, `WebOpener.swift`, `AppLink.swift`, `PlacesPanel.swift` |
| Screen tasks and chains | `ScreenTask.swift`, `ScreenPolicy.swift`, `ScreenScanner.swift`, `Command*.swift`, `ChainRunner.swift` |
| Apps and Office | `AppLibrary.swift`, `AppHelp.swift`, `AppNavigator.swift`, `Office*.swift` |
| Remote | `RemoteBridge.swift`, `RemoteTools.swift`, `RemoteGate.swift`, `UnlockGate.swift`, `RemoteAdvanced.swift`, `Away*.swift` |
| App Control | `AppControl.swift`, `Control*.swift` |

| Worker | File in `Remote/src/` |
| --- | --- |
| Routing and OAuth | `index.mjs` |
| Sign-in page and consent | `consent.mjs`, `security.mjs` |
| Tool list and forwarding to the Mac | `tools.mjs` |
| The `/away` phone page | `away.mjs`, `away-page.mjs` |

## A design habit worth knowing

The parts that decide whether something may happen, such as `UnlockGate`, `ControlPolicy`, `ScreenPolicy` and the web and link patterns, are written as plain code that reads no settings and touches no screen, so they can be tested without a desktop. See [build and test](build-and-test.md).
