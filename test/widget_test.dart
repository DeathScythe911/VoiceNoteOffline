import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_note_offline/main.dart';

void main() {
  testWidgets('VoiceNote home, transcript and settings', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 892);
    final dm = FontLoader('DM Sans')
      ..addFont(rootBundle.load('assets/fonts/DMSans_400Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/DMSans_700Bold.ttf'));
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await dm.load();
    await icons.load();
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(key: key, child: const VoiceNoteApp(preview: true)),
    );
    await tester.pumpAndSettle();
    Future<void> shot(String file) async {
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(file).writeAsBytes(data!.buffer.asUint8List());
      });
    }

    await shot('home.png');
    expect(find.text('Choose audio'), findsOneWidget);
    await tester.tap(find.text('Auto-detect'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text('English'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'This is a test.');
    await tester.pumpAndSettle();
    expect(find.text('4 words'), findsOneWidget);
    await tester.tap(find.byTooltip('Expand'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await shot('settings.png');
    expect(find.text('Skip silence'), findsOneWidget);
    tester.view.physicalSize = const Size(320, 650);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('4 words'), findsOneWidget);
  });
}
