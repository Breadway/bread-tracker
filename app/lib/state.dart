import 'dart:async';
import 'dart:convert';

import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:drift/drift.dart' show Value;

import 'data/api.dart';
import 'data/database.dart';
import 'data/family.dart';
import 'data/store.dart';
import 'data/sync.dart';
import 'fx/fx.dart';
import 'fx/sfx.dart';
import 'push.dart';
import 'rules.dart';
import 'theme.dart';

final prefsProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('override in main'),
);
final storeProvider = Provider<Store>((ref) => Store(ref.watch(prefsProvider)));
final appStoreProvider = storeProvider;
final dbProvider = Provider<AppDb>((ref) {
  final db = AppDb();
  ref.onDispose(db.close);
  return db;
});
final syncEngineProvider = Provider<SyncEngine>(
  (ref) => SyncEngine(
    ref.watch(dbProvider),
    ref.watch(storeProvider),
    apiFactory: ref.watch(apiFactoryProvider),
  ),
);

/// How the app builds an [Api] for one-off calls (settings, sign out). Tests override it.
final apiFactoryProvider = Provider<Api Function(String base, String? token)>(
  (ref) =>
      (base, token) => Api(base, token: token),
);

/// The phone's IANA timezone name (for example `Europe/Berlin`), or null when unknown.
/// Tests override it; failures must never block signing up.
final phoneTimezoneProvider = Provider<Future<String?> Function()>(
  (ref) => () async {
    try {
      return (await FlutterTimezone.getLocalTimezone()).identifier;
    } catch (_) {
      return null;
    }
  },
);
final sfxProvider = Provider<Sfx>((ref) => NoSfx());
final pushProvider = Provider<PushService>((ref) => NoPushService());

ProviderContainer createAppContainer({
  required SharedPreferences prefs,
  required Store store,
  required Sfx sfx,
  required PushService push,
}) => ProviderContainer(
  overrides: [
    prefsProvider.overrideWithValue(prefs),
    storeProvider.overrideWithValue(store),
    sfxProvider.overrideWithValue(sfx),
    pushProvider.overrideWithValue(push),
  ],
);
final fxProvider = Provider<FxController>((ref) {
  final c = FxController();
  ref.onDispose(c.dispose);
  return c;
});

final itemsProvider = StreamProvider<List<ItemRow>>(
  (ref) => ref.watch(dbProvider).watchItems(),
);
final completionsProvider = StreamProvider<List<CompletionRow>>(
  (ref) => ref.watch(dbProvider).watchCompletions(),
);
final scoredPerfectDaysProvider = StreamProvider<List<ScoredPerfectDayRow>>(
  (ref) => ref.watch(dbProvider).watchScoredPerfectDays(),
);
final scoredThroughProvider = StreamProvider<String?>(
  (ref) => ref.watch(dbProvider).watchScoredThrough(),
);
final familyLinksProvider = StreamProvider<List<FamilyLinkRow>>(
  (ref) => ref.watch(dbProvider).watchFamilyLinks(),
);
final assignedItemsProvider = StreamProvider<List<AssignedItemRow>>(
  (ref) => ref.watch(dbProvider).watchAssignedItems(),
);
final assignedCompletionsProvider = StreamProvider<List<AssignedCompletionRow>>(
  (ref) => ref.watch(dbProvider).watchAssignedCompletions(),
);

/// Active parent-direction links: the children this parent may assign to. Drives whether
/// the Children tab exists at all, so single users see no change.
final linkedChildrenProvider = Provider<List<FamilyLinkRow>>((ref) {
  final links = ref.watch(familyLinksProvider).value ?? const <FamilyLinkRow>[];
  return [
    for (final l in links)
      if (l.direction == 'parent' && l.status == 'active') l,
  ];
});

class FamilyMessageNotifier extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? message) => state = message;
}

final familyMessageProvider = NotifierProvider<FamilyMessageNotifier, String?>(
  FamilyMessageNotifier.new,
);

final familyServiceProvider = Provider<FamilyService>(
  (ref) => FamilyService(
    db: ref.watch(dbProvider),
    store: ref.watch(storeProvider),
    apiFactory: ref.watch(apiFactoryProvider),
    onMessage: (m) => ref.read(familyMessageProvider.notifier).set(m),
  ),
);

DateTime _todayLocal() {
  final n = DateTime.now();
  return DateTime.utc(n.year, n.month, n.day);
}

/// Today's date (as a UTC-midnight DateTime used purely as a calendar date). Refreshed on resume.
class TodayNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => _todayLocal();
  void refresh() {
    final t = _todayLocal();
    if (t != state) state = t;
  }
}

final todayProvider = NotifierProvider<TodayNotifier, DateTime>(
  TodayNotifier.new,
);

class SelectedDayNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => ref.watch(todayProvider);
  void select(DateTime d) => state = d;
}

final selectedDayProvider = NotifierProvider<SelectedDayNotifier, DateTime>(
  SelectedDayNotifier.new,
);

/// A reminder tap asking the shell to show Today for [date]. The serial makes
/// repeated requests for the same day distinct events.
class OpenTodayRequest {
  const OpenTodayRequest(this.date, this.serial);
  final String? date;
  final int serial;
}

class OpenTodayNotifier extends Notifier<OpenTodayRequest?> {
  int _n = 0;
  @override
  OpenTodayRequest? build() => null;
  void request(String? date) => state = OpenTodayRequest(date, ++_n);
}

final openTodayProvider = NotifierProvider<OpenTodayNotifier, OpenTodayRequest?>(
  OpenTodayNotifier.new,
);

class SyncStatusNotifier extends Notifier<SyncStatus> {
  @override
  SyncStatus build() => SyncStatus.idle;
  void set(SyncStatus s) => state = s;
}

final syncStatusProvider = NotifierProvider<SyncStatusNotifier, SyncStatus>(
  SyncStatusNotifier.new,
);

/// Revision for consumers of the persisted pairing state. Auth transitions bump
/// this dependency without coupling the controller to a UI-owned provider.
class PairedStateRevision extends Notifier<int> {
  @override
  int build() => 0;

  void refresh() => state++;
}

final pairedStateRevisionProvider = NotifierProvider<PairedStateRevision, int>(
  PairedStateRevision.new,
);

List<RItem> toRItems(List<ItemRow> rows) => [
  for (final i in rows)
    RItem(
      id: i.id,
      kind: i.kind,
      weekdays: i.weekdays,
      points: i.points,
      active: i.active,
      deleted: i.deletedAt != null,
      createdOn: i.createdOn,
    ),
];

List<RCompletion> toRCompletions(List<CompletionRow> rows) => [
  for (final c in rows)
    RCompletion(c.itemId, c.date, deleted: c.deletedAt != null),
];

/// Local stats with the persisted scored record applied (TRACK-112): ended days settle from
/// the scored set, today scores live.
Stats statsFor(
  List<ItemRow> items,
  List<CompletionRow> comps,
  DateTime today, {
  String? scoredThrough,
  Set<String> scoredPerfectDays = const {},
}) => computeStats(
  toRItems(items),
  toRCompletions(comps),
  today,
  scoredThrough: scoredThrough,
  scoredPerfectDays: scoredPerfectDays,
);

final statsProvider = Provider<Stats>((ref) {
  final items = ref.watch(itemsProvider).value ?? const <ItemRow>[];
  final comps = ref.watch(completionsProvider).value ?? const <CompletionRow>[];
  final scoredPerfect = {
    for (final r
        in ref.watch(scoredPerfectDaysProvider).value ??
            const <ScoredPerfectDayRow>[])
      r.date,
  };
  return statsFor(
    items,
    comps,
    ref.watch(todayProvider),
    scoredThrough: ref.watch(scoredThroughProvider).value,
    scoredPerfectDays: scoredPerfect,
  );
});

const _defaultPoints = {'chore': 10, 'habit': 15, 'todo': 20};

/// Generic example chores offered from the empty state and Settings. Ids are deterministic
/// (uuid v5) so seeding on two devices cannot create duplicates. Weekdays is a bitmask,
/// bit0 = Monday .. bit6 = Sunday.
class StarterChore {
  const StarterChore(this.name, this.weekdays, this.time);
  final String name, time;
  final int weekdays;
}

class _AuthTransitionSuperseded implements Exception {
  const _AuthTransitionSuperseded();
}

class _LocalWipeFailed implements Exception {
  const _LocalWipeFailed();
}

const starterChores = [
  StarterChore('Take out the bins', 1, '18:00'),
  StarterChore('Water the plants', 4, '17:00'),
  StarterChore('Laundry', 16, '16:00'),
  StarterChore('Clean the bathroom', 16, '17:00'),
  StarterChore('Tidy your room', 32, '10:00'),
  StarterChore('Dishes or cook dinner', 127, '18:30'),
];

/// All user actions that change data go through here: write locally, reward, schedule a sync.
class AppController {
  AppController(this.ref);
  final Ref ref;
  Timer? _syncTimer;
  int _authGeneration = 0;
  int _pairedGeneration = 0;
  int? _pairedStoreGeneration;
  String? _pairedServer;
  bool _signedOut = false;
  bool _signOutCleanupPending = false;
  bool _pairingPending = false;
  bool _pairedCredentialAccepted = false;
  bool get pairedCredentialAccepted => _pairedCredentialAccepted;
  bool _hasEstablishedPairing = false;
  bool get isSignedOutForPairing =>
      _signedOut || _pairingPending || _signOutCleanupPending;
  Completer<void>? _wipeCommitCompletion;
  bool _wipeCommitFailed = false;
  bool get isWipeRecoveryPending => _wipeCommitFailed;
  Future<bool>? _wipeRecovery;
  int _combo = 0;
  DateTime _lastTick = DateTime.fromMillisecondsSinceEpoch(0);

