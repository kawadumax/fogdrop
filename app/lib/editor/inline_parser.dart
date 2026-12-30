class InlineParser {
  /// `[[Drop title]]`. Tags are read by `FogReferences` (#163).
  static final wikiLinkPattern = RegExp(r'\[\[[^\]]+\]\]');
}
