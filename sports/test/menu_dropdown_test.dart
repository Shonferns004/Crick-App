import 'package:actiscore/data/picture_api.dart';
import 'package:actiscore/data/repository.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/help_screen.dart';
import 'package:actiscore/ui/home_screen.dart';
import 'package:actiscore/ui/picture_picker.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Pictures extends PictureApi {
  const _Pictures();

  @override
  Future<List<Design>> designs(PictureKind kind) async => [
    Design(id: 'lion', name: 'Lion', url: 'https://x.test/${kind.name}/lion'),
    Design(id: 'eagle', name: 'Eagle', url: 'https://x.test/${kind.name}/eagle'),
  ];
}

void main() {
  testWidgets('the account menu has arrows only on dropdowns, and an opened '
      'one moves to the top', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(400, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      AppScope(
        state: AppState(CricketRepository()),
        child: MaterialApp(theme: AppTheme.build(), home: const HomeScreen()),
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Profile'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));

    final title = find.text('Others');
    await tester.scrollUntilVisible(
      title,
      120,
      scrollable: find
          .ancestor(
            of: find.text('Your Cricket Profile'),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pump(const Duration(milliseconds: 300));
    final list = find.ancestor(of: title, matching: find.byType(Scrollable)).first;
    expect(
      find.descendant(of: list, matching: find.byIcon(Icons.chevron_right)),
      findsNothing,
    );
    expect(
      find.descendant(
        of: list,
        matching: find.byIcon(Icons.chevron_right_rounded),
      ),
      findsNothing,
    );
    // Low on the screen, where most of the dropdown would stay hidden.
    await tester.drag(list, Offset(0, 420 - tester.getTopLeft(title).dy));
    await tester.pump(const Duration(seconds: 1));
    final before = tester.getTopLeft(title).dy;
    expect(before, inInclusiveRange(300, 450));
    await tester.tap(title);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final after = tester.getTopLeft(title).dy;
    expect(after, lessThan(before - 100));
    // At the top, or as far up as the list can go.
    final place = tester.state<ScrollableState>(list).position;
    if (place.pixels < place.maxScrollExtent - 1) {
      expect(after - tester.getTopLeft(list).dy, lessThan(40));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('an answer of the help page moves to the top', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 560));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.build(), home: const HelpScreen()),
    );
    final question = find.text('How do I add my team?');
    final before = tester.getTopLeft(question).dy;
    await tester.tap(question);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(question).dy, lessThan(before));
    expect(find.textContaining('choose Add team'), findsOneWidget);
  });

  testWidgets('a banner or logo comes from the phone or the gallery', (
    tester,
  ) async {
    String? answer = 'nothing yet';
    Future<void> open(PictureKind kind, {bool hasOne = false}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => answer = await pickPicture(
                context,
                kind,
                hasOne: hasOne,
                api: const _Pictures(),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    await open(PictureKind.logo);
    expect(find.text('Upload from device'), findsOneWidget);
    expect(find.text('Remove logo'), findsNothing);
    await tester.tap(find.text('Select from gallery'));
    await tester.pumpAndSettle();
    expect(find.text('Select a logo'), findsOneWidget);
    await tester.tap(find.text('Eagle'));
    await tester.pumpAndSettle();
    expect(answer, 'https://x.test/logo/eagle');

    await open(PictureKind.banner, hasOne: true);
    await tester.tap(find.text('Remove banner'));
    await tester.pumpAndSettle();
    expect(answer, '');

    await open(PictureKind.banner);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(answer, isNull);
  });
}