  AppDb get _db => ref.read(dbProvider);
  int get currentAuthGeneration => _authGeneration;
  int get acceptedPairingGeneration => _pairedGeneration;
  int? get acceptedStoreGeneration => _pairedStoreGeneration;
  String? get acceptedPairingServer => _pairedServer;
  bool get hasEstablishedPairing => _hasEstablishedPairing;

  static int nowMs() => DateTime.now().millisecondsSinceEpoch;

  void scheduleSync() {
    if (_signedOut) return;
    _syncTimer?.cancel();
    _syncTimer = Timer(const Duration(milliseconds: 1500), syncNow);
  }

  Future<void> syncNow() async {
    if (_signedOut || _signOutCleanupPending || _pairingPending) return;
    final generation = _authGeneration;
    SyncStatus status;
    try {
      status = await ref.read(syncEngineProvider).sync();
    } catch (_) {
      // Timer-driven sync errors are reported as offline, not unhandled async errors.
      status = SyncStatus.offline;
    }
    if (generation != _authGeneration || _signedOut) return;
    if (status != SyncStatus.syncing) {
      ref.read(syncStatusProvider.notifier).set(status);
    }
    if (status == SyncStatus.unpaired) {
      ref.read(pairedStateRevisionProvider.notifier).refresh();
      unawaited(ref.read(pushProvider).register());
    }
    if (status == SyncStatus.idle) {
      // The account sync reached the server, so family state can refresh against the
      // same token. Failures keep the cached family data and surface as a message.
      unawaited(ref.read(familyServiceProvider).refresh());
    }
  }

  /// Refresh family links and assigned items now (also runs after a successful sync).
  Future<void> refreshFamily() => ref.read(familyServiceProvider).refresh();

  Future<String?> linkChildByCode(String code) =>
      ref.read(familyServiceProvider).linkChildByCode(code);

  Future<String?> unlinkFamilyLink(int linkId, int otherId) =>
      ref.read(familyServiceProvider).unlink(linkId, otherId);

  Future<String?> acceptFamilyLink(int linkId) =>
      ref.read(familyServiceProvider).acceptLink(linkId);

  Future<PairCode?> createFamilyCode() =>
      ref.read(familyServiceProvider).createFamilyCode();

  Future<String?> setChildPermission(int linkId, String level) =>
      ref.read(familyServiceProvider).setChildPermission(linkId, level);

  Future<String?> setChildNotify(int linkId, bool on) =>
      ref.read(familyServiceProvider).setChildNotify(linkId, on);

  /// Queue an assigned-item write locally; [FamilyService.refresh] sends it when online.
  Future<void> saveAssignedItem({
    String? id,
    required int childId,
    required bool creating,
    required String kind,
    required String name,
    int weekdays = 127,
    String? remindTime,
    int? points,
    String? dueDate,
    bool active = true,
    String? permissionOverride,
  }) => ref
      .read(familyServiceProvider)
      .saveAssigned(
        childId: childId,
        id: id,
        creating: creating,
        kind: kind,
        name: name,
        weekdays: weekdays,
        remindTime: remindTime,
        points: points ?? const {'chore': 10, 'habit': 15, 'todo': 20}[kind]!,
        dueDate: dueDate,
        active: active,
        permissionOverride: permissionOverride,
      );

  Future<void> deleteAssignedItem(int childId, String id) =>
      ref.read(familyServiceProvider).deleteAssigned(childId, id);

  /// True when the rows already on this phone could belong to another account than the one
  /// about to be joined, so joining may delete them and the user must be asked first. That is
  /// the case when there is local data and the phone has a history: a recorded account, or a
  /// token from before accounts were recorded. A phone that was only ever used offline has no
  /// history; its data is simply uploaded to the new account.
  Future<bool> localDataAtRisk() async {
    final store = ref.read(storeProvider);
    await ensureAccount();
    if (store.account == null &&
        await store.token == null &&
        !store.prefs.containsKey('account_owner_unknown')) {
      return false;
    }
    return await _db.hasLocalData();
  }

