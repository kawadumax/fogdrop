# Storing Fog and Drop bodies as documents (#109)

Fog and Drop bodies edited visually are stored as Super Editor documents (JSON), not as Markdown. Markdown stays as an input aid and as the format for export and outside posts.

## Why

Saving used to go "document → Markdown → document" every time. That round trip added blank lines, turned `- ` into `  * `, renumbered every ordered list to `1.`, and turned hand-typed backticks into code (#109). Storing the document itself means opening, writing and closing never changes the body.

## Storage format

A body starts with a format marker.

| Format | Starts with | Content |
|---|---|---|
| Document | `fogdrop:doc:1\n` | `{"v":1,"nodes":[...],"article":{...}}` |
| Markdown (older) | `fogdrop:markdown:1\n` | Markdown |
| No marker | nothing | Read as Markdown (older Fogs, the external posting API) |

- Nodes are `paragraph`, `quote`, `code`, `h1` to `h6`, `bullet`, `ordered`, `check`, `todo` (TODO/DOING/DONE/CANCELLED), `rule` and `image`. Indentation is `indent`; styling is `marks` (`[name, start, end]`, links with their URL).
- An article card goes in `article`.
- JSON that can't be read (a damaged body, or an outside post imitating the marker) is treated as a Markdown string and never deleted.
- D1 receives documents with their marker and Markdown without one. The Worker doesn't read bodies. The limit is still 16KB; JSON is longer than Markdown, so long Fogs reach it sooner. Raising the limit would need the D1 table rebuilt, which is left for a separate change.

## Behaviour

- A document Fog opens exactly as stored. Closing it without changes leaves it the same.
- An older Markdown Fog is converted to a document once, when it opens in the visual editor, and saved only if you actually edit it. Undo back to the original and save, and the original Markdown is saved. Bodies that can't be converted safely (images, reference-style link definitions, tables, anything that would lose text) open in source mode as before.
- The editor no longer has a Visual/Markdown switch or source editing. Its menu (`</>`) has "Paste as Markdown" and "View or copy as Markdown" instead. Pasted Markdown is converted to a document and inserted at the cursor; Markdown that can't be converted goes in line by line as plain paragraphs.
- Source mode remains only for older bodies that can't be converted safely. Edits there are saved as Markdown.
- A button inserts a checkbox where the cursor is. Typing `[ ] ` or `[x] ` at the start of a line (full-width brackets work too) also makes a checklist item. Typing `TODO ` and the like at the start of a bullet makes a managed task.
- Timeline cards, tags, `[[links]]`, the TODO list and tag extraction for search all read the Markdown exported from the document. The export escapes symbols, so a hand-typed `` ` `` or `*` reads back as text.
- Changing a check or a status from a card or the TODO list writes only that status back to the document; the rest stays as stored. If the change can't be matched, nothing is saved.
- Drop bodies use the same format. An older Markdown Drop moves to a document when it is edited.

## Export

The ZIP from the data export in settings holds `backup.json` and a Markdown file per Fog (`markdown/fogs/<date>-<ID>.md`). Bodies in `backup.json` stay in their stored format, so it can be restored.

## Known limits

- Runs of blank lines collapse into one in exported Markdown (cards, export). The document keeps them.
- On-device search (the native app) searches the stored string, so for document Fogs it searches inside the JSON.
- Bold next to Japanese punctuation (`**「強調」**です`) may not render bold on cards. This comes from the Markdown rules.

## Migrating existing data

Older Fogs and Drops can stay in Markdown; they move to documents when edited. Existing hosted data was converted in bulk by the rules below. The migration scripts and workflow were deleted once they had done their job; they can be restored from the git history (#113 to #115).

### Conversion rules

- Only bodies of live Fogs and Drops in Markdown (no marker, or `fogdrop:markdown:1`) are converted.
- A body is converted only if `FogDocuments.fromMarkdown` can make a document of it, the tags and `[[links]]` are the same before and after, and it fits in 16KB. A Fog's article card moves into `article`.
- These are left as they are: bodies already in document form, empty bodies, old block JSON, Markdown that can't be converted safely (images, tables, reference-style link definitions and so on), and bodies that would exceed 16KB.
- `revision` goes up by one. `updated_at_ms` is unchanged, so ordering and "updated" times stay the same.
- Each UPDATE only applies at the `revision` seen when the data was exported, so Fogs and Drops edited after the export are untouched.
- Changing a Drop body adds an "updated" row to `drop_activity`; that row alone is removed (only rows newer than the export whose body and `revision` match the Drop's new ones).
