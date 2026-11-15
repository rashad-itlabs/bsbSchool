import 'package:bsbschool/core/l10n/l10n.dart';
import 'package:bsbschool/dr/screens/homework_detail_screen.dart';
import 'package:bsbschool/dr/theme/dr_theme.dart';
import 'package:bsbschool/features/homework/data/models/homework_model.dart';
import 'package:bsbschool/features/homework/domain/entities/homework.dart';
import 'package:bsbschool/features/homework/domain/entities/homework_file.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _base = 'https://online.bsb.edu.az/uploads/homework';

/// The three files of the live `home_works` row 9873, as `GET /homework`
/// sends them.
const _threeFiles = [
  {
    'url': '$_base/1793941845_dc8YUf_Screen_Shot_2026-11-06_at_09.07.36.png',
    'name': 'Screen Shot 2026-11-06 at 09.07.36.png',
    'size': 90345,
  },
  {
    'url': '$_base/1793941845_ExqWde_Screen_Shot_2026-11-06_at_09.08.13.png',
    'name': 'Screen Shot 2026-11-06 at 09.08.13.png',
    'size': 91799,
  },
  {
    'url': '$_base/1793941845_o1P0nm_Screen_Shot_2026-11-06_at_09.08.35.png',
    'name': 'Screen Shot 2026-11-06 at 09.08.35.png',
    'size': 91785,
  },
];

HomeworkModel _parse(Map<String, dynamic> fields) =>
    HomeworkModel.fromJson({'id': 9873, 'homework_name': 'Test', ...fields});

void main() {
  group('parsing', () {
    test('every entry of documents is kept, not only the first', () {
      final files = _parse({
        'document': _threeFiles.first['url'],
        'documents': _threeFiles,
      }).files;

      expect(files.map((f) => f.name), [
        'Screen Shot 2026-11-06 at 09.07.36.png',
        'Screen Shot 2026-11-06 at 09.08.13.png',
        'Screen Shot 2026-11-06 at 09.08.35.png',
      ]);
      expect(files.map((f) => f.url), _threeFiles.map((f) => f['url']));
    });

    test('a server without documents still gives its one document', () {
      expect(_parse({'document': '$_base/old.pdf'}).files,
          const [HomeworkFile(url: '$_base/old.pdf')]);
    });

    test('an empty documents list falls back to document', () {
      expect(_parse({'document': '$_base/old.pdf', 'documents': []}).files,
          const [HomeworkFile(url: '$_base/old.pdf')]);
    });

    test('no files at all', () {
      expect(_parse({'document': null, 'documents': []}).files, isEmpty);
    });

    test('an entry without a url is skipped, a missing name is tolerated', () {
      expect(
        _parse({
          'documents': [
            {'name': 'broken.pdf'},
            {'url': '$_base/a.pdf'},
          ],
        }).files,
        const [HomeworkFile(url: '$_base/a.pdf')],
      );
    });
  });

  group('detail screen', () {
    Widget app(Homework homework) => MaterialApp(
          theme: DrTheme.dark,
          locale: const Locale('az'),
          supportedLocales: AppL10n.supportedLocales,
          localizationsDelegates: AppL10n.localizationsDelegates,
          home: HomeworkDetailScreen(homework: homework),
        );

    // A narrow phone: the file names here do not fit on one line, and an
    // overflowing button would fail the test.
    void useNarrowPhone(WidgetTester tester) {
      tester.view.physicalSize = const Size(320, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    testWidgets('several files: one button per file, by name', (tester) async {
      useNarrowPhone(tester);
      await tester.pumpWidget(app(_parse({'documents': _threeFiles})));
      await tester.pumpAndSettle();

      for (final file in _threeFiles) {
        expect(find.text(file['name'] as String), findsOneWidget);
      }
      expect(find.byIcon(Icons.download_rounded), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('one file keeps the generic wording', (tester) async {
      useNarrowPhone(tester);
      await tester.pumpWidget(
        app(_parse({'documents': _threeFiles.sublist(0, 1)})),
      );
      await tester.pumpAndSettle();

      expect(find.text('Faylı yüklə'), findsOneWidget);
      expect(find.byIcon(Icons.download_rounded), findsOneWidget);
    });

    testWidgets('no files: no button', (tester) async {
      useNarrowPhone(tester);
      await tester.pumpWidget(app(_parse({})));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.download_rounded), findsNothing);
    });
  });
}
