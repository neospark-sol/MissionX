# Contributing

Thank you for helping.

## Before you start

For anything more than a small fix, open an issue first and say what you want to change.

## Make a change

1. Fork and branch.
2. Keep the change small and in the style of the code around it.
3. Build and run the tests that cover what you touched. See [build and test](docs/build-and-test.md).
4. Update the guide in `docs/` in the same change, and `CHANGELOG.md` if a user would notice.
5. Open a pull request and say what you tested on screen and what you did not.

## Rules that matter here

- Code that decides whether something may happen should stay plain and testable. See [architecture](docs/architecture.md).
- A change that lets a chat do more must be off by default and described in the [safety model](docs/safety.md).
- Never commit keys, tokens, `wrangler.jsonc`, real host names, real account names or screenshots that show private content.
- Tests must not press controls in your own apps or send anything.

By contributing you agree that your work is released under the MIT licence in [LICENSE](LICENSE).
