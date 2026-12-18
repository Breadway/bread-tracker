// TRACK-60 child experience: parent-assigned items carry their provenance, the editor
// disables what the effective permission does not allow, badges name the parent, and the
// Family section works for a child with no parent linked.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tracker/data/api.dart';
import 'package:tracker/data/database.dart';
import 'package:tracker/data/store.dart';
import 'package:tracker/data/sync.dart';
import 'package:tracker/state.dart';
import 'package:tracker/ui/family.dart';
import 'package:tracker/ui/items.dart';

class MemStore extends Store {
  MemStore(super.prefs);
  String? _t = 'tok';
  @override
  Future<String?> get token async => _t;
  @override
  Future<void> saveToken(String t) async => _t = t;
  @override
  Future<void> clearToken() async => _t = null;
}

/// Answers every sync with the post-revoke shape of the assigned item: `created_by` is the
/// child (5) again and `effective_permission` is absent entirely (the server omits it when
/// no link is active). This is the row the seq-bumped revoke makes an incremental pull
/// resend.
class ClearedRowApi extends Api {
  ClearedRowApi() : super('http://fake', token: 't');

  @override
  Future<Map<String, dynamic>> sync(
    int since,
    List<Map<String, dynamic>> items,
    List<Map<String, dynamic>> completions, {
    String? epoch,
  }) async => {
    'cursor': 42,
    'items': [
      {
        'id': 'p1',
        'kind': 'chore',
        'name': 'Bins',
        'weekdays': 127,
        'remind_time': null,
        'points': 10,
        'due_date': null,
        'sort': 0,
        'active': true,
        'updated_at': 9999,
        'deleted_at': null,
        'created_by': 5,
        'seq': 77,
      },
    ],
    'completions': <dynamic>[],
    'server_time': 1,
  };
}

class FakeFamilyApi extends Api {
  FakeFamilyApi(this.links) : super('http://fake', token: 't');
  List<FamilyLink> links;
  final accepted = <int>[];

  @override
  Future<List<FamilyLink>> familyLinks() async => links;

  @override
  Future<void> acceptFamilyLink(int id) async {
    accepted.add(id);
    links = [
      for (final l in links)
        if (l.id == id)
          FamilyLink(
            id: l.id,
            direction: l.direction,
            status: 'active',
            permission: l.permission,
            notifyOnComplete: l.notifyOnComplete,
            otherId: l.otherId,
            otherName: l.otherName,
          )
        else
          l,
    ];
  }

  @override
  Future<void> deleteFamilyLink(int id) async {
    links = [
      for (final l in links)
        if (l.id != id) l,
    ];
  }

  @override
  Future<PairCode> createFamilyCode() async =>
      const PairCode('ABCD-EFGH-IJKL', 900);
}

const parentId = 9;

