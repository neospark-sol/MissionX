# App Control from chats

A connected chat can work in one app on this Mac: it looks at the window in front, then clicks, types, scrolls, drags, presses keys or chooses a menu item, one step at a time. It can also pick a file it found in an open or attach panel. This is off by default.

![The banner while a chat is working in an app](images/app-control-banner.png)

![A step that could send something waits for a person at the Mac](images/app-control-waiting-step.png)

The pictures show a test app made for this.

To use it:

1. Turn on **Allow Advanced Features from Chats** and **Allow App Control from Chats** in the MissionX menu.
2. Choose **Apps a Chat May Control…** and tick each app you want to allow. A chat cannot turn the switch on or change this list.
3. In the chat, [unlock advanced features](advanced-features.md), then ask for work in one of those apps.

While a chat is working, a banner on the Mac names the app and counts the steps. **Stop** ends the run at once. It does not lock the chat out: while still unlocked, it can start another run. To prevent that, ask the chat to lock advanced features, turn off **Allow App Control from Chats**, or choose **Pause Remote Control**. A run is one app and 60 steps at most. It also ends when the unlock ends, the Mac locks or sleeps, Remote Control is paused, the app is closed or you take the app off the list. The Mac must be awake and unlocked, and the app must stay in front. If another app covers it, the chat can start the same app again, which brings it forward and goes on with the same run and step count.

**Steps that run at once.** Ordinary clicks and scrolling, typing into a text box and pressing Delete there do not wait. A chat can change or erase the text you are working on.

**Steps that wait for you.** A step that could send, reply, delete, close, share, submit, upload, install or change something waits on the banner until you choose **Press once** or **Refuse**. So does a step MissionX cannot read, such as a button with no name, a shortcut it does not know, Return in a mail, message or browser window, Paste, opening something in Finder, and choosing a file in a browser. In an open or save panel every step waits, except scrolling, Escape and Cancel. A file the chat found with its own tool can still be picked at once outside a browser. Press once allows that one step only, after every check is made again. It expires after 2 minutes. There is no way to approve it from the chat.

**What is always refused.** Payments, passwords, passkeys, sign-in and anything named after them, password boxes, and the Apple menu. While a menu is open, typing is refused, and so is every key except the arrow keys, Tab and Escape. An item is then chosen by its number or by its menu path, such as View > Zoom In, and both are checked by the item's name. This also refuses some harmless controls with such a word in their name. A row in a list holds content, such as the subject of a mail, so clicking one with such a word waits for **Press once** instead, and clicking one with a word like “update” or “reply” goes ahead. A row that works like a button, such as “Sign Out” in some lists of settings, is checked as strictly as a button. So are all rows in a browser and in Finder. These apps cannot be ticked: MissionX itself, and the terminals, script and shortcut runners, code editors, System Settings, password managers, other AI agent apps and apps showing another computer that MissionX knows by bundle ID. A less common app of one of these kinds is not recognised, so do not allow one. App Control needs a Mac whose first language is English, because the words it checks are English.

**What the chat sees.** Each look sends the names, text and field contents of that window, and a picture of it when Screen Recording is allowed. They travel through Cloudflare to the chat provider. The whole screen and other apps are never sent, and what is in a password box is never read. While a password box shows its text, no picture is taken. A very large window may give no picture either, because MissionX cannot check all of it for a password. A web page or message on show can contain text meant to mislead a chat. The word checks above lower that risk but do not remove it, because an app or a web page chooses the names of its own buttons. Allow only apps you are happy to have read, and watch the banner.

**The record.** Each step is written to a private folder on this Mac with a small picture of the window after it, and kept for about 7 days: older entries are removed when MissionX starts and when a new run starts, so they can last longer if neither happens. A picture is saved only when one could be taken and written. Typed text is kept up to 200 characters. Choose **Show App Control Record** in the menu to open it. If a line of the record cannot be written, the run stops, and a step that was waiting for you is withdrawn. The record is never sent to a chat.

The tools are `missionx_control_start`, `missionx_look`, `missionx_act`, `missionx_choose_file` and `missionx_control_stop`. The Mac and the Worker must both be on version 0.21.0 or later.
