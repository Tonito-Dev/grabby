import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grabby/services/music/track.dart';
import 'package:grabby/ui/theme/neu_theme.dart';
import 'package:grabby/ui/viewer/lyric_card.dart';

void main() {
  const track = Track(source: TrackSource.file, ref: '/x.m4a', title: 'A really long song title that goes on', artist: 'Some Artist');
  final long = List.generate(9, (i) => 'This is a fairly long lyric line number $i that wraps across the card');
  for (final scale in [1.0, 1.6]) {
    for (final size in [const Size(360, 780), const Size(400, 640)]) {
      testWidgets('no overflow scale=$scale size=$size', (tester) async {
        tester.view.physicalSize = size * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(MaterialApp(theme: buildTheme(Brightness.dark), 
          home: MediaQuery(
            data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
            child: LyricCardScreen(track: track, lines: long, before: const ['Before one', 'Before two is longer here'], after: const ['After one', 'After two']),
          ),
        ));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Before two is longer here'), findsNothing); // too long: nearby lines dropped
        await tester.tap(find.text('Square'));
        await tester.pump(const Duration(milliseconds: 500));
      });
    }
  }
  testWidgets('short quote keeps nearby lines', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: buildTheme(Brightness.dark), 
      home: const LyricCardScreen(track: track, lines: ['Hello from the other side'], before: ['Line above'], after: ['Line below']),
    ));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Line above'), findsOneWidget);
    expect(find.text('Line below'), findsOneWidget);
  });
}
