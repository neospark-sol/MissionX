# Advanced features from a chat

Three things normally need you at the Mac: opening a website, opening a place saved in **My Places**, and running a command chain. With advanced features on and unlocked, a connected chat can do them while no one is at the Mac. The Mac must still be awake and unlocked. This is off by default.

An unlocked chat can also read the names of your saved places straight away, with no second call. It gets each place’s name, kind and app, never the address.

To turn it on:

1. Choose your first value: one line of 4 to 64 characters. Keep it in a file named `unlock.word`, in the same folder as `remote.key`, that only your account can read. Replace `<bundle-id>` with the app’s bundle ID and `YOUR-WORD` with your own value:

   ```sh
   cd ~/Library/Application\ Support/<bundle-id>/
   (umask 077; printf '%s\n' 'YOUR-WORD' > unlock.word)
   chmod 600 unlock.word
   ```

   The command, with your value in it, may stay in your Terminal history. You can write the file in a plain text editor instead, then run only the `chmod` line. Never reuse a real password.
2. The second value is a simple check written in `Sources/UnlockGate.swift` (see `today`). Read it before you turn this on. Anyone who can read the source can work it out, so it guards against accidents and is not a secret. That check, and the end of the day for an unlock, use the Australia/Sydney time zone, which is fixed in that file whatever your Mac is set to.
3. Choose **Allow Advanced Features from Chats** in the MissionX menu and confirm. For websites, **Open Websites on Request** must also be on. For chains, **Command Chains (Experimental)** must also be on.
4. In the chat, ask to unlock advanced features and give both values. A notice appears on the Mac. If they are not right, the chat is told only that it did not work, never which value was wrong.

Opening a website, opening a saved place and running a chain each take two calls. The first opens no website or place, presses no command and types nothing, but preparing a chain may open the app or bring it to the front. MissionX checks the request, shows it on the Mac, and gives the chat the plan and a one-use step ID that lasts two minutes. The plan is the full address and browser, the saved place, or the full list of steps. The chat is told to read it to you and wait for your yes. The second call approves that exact plan. If the plan on the Mac has changed, nothing runs. A chain from a chat also checks the title of the app’s window before every step and stops if it has changed since the steps were worked out, even when an earlier step of the chain changed it. It stops at a button if another one has taken its name. From a chat every chain waits for that second call, even the one known navigation menu item that runs without the question at the Mac.

The unlock ends, any waiting step is dropped and a running chain from a chat is stopped when any of these happens:

- 15 minutes pass without use, or the day ends.
- You ask the chat to lock advanced features again.
- The Mac locks or sleeps.
- You choose **Pause Remote Control**, turn the switch off or quit MissionX.
- Someone gives a wrong pair of values. Three wrong tries in a row lock advanced features out for 15 minutes. A third lock-out in one day turns the switch off, and only you can turn it on again, at the Mac. Wrong tries and lock-outs are counted in memory, so restarting MissionX clears them.

What stays refused while unlocked:

- Commands that quit, delete, erase, send, reply, buy, reset, revert, install, update, sign out or change an account.
- The Return and Space keys. A chain from a chat never presses them, because Return after typed words can send a message.
- In a chain from a chat, commands that close, clear, remove, post, submit, publish, forward, share, archive, overwrite, transfer, check out, subscribe, donate, accept, agree, authorise, approve or grant something, and other forms of any refused word, such as “Resend”, “Deletion” or “Removal”. This also refuses some harmless names that contain one, such as “Description” or “Design”. You can still run those in a chain at the Mac, where you read the steps first.
- Every chain from a chat when this Mac’s first language is not English, because the refused words are English.
- A website or saved place when the developer of the app that would open it cannot be confirmed. You can still open it at the Mac.
- Places that are not saved in **My Places**, and addresses that [Open a website](websites-and-places.md#open-a-website) refuses.
- Closing windows, restoring set layouts and **Press once** steps. These still wait for someone at the Mac.

Website and chain requests can ask the AI model chosen on the Mac, as they do when you make them at the Mac. With a cloud model, those words leave the Mac.

The unlock is for the chat app that gave the values. Other chat apps you have connected stay locked, and they are told only that advanced features are locked. The activity list, which every connected app can read, says only what kind of step was asked for and how far it got. If another one gives both values, the unlock moves to it, and a step the first one prepared is dropped. A wrong pair or a lock request from any of them ends the unlock. Each sign-in counts as its own app, so unlock again after you reconnect. `missionx_status` only says whether some connected app is unlocked, which may not be the one you are asking from. A step belongs to the unlock it was prepared under: if you lock and unlock again, prepare it again.

The Mac and the Worker must both be on version 0.18.2 or later for the advanced tools to work. An app that was connected before the Worker could tell apps apart (0.18.1) must disconnect MissionX and connect it again before it can use advanced features. Until then it is told that it needs a fresh sign-in, and nothing it sends counts as a wrong try. It can still lock advanced features. Everything else keeps working.

The refused commands are found by the words in their names. That catches the usual ones but not every command that loses work or sends something. It cannot catch a command whose name uses none of these words, an app that shows its menus in another language than the Mac, or a button with no helpful name. Read each plan before you say yes.

**How strong is this?** The two values are an arming phrase, not a strong lock. They stop accidents and casual misuse. They pass through the chat provider and Cloudflare each time, and they stay in your chat history. The real protection is the Google sign-in: only your account can connect a chat, for 24 hours at a time. The main risk while unlocked is a chat that follows instructions it read on a web page or in a document. Showing you the plan before approval and the limits above reduce that risk but do not remove it: MissionX cannot check that the chat really asked you. Unlock only when you need it, and lock it again when you finish.