Future<(AppDb, ProviderContainer, FakeFamilyApi)> setup({
  List<FamilyLink> links = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDb(NativeDatabase.memory());
  addTearDown(db.close);
  final store = MemStore(prefs);
  await store.setServerUrl('http://fake');
  await store.setAccount(const Account('http://fake', 5, 'Kid'));
  final fake = FakeFamilyApi(List.of(links));
  final container = ProviderContainer(
    overrides: [
      prefsProvider.overrideWithValue(prefs),
      dbProvider.overrideWithValue(db),
      storeProvider.overrideWithValue(store),
      apiFactoryProvider.overrideWithValue((_, _) => fake),
    ],
  );
  addTearDown(container.dispose);
  return (db, container, fake);
}

Future<ItemRow> seedItem(
  AppDb db, {
  String? effectivePermission,
  int? createdBy = parentId,
}) async {
  await db.upsertItem(
    ItemsCompanion(
      id: const Value('p1'),
      kind: const Value('chore'),
      name: const Value('Bins'),
      weekdays: const Value(127),
      points: const Value(10),
      updatedAt: const Value(100),
      createdBy: Value(createdBy),
      effectivePermission: Value(effectivePermission),
      dirty: const Value(false),
    ),
  );
  return db.select(db.items).getSingle();
}

Future<void> openEditor(
  WidgetTester tester,
  ProviderContainer container,
) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Consumer(
          builder: (context, ref, _) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  final db = container.read(dbProvider);
                  final item = await db.select(db.items).getSingle();
                  if (context.mounted) showItemEditor(context, ref, item: item);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  test('resent cleared-provenance row lifts the local restriction', () async {
    final (db, container, _) = await setup();
    await seedItem(db, effectivePermission: 'complete_only');
    final before = await db.select(db.items).getSingle();
    expect(before.createdBy, parentId);
    expect(before.effectivePermission, 'complete_only');

    final engine = SyncEngine(
      db,
      container.read(storeProvider),
      apiFactory: (_, _) => ClearedRowApi(),
    );
    expect(await engine.sync(), SyncStatus.idle);

    final after = await db.select(db.items).getSingle();
    expect(after.createdBy, 5, reason: 'provenance cleared back to the child');
    expect(
      after.effectivePermission,
      isNull,
      reason:
          'absent effective_permission on a resent row clears the restriction',
    );
  });

  testWidgets('complete_only editor disables fields and hides delete', (
    tester,
  ) async {
    final (db, container, _) = await setup();
    await seedItem(db, effectivePermission: 'complete_only');
    await openEditor(tester, container);

    expect(find.textContaining('complete only'), findsOneWidget);
    final nameField = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Name'),
    );
    expect(nameField.enabled, isFalse);
    final pointsField = tester.widget<TextField>(
      find.widgetWithText(TextField, 'XP when done'),
    );
    expect(pointsField.enabled, isFalse);
    final chip = tester.widget<FilterChip>(find.byType(FilterChip).first);
    expect(chip.onSelected, isNull, reason: 'days are locked at complete_only');
    expect(find.text('Delete'), findsNothing);
  });

  testWidgets('complete_and_reschedule allows days but not rename or delete', (
    tester,
  ) async {
    final (db, container, _) = await setup();
    await seedItem(db, effectivePermission: 'complete_and_reschedule');
    await openEditor(tester, container);

    expect(find.textContaining('complete and reschedule'), findsOneWidget);
    final nameField = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Name'),
    );
    expect(nameField.enabled, isFalse);
    final chip = tester.widget<FilterChip>(find.byType(FilterChip).first);
    expect(chip.onSelected, isNotNull, reason: 'days stay editable');
    expect(find.text('Delete'), findsNothing);
  });

  testWidgets('full permission keeps the editor unrestricted', (tester) async {
    final (db, container, _) = await setup();
    await seedItem(db, effectivePermission: 'full');
    await openEditor(tester, container);

    final nameField = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Name'),
    );
    expect(nameField.enabled, isTrue);
    expect(find.text('Delete'), findsOneWidget);
  });

  testWidgets('own items carry no badge and stay unrestricted', (tester) async {
    final (db, container, _) = await setup();
    await seedItem(db, createdBy: 5);
    await openEditor(tester, container);

    final nameField = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Name'),
    );
    expect(nameField.enabled, isTrue);
    expect(find.text('Delete'), findsOneWidget);
    expect(find.textContaining('complete only'), findsNothing);
  });

  testWidgets('manage items badge names the assigning parent', (tester) async {
    final (db, container, _) = await setup();
    await seedItem(db, effectivePermission: 'complete_only');
    await db
        .into(db.familyLinks)
        .insert(
          const FamilyLinksCompanion(
            id: Value(3),
            direction: Value('child'),
            status: Value('active'),
            permission: Value('complete_only'),
            otherId: Value(parentId),
            otherName: Value('Mum'),
          ),
        );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: ItemsScreen())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Assigned by Mum'), findsOneWidget);
  });

  testWidgets(
    'child family section shows parents, plain visibility, accept flow',
    (tester) async {
      const fakeLinks = [
        FamilyLink(
          id: 3,
          direction: 'child',
          status: 'pending',
          permission: 'complete_only',
          notifyOnComplete: false,
          otherId: parentId,
          otherName: 'Mum',
        ),
      ];
      final (db, container, fake) = await setup(links: fakeLinks);
      await db
          .into(db.familyLinks)
          .insert(
            const FamilyLinksCompanion(
              id: Value(3),
              direction: Value('child'),
              status: Value('pending'),
              permission: Value('complete_only'),
              otherId: Value(parentId),
              otherName: Value('Mum'),
            ),
          );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: FamilySettingsSection()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Mum'), findsOneWidget);
      expect(find.text('Wants to link to you'), findsOneWidget);

      await tester.tap(find.text('Accept'));
      await tester.pumpAndSettle();
      expect(fake.accepted, [3]);
      expect(find.text('Complete only'), findsOneWidget);
      expect(find.textContaining('cannot see your own items'), findsOneWidget);
      expect(find.text('Create a family code'), findsOneWidget);
    },
  );

  testWidgets('no parent linked: only the code entry appears', (tester) async {
    final (_, container, _) = await setup();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: FamilySettingsSection())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Create a family code'), findsOneWidget);
    expect(find.text('Link a child'), findsNothing);
    expect(find.text("I have a child's code"), findsOneWidget);
    expect(find.textContaining('Waiting for them to accept'), findsNothing);
    expect(find.textContaining('Wants to link to you'), findsNothing);
    expect(find.textContaining('cannot see your own items'), findsNothing);
  });
}
