# Fogdrop fonts

## Fogdrop Japanese

Both fonts are subsets of Noto Sans CJK JP Regular 2.004 from
[Noto CJK](https://github.com/notofonts/noto-cjk), licensed under
[SIL OFL 1.1](OFL.txt). They share the same Japanese outlines. Latin and
monospace text keep their original primary faces.

- `FogdropJapanese-UI-7eaab696.otf` is the startup face (less than 256 KiB).
  It covers Japanese localization strings, hard-coded UI strings, common
  punctuation and kana, and the glyphs historically checked for Japanese forms.
- `FogdropJapanese-Full-ce789058.otf` is the existing full Fogdrop Japanese
  repertoire (6,389,264 bytes; 10,951 Unicode entries). Web keeps it out of
  the font manifest and loads it after the first Japanese UI frame. Native
  app startup can register it directly from the local bundle.

Characters outside the startup subset may temporarily use Flutter/platform
fallbacks until the full face arrives. If the extra download fails, it does
not block the app or posting. The font filenames are content-versioned and
only those two files use long private browser caching.

To regenerate the full face from the upstream Regular TTC, use
`python3 tool/subset_japanese_font.py /path/to/NotoSansCJK-Regular.ttc output.otf`.
Then, from `app/`, use
`python3 tool/subset_japanese_startup_font.py FULL.otf STARTUP.otf`.
When glyphs change, use each output's printed SHA-256 prefix in its filename
and update the asset paths in `pubspec.yaml`, the Dart loader and
`web/_headers` as applicable.

Full asset checksum:
`ce7890586a3efb83f94357f88a99bf0ee6d02ba8ee80db6d8911990c3b99a944`.

## Fogdrop Mono

`FogdropMono-663e6405.ttf` is a subset of JetBrains Mono NL Regular 2.304 from
[JetBrains Mono](https://github.com/JetBrains/JetBrainsMono), licensed under
[SIL OFL 1.1](OFL-JetBrainsMono.txt). It is the face of `AppText.code` and
`AppText.monoFamily` (code blocks, inline code, tokens). The NL ("no
ligatures") cut keeps `->`, `!=` and the like as written. It holds Basic
Latin, Latin-1, general punctuation, arrows and box drawing (44,036 bytes);
Japanese in code falls back to Fogdrop Japanese.

To regenerate it from the release zip, from `app/`:

```
pyftsubset JetBrainsMonoNL-Regular.ttf \
  --unicodes="U+0020-007E,U+00A0-00FF,U+2010-2027,U+2030-203A,U+2190-2193,U+2500-257F,U+FFFD" \
  --layout-features='kern' --name-IDs='*' --output-file=out.ttf
```

Then use the first 8 hex digits of its SHA-256 in the filename and update
`pubspec.yaml` and `web/_headers`.
