# Hosted Fog image attachments

The image button in the mobile and desktop Timeline composers attaches JPEG/PNG
files to a new Fog. A caption is optional. You can remove a selected image before
posting. Caption edits preserve existing images; changing images on a previously
posted Fog is not supported in this initial version. Limits: four files, 4 MiB
each, 8 MiB in total, and 4096 × 4096 per file. In the Web app, a JPEG that would exceed those limits is resized and encoded
locally before upload, starting at a maximum long edge of 2560 pixels. The
original is not changed. Only the resized copy is sent; it no longer contains
original camera metadata. JPEGs and PNGs already within the limits retain their
original bytes and metadata. PNGs are not re-encoded to preserve transparency.
The Web preparation step bounds the input to 24 MiB and 50 megapixels.

The Worker checks raster headers and dimensions, stores bytes in private R2,
and keeps attachment IDs and MIME types in D1. It serves images only through
the authenticated Fog endpoint, scoped to a live Fog owned by the caller.
Images are not public links. Deleting a Fog makes its images inaccessible and
removes its R2 objects; retrying the delete can finish cleanup if storage failed.
An interrupted or competing creation can leave an unreachable object. Future
orphan cleanup must allow for in-flight writes and check active D1 references
before deleting.

## Self-hosting and release

Apply Worker migrations through `0007_fog_images.sql` **before** activation.
Bind a private R2 bucket as `IMAGES`. Use separate buckets for Preview and
Dogfood, with public bucket access disabled. Local Wrangler emulates R2 without
cloud credentials. Without the binding, text operations still work after
migration and image creation returns a configuration error.

`npm run test:integration` in `server/worker` uses local D1/R2 to exercise creation
and byte round-tripping, authorization, idempotency, caption edits, and deletion.

