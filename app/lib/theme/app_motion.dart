// Motion tokens: how long Fogdrop's small water motions take and how big
// the loader is. The rules for motion are in documents/design-tokens.md.
//
// Every motion here is skipped when the system asks for less motion
// (MediaQuery.disableAnimations): the widgets then show a still droplet
// and no ripple.

/// Timing and size for the water motif (loader, arrival ripple).
abstract final class AppMotion {
  /// One loop of [WaterLoader]: a droplet falls and a ripple spreads.
  static const Duration loaderCycle = Duration(milliseconds: 1200);

  /// The ripple that spreads once over a Fog you just posted.
  static const Duration arrivalRipple = Duration(milliseconds: 650);

  /// The default size of [WaterLoader] where a screen or list is loading.
  static const double loaderSize = 40;

  /// The [WaterLoader] size inside a short row or list footer.
  static const double loaderSizeSmall = 28;

  /// How long a first load may take before its skeleton cards appear, so a
  /// fast load never flashes them.
  static const Duration skeletonDelay = Duration(milliseconds: 300);

  /// The fade between the skeleton cards and the real Timeline.
  static const Duration skeletonFade = Duration(milliseconds: 200);

  /// How long the first Timeline waits for every source (Mastodon, weather,
  /// Drop activity) before it shows what has arrived. Sources that come later
  /// slide in with [lateCardAppear].
  static const Duration sourcesSettleTimeout = Duration(milliseconds: 1500);

  /// How a card that arrives after the Timeline is on screen opens up: its
  /// height grows from zero while it fades in.
  static const Duration lateCardAppear = Duration(milliseconds: 250);
}