  /// Make this phone belong to [account] on [server], with [token] as its credential.
  ///
  /// The local database is one store shared by whoever signs in, so rows from a previous
  /// account must never be mixed into the new one or pushed to it. If the account or server
  /// differs from the recorded one, or the phone has a token from before accounts were
  /// recorded (so the owner is unknown), local rows are deleted only after new credentials
  /// persist successfully, inside a database transaction. The same
  /// account again keeps its data and offers it to the server, and a phone with no history
  /// (offline use only) keeps its data and uploads it. Returns whether local data was deleted.
  Future<bool> adoptAccount({
    required String server,
    required String token,
    required AccountInfo account,
    PairingOwnership? ownership,
    bool Function()? stillCurrent,
  }) async {
    final store = ref.read(storeProvider);
    await ensureAccount();
    server = server.trim().replaceAll(RegExp(r'/+$'), '');
    final prev = store.account;
    final hadToken = await store.token != null;
    final same = prev != null && prev.sameAs(server, account.userId);
    final wipe =
        !same &&
        (prev != null ||
            hadToken ||
            store.prefs.containsKey('account_owner_unknown'));
    if (ownership == null) await pairedAgain();
    final generation = _authGeneration;
    final owner = ownership ?? store.pairingOwnership(server);
    PairingPersistenceReceipt? receipt;
    final previousAccount = store.account;
    final completion = Completer<void>();
    try {
      await _db.transaction(() async {
        // Persist credentials before deleting rows. A storage failure must never
        // irreversibly erase the previous account's local data.
        receipt = await store.persistPairing(owner, server, token);
        await store.setAccount(Account(server, account.userId, account.name));
        if (generation != _authGeneration || !(stillCurrent?.call() ?? true)) {
          throw const _AuthTransitionSuperseded();
        }
        // Fence claims only at the destructive transaction boundary. While
        // credential I/O is pending, a newer claim must be able to supersede it.
        _wipeCommitCompletion = completion;
        if (wipe) {
          await _db.delete(_db.completions).go();
          await _db.delete(_db.items).go();
        } else {
          await _db.markAllDirty();
        }
        if (!(stillCurrent?.call() ?? true)) {
          throw const _AuthTransitionSuperseded();
        }
      });
      pairingPersisted();
    } catch (_) {
      final saved = receipt;
      if (saved != null) await store.rollbackPairing(saved);
      if (store.authGeneration == owner.generation) {
        if (previousAccount != null) {
          await store.setAccount(previousAccount);
        } else {
          await store.clearAccount();
        }
        pairingPersistenceFailed();
      }
      rethrow;
    } finally {
      if (identical(_wipeCommitCompletion, completion)) {
        _wipeCommitCompletion = null;
      }
      if (!completion.isCompleted) completion.complete();
    }
    ref.read(pairedStateRevisionProvider.notifier).refresh();
    unawaited(syncNow());
    unawaited(ref.read(pushProvider).register(requestPermission: true));
    return wipe;
  }

  /// A phone paired before accounts were recorded does not know whose data it holds. Ask the
  /// server once and remember it, so a later re-pair to the same account does not wipe.
  /// Best effort: offline, revoked, or an old server leave things as they were.
  Future<void> ensureAccount() async {
    final store = ref.read(storeProvider);
    if (store.account != null) return;
    final generation = store.authGeneration;
    final server = store.serverUrl;
    final token = await store.readTokenForGeneration(generation);
    if (token == null) return;
    // Preserve unknown legacy provenance even after keep-data signout. Offline
    // owner discovery must not relabel those rows as never-paired local data.
    if (!await store.prefs.setBool('account_owner_unknown', true)) {
      throw StateError('Could not preserve local account ownership.');
    }
    if (store.authGeneration != generation || store.serverUrl != server) return;
    try {
      final me = await ref.read(apiFactoryProvider)(server, token).me();
      await store.runIfTokenCurrent(token, generation, () async {
        if (store.serverUrl != server) return;
        await store.setAccount(Account(server, me.userId, me.name));
      });
    } catch (_) {}
  }

  /// Delete the signed-in account on the server (it must be confirmed with the account name),
  /// then forget everything about it on this phone: token, cursor, account and the local items
  /// and ticks. The local data is only deleted after the server confirmed, so a failed or
  /// refused request (offline, admin account, wrong name) leaves the phone as it was.
  /// Throws [ApiException] or [AuthLost] from the request.
  Future<void> deleteAccount(String confirm) async {
    final store = ref.read(storeProvider);
    final generation = _authGeneration;
    final storeGeneration = store.authGeneration;
    final server = store.serverUrl;
    final token = await store.readTokenForGeneration(storeGeneration);
    if (token == null) throw ApiException('Not signed in');
    if (generation != _authGeneration || store.serverUrl != server) return;
    await ref.read(apiFactoryProvider)(server, token).deleteAccount(confirm);
    // Reuse the same owner-bound, verified-removal and COMMIT-fenced cleanup as
    // signout. A delayed deletion response never owns a replacement account.
    await signOut(
      wipeLocal: true,
      expectedAuthGeneration: generation,
      expectedStoreGeneration: storeGeneration,
      expectedServer: server,
    );
  }

