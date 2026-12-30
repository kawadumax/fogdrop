# Fogdrop concept

## Vision

**"Fog to Drop": from thoughts like fog to knowledge like drops.**

Fogdrop is a personal knowledge tool that joins a microblog and a PKM. You write small, unfinished notes the moment they come to you: Fogs. Later, related Fogs gather into named pages: Drops.

Note apps that start from pages ask you where a note belongs before you can write it. Fogdrop asks nothing: a Fog needs no place. Gathering happens afterwards, through names.

## Fog and Drop

### Fog
- Short, unfinished, personal: a passing thought, a memo, a photo, a link.
- You post it to the timeline. It needs no title and no folder.
- It can hold checklists (`- [ ]`), tasks (`TODO`, `DOING`, `DONE`, `CANCELLED`), `#tags` and `[[links]]`.

### Drop
- A page with a title that collects and grows knowledge on one subject.
- **A Drop's title is its tag.** `#coffee` and `[[coffee]]` both refer to the Drop titled "coffee". A Drop can also have aliases, other names that lead to it.
- Beside the body, each Drop has a **Stream**: the Fogs, Drops and outside posts that refer to it by any of its names, and other Drops that share its tags.
- Tapping a `#tag` with no Drop yet opens an unsaved Drop on its Stream. Nothing is created until you save it.
- Renaming a Drop asks whether to rewrite the old references. References that aren't rewritten keep working through the old name, kept as an alias.

### Daily notes
Each day has a note, a Drop named by its date. The timeline places it at the end of its day. Opening it doesn't create it; it is saved once you write something.

### Sources
Posts from outside, such as your Mastodon posts or the day's weather, show in the timeline and the Stream as cards from a source. They stay separate from your own Fogs.

## User story

1. **Capture:** On the phone, you write "Today's coffee: bright and sour, from Ethiopia. #coffee" and post it. No title, no place to choose.
2. **Look back:** On the weekend you open the Drop "coffee". Its Stream shows a month of Fogs that mention it, and you notice how often you write about sourness.
3. **Synthesise:** In the body of the Drop you write what you've learned: "I prefer light, bright roasts to dark ones." The Fogs stay where they were; the Drop is the place you think about them.
4. **Everywhere:** Fogs and Drops sync through your own Worker, so the phone and the browser show the same notes.

## Principles

- **Frictionless capture:** the app opens ready to write, and posting takes as few steps as possible.
- **Gather later, by name:** structure comes from titles, tags and links, not from filing at write time.
- **Your data on your server:** Fogdrop runs on your own Cloudflare account (see [self-hosting](self-hosting.md)), and backups export to Markdown.
- **Quiet and fast:** a calm UI built from a small set of design tokens (see [design tokens](design-tokens.md)), smooth scrolling and short, one-off motion.
