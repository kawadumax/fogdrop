import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/theme/app_motion.dart';
import 'package:fogdrop/ui/components/drop_glyph.dart';
import 'package:fogdrop/ui/components/water_motion.dart';

Widget _host(Widget child, {bool reduceMotion = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduceMotion),
    child: Scaffold(body: Center(child: child)),
  ),
);

void main() {
  group('DropGlyph', () {
    testWidgets('takes size and color from the surrounding IconTheme', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const IconTheme(
            data: IconThemeData(size: 30, color: Colors.teal),
            child: DropGlyph(),
          ),
        ),
      );
      final box = tester.getSize(find.byType(DropGlyph));
      expect(box, const Size.square(30));
      final paint = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byType(DropGlyph),
          matching: find.byType(CustomPaint),
        ),
      );
      expect((paint.painter! as DropGlyphPainter).color, Colors.teal);
    });

    testWidgets('can stand in for an Icon in the bottom navigation', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            bottomNavigationBar: BottomNavigationBar(
              currentIndex: 1,
              items: const [
                BottomNavigationBarItem(
                  icon: Icon(Icons.timeline),
                  label: 'Timeline',
                ),
                BottomNavigationBarItem(
                  icon: DropGlyph(filled: false),
                  activeIcon: DropGlyph(),
                  label: 'Drop',
                ),
              ],
            ),
          ),
        ),
      );
      final glyph = tester.widget<DropGlyph>(find.byType(DropGlyph));
      expect(glyph.filled, isTrue);
      expect(find.text('Drop'), findsOneWidget);
    });
  });

  group('WaterLoader', () {
    testWidgets('a droplet falls, then a ripple spreads', (tester) async {
      await tester.pumpWidget(_host(const WaterLoader()));
      expect(
        tester.getSize(find.byType(WaterLoader)).width,
        AppMotion.loaderSize,
      );
      expect(find.byKey(const ValueKey('water-loader-still')), findsNothing);
      // Falling: no ring yet.
      expect(
        find.descendant(
          of: find.byType(WaterLoader),
          matching: find.byType(Opacity),
        ),
        findsNothing,
      );
      await tester.pump(AppMotion.loaderCycle * 0.7);
      // Landed: the ripple rings are showing.
      expect(
        find.descendant(
          of: find.byType(WaterLoader),
          matching: find.byType(Opacity),
        ),
        findsWidgets,
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('stays still when the system asks for less motion', (
      tester,
    ) async {
      await tester.pumpWidget(_host(const WaterLoader(), reduceMotion: true));
      expect(find.byKey(const ValueKey('water-loader-still')), findsOneWidget);
      // Nothing is ticking, so the frame settles.
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('ArrivalRipple', () {
    const card = SizedBox(width: 300, height: 80, child: Text('Fog'));

    testWidgets('plays once when play turns on', (tester) async {
      await tester.pumpWidget(
        _host(const ArrivalRipple(play: false, child: card)),
      );
      expect(find.byKey(const ValueKey('arrival-ripple')), findsNothing);

      await tester.pumpWidget(
        _host(const ArrivalRipple(play: true, child: card)),
      );
      await tester.pump(AppMotion.arrivalRipple * 0.3);
      expect(find.byKey(const ValueKey('arrival-ripple')), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('arrival-ripple')), findsNothing);

      // Staying on does not play it again.
      await tester.pumpWidget(
        _host(const ArrivalRipple(play: true, child: card)),
      );
      await tester.pump(AppMotion.arrivalRipple * 0.3);
      expect(find.byKey(const ValueKey('arrival-ripple')), findsNothing);
      expect(find.text('Fog'), findsOneWidget);
    });

    testWidgets('reads play from ArrivalRippleScope', (tester) async {
      await tester.pumpWidget(
        _host(
          ArrivalRippleScope(
            play: true,
            child: Builder(
              builder: (context) => ArrivalRipple(
                play: ArrivalRippleScope.playOf(context),
                child: card,
              ),
            ),
          ),
        ),
      );
      await tester.pump(AppMotion.arrivalRipple * 0.3);
      expect(find.byKey(const ValueKey('arrival-ripple')), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('shows no ripple when the system asks for less motion', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(const ArrivalRipple(play: true, child: card), reduceMotion: true),
      );
      await tester.pump(AppMotion.arrivalRipple * 0.3);
      expect(find.byKey(const ValueKey('arrival-ripple')), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });
}