  /// The account's data as pretty printed JSON, for the user to keep.
  Future<String> exportJson() async {
    final store = ref.read(storeProvider);
    final generation = store.authGeneration;
    final server = store.serverUrl;
    final token = await store.readTokenForGeneration(generation);
    if (token == null) throw ApiException('Not signed in');
    if (store.serverUrl != server) {
      throw ApiException('Account changed. Retry export.');
    }
    final doc = await ref.read(apiFactoryProvider)(server, token).exportData();
    if (store.authGeneration != generation || store.serverUrl != server) {
      throw ApiException('Account changed. Retry export.');
    }
    return const JsonEncoder.withIndent('  ').convert(doc);
  }

  /// Sign this phone out: ask the server to revoke the token (best effort, the phone may be
  /// offline), forget the token and sync cursor, and optionally delete the local data.
  /// Returns false when the server could not be told, so the caller can say the token may
  /// still be valid until revoked from the server.
  Future<bool> signOut({
    bool wipeLocal = false,
    int? expectedAuthGeneration,
    int? expectedStoreGeneration,
    String? expectedServer,
  }) async {
    final pendingWipe = _wipeCommitCompletion;
    if (pendingWipe != null) await pendingWipe.future;
    final store = ref.read(storeProvider);
    if ((expectedAuthGeneration != null &&
            _authGeneration != expectedAuthGeneration) ||
        (expectedStoreGeneration != null &&
            store.authGeneration != expectedStoreGeneration) ||
        (expectedServer != null && store.serverUrl != expectedServer)) {
      return false;
    }
    store.claimAuthGeneration();
    final storeGeneration = store.authGeneration;
    final wipeRecoveryRetry = !wipeLocal && _wipeCommitFailed;
    final generation = ++_authGeneration;
    _signedOut = true;
    _pairedCredentialAccepted = false;
    _signOutCleanupPending = true;
    _pairingPending = false;
    _syncTimer?.cancel();
    ref.read(syncEngineProvider).beginSignOut();
    final epoch = store.credentialEpoch;
    final cursorBeforeCleanup = store.cursor;
    final token = await store.readTokenForGeneration(storeGeneration);
    if (token != null && store.account == null) {
      if (!await store.prefs.setBool('account_owner_unknown', true)) {
        throw StateError('Could not preserve local account ownership.');
      }
    }
    if (generation != _authGeneration ||
        (!_signedOut && !wipeRecoveryRetry) ||
        store.credentialEpoch != epoch ||
        store.authGeneration != storeGeneration) {
      return false;
    }
    if (wipeRecoveryRetry && _wipeCommitFailed) {
      return store.runIfCredentialCurrentForRecovery(
        token,
        storeGeneration,
        store.serverUrl,
        () async {
          try {
            await _db.select(_db.items).get();
            await _db.select(_db.completions).get();
            await store.resetSync();
            _wipeCommitFailed = false;
            _signOutCleanupPending = false;
            return true;
          } catch (_) {
            return false;
          }
        },
      );
    }
    final server = store.serverUrl;
    var revoked = true;
    if (token != null) {
      try {
        await ref.read(apiFactoryProvider)(server, token).signOut();
      } on AuthLost {
        // Already revoked on the server.
      } catch (_) {
        revoked = false;
      }
    }
    // DELETE can be slow. Pairing a replacement credential while it is in-flight
    // transfers ownership to the new generation, so the old sign-out must not
    // clear that credential, cursor, or the replacement device's local data.
    if (generation != _authGeneration ||
        (!_signedOut && !wipeRecoveryRetry) ||
        store.authGeneration != storeGeneration) {
      return revoked;
    }
    final cleanup = token == null
        ? await store.runIfTokenlessAndEpochCurrent(
            epoch,
            () async {
              if (generation != _authGeneration || !_signedOut) return;
              await _finishSignoutCleanup(
                generation,
                epoch,
                cursorBeforeCleanup,
                wipeLocal,
              );
            },
            expectedGeneration: storeGeneration,
            expectedServer: server,
          )
        : await store.clearTokenAndRunIfCurrent(
            token,
            epoch,
            () async {
              if (generation != _authGeneration || !_signedOut) return;
              await _finishSignoutCleanup(
                generation,
                epoch,
                cursorBeforeCleanup,
                wipeLocal,
              );
            },
            expectedGeneration: storeGeneration,
            expectedServer: server,
          );
    if (!cleanup ||
        generation != _authGeneration ||
        (!_signedOut && !wipeRecoveryRetry) ||
        store.credentialEpoch != epoch ||
        store.authGeneration != storeGeneration) {
      return revoked;
    }
    _signOutCleanupPending = false;
    if (!wipeLocal && _wipeCommitFailed) _wipeCommitFailed = false;
    if (generation == _authGeneration &&
        (_signedOut || wipeRecoveryRetry) &&
        store.credentialEpoch == epoch) {
      ref.read(syncStatusProvider.notifier).set(SyncStatus.unpaired);
      ref.read(pairedStateRevisionProvider.notifier).refresh();
      unawaited(ref.read(pushProvider).register());
    }
    return revoked;
  }

