import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:masterskaya/demo.dart';
import 'package:masterskaya/main.dart';

void main() {
  testWidgets('Экраны деморежима', (t) async {
    const sdk = String.fromEnvironment('PREVIEW_SDK');
    if (sdk.isEmpty) fail('Укажите --dart-define=PREVIEW_SDK=<путь к Flutter>');
    final dir = Directory('build/preview')..createSync(recursive: true);
    await t.runAsync(() async {
      for (final (name, fonts) in [
        (
          'Roboto',
          [
            'roboto-regular.ttf',
            'roboto-medium.ttf',
            'roboto-bold.ttf',
            'roboto-black.ttf',
          ],
        ),
        ('MaterialIcons', ['materialicons-regular.otf']),
      ]) {
        final loader = FontLoader(name);
        for (final font in fonts) {
          loader.addFont(
            Future.value(
              ByteData.sublistView(
                File(
                  '$sdk/bin/cache/artifacts/material_fonts/$font',
                ).readAsBytesSync(),
              ),
            ),
          );
        }
        await loader.load();
      }
    });
    addTearDown(t.view.reset);
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    final key = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: Workshop(
          initial: DemoApi(now: () => DateTime.utc(2026, 12, 29, 12, 12)),
        ),
      ),
    );
    await t.pumpAndSettle();
    for (final (i, name) in [
      'Главная',
      'Заказы',
      'Расчёт',
      'Партия',
      'Рецепты',
      'Анна Примерова',
    ].indexed) {
      if (i > 0) {
        if (name == 'Анна Примерова') {
          await t.tap(find.text('Заказы').last);
          await t.pumpAndSettle();
        }
        await t.tap(find.text(name).last);
        await t.pumpAndSettle();
      }
      await t.runAsync(() async {
        final img =
            await (key.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 1);
        final buf = await img.toByteData(format: ui.ImageByteFormat.png);
        File(
          '${dir.path}/ui-$i.png',
        ).writeAsBytesSync(buf!.buffer.asUint8List());
        img.dispose();
      });
    }
  });
}
