# Fogdrop

Fogdrop is a personal knowledge tool that joins a microblog and a PKM. Write small notes (Fogs) the moment they come to you, and let them gather later into named pages (Drops). A Drop's title is also its tag. See [the concept](documents/concept.md).

- **Website:** [fogdrop.pages.dev](https://fogdrop.pages.dev), with a short guide in English, Japanese and Chinese.
- **Download:** the Android app is on [the latest release](https://github.com/kawadumax/fogdrop/releases/latest).
- **Runs on:** the Web and Android. Windows is not supported yet (planned).
- **Server:** one Cloudflare Worker with D1 and R2 on your own account. See [self-hosting](documents/self-hosting.md).
- **Repository map:** [architecture](documents/architecture.md).

<p>
  <img src="documents/images/readme-timeline.png" width="300" alt="The timeline: small notes (Fogs) with tags, links and tasks">
  <img src="documents/images/readme-drop-stream.png" width="300" alt="A Drop named Books, with the Fogs that mention it gathered in its Stream">
</p>

<sub>Screenshots of the Android app with sample data.</sub>

## Checklists and tasks

**A checklist is for ticking off on the spot.** Write `- [ ] Buy milk` and you can tick it in the body. `- [x]` is ticked. Neither appears in the overall task list.

**A task is for finding later.** Write it as a top-level bullet in a Fog or Drop body:

```markdown
- TODO Send the estimate
- DOING Check the documents
- DONE Sent the application
- CANCELLED Skipping this booking
```

The Tasks screen lists only TODO and DOING items by default; turn on showing done and cancelled tasks to see the history. Change a status from its label, and tap a row to go back to its Fog or Drop. "Add task" in the composer toolbar turns an ordinary checklist item into a tracked task. Status labels show both while editing visually and while reading. While editing, a task's checkbox marks it done, and unticking it sets it back to TODO. The status stays in the body's Markdown; no separate task data is created.

## License

Fogdrop is released under the [GNU Affero General Public License v3.0](LICENSE) (AGPL-3.0-only).

The fonts in `app/assets/fonts/` (subsets of Noto Sans CJK JP and JetBrains Mono) keep the SIL Open Font License 1.1 in that folder.

## Contributing and security

Issues and pull requests are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md). Contributors are asked to agree to the [Contributor License Agreement (CLA)](CLA.md).

To report a security problem, follow [SECURITY.md](SECURITY.md) instead of opening a public issue.