  Future<void> _finishSignoutCleanup(
    int generation,
    int epoch,
    int cursorBeforeCleanup,
    bool wipeLocal,
  ) async {
    final store = ref.read(storeProvider);
    if (generation != _authGeneration ||
        !_signedOut ||
        store.credentialEpoch != epoch) {
      return;
    }
    try {
      await store.resetSync();
    } catch (_) {
      var restored = false;
      try {
        await store.setCursor(cursorBeforeCleanup);
        restored = store.cursor == cursorBeforeCleanup;
      } catch (_) {
        restored = false;
      }
      if (!restored) {
        store.markPreferencesUnreliable();
      }
      rethrow;
    }
    if (generation != _authGeneration ||
        !_signedOut ||
        store.credentialEpoch != epoch) {
      return;
    }
    if (wipeLocal) {
      try {
        if (!await _wipeLocalIfCurrent(generation)) {
          if (_wipeCommitFailed) throw const _LocalWipeFailed();
          await store.setCursor(cursorBeforeCleanup);
        } else {
          await store.clearAccount();
        }
      } catch (_) {
        var restored = false;
        try {
          await store.setCursor(cursorBeforeCleanup);
          restored = store.cursor == cursorBeforeCleanup;
        } catch (_) {
          restored = false;
        }
        if (!restored) {
          store.markPreferencesUnreliable();
        }
        rethrow;
      }
    }
    if (generation != _authGeneration ||
        !_signedOut ||
        store.credentialEpoch != epoch) {
      return;
    }
  }

  Future<bool> _wipeLocalIfCurrent(int generation) async {
    final completion = Completer<void>();
    _wipeCommitCompletion = completion;
    try {
      await _db.transaction(() async {
        if (generation != _authGeneration || !_signedOut) {
          throw const _AuthTransitionSuperseded();
        }
        await _db.delete(_db.completions).go();
        await _db.delete(_db.items).go();
        if (generation != _authGeneration || !_signedOut) {
          throw const _AuthTransitionSuperseded();
        }
      });
      _wipeCommitFailed = false;
      return generation == _authGeneration && _signedOut;
    } on _AuthTransitionSuperseded {
      return false;
    } catch (_) {
      _wipeCommitFailed = true;
      rethrow;
    } finally {
      if (identical(_wipeCommitCompletion, completion)) {
        _wipeCommitCompletion = null;
      }
      if (!completion.isCompleted) completion.complete();
    }
  }

  Future<void> pairedAgain() async {
    final pendingWipe = _wipeCommitCompletion;
    if (pendingWipe != null) await pendingWipe.future;
    if (_wipeCommitFailed) throw const _LocalWipeFailed();
    _authGeneration++;
    _signedOut = false;
    _pairedCredentialAccepted = false;
    ref.read(storeProvider).claimPairingOwnership();
    _pairingPending = true;
    // Keep sync admission closed until the old sign-out's local cleanup finishes.
    ref.read(syncEngineProvider).invalidate();
  }

  /// Recover a rolled-back destructive wipe without deleting retained rows or
  /// revoking the just-issued pairing credential. The caller must retry the
  /// pending pairing only after this returns true.
  Future<bool> recoverAfterWipeFailure() async {
    if (!_wipeCommitFailed) return true;
    final active = _wipeRecovery;
    if (active != null) return active;
    final recovery = _verifyRolledBackDatabase();
    _wipeRecovery = recovery;
    try {
      return await recovery;
    } finally {
      if (identical(_wipeRecovery, recovery)) _wipeRecovery = null;
    }
  }

  Future<bool> _verifyRolledBackDatabase() async {
    final pendingWipe = _wipeCommitCompletion;
    if (pendingWipe != null) await pendingWipe.future;
    if (!_wipeCommitFailed) return true;
    try {
      // Read every retained row before releasing the fail-closed latch. This
      // proves rollback readability on the current production executor. The
      // latch remains set until a keep-data sign-out completes successfully.
      await _db.select(_db.items).get();
      await _db.select(_db.completions).get();
      return _wipeCommitFailed;
    } catch (_) {
      return false;
    }
  }

