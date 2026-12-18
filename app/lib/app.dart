import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'fx/fx.dart';
import 'push.dart';
import 'reminders.dart';
import 'state.dart';
import 'theme.dart';
import 'ui/family.dart';
import 'ui/pair.dart';
import 'ui/settings.dart';
import 'ui/stats.dart';
import 'ui/today.dart';
import 'ui/todos.dart';

class TrackerApp extends ConsumerWidget {
  const TrackerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'Bread Tracker',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Pal.light),
      darkTheme: buildTheme(Pal.dark),
      themeMode: ThemeMode.system,
      builder: (context, child) =>
          FxLayer(controller: ref.watch(fxProvider), child: child!),
      home: const Gate(),
    );
  }
}

/// Shows the pairing screen until the device is paired or the user chooses offline use.
class Gate extends ConsumerStatefulWidget {
  const Gate({super.key});
  @override
  ConsumerState<Gate> createState() => _GateState();
}

class _GateState extends ConsumerState<Gate> {
  @override
  Widget build(BuildContext context) {
    final paired = ref.watch(pairedProvider);
    final prefs = ref.watch(prefsProvider);
    final skipped = prefs.getBool('skipPair') ?? false;
    return paired.when(
      loading: () => const Scaffold(body: SizedBox.shrink()),
      error: (_, _) => const Shell(),
      data: (isPaired) {
        if (isPaired || skipped) return const Shell();
        return PairScreen(
          onSkip: () async {
            try {
              final saved = await prefs.setBool('skipPair', true);
              if (!saved) {
                await prefs.reload();
                if (!(prefs.getBool('skipPair') ?? false)) {
                  throw StateError('Offline choice was not persisted.');
                }
              }
              if (mounted) setState(() {});
            } catch (_) {
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Could not save offline mode. Pairing remains available.',
                  ),
                ),
              );
            }
          },
        );
      },
    );
  }
}

class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});
  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> with WidgetsBindingObserver {
  int _tab = 0;
  PushService? _pushService;
  Timer? _poll;
  StreamSubscription<List<ConnectivityResult>>? _conn;
  StreamSubscription<ReminderPayload>? _taps;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final ctl = ref.read(controllerProvider);
    ctl.syncNow();
    final push = ref.read(pushProvider);
    _pushService = push;
    push.register();
    _taps = push.taps.listen((p) {
      ref.read(openTodayProvider.notifier).request(p.date);
      final push = ref.read(pushProvider);
      if (push is FcmPushService) push.acknowledgeTap(p);
    });
    if (push is FcmPushService) push.replayPendingTap();
    _poll = Timer.periodic(const Duration(seconds: 60), (_) => ctl.syncNow());
    _conn = Connectivity().onConnectivityChanged.listen((r) {
      if (r.any((c) => c != ConnectivityResult.none)) {
        ctl.syncNow();
        ref.read(pushProvider).register();
      }
    }, onError: (_) {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(todayProvider.notifier).refresh();
      // A notification action may have written rows from another isolate while we slept.
      ref.read(dbProvider).refreshStreams();
      ref.read(controllerProvider).syncNow();
      ref.read(pushProvider).register();
    }
  }

  @override
  void dispose() {
    final push = _pushService;
    // Unacknowledged tap remains pending and can be replayed by a later Shell.
    if (push is FcmPushService) push.releaseTapDelivery();
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _taps?.cancel();
    _conn?.cancel().catchError((_) {});
    super.dispose();
  }

  void _openToday(OpenTodayRequest? r) {
    if (r == null) return;
    final d = r.date == null ? null : DateTime.tryParse(r.date!);
    if (d != null) {
      ref
          .read(selectedDayProvider.notifier)
          .select(DateTime.utc(d.year, d.month, d.day));
    }
    setState(() => _tab = 0);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(openTodayProvider, (_, r) => _openToday(r));
    // The Children tab exists only while at least one child is linked, so single users
    // see exactly the original four tabs.
    final hasChildren = ref.watch(linkedChildrenProvider).isNotEmpty;
    final screens = <Widget>[
      const TodayScreen(),
      const TodosScreen(),
      if (hasChildren) const ChildrenScreen(),
      const StatsScreen(),
      const SettingsScreen(),
    ];
    final index = _tab.clamp(0, screens.length - 1);
    return Scaffold(
      body: IndexedStack(index: index, children: screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.calendar_today_outlined),
            selectedIcon: Icon(Icons.calendar_today),
            label: 'Today',
          ),
          const NavigationDestination(
            icon: Icon(Icons.checklist_rounded),
            label: 'To-dos',
          ),
          if (hasChildren)
            const NavigationDestination(
              icon: Icon(Icons.group_outlined),
              selectedIcon: Icon(Icons.group),
              label: 'Children',
            ),
          const NavigationDestination(
            icon: Icon(Icons.bar_chart_rounded),
            label: 'Stats',
          ),
          const NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
