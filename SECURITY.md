# Security

MissionX can read window contents and press controls on a Mac, so security reports matter.

## Report a problem

Please do not open a public issue for a security problem. Use **Report a vulnerability** under the **Security** tab of this repository, which sends the report privately to the maintainers. If that button is not there, open an issue that says only that you have a security report, with no details, so a private channel can be arranged.

Say what you found, how to reproduce it, the MissionX version and your macOS version. Leave out real keys, account names and window contents.

This is a small project. No response or fix time is promised.

## What is in scope

- Reaching the Mac bridge or a tool without the owner's sign-in.
- A chat doing something the [safety model](docs/safety.md) says it cannot, or passing an approval step.
- Leaking data that the safety model says stays on the Mac.

The limits listed under [Limits you should know](docs/safety.md#limits-you-should-know) are known.

## Your own deployment

You run your own server with your own secrets. If `remote.key` or a Worker secret may have leaked, act in this order. Replacing the file alone changes nothing while MissionX is running, because it has already loaded the key.

1. Choose **Pause Remote Control** in the MissionX menu.
2. In the Away Mode panel, clear the inbox. It is encrypted with the old key.
3. Quit MissionX.
4. Make a new `remote.key` and set the same value as `BRIDGE_KEY` on the Worker. Remove the connected chats.
5. Open MissionX, choose **Start Remote Control**, and check that a chat can sign in and call `missionx_status`.

See [Deploy your own server](docs/deploy.md).