  Future<bool> claimPairingAfterRecovery() async {
    final recovered = await recoverAfterWipeFailure();
    if (!recovered) return false;
    if (_wipeCommitFailed) {
      // This is an explicit keep-data recovery transition, serialized with
      // token/cursor mutations. It does not contact the server or wipe rows.
      final store = ref.read(storeProvider);
      final generation = store.authGeneration;
      final server = store.serverUrl;
      final token = await store.readTokenForGeneration(generation);
      if (store.authGeneration != generation || store.serverUrl != server) {
        return false;
      }
      final kept = await store.runIfCredentialCurrentForRecovery(
        token,
        generation,
        server,
        () async {
          try {
            await _db.select(_db.items).get();
            await _db.select(_db.completions).get();
            await store.resetSync();
            return true;
          } catch (_) {
            return false;
          }
        },
      );
      if (!kept) return false;
      _wipeCommitFailed = false;
    }
    if (_wipeCommitFailed) return false;
    _authGeneration++;
    _signedOut = true;
    _pairedCredentialAccepted = false;
    ref.read(storeProvider).claimPairingOwnership();
    _pairingPending = true;
    ref.read(syncEngineProvider).invalidate();
    return true;
  }

  Future<bool> restoreEstablishedPairing(
    int storeGeneration,
    String server,
  ) async {
    if (_hasEstablishedPairing || _signedOut || _pairingPending) return false;
    final store = ref.read(storeProvider);
    final token = await store.readTokenForGeneration(storeGeneration);
    if (token == null ||
        _hasEstablishedPairing ||
        _signedOut ||
        _pairingPending ||
        _signOutCleanupPending ||
        store.authGeneration != storeGeneration ||
        store.serverUrl != server) {
      return false;
    }
    _pairedCredentialAccepted = true;
    _pairedGeneration = _authGeneration;
    _pairedStoreGeneration = storeGeneration;
    _pairedServer = server;
    _hasEstablishedPairing = true;
    return true;
  }

  Future<void> abandonRecoveredPairing(String expectedToken) async {
    final store = ref.read(storeProvider);
    final generation = store.authGeneration;
    final server = store.serverUrl;
    await store.clearTokenIfCurrent(
      expectedToken,
      generation,
      expectedServer: server,
    );
    if (store.authGeneration == generation && store.serverUrl == server) {
      _authGeneration++;
      _signedOut = true;
      _pairingPending = false;
      _signOutCleanupPending = false;
      ref.read(syncEngineProvider).invalidate();
    }
  }

  void pairingPersistenceFailed() {
    _pairingPending = false;
    _signedOut = true;
    _pairedCredentialAccepted = false;
    _signOutCleanupPending = true;
    ref.read(syncEngineProvider).invalidate();
  }

  void pairingPersistenceFailedForCredentialOwner(
    int expectedGeneration,
    String expectedServer,
  ) {
    final store = ref.read(storeProvider);
    if (_authGeneration != expectedGeneration ||
        store.serverUrl != expectedServer) {
      return;
    }
    pairingPersistenceFailed();
  }

  void pairingPersisted() {
    _pairingPending = false;
    _signedOut = false;
    _pairedCredentialAccepted = true;
    _pairedGeneration = _authGeneration;
    _pairedStoreGeneration = ref.read(storeProvider).authGeneration;
    _pairedServer = ref.read(storeProvider).serverUrl;
    _hasEstablishedPairing = true;
    if (!_signedOut) {
      _signOutCleanupPending = false;
      ref.read(syncEngineProvider).revalidate();
    }
  }

  Future<void> toggle(ItemRow item, DateTime date, {Offset? at}) async {
    final items = ref.read(itemsProvider).value ?? const <ItemRow>[];
    final comps =
        ref.read(completionsProvider).value ?? const <CompletionRow>[];
    // A to-do is done once, on whichever day it was ticked; chores and habits are per day.
    final existingTodo = item.kind == 'todo'
        ? comps.where((c) => c.itemId == item.id).firstOrNull
        : null;
    final dayStr = existingTodo?.date ?? fmtDay(date);
    final already = comps.any((c) => c.itemId == item.id && c.date == dayStr);
    final today = ref.read(todayProvider);
    final scoredThrough = ref.read(scoredThroughProvider).value;
    final scoredPerfect = {
      for (final r
          in ref.read(scoredPerfectDaysProvider).value ??
              const <ScoredPerfectDayRow>[])
        r.date,
    };
    final before = statsFor(
      items,
      comps,
      today,
      scoredThrough: scoredThrough,
      scoredPerfectDays: scoredPerfect,
    );

    await _db.setCompletion(item.id, dayStr, !already, nowMs());
    scheduleSync();

    final sfx = ref.read(sfxProvider);
    if (already) {
      sfx.buzz();
      return;
    }
    final after = computeStats(
      toRItems(items),
      [...toRCompletions(comps), RCompletion(item.id, dayStr)],
      today,
      scoredThrough: scoredThrough,
      scoredPerfectDays: scoredPerfect,
    );
    _reward(item, dayStr, before, after, at);
  }

