# Mastodon OAuth (preview setup)

This uses a confidential, instance-specific OAuth application on a Mastodon
4.3+ HTTPS home server. The self-host operator, not a URL from the browser,
sets the only upstream origin the Fogdrop Worker can contact. Use a separate
Mastodon application and data key for preview and production.

The Worker holds the connection, so every client (Web and the Android app)
shows the same Mastodon posts after one sign-in.

1. The Fogdrop Worker must run in `FOGDROP_AUTH_MODE=session` or `access`, with
   the `FOGDROP_ORIGIN` that the callback
   `https://<fogdrop-host>/api/v1/mastodon/oauth/callback` uses, and a private
   D1 binding `DB`. Apply the migrations `0006_mastodon_oauth_sessions.sql`,
   `0008_mastodon_archive.sql` and `0025_mastodon_apps.sql` before enabling the
   feature.
2. The OAuth application. By default nothing is needed: when the first
   sign-in starts, the Worker registers an app on the instance with
   `POST /api/v1/apps` (name Fogdrop, the exact callback above, scopes
   **read:accounts read:statuses** only) and keeps it in D1
   (`mastodon_apps`, one per Mastodon origin and callback; the client secret is
   sealed with `FOGDROP_DATA_KEY`). Reading the status never registers one, and
   a failed registration keeps nothing. A new `FOGDROP_ORIGIN` registers a new
   app; a row that can't be unsealed (the data key changed) is replaced at the
   next sign-in. To use an app you registered yourself, with the same callback
   and only those two scopes, set the Worker secrets
   `FOGDROP_MASTODON_CLIENT_ID` and `FOGDROP_MASTODON_CLIENT_SECRET` (both or
   neither); they take precedence and nothing is registered. Changing the app
   means connecting again.
3. Set Worker var `FOGDROP_MASTODON_ORIGIN` to the exact Mastodon public HTTPS
   API origin. Set the Worker secret
   `FOGDROP_DATA_KEY` to a 32-byte random key in unpadded base64url
   (generate locally with
   `python -c 'import secrets; print(secrets.token_urlsafe(32))'`).
   `FOGDROP_DATA_KEY` is the Worker's general key for stored secrets
   (`secret_box`, AES-GCM, values start with `v1.<key number>.`); it is not
   specific to Mastodon. Losing or changing it means signing in to Mastodon
   again. `FOGDROP_MASTODON_SEAL_KEY` is no longer used.
   Supply values directly to the appropriate secret store. Do not put them in
   Git, PRs, chat, browser configuration or build logs.
4. Under Fogdrop Settings → Official Plugins → Mastodon, choose **Connect**
   and authorize on the named Mastodon instance. On the Web you return to
   Fogdrop; in the Android app the browser shows a short page asking you to go
   back to Fogdrop. The timeline shows the authorized account's posts,
   including followers-only posts with a lock. DMs, unlisted posts, boosts and
   replies are excluded. Settings can disconnect.

The Worker never accepts a host from browser inputs, never follows upstream
redirects, and never sends the token to an asset/media/CDN URL. Login uses
authorization-code + S256 PKCE and a random state. The sign-in in progress is
kept encrypted in D1 for ten minutes and its state works once, so the callback
needs no Fogdrop login and no cookie (the Android app's browser has neither).
D1 keeps one encrypted connection per Fogdrop owner; no client stores the
Mastodon token, and the connection does not expire after a set time.
The display deliberately bypasses the public SharedPreferences cache. This
feature does not implement upstream historical backfill.
Disconnect clears the connection
and requests upstream revocation; if revocation could not be confirmed, revoke
the application in Mastodon. Treat both
authorization codes and tokens as secrets: do not enable request URL logging
of the callback query or remote request headers/bodies. No cron is needed.

API: [Authorize / exchange / revoke](https://docs.joinmastodon.org/methods/oauth/),
[verify the account](https://docs.joinmastodon.org/methods/accounts/#verify_credentials),
[read own statuses](https://docs.joinmastodon.org/methods/accounts/#statuses).

## Durable archive

Connecting saves a private copy of your own public and followers-only
posts in the Fogdrop database; there is no separate switch. Refresh takes place
when opening/resuming the timeline or via the refresh action; there is no
background job yet. The first refresh saves the latest 40 posts. Later
refreshes ask only for posts newer than the newest saved one, up to 200 at a
time, so a gap of a few days is filled in. Older copies can be
loaded from the plugin settings, but there is no historical upstream backfill.
Direct messages, unlisted posts, replies and boosts are excluded. Text, content warning, original link and time are stored. Eligible static
image previews can also be saved as described below. Timeline dates use the original publication time, not when
Fogdrop fetched the post. If Mastodon revokes the authorization, reconnect to
resume new imports, not to recover saved posts.

Access to the archive remains behind the authenticated Fogdrop owner boundary.
Archive keys include the configured Mastodon origin and the verified account
ID. Revoking OAuth or pausing ingestion leaves the archive intact. After
disconnect the most recently enabled archive at the configured origin remains
readable, but does not fetch new posts. A newly connected account sees only
its own archive. Keep the Mastodon origin configured to access its archive;
an offline or deleted Mastodon account itself is not required. Delete from the
card menu to remove a locally stored payload without touching Mastodon. A
minimal tombstone prevents accidental re-import; database backup retention
follows the deployment's own policy.

Apply `0008_mastodon_archive.sql` using the standard migration workflow after
OAuth migration 0006 and the separately reserved image-upload migration 0007.
Nothing needs to be recreated on the Mastodon server.


## OAuth image previews

Fogdrop fetches the instance's preview rendition, not the full-resolution original.
Only static JPEG/PNG, up to 512 KiB each and 2048 × 2048, with at most four
attachments per post, are supported. The browser receives a same-origin
authenticated route and alt text, never the instance's private image URL or
OAuth token. Content warnings and the image reveal button still apply.

The Worker only fetches image URLs named in a status verified as belonging to
the connected Mastodon account. The URL must be direct HTTPS on the configured
instance or one exact operator-approved HTTPS CDN origin
(`FOGDROP_MASTODON_MEDIA_ORIGIN`, optional). No cookies or Authorization
headers go to image origins. Redirects are rejected; images that require image
requests with credentials are not available in this version.

While archiving is off and has never been configured, images can be viewed live
but are not saved. With archive enabled, up to four new copies are attempted per
refresh; unavailable or unsupported previews are not labeled as saved. Later
refreshes skip previously copied images, retry temporary failures, and rotate
through pending posts. Pausing or disconnecting keeps saved previews but stops
new copying. Once copied, the bytes stay in Fogdrop's private `IMAGES` R2
bucket if the original disappears. Removing an archived post immediately revokes
access to its images and deletes its stored previews; repeated refresh will not
re-import it. No new DB migration is needed.
