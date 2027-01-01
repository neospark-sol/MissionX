# Build and test

From the source directory on a Mac with Xcode, run:

```sh
./tools/test.sh
./tools/test-away.sh
./tools/test-voice-tools.sh
./tools/test-office-guides.sh
./tools/test-office-documents.sh
./tools/test-office-vision.sh
./build.sh
./tools/build-fixture.sh
open build/WindowFixture.app
./build/FixtureProbe
```

The default build is ad hoc and native to the build machine. Set `MISSIONX_BUNDLE_ID` to a unique reverse-DNS identifier for your build. Keep it stable for existing sets and permissions. Use `UNIVERSAL=1 SIGN_IDENTITY="your signing identity" ./build.sh` for a signed universal build. The build script writes only to build/ and does not install the app. Avoid running two copies. The test probe lists only the dedicated fixture by default. The fixture exits after ten minutes or when all windows close. The integration probe requires an authorised test runner and the standard top-left, large buttons.

## Optional on-device test

On an Apple Silicon Mac with the macOS 26 SDK and Apple Intelligence available, run the following from the source directory after the unit tests.

```sh
swiftc -swift-version 5 -target arm64-apple-macos14.0 -parse-as-library Tests/WorkProbe.swift Sources/WorkSearch.swift -o build/WorkProbe
build/WorkProbe
```

This probe uses synthetic titles and the real local model. Its expected results may change with model updates. Each request gets a new session. MissionX caps the query at 512 UTF-8 bytes for inference and the response at 200 tokens, allowing room for instructions and the schema within [Apple’s 4,096-token context window](https://developer.apple.com/documentation/technotes/tn3193-managing-the-on-device-foundation-model-s-context-window). Longer searches still use text matching. Without a supported SDK, device or available model, text search and category filters remain available.

## Voice and screen checks

Run `./tools/test-screen.sh`, `./tools/test-voice-intent.sh`, `./tools/test-model-choice.sh`, `./tools/test-command-chain.sh`, `./tools/test-web-request.sh` and `./tools/test-app-link.sh` for policy, routing, plain-rule, default-model, command-chain, website-request and saved-place checks. `./tools/test-remote-unlock.sh` and `./tools/test-remote-steps.sh` check advanced features from a chat, with a made-up unlock file and stand-ins for the Mac. `./tools/test-control-policy.sh` and `./tools/test-control-run.sh` check which App Control steps run, wait or are refused, and how a run ends. They press nothing. `./tools/bench-command-chain.sh` and `./tools/bench-screen-choice.sh` are reports on hand-written menus, with the same `--provider`, `--url` and `--model` options as the voice report. They press nothing. `./tools/bench-voice-intent.sh` reports how 88 labelled requests are read through the app’s own path: the plain rules, then a model. It prints a tuning set of 52 and a held-out set of 36 separately, with the number correct, every mismatch by kind, how many were decided without a model, and the response times. With no options it uses the default model on this Mac. `--provider local --url http://127.0.0.1:8080/v1 --model NAME` names a local server, and `--provider none` shows the plain rules alone. Tune rules and prompts on the tuning set only. On a Mac with Apple Intelligence, `./tools/test-apple-model.sh` reports how the on-device model answers labelled requests. Both are reports, not pass or fail checks. With a signed-in Codex CLI, `./tools/test-voice-intent.sh --live` checks example requests against Luna. On a Mac with Microsoft Teams installed, `./tools/test-spoken-intent.sh` synthesises a Teams launch request, withholds the final speech callback and checks for exactly one launch decision, which the plain rules make without a model. These checks do not press controls.

## Optional synthetic speech check

This runs the recogniser and command parser without using the microphone, playing sound or performing an action.

```sh
say -v Samantha -r 155 -o build/command.aiff 'Close all Chrome windows.'
swiftc -swift-version 5 -parse-as-library Tests/SpeechProbe.swift Sources/AssistantRoute.swift Sources/WindowCommand.swift Sources/WebRequest.swift Sources/AppLink.swift -o build/SpeechProbe
build/SpeechProbe build/command.aiff
```

## All the test scripts

Run each from the source directory. None of them presses controls in your apps.

```sh
for script in tools/test.sh tools/test-{away,voice-tools,office-guides,office-documents,office-vision,screen,voice-intent,model-choice,command-chain,web-request,app-link,remote-unlock,remote-steps,control-policy,control-run,folder-listing,app-library}.sh; do ./$script || break; done
```

`./tools/test-100.sh` runs 100 synthetic cases. It uses the macOS `say` command and Spotlight, so it can be slow or stall on some Macs, and the Spotlight cases depend on how quickly your Mac searches.

`./tools/test-setup-remote.sh` checks the remote setup script in a temporary home folder. It contacts nothing and never touches your own MissionX folder.

The Worker has its own tests:

```sh
cd Remote
npm ci --ignore-scripts
npm test
```

## Make a signed download

`scripts/package-release.sh` builds the app for Apple silicon and Intel, signs it with a Developer ID, has Apple notarise it and makes a disk image. It needs a paid Apple Developer account. It publishes nothing.

Save your Apple sign-in for the notary service once. The command asks for what it needs and keeps it in your keychain:

```sh
xcrun notarytool store-credentials missionx-notary
```

Then run it with your own names:

```sh
MISSIONX_BUNDLE_ID="com.example.MissionX" \
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE="missionx-notary" \
./scripts/package-release.sh
```

The disk image goes to `dist/`, or to `OUTPUT_DIR` if you set it. Without `NOTARY_PROFILE` the script still makes an image, with `NOT-NOTARISED` in its name, for your own checks only. Keep the same bundle ID for every release, or people lose their settings and permissions when they update. The official download uses `au.com.neospark.MissionX`.

The Mac App Store is not an option: its sandbox blocks the Accessibility control that MissionX needs.

---

With the current Xcode, the build prints deprecation warnings for Apple's on-device model calls. They do not stop the build.
