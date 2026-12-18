// TRACK-59 parent experience: family refresh caches assigned items separately from the
// parent's own items, offline assigned writes queue and flush through the parent routes,
// a revoked link clears the cache, and the Children/Settings screens show only assigned
// data. The fake API stands in for the server routes; no real tokens or child data.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tracker/data/api.dart';
import 'package:tracker/data/database.dart';
import 'package:tracker/data/store.dart';
import 'package:tracker/rules.dart';
import 'package:tracker/state.dart';
import 'package:tracker/ui/family.dart';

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

const kidId = 42;
const assignedId = '11111111-1111-4111-8111-111111111111';
const privateId = '55555555-5555-4555-8555-555555555555';

Map<String, dynamic> itemJson(String id, String name, int points) => {
  'id': id,
  'kind': 'chore',
  'name': name,
  'weekdays': 127,
  'remind_time': null,
  'points': points,
  'due_date': null,
  'sort': 0,
  'active': true,
  'updated_at': 100,
  'deleted_at': null,
  'created_on': '2026-01-01',
  'created_by': 7,
  'permission_override': null,
  'effective_permission': 'complete_only',
  'seq': 3,
};

class FakeFamilyServer {
  bool offline = false;
  bool progress404 = false;
  List<FamilyLink> links = const [
    FamilyLink(
      id: 7,
      direction: 'parent',
      status: 'active',
      permission: 'complete_only',
      notifyOnComplete: false,
      otherId: kidId,
      otherName: 'Kid',
    ),
  ];
  final created = <Map<String, dynamic>>[];
}

class FakeFamilyApi extends Api {
  FakeFamilyApi(this.server) : super('http://fake', token: 't');
  final FakeFamilyServer server;

  void _guard() {
    if (server.offline) throw ApiException('Cannot reach the server');
  }

  @override
  Future<List<FamilyLink>> familyLinks() async {
    _guard();
    return server.links;
  }

  @override
  Future<Map<String, dynamic>> familyChildProgress(int childId) async {
    _guard();
    if (server.progress404 || childId != kidId) {
      throw ApiException('Not Found', statusCode: 404);
    }
    final now = DateTime.now();
    final today = fmtDay(DateTime.utc(now.year, now.month, now.day));
    return {
      'items': [
        itemJson(assignedId, 'Bins', 10),
        for (final c in server.created)
          {...c, 'updated_at': 999, 'seq': 5, 'deleted_at': null},
      ],
      'completions': [
        {'item_id': assignedId, 'date': today, 'deleted_at': null},
      ],
      'stats': {'xp': 10},
    };
  }

  @override
  Future<Map<String, dynamic>> createAssignedItem(
    int childId,
    Map<String, dynamic> body,
  ) async {
    _guard();
    server.created.add(body);
    return {...body, 'updated_at': 999, 'seq': 5, 'deleted_at': null};
  }

  @override
  Future<Map<String, dynamic>> updateAssignedItem(
    int childId,
    String itemId,
    Map<String, dynamic> patch,
  ) async {
    _guard();
    return {
      ...itemJson(itemId, patch['name'] as String, 10),
      'updated_at': 1000,
    };
  }

  @override
  Future<void> deleteAssignedItem(int childId, String itemId) async {
    _guard();
  }

  @override
  Future<FamilyLink> createFamilyLink(String code) async {
    _guard();
    if (code != 'GOOD-CODE') {
      throw ApiException('Unauthorized', statusCode: 401);
    }
    const link = FamilyLink(
      id: 8,
      direction: 'parent',
      status: 'pending',
      permission: 'complete_only',
      notifyOnComplete: false,
      otherId: 43,
      otherName: 'New Kid',
    );
    server.links = [...server.links, link];
    return link;
  }

  @override
  Future<FamilyLink> updateFamilyLink(
    int id,
    Map<String, Object?> patch,
  ) async {
    _guard();
    FamilyLink? updated;
    server.links = [
      for (final l in server.links)
        if (l.id == id)
          updated = FamilyLink(
            id: l.id,
            direction: l.direction,
            status: l.status,
            permission: patch['default_permission'] as String? ?? l.permission,
            notifyOnComplete:
                patch['notify_on_complete'] as bool? ?? l.notifyOnComplete,
            otherId: l.otherId,
            otherName: l.otherName,
          )
        else
          l,
    ];
    return updated!;
  }

  @override
  Future<void> deleteFamilyLink(int id) async {
    _guard();
    server.links = [
      for (final l in server.links)
        if (l.id != id) l,
    ];
  }
}

