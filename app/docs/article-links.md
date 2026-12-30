# Article links in Fog

Paste a URL into a Fog as part of your text or on its own. The composer
automatically creates one link card. Keep typing while the headline and short description load,
tap the card to change its headline, or close it to keep the URL as text
without the card. You can post before the headline loads.

On hosted Web and in the Android app, the Fogdrop server reads a headline,
short description, image, site name and publication date from the Open Graph
metadata of any public web page. Where a page has no Open Graph tags it falls
back to Twitter card tags, then to the page's `<title>` and
`<meta name="description">`. The card shows the image across the top, the site
name (or the host) with the date, the headline and the description. The image
is served through the authenticated Fogdrop server, so the browser or phone
never contacts the image host.

The server only contacts public `http`/`https` addresses on their default
ports. It refuses IP addresses, `localhost`, and private names such as
`.local` or `.internal`, follows at most three redirects and checks each one
again, stops after 3.5 seconds, reads only the page's `<head>` (at most
256 KB), and accepts only PNG, JPEG, WebP or GIF images up to 2 MB. It never
forwards cookies, credentials or URL fragments, and drops tracking parameters
such as `utm_*` before contacting the page. Results are cached for a day. If
metadata or the image is unavailable, the card still links to the original
address.

Cards are read once, when the link is added. Opening a saved Fog for editing
looks its card up again if it lacks an image, description or site name, and
saving the edit stores the newer card. Closing without saving changes nothing.

On Android with an installed, compatible PWA, share a link from Chrome,
Discover, or another app and select Fogdrop. The shared URL appears in a new
draft with the same card, and is never posted automatically. If Fogdrop does
not appear in the share sheet, paste the URL into a Fog. An ordinary Web tab
and the Android APK are not share targets in this version.

The optional card uses a standard Markdown link with a Fogdrop title marker.
Backups preserve the metadata and image reference with the Fog body, not the\nremote image bytes. No schema migration is needed.

The posted URL is clickable even when you remove the optional card.

## Known limitations

- **Android Chrome on the Web:** After long-pressing a link in a Fog, the
  selection can be highlighted without visible start and end handles. You can
  still drag from the edges of the highlight to adjust the range. Copy,
  Select all (this Fog only), and tapping away to clear the selection work.
  Confirmed on Pixel; native Android has not been verified.
- **Article thumbnails:** A card can show the title and description without a
  thumbnail, even if another app shows an image for the same URL. This was
  observed on a Posfie article. The precise cause for that article is unknown.
  The title and original link still work when the image is unavailable.