  void _reward(
    ItemRow item,
    String dayStr,
    Stats before,
    Stats after,
    Offset? at,
  ) {
    final fx = ref.read(fxProvider);
    final sfx = ref.read(sfxProvider);
    final p = Pal.dark; // confetti palette is accent-based; the dark set reads on both themes
    final pos = at ?? const Offset(200, 400);
    final now = DateTime.now();
    _combo = now.difference(_lastTick).inSeconds < 6 ? _combo + 1 : 1;
    _lastTick = now;

    fx.floatText('+${item.points} XP', pos - const Offset(0, 8));
    fx.burst(pos, 16 + (_combo.clamp(1, 6)) * 4, 4.2, p.confetti);
    sfx.tick(_combo - 1);
    sfx.buzz();

    final size =
        PlatformDispatcher.instance.views.first.physicalSize /
        PlatformDispatcher.instance.views.first.devicePixelRatio;
    final perfect =
        after.perfectDays.contains(dayStr) &&
        !before.perfectDays.contains(dayStr);
    final streakNow = after.streaks[item.id] ?? 0;
    final streakBefore = before.streaks[item.id] ?? 0;
    if (perfect) {
      fx.showToast('Perfect day! +$perfectDayBonus bonus XP', gold: true);
      fx.burst(Offset(size.width / 2, size.height * .3), 160, 11, p.confetti);
      fx.burst(Offset(size.width * .2, size.height * .45), 70, 8, p.confetti);
      fx.burst(Offset(size.width * .8, size.height * .45), 70, 8, p.confetti);
      sfx.fanfare();
      sfx.buzz(60);
    } else if (after.level > before.level) {
      fx.showToast('Level ${after.level}! ${after.rank}', gold: true);
      fx.burst(Offset(size.width / 2, size.height * .25), 110, 9, p.confetti);
      sfx.level();
      sfx.buzz(60);
    } else if (item.kind == 'habit' &&
        streakNow > streakBefore &&
        {3, 5, 7}.contains(streakNow)) {
      fx.showToast('$streakNow day streak, keep it burning');
      fx.burst(pos, 40, 6, p.confetti);
    } else if (_combo >= 3) {
      fx.showToast('x$_combo combo');
    }
  }

  /// Saves an item and returns whether it changed local data. [creating] is required because
  /// newness cannot be inferred from [id]: starter chores pass a precomputed id, and looking the
  /// row up to decide would race with sync. New rows always get today's creation date; edits
  /// never touch the stored one.
  Future<bool> saveItem({
    String? id,
    required String kind,
    required String name,
    required bool creating,
    int weekdays = 127,
    String? remindTime,
    int? points,
    String? dueDate,
    bool active = true,
  }) async {
    // TRACK-112: freeze ended days under the definitions stored now, before this edit (or
    // creation, harmlessly) changes them, so it cannot rescore a day that already ended.
    await _db.freezeEndedPerfectDays(ref.read(todayProvider));
    final companion = ItemsCompanion(
      id: Value(id ?? const Uuid().v4()),
      kind: Value(kind),
      name: Value(name.trim()),
      weekdays: Value(weekdays),
      remindTime: Value(remindTime),
      points: Value(points ?? _defaultPoints[kind]!),
      dueDate: Value(dueDate),
      active: Value(active),
      updatedAt: Value(nowMs()),
      deletedAt: const Value(null),
      // Immutable: recorded on creation, never touched by an edit so past perfect days stay
      // earned. Absent leaves an existing (or legacy NULL) value exactly as it is.
      createdOn: creating
          ? Value(fmtDay(DateTime.now()))
          : const Value.absent(),
      dirty: const Value(true),
    );
    if (creating) {
      // Insert only. A deterministic id must never overwrite a row a sync just landed, and that
      // row's creation date is immutable.
      if (!await _db.createItem(companion)) return false;
    } else {
      await _db.upsertItem(companion);
    }
    scheduleSync();
    return true;
  }

  Future<void> deleteItem(String id) async {
    // TRACK-112: freeze ended days before the delete lands, so it cannot revoke a bonus.
    await _db.freezeEndedPerfectDays(ref.read(todayProvider));
    await _db.softDeleteItem(id, nowMs());
    scheduleSync();
  }

  Future<int> addStarterChores() async {
    var added = 0;
    for (final c in starterChores) {
      final id = const Uuid().v5(
        Namespace.url.value,
        'bread-tracker:chore:${c.name}',
      );
      // The id is deterministic, so a row may already exist (including one a sync just
      // landed). `saveItem` inserts only when absent, which keeps its creation date intact.
      final inserted = await saveItem(
        id: id,
        kind: 'chore',
        name: c.name,
        weekdays: c.weekdays,
        remindTime: c.time,
        creating: true,
      );
      if (inserted) added++;
    }
    return added;
  }
}

final controllerProvider = Provider<AppController>((ref) => AppController(ref));