Future<(AppDb, ProviderContainer, FakeFamilyServer)> setup() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDb(NativeDatabase.memory());
  addTearDown(db.close);
  final server = FakeFamilyServer();
  final fake = FakeFamilyApi(server);
  final container = ProviderContainer(
    overrides: [
      prefsProvider.overrideWithValue(prefs),
      dbProvider.overrideWithValue(db),
      storeProvider.overrideWithValue(MemStore(prefs)),
      apiFactoryProvider.overrideWithValue((_, _) => fake),
    ],
  );
  addTearDown(container.dispose);
  return (db, container, server);
}

void main() {
  test(
    'refresh caches links and assigned items separately from own items',
    () async {
      final (db, container, _) = await setup();
      await container.read(controllerProvider).refreshFamily();

      final links = await db.select(db.familyLinks).get();
      expect(links, hasLength(1));
      expect(links.single.otherId, kidId);

      final assigned = await db.select(db.assignedItems).get();
      expect(assigned, hasLength(1));
      expect(assigned.single.name, 'Bins');
      expect(assigned.single.pendingOp, isNull);
      expect(
        await db.select(db.items).get(),
        isEmpty,
        reason: 'own items stay untouched',
      );
      expect(await db.select(db.assignedCompletions).get(), hasLength(1));
    },
  );

  test(
    'offline assigned create queues then flushes when back online',
    () async {
      final (db, container, server) = await setup();
      server.offline = true;
      final service = container.read(familyServiceProvider);
      await service.saveAssigned(
        childId: kidId,
        creating: true,
        kind: 'chore',
        name: 'New chore',
        weekdays: 127,
        points: 10,
        active: true,
      );
      // Let the refresh attempted by saveAssigned settle while still offline.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await service.refresh();

      var row = await db.assignedItemRow(
        kidId,
        (await db.select(db.assignedItems).get()).single.id,
      );
      expect(row!.pendingOp, 'create');
      expect(server.created, isEmpty);

      server.offline = false;
      await service.refresh();
      expect(server.created, hasLength(1));
      expect(server.created.single['name'], 'New chore');

      row = await db.assignedItemRow(
        kidId,
        server.created.single['id'] as String,
      );
      expect(row, isNotNull);
      expect(row!.pendingOp, isNull);
      expect(row.seq, 5);
    },
  );

  test('a revoked link clears the assigned cache on refresh', () async {
    final (db, container, server) = await setup();
    final service = container.read(familyServiceProvider);
    await service.refresh();
    expect(await db.select(db.assignedItems).get(), hasLength(1));

    server.progress404 = true;
    await service.refresh();
    expect(await db.select(db.assignedItems).get(), isEmpty);
    expect(container.read(familyMessageProvider), contains('has ended'));
  });

  testWidgets('Children screen shows only assigned items and their XP', (
    tester,
  ) async {
    final (db, container, _) = await setup();
    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);
    await db.replaceFamilyLinks(const [
      FamilyLinksCompanion(
        id: Value(7),
        direction: Value('parent'),
        status: Value('active'),
        permission: Value('complete_only'),
        otherId: Value(kidId),
        otherName: Value('Kid'),
      ),
    ]);
    await db.upsertAssignedItem(
      AssignedItemsCompanion(
        id: const Value(assignedId),
        childId: const Value(kidId),
        kind: const Value('chore'),
        name: const Value('Bins'),
        points: const Value(10),
        updatedAt: Value(now.millisecondsSinceEpoch),
      ),
    );
    await db
        .into(db.assignedCompletions)
        .insert(
          AssignedCompletionsCompanion(
            childId: const Value(kidId),
            itemId: const Value(assignedId),
            date: Value(fmtDay(today)),
          ),
        );
    await db.upsertItem(
      ItemsCompanion(
        id: const Value(privateId),
        kind: const Value('chore'),
        name: const Value('Private chore'),
        points: const Value(10),
        updatedAt: Value(now.millisecondsSinceEpoch),
      ),
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: ChildrenScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bins'), findsOneWidget);
    expect(find.text('10 XP from items you assigned'), findsOneWidget);
    expect(find.text('Private chore'), findsNothing);
    expect(find.text('Kid'), findsOneWidget);
  });

  testWidgets('Settings family section links by code and explains bad codes', (
    tester,
  ) async {
    final (_, container, server) = await setup();
    server.links = const [];
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: FamilySettingsSection())),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'No children linked yet. Ask your child to create a family code in their app, then enter it here.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Link a child'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'WRONG');
    await tester.tap(find.text('Link child'));
    await tester.pumpAndSettle();
    expect(find.textContaining('That code was not accepted'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'GOOD-CODE');
    await tester.tap(find.text('Link child'));
    await tester.pumpAndSettle();
    expect(find.textContaining('That code was not accepted'), findsNothing);
  });
}
