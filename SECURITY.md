# Security policy

## Reporting a vulnerability

Please do not open a public issue for a security problem.

Report it privately through GitHub instead: open the repository's **Security** tab and choose **Report a vulnerability**. Only the maintainer can read the report. If you cannot use that form, open an issue that asks for a private contact and leaves out all details of the problem.

Helpful details:

- what an attacker can do, and what they need first (for example a signed-in session or access to the same network)
- the steps to reproduce it, and the commit or release you tested
- which part is affected: the Worker (`server/worker/`), the Android app, or the Web app

You will get a first answer within 7 days. Fogdrop is maintained by one person, so a fix may take longer; you will hear how it is going. Once a fix is released, the report is published as a GitHub security advisory, with credit to you if you want it.

## Supported versions

Fixes go into the `dev` branch and the next release. Older releases are not patched, so self-hosters should update to the latest release.

## Scope

In scope: the code in this repository, including the Worker you deploy to your own Cloudflare account and the apps that connect to it.

Out of scope: problems in Cloudflare, GitHub, Mastodon or other services themselves, and setups that ignore [self-hosting](documents/self-hosting.md), such as a Worker without the owner password.
