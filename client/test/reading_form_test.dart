import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insulink/main.dart';
import 'package:insulink/models.dart';
import 'package:insulink/strings.dart';
import 'package:insulink/widgets.dart';

import 'fake_server.dart';

/// The simpler reading form and the Palestinian food table (FR-05, FR-07). Patients see it in Arabic.
void main() {
  const save = '/api/v1/entries/readings';
  String ar(String key) => const S('ar')(key);
  late FakeServer server;
  setUp(() => server = FakeServer()
    ..foods = [
      {'id': 'f1', 'name_ar': 'مقلوبة', 'name_en': 'Maqluba', 'portion': 'صحن فيه كوب أرز مطبوخ', 'carbs_g': 50.0},
      {'id': 'f2', 'name_ar': 'أرز بالحليب', 'name_en': 'Rice pudding', 'portion': 'نصف كوب', 'carbs_g': 28.0},
      {'id': 'f3', 'name_ar': 'كنافة', 'name_en': 'Knafeh', 'portion': 'قطعة', 'carbs_g': 40.0},
    ]);

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await settle(t); // let a focused field finish scrolling into view
    await t.ensureVisible(f.last);
    await settle(t);
    await t.tap(f.last);
    await settle(t);
  }

  Finder field(String key) => find.widgetWithText(TextFormField, ar(key));

  Future<void> open(WidgetTester t, {double width = 1080, double scale = 1}) async {
    t.view.physicalSize = Size(width, 2340);
    t.view.devicePixelRatio = 2.75;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    await t.runAsync(() => server.signedIn());
    await t.pumpWidget(InsulinkApp(state: server.state));
    await settle(t);
    await tap(t, find.text(ar('new_reading')));
  }

  test('the spelling of a food does not matter', () {
    final foods = [for (final f in server.foods) Food.fromJson(f)];
    List<String> ids(String q) => [for (final f in searchFoods(foods, q)) f.id];
    expect(ids('المقلوبه'), ['f1']);
    expect(ids('كنافه'), ['f3']);
    expect(ids('ارز'), ['f2']);
    expect(ids('rice'), ['f2']);
    expect(ids(''), hasLength(3));
    expect(ids('سوشي'), isEmpty);
  });

  testWidgets('a food from the table fills in the carbohydrates; half a plate is half', (t) async {
    await open(t);
    await t.enterText(find.byKey(const ValueKey('glucose')), '180');
    await tap(t, find.text(ar('insulin_no')));
    await tap(t, find.text(ar('meal')));
    await t.enterText(field('food'), 'مقلوبه');
    await settle(t);
    expect(find.text('كنافة'), findsNothing);
    await tap(t, find.text('مقلوبة'));
    expect(find.text('50'), findsOneWidget);
    expect(find.text(ar('food_estimate')), findsOneWidget);
    await tap(t, find.text('½'));
    expect(find.text('25'), findsOneWidget);
    await tap(t, find.text(ar('add')));
    await tap(t, find.text(ar('save')));
    expect((server.posted[save]!.single['meals'] as List).single,
        {'description': 'مقلوبة', 'portion': '½ × صحن فيه كوب أرز مطبوخ', 'carbs_g': 25.0, 'food_item_id': 'f1', 'source': 'text'});
  });

  testWidgets("a changed number is the patient's own; another name removes the old carbohydrates", (t) async {
    await open(t);
    await t.enterText(find.byKey(const ValueKey('glucose')), '180');
    await tap(t, find.text(ar('insulin_no')));
    await tap(t, find.text(ar('meal')));
    await tap(t, find.text('كنافة'));
    await t.enterText(field('food'), 'كنافة بيتية');
    await settle(t);
    expect(find.text('40'), findsNothing);
    expect(find.text(ar('food_missing')), findsOneWidget);
    await t.enterText(field('food'), 'كنافة');
    await settle(t);
    await tap(t, find.widgetWithText(ListTile, 'كنافة'));
    await t.enterText(field('carbs'), '55');
    await tap(t, find.text(ar('add')));
    await tap(t, find.text(ar('save')));
    final m = (server.posted[save]!.single['meals'] as List).single as Map;
    expect(m['carbs_g'], 55);
    expect(m.containsKey('food_item_id'), isFalse);
  });

  testWidgets('exercise and insulin by tapping; the insulin type is required', (t) async {
    await open(t);
    await t.enterText(find.byKey(const ValueKey('glucose')), '120');
    await tap(t, find.text(ar('exercise')));
    await tap(t, find.text('كرة قدم'));
    await tap(t, find.text('30 دقيقة'));
    await tap(t, find.text(ar('high')));
    await tap(t, find.text(ar('add')));
    await tap(t, find.text(ar('insulin_yes')));
    await t.enterText(field('units'), '5');
    await tap(t, find.text(ar('add')));
    expect(find.text(ar('required')), findsOneWidget);
    await tap(t, find.text(ar('rapid')));
    await tap(t, find.text(ar('add')));
    await tap(t, find.text(ar('save')));
    final e = server.posted[save]!.single;
    expect(e['exercise'], {'type': 'كرة قدم', 'duration_min': 30, 'intensity': 'high', 'source': 'text'});
    expect((e['insulin'] as List).single, {'kind': 'rapid', 'units': 5.0, 'source': 'text'});
  });

  testWidgets('a reading is not saved until the patient answers about insulin', (t) async {
    await open(t);
    final yes = find.text(ar('insulin_yes')), no = find.text(ar('insulin_no')), more = find.text(ar('insulin_more'));
    await t.enterText(find.byKey(const ValueKey('glucose')), '120');
    await tap(t, find.text(ar('save')));
    expect(find.text(ar('insulin_answer')).hitTestable(), findsOneWidget);
    await tap(t, yes);
    await tap(t, find.text(ar('cancel'))); // yes without a dose is no answer
    await tap(t, find.text(ar('save')));
    expect(server.posted[save], isNull);
    await tap(t, yes);
    await tap(t, find.text(ar('basal')));
    await t.enterText(field('units'), '12');
    await tap(t, find.text(ar('add')));
    expect(find.text(ar('insulin_answer')), findsNothing);
    expect(more, findsOneWidget);
    await tap(t, no); // changed their mind
    expect(more, findsNothing);
    await tap(t, find.text(ar('save')));
    expect(server.posted[save]!.single['insulin'], isEmpty);
  });

  testWidgets('the dose goes with the check before the meal; after it only an extra dose is asked', (t) async {
    await open(t);
    await t.enterText(find.byKey(const ValueKey('glucose')), '120');
    for (final before in ['fasting', 'pre_meal']) {
      await tap(t, find.text(ar(before)));
      expect(find.text(ar('insulin_meal')), findsOneWidget);
      await tap(t, find.text(ar('save')));
      expect(find.text(ar('insulin_answer')), findsOneWidget);
    }
    await tap(t, find.text(ar('post_meal')));
    expect(find.text(ar('insulin_answer')), findsNothing);
    expect(find.text(ar('insulin_extra')), findsOneWidget);
    await tap(t, find.text(ar('save'))); // an extra dose is optional
    expect(server.posted[save]!.single['insulin'], isEmpty);
  });

  testWidgets('a check before or after eating names its meal', (t) async {
    await open(t);
    await t.enterText(find.byKey(const ValueKey('glucose')), '120');
    await tap(t, find.text(ar('bedtime')));
    expect(find.text(ar('which_meal')), findsNothing);
    await tap(t, find.text(ar('post_meal')));
    expect(find.text(ar('which_meal')), findsOneWidget);
    await tap(t, find.text(ar('breakfast')));
    await tap(t, find.text(ar('save')));
    final e = server.posted[save]!.single;
    expect((e['context'], e['meal_name']), ('post_meal', 'breakfast'));
  });

  testWidgets('another meal is saved without a name', (t) async {
    await open(t);
    await t.enterText(find.byKey(const ValueKey('glucose')), '120');
    await tap(t, find.text(ar('post_meal')));
    await tap(t, find.text(ar('other_meal')));
    await tap(t, find.text(ar('save')));
    expect(server.posted[save]!.single.containsKey('meal_name'), isFalse);
  });

  testWidgets('adding the meal after the dose does not turn the check into one after the meal', (t) async {
    await open(t);
    await t.enterText(find.byKey(const ValueKey('glucose')), '120');
    await tap(t, find.text(ar('insulin_yes')));
    await tap(t, find.text(ar('rapid')));
    await t.enterText(field('units'), '4');
    await tap(t, find.text(ar('add')));
    await tap(t, find.text(ar('meal')));
    await tap(t, find.text('مقلوبة'));
    await tap(t, find.text(ar('add')));
    await tap(t, find.text(ar('save')));
    final e = server.posted[save]!.single;
    expect(e['context'], isNot('post_meal'));
    expect((e['insulin'] as List).single, containsPair('units', 4.0));
  });

  testWidgets('after the meal the earlier dose is shown, and an extra one can be added', (t) async {
    final now = DateTime.now(), earlier = now.subtract(const Duration(minutes: 1));
    final dose = ar('n_units').replaceAll('{a}', '6');
    server.today = [reading(extra: {'insulin': [{'kind': 'rapid', 'units': 6.0, 'taken_at': earlier.toUtc().toIso8601String()}]})];
    await open(t);
    await t.enterText(find.byKey(const ValueKey('glucose')), '220');
    await tap(t, find.text(ar('post_meal')));
    if (now.hour >= 4) expect(find.textContaining(dose), findsOneWidget); // the day before is not loaded
    await tap(t, find.text(ar('insulin_extra_add')));
    await tap(t, find.text(ar('rapid')));
    await t.enterText(field('units'), '2');
    await tap(t, find.text(ar('add')));
    await tap(t, find.text(ar('save')));
    expect((server.posted[save]!.single['insulin'] as List).single, {'kind': 'rapid', 'units': 2.0, 'source': 'text'});
  });

  testWidgets('Save is always in view, and shows what is missing', (t) async {
    await open(t);
    expect(find.text(ar('save')).hitTestable(), findsOneWidget);
    await t.drag(find.byType(SingleChildScrollView).last, const Offset(0, -900));
    await settle(t);
    await t.tap(find.descendant(of: find.byType(ActionButton), matching: find.text(ar('save'))));
    await settle(t);
    expect(find.text(ar('required')).hitTestable(), findsOneWidget);
    expect(find.text(ar('insulin_answer')), findsOneWidget);
  });

  testWidgets('fits a small phone with very large text', (t) async {
    await open(t, width: 880, scale: 1.6); // 320 dp wide
    for (final x in ['meal', 'insulin_yes', 'exercise']) {
      await tap(t, find.text(ar(x)));
      await tap(t, find.text(ar('cancel')));
    }
    expect(t.takeException(), isNull);
  });
}
