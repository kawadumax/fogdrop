# Public Mastodon posts

Turn on Mastodon under Official plugins in settings, and enter your account as `@name@server`. For the server, use the Mastodon web server that offers the public API.

- No password or access token is used. Only public, ordinary posts are fetched; replies, boosts and unlisted, followers-only and direct posts are left out.
- The first fetch brings the latest 20 posts at most. When the timeline is shown or the app is reopened, new posts are checked if 15 minutes have passed since the last fetch. There is no background process or cron.
- Refetching posts or refreshing the timeline also re-reads recent posts along with new ones. Past deletions are not synced.
- Up to 150 posts are cached in that browser or device. They aren't written to Fogs or D1 and don't sync between devices. This is not an import of all past posts, not even the first time.
- Post text is shown as text. Thumbnails of attached images load straight from the image server only when you choose to show images. Mastodon's alt text is supported, and sensitive or content-warned media start hidden. Check video, audio, embeds and full-size images on the original post. If the image server doesn't allow loading from a browser, the original post still shows them.
- Servers that restrict the public API or browser access aren't supported. Mastodon OAuth for non-public posts is described in [mastodon-oauth.md](mastodon-oauth.md).

[Mastodon accounts API](https://docs.joinmastodon.org/methods/accounts/) / [Mastodon OAuth](https://docs.joinmastodon.org/client/authorized/)
