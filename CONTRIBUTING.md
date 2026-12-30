# Contributing to Fogdrop

Thank you for your interest in Fogdrop. It is a small project kept by one maintainer, so these notes keep things simple for both sides.

## Start with an issue

For anything bigger than a typo, please open an issue first and describe what you want to change and why. Fogdrop has a particular idea of how notes should feel (see [the concept](documents/concept.md)), and agreeing on the direction first saves you work that might not be merged. Ideas, bug reports and questions are all welcome as issues.

For a security problem, follow [SECURITY.md](SECURITY.md) instead of opening an issue.

## Branches and pull requests

- Base your branch on `dev` and open the pull request against `dev`. `main` only receives releases.
- Keep one topic per pull request. Pull requests are merged with **squash merge**, so the title becomes the commit message on `dev`.
- In the description, say what a user would see before and after the change, and how you tested it.
- Add or update tests for what you change.

## Contributor License Agreement

Before your first pull request can be merged, you need to agree to the [Contributor License Agreement](CLA.md) (CLA). A bot comments on your pull request with the text to post; posting it as a comment records your agreement, and it covers your later pull requests too.

The CLA lets the maintainer offer Fogdrop under other terms as well, such as a hosted service, while the code here stays under the AGPL-3.0. You keep the copyright in your work.

If you used AI tools to prepare a contribution, you are still responsible for it: review it, test it, and make sure it does not copy material you are not allowed to submit (CLA section 4).

## Building and testing

The versions match CI: Flutter 3.41.1, Rust 1.93.0 with the `wasm32-unknown-unknown` target, Node.js 22, and `worker-build` 0.9.0.

The Flutter app (`app/`):

```bash
cd app
flutter pub get
flutter test
node tool/test-deployment-branding.mjs
flutter build web --release --no-web-resources-cdn --no-wasm-dry-run --pwa-strategy=none --target lib/main_web_d1.dart
```

The Worker (`server/worker/`):

```bash
cd server/worker
cargo fmt --check
cargo test --locked
cargo clippy --locked --all-targets -- -D warnings
npm ci
npm run test:integration
npm run test:access
```

To run your own Worker for manual testing, see [self-hosting](documents/self-hosting.md). [The architecture page](documents/architecture.md) is a map of the repository.

## Code style

- Format Dart with `dart format` and Rust with `cargo fmt`.
- UI code uses the design tokens in `app/lib/theme/` for spacing, corners, type, colours and motion; see [design tokens](documents/design-tokens.md). `app/test/design/design_rules_test.dart` checks this.
- Write comments, documentation and commit messages in English.
