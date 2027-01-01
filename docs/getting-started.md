# Getting started

## What you need

- A Mac running macOS 14 or later.
- Optional: Apple Intelligence, a local model server, or a cloud model. See [Choose a model](models.md). Clear requests are handled by plain rules with no model at all.

Moving windows between desktops works on macOS 26 and 27.

## Download and open

1. Download the `.dmg` file from the [latest release](https://github.com/neospark-sol/MissionX/releases/latest) and open it.
2. Drag **MissionX** to **Applications**, then eject the disk image.
3. Open MissionX from your Applications folder. macOS asks once whether to open an app from the internet. Choose **Open**.
4. The MissionX window opens. Choose **Open Accessibility Settings**, then switch **MissionX** on in the list. The window changes to “Accessibility access granted.”
5. Look for the MissionX icon in the menu bar. There is no Dock icon.

![The MissionX window waiting for Accessibility access, with the Open Accessibility Settings button](images/welcome-accessibility.png)

The download is signed with an Apple Developer ID and notarised, which means Apple has scanned it for known harmful software. It is built for Apple silicon and Intel, and tested on Apple silicon only. Its bundle ID is `au.com.neospark.MissionX`.

MissionX does not update itself. To update, quit it, download the new version and replace the app in Applications. Your settings and permissions stay. Run one copy at a time.

## Build it yourself

You need Xcode. MissionX was last built and tested with Xcode 27.3 on macOS 27.3. Older versions have not been checked.

```bash
git clone https://github.com/neospark-sol/MissionX.git
cd MissionX
./build.sh
open build/MissionX.app
```

The build writes only to `build/`. It does not install anything. To keep the app, move `build/MissionX.app` to your Applications folder, and run one copy at a time. MissionX lives in the menu bar and has no Dock icon.

### Keep your permissions across rebuilds

By default the app is signed ad hoc with the bundle ID `org.missionx.MissionX`. macOS ties permissions to the signature, so a rebuild can ask for them again. To avoid that, choose your own bundle ID and sign with your own identity:

```bash
MISSIONX_BUNDLE_ID="com.example.MissionX" SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./build.sh
```

Keep the bundle ID the same from build to build. Your sets, places and settings are stored under it.

## Permissions

| Permission | What it is for | Needed |
| --- | --- | --- |
| Accessibility | List, focus, move and close windows, read menus and press controls | Yes |
| Screen Recording | Window previews, screen tasks, Office scans and, if you allow it, window pictures for a chat | Only for those |
| Microphone and Speech Recognition | Voice requests. Speech is recognised on the Mac | Only for voice |
| Desktop, Documents and Downloads folders | Listing files when a chat you connected asks to find one | Only for that |

Grant each in **System Settings → Privacy & Security**. MissionX asks for Accessibility, voice and folder access when it first needs them. For Screen Recording, choose **Enable previews** in the palette, or grant it in System Settings; a chat cannot prompt for it. Window pictures for a chat also need macOS 14.2 or later.

Click the MissionX icon in the menu bar for everything else:

<img src="images/menu.png" alt="The MissionX menu, from Speak to MissionX at the top to Quit MissionX at the bottom" width="344">

Your menu is shorter until you [set up remote access](deploy.md): the lines for Away Mode, Remote Control and chats appear after that.

## First things to try

1. Press **Control-Option-X**. You see your apps. Click one to see its windows.
2. Press **Control-Option-Space** and say “Show Chrome”, or the name of another open app.
3. Open the menu bar icon, choose **Window Sets → Manage Sets…**, and save a set of windows.
4. Open the menu bar icon and look at **AI Model** to see which model answers. See [Choose a model](models.md).

[Windows and desktops](windows.md#try-it) walks through Mission Control.

## Remove MissionX

Quit MissionX from the menu bar, remove the app from Applications, and revoke its Accessibility entry. Disable **Launch at Login** first if you enabled it. Then delete what you do not want to keep:

- `~/Library/Application Support/<bundle-id>/`: sets, places, keys and the App Control record;
- the app's preferences, which hold the switches, the allowed apps, the model choice and AI tips: run `defaults delete <bundle-id>`;
- `~/MissionX Inbox`: Office files saved from chats.

Anything you leave is picked up again by a later install with the same bundle ID.

If you deployed a server, retire it first. See [Deploy your own server](deploy.md).
