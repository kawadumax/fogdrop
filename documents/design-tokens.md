# Design tokens (the look of Fogdrop)

All spacing, corners, type and colour in Fogdrop come from the tokens in `app/lib/theme/design_tokens.dart`.
Writing a number or a colour directly outside `app/lib/theme/` fails `app/test/design/design_rules_test.dart`.

## Values

| Rule | Token | Values and roles |
| --- | --- | --- |
| Spacing | `AppSpace` | `xs` 4 (parts of one thing), `sm` 8 (parts side by side), `md` 12 (between list items), `lg` 16 (inside cards and sheets, screen sides). Between timeline cards: `sm` 8 (`fogTimelineCardGap`). `xl` 24 (between groups), `xxl` 32 (outer edge on wide screens). `xxs` 2 only inside chips and badges |
| Corners | `AppRadius` | `control` 4 (buttons, inputs, code blocks), `card` 4 (cards, list boxes), `menu` 12 (menus, popovers), `sheet` 16 (sheets, dialogs), `sidebarAction` 8 ("New Drop" and "Today's note" at the top of the desktop sidebar). Tags use `StadiumBorder` (`AppRadius.pill`) |
| Type | `AppText` | `badge` 11 (counts only), `caption` 13 (times, sources, tags, help text), `body` 14 (screen text, buttons), `content` 16 (Fog and Drop bodies, line height 24), `title` 20 (page heading, once per screen). `code` 14 is for code and uses the bundled monospace font `AppText.monoFamily` (Fogdrop Mono). Inline code is `inlineCodeScale` (14/16) of the text around it. Icons inside text (the task box in Drop list excerpts) are `inlineIconScale` (1.1) of the text, lowered by `inlineIconDrop` (0.18 of the text size) from the baseline to sit at the text's middle |
| Sidebar buttons | `AppSidebar` | `primaryActionHeight` 48 ("New Drop", filled with the primary colour), `secondaryActionHeight` 40 ("Today's note", a quieter fill). Both share width and corners |
| Lists | `AppList` | `column` 28 (the leading column of bullets, numbers and `- [ ]` rows; one nesting level is the same width), `bullet` 6 (dot diameter). The timeline cards, the Fog composer and the Drop editor all use the same values |
| Link cards | `AppLinkCard` | `imageAspectRatio` 1200/630 (the article image across the top of a reading card), `draftThumbnail` 56 (the square image in the composer's draft card) |
| Weight | `AppWeight` | Only `regular` 400 and `medium` 500. No bold (700) |
| Colour | `context.appColors` | `page`, `card`, `text`, `textSecondary`, `textDisabled`, `border`, `divider`, `link`, `tagBackground`, `tagText`, `danger`, `codeBackground` (behind code blocks and inline code), `sourceBand` (the strip on the left of cards from outside sources), `placeholder` (the grey bars of loading skeletons) |

The monospace font is JetBrains Mono NL (OFL), cut down to the characters we need (`app/assets/fonts/README.md`).
The Web has no real `monospace` face, and naming one alone falls back to the body font.

Colours are built from the `ColorScheme`, so the same role names work in the standard and coffee palettes, light and dark.

## How to write it

```dart
Padding(
  padding: const EdgeInsets.all(AppSpace.lg),
  child: Text(
    label,
    style: AppText.caption.copyWith(color: context.appColors.textSecondary),
  ),
)
```

- Use `AppSpace` for `EdgeInsets` and for childless `SizedBox` gaps. `EdgeInsets.zero` is fine.
- To make text quieter, pick `textSecondary` or `textDisabled`. Don't use `withAlpha` or `withValues(alpha:)`.
- Red (`danger`) is for errors only. The primary colour (`link`) is for actions, links and selection only.
- No shadows (`elevation`). The theme sets menu shadows.
- For emphasis, reach for colour first, then spacing, then weight, and size last.
- Timeline header rows use grey icons (`textSecondary`) and short source labels such as "Mastodon · @name" or "Updated a Drop".
- Cards from outside sources such as weather or Mastodon use `TimelineCard(external: true)`, which adds a thin strip on the left (`sourceBand`, 3px). Your own Fogs and Drop activity don't get one.
- Build bullet, number and checkbox (`- [ ]`) rows with `FogListRow` and `FogTaskLine` (`app/lib/editor/fog_task_component.dart`). Dots are `FogBulletMarker`, numbers `FogOrdinalMarker` and checkboxes `FogTaskCheckbox`. The timeline cards, the Fog composer and the Drop editor share these parts, so text looks the same while writing and reading. Dots and checkboxes line up with the middle of the first line, and rows are at least 24px tall. TODO rows use the `fogCheckboxColumnWidth` (40) column.
- Links (`[[Drop]]`, `#tag`, web links) get the accent colour and an underline through `fogLinkStyle` and friends, in the composer as on cards. Rules (`---`) are `fogRuleHeight` (24) tall in the `divider` colour.
- The settings screen is a single list. Groups use `SettingsSection` (`app/lib/ui/components/settings_section.dart`): a small grey heading, the rows, and a thin line, with no box around them. Rows that belong to the row above (the weather city, Mastodon saving, tokens) use `SettingsSubTile` or `SettingsSubSwitch` and line their text up with the text above (`settingsTextInset`, 56px). Rows that disconnect or delete use `destructive: true` for red text (`danger`). Don't add rows for features that don't work yet.

## When no value fits

Don't write the number in place. Add a named token to `design_tokens.dart`, say in a comment what it is for,
and update the table in `documents/design-tokens.md`. A new token always shows in the diff, which is where it gets judged.

## How the rules are enforced

1. **Source check test** (`app/test/design/design_rules_test.dart`)
   It reads the Dart files in `lib/` and counts these patterns (not inside comments or strings):

   | Rule | Fails on |
   | --- | --- |
   | `spacing` | A non-zero number in `EdgeInsets.*(…)` or a childless `SizedBox(width:/height:)` |
   | `radius` | `Radius.circular(number)`, `BorderRadius.circular(number)` |
   | `font-size` | `fontSize: number` |
   | `font-weight` | `FontWeight.*` (use `AppWeight`) |
   | `font-family` | A font name as a string, like `fontFamily: '…'` (code uses `AppText.code` or `AppText.monoFamily`) |
   | `color` | `Color(…)`, `Color.fromARGB/fromRGBO`, `Colors.*` (`Colors.transparent` is allowed) |
   | `alpha` | `withAlpha`, `withValues`, `withOpacity` |
   | `elevation` | `elevation:` with a number of 1 or more |

   `lib/theme/`, `*.g.dart`, `*.freezed.dart` and `lib/l10n/` are skipped.

2. **A baseline that only tightens**
   Existing code is recorded in `app/test/design/design_rules_baseline.json` as a count per rule and per file.
   - A count above the baseline fails. New code has to use tokens from the start.
   - A count below the baseline also fails, asking you to lower the baseline. To lower it, run
     `FOGDROP_DESIGN_BASELINE=update flutter test test/design/design_rules_test.dart`.
     This update only lowers numbers; it never raises them or adds files.
   - Never raise a number in the baseline by hand. Reviews check that the diff of this file only goes down.

3. **Tests of the tokens themselves** (`app/test/design/design_tokens_test.dart`)
   They check that spacing is a multiple of 4, that there are two weights, that every palette and brightness puts `AppColors` in the theme,
   and that body text, secondary text and tag text reach a contrast ratio of 4.5 or more against their backgrounds.

4. **When an AI writes code**: the two tests above check the same rules. Point the AI at this page and the tests.

5. **CI**: the `web-shell` job of `Fogdrop CI` runs the two tests above.

## Motion (the water motif)

Fogdrop's small motions all come from one image: a drop falls and ripples spread on the water. Times and sizes come from `AppMotion` in `app/lib/theme/app_motion.dart`.

| Rule | Token | Values and roles |
| --- | --- | --- |
| One loading cycle | `AppMotion.loaderCycle` | 1200ms. A drop falls and two ripples spread |
| Arrival ripple | `AppMotion.arrivalRipple` | 650ms. Spreads once on the card of a Fog you just posted |
| Loader size | `AppMotion.loaderSize` / `loaderSizeSmall` | 40 (loading a screen or list) / 28 (short rows such as the end of a list) |
| Wait before skeletons | `AppMotion.skeletonDelay` | 300ms. If loading finishes sooner, the real cards appear without skeletons |
| Skeleton swap | `AppMotion.skeletonFade` | 200ms. Skeletons and real cards cross-fade |
| Wait for sources | `AppMotion.sourcesSettleTimeout` | 1500ms. The first timeline stays as skeletons until Mastodon, weather and Drop activity are all in, or until this time passes |
| Late card | `AppMotion.lateCardAppear` | 250ms. A card that arrives after the first paint grows in height and fades in (`TimelineAppear`) |

- The parts are in `app/lib/ui/components/`: `DropGlyph` is the Drop mark (filled when selected, outlined when not), `WaterLoader` is the loader and `ArrivalRipple` marks a new post.
- Use `WaterLoader` when a screen or list loads. Small waits inside a row, such as in a button or pull to refresh, keep the thin `CircularProgressIndicator`.
- When the device asks for less motion (`MediaQuery.disableAnimations`), nothing moves. `WaterLoader` shows a still drop and `ArrivalRipple` does nothing. Do the same for any new motion.
- Keep motions short and one-off. Only `WaterLoader` repeats, while something is loading.
- Only the first load of the timeline (when nothing is shown yet) uses `TimelineSkeleton`, placeholder cards as tall as a short Fog. They don't shimmer. Refreshing or loading older cards keeps the current cards on screen instead. The first load waits until the sources in use are in and shows them together; only cards that arrive later are slid in with `TimelineAppear`.

## Next

- Timeline cards are built from `TimelineCard` (the shell) and `TimelineCardHeader` (the time, source and menu row) in `app/lib/ui/components/timeline_card.dart`. A rule that fails on `Card` or decorated `Container` outside these parts comes next.
- Golden tests for the shell parts alone (kept few, since fonts make them flaky).
- Once the rules settle, the same checks can become a Dart analyzer plugin, so the editor warns as you type.
