import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/api.dart' show PairCode;
import '../data/database.dart';
import '../rules.dart';
import '../state.dart';
import '../theme.dart';
import 'items.dart' show showAssignedItemEditor, weekdaysLabel;
import 'pair.dart' show PanelButton;
import 'widgets.dart';

/// Plain-language labels for the three permission levels, shared by the parent screens
/// here and the child screens in TRACK-60.
String permissionLabel(String level) => switch (level) {
  'complete_and_reschedule' => 'Complete and reschedule',
  'full' => 'Full control',
  _ => 'Complete only',
};

const permissionLevels = ['complete_only', 'complete_and_reschedule', 'full'];

String permissionBlurb(String level) => switch (level) {
  'complete_and_reschedule' => 'Your child can tick items and change due dates, days, reminder times and pause them.',
  'full' => 'Your child can tick and edit anything, including deleting items.',
  _ => 'Your child can only tick items done (and untick them).',
};

/// The same levels in the child's own voice, for their Family section.
String childPermissionBlurb(String level) => switch (level) {
  'complete_and_reschedule' => 'You can tick these items and change their days, due dates, reminder times and active state.',
  'full' => 'You can tick and edit these items, including deleting them.',
  _ => 'You can tick these items done (and untick them), but not change them.',
};

/// Settings: link a child by family code, and manage each outgoing link (TRACK-59).
class FamilySettingsSection extends ConsumerStatefulWidget {
  const FamilySettingsSection({super.key});

  @override
  ConsumerState<FamilySettingsSection> createState() =>
      _FamilySettingsSectionState();
}

class _FamilySettingsSectionState extends ConsumerState<FamilySettingsSection> {
  // One-shot load rather than a watched stream: the section refreshes through the family
  // service and then reads the cache once. (A watched drift stream here also kept the
  // older Settings tests from ever settling under pumpAndSettle.)
  late Future<List<FamilyLinkRow>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<FamilyLinkRow>> _load() async {
    try {
      await ref.read(familyServiceProvider).refresh();
    } catch (_) {
      // Offline: fall through to whatever is cached.
    }
    final db = ref.read(dbProvider);
    return db.select(db.familyLinks).get();
  }

  void _reload() => setState(() {
    _future = _load();
  });

  @override
  Widget build(BuildContext context) {
    final p = palOf(context);
    final message = ref.watch(familyMessageProvider);
    return FutureBuilder<List<FamilyLinkRow>>(
      future: _future,
      initialData: const [],
      builder: (context, snapshot) {
        final links = snapshot.data ?? const <FamilyLinkRow>[];
        final outgoing = [
          for (final l in links)
            if (l.direction == 'parent' && l.status != 'revoked') l,
        ];
        final incoming = [
          for (final l in links)
            if (l.direction == 'child' && l.status != 'revoked') l,
        ];
        return _buildSection(p, outgoing, incoming, message);
      },
    );
  }

  Widget _buildSection(
    Pal p,
    List<FamilyLinkRow> outgoing,
    List<FamilyLinkRow> incoming,
    String? message,
  ) {
    final noLinksAtAll = outgoing.isEmpty && incoming.isEmpty;
    final hasActiveIncoming = incoming.any((l) => l.status == 'active');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('Family'),
        if (message != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(message, style: TextStyle(color: p.pink, fontSize: 12)),
          ),
        if (noLinksAtAll)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Family links let a parent assign items to your list. Nothing is '
              'shared until a link is accepted. With no parent linked, '
              'everything here works exactly as before.',
              style: TextStyle(color: p.dim),
            ),
          ),
        if (hasActiveIncoming)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Linked parents can see the items they assign to you and whether '
              'you finished them. They cannot see your own items, your settings, '
              'or your devices.',
              style: TextStyle(color: p.dim),
            ),
          ),
        for (final link in incoming) ...[
          _IncomingLinkPanel(link: link, onChanged: _reload),
          const SizedBox(height: 8),
        ],
        if (outgoing.isEmpty && incoming.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'No children linked yet. Ask your child to create a family code '
              'in their app, then enter it here.',
              style: TextStyle(color: p.dim),
            ),
          ),
        for (final link in outgoing) ...[
          _OutgoingLinkPanel(link: link, onChanged: _reload),
          const SizedBox(height: 8),
        ],
        // With no links at all, this account is in the child position: the only
        // primary entry is creating a code. The parent direction stays available as
        // a secondary, parent-addressed action for accounts that also act as parents,
        // and becomes a full button once any link exists.
        if (noLinksAtAll) ...[
          PanelButton(
            icon: Icons.qr_code_2,
            title: 'Create a family code',
            subtitle: 'For a parent to link to you. Expires in 15 minutes.',
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => const _FamilyCodeDialog(),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () async {
                final linked = await showDialog<bool>(
                  context: context,
                  builder: (_) => const _LinkChildDialog(),
                );
                if (linked == true) _reload();
              },
              child: const Text("I have a child's code"),
            ),
          ),
        ] else ...[
          PanelButton(
            icon: Icons.family_restroom,
            title: 'Link a child',
            subtitle: 'Enter a family code from your child',
            onTap: () async {
              final linked = await showDialog<bool>(
                context: context,
                builder: (_) => const _LinkChildDialog(),
              );
              if (linked == true) _reload();
            },
          ),
          const SizedBox(height: 8),
          PanelButton(
            icon: Icons.qr_code_2,
            title: 'Create a family code',
            subtitle: 'For a parent to link to you. Expires in 15 minutes.',
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => const _FamilyCodeDialog(),
            ),
          ),
        ],
      ],
    );
  }
}

/// Code entry dialog (TRACK-59). Kept out of the Settings list itself: the section stays
/// a list of actions, and the dialog owns the only text field while it is open.
class _LinkChildDialog extends ConsumerStatefulWidget {
  const _LinkChildDialog();

  @override
  ConsumerState<_LinkChildDialog> createState() => _LinkChildDialogState();
}

class _LinkChildDialogState extends ConsumerState<_LinkChildDialog> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = _code.text.trim();
    if (code.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await ref.read(controllerProvider).linkChildByCode(code);
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = palOf(context);
    return AlertDialog(
      title: const Text('Link a child'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Enter the family code your child created in their app. They still '
            'have to accept the link before you can assign items.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _code,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Family code',
              hintText: 'XXXX-XXXX-XXXX',
            ),
            textCapitalization: TextCapitalization.characters,
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!, style: TextStyle(color: p.pink)),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? 'Linking...' : 'Link child'),
        ),
      ],
    );
  }
}

/// One incoming link (TRACK-60): a parent who wants to link to this child, or one who
/// already has. Pending links can be accepted or declined; active ones show the level in
/// plain language and can be removed at any time.
class _IncomingLinkPanel extends ConsumerWidget {
  const _IncomingLinkPanel({required this.link, required this.onChanged});
  final FamilyLinkRow link;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = palOf(context);
    final ctl = ref.read(controllerProvider);
    final active = link.status == 'active';
    void toast(String m) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
      }
    }

    Future<void> remove() async {
      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text('Remove ${link.otherName}?'),
          content: const Text(
            'They stop seeing progress on items they assigned straight away. '
            'Those items stay on your list as your own.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      final error = await ctl.unlinkFamilyLink(link.id, link.otherId);
      if (error != null) {
        toast(error);
      } else {
        onChanged();
      }
    }

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  link.otherName,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                active
                    ? 'Linked'
                    : link.pendingExpired
                    ? 'Request expired'
                    : 'Wants to link to you',
                style: TextStyle(color: p.dim, fontSize: 12),
              ),
            ],
          ),
          if (active) ...[
            const SizedBox(height: 4),
            Text(
              permissionLabel(link.permission),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Text(
              childPermissionBlurb(link.permission),
              style: TextStyle(color: p.dim, fontSize: 12),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: remove,
                child: Text('Remove', style: TextStyle(color: p.pink)),
              ),
            ),
          ] else if (link.pendingExpired)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: remove,
                child: Text('Dismiss', style: TextStyle(color: p.pink)),
              ),
            )
          else
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: remove, child: const Text('Decline')),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () async {
                    final error = await ctl.acceptFamilyLink(link.id);
                    if (error != null) {
                      toast(error);
                    } else {
                      onChanged();
                    }
                  },
                  child: const Text('Accept'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Shows a fresh single-use family code for a parent to link to this account (TRACK-60).
class _FamilyCodeDialog extends ConsumerStatefulWidget {
  const _FamilyCodeDialog();

  @override
  ConsumerState<_FamilyCodeDialog> createState() => _FamilyCodeDialogState();
}

class _FamilyCodeDialogState extends ConsumerState<_FamilyCodeDialog> {
  PairCode? _code;
  DateTime? _expiresAt;
  bool _busy = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    final code = await ref.read(controllerProvider).createFamilyCode();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _code = code;
      _failed = code == null;
      if (code != null) {
        _expiresAt = DateTime.now().add(Duration(seconds: code.expiresInSecs));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Your family code'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_busy)
            const CircularProgressIndicator()
          else if (_failed || _code == null)
            const Text(
              'Could not create a code. Check your connection and try again.',
            )
          else ...[
            SelectableText(
              _code!.code,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text('Expires at ${_expiresAt!.toLocal()}. Single use.'),
            const Text(
              'Give this code to your parent. Nothing is shared until you accept their link.',
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        if (_code != null)
          FilledButton(
            onPressed: _busy ? null : _load,
            child: const Text('New code'),
          ),
      ],
    );
  }
}

class _OutgoingLinkPanel extends ConsumerWidget {
  const _OutgoingLinkPanel({required this.link, required this.onChanged});
  final FamilyLinkRow link;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = palOf(context);
    final ctl = ref.read(controllerProvider);
    final active = link.status == 'active';
    void toast(String m) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
      }
    }

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  link.otherName,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                active
                    ? 'Linked'
                    : link.pendingExpired
                    ? 'Request expired'
                    : 'Waiting for them to accept',
                style: TextStyle(color: p.dim, fontSize: 12),
              ),
            ],
          ),
          if (active) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('Can they edit assigned items?'),
                const Spacer(),
                DropdownButton<String>(
                  value: link.permission,
                  items: [
                    for (final level in permissionLevels)
                      DropdownMenuItem(
                        value: level,
                        child: Text(permissionLabel(level)),
                      ),
                  ],
                  onChanged: (level) async {
                    if (level == null) return;
                    final error = await ctl.setChildPermission(link.id, level);
                    if (error != null) {
                      toast(error);
                    } else {
                      onChanged();
                    }
                  },
                ),
              ],
            ),
            Text(
              permissionBlurb(link.permission),
              style: TextStyle(color: p.dim, fontSize: 12),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Tell me when they finish an assigned item'),
              value: link.notifyOnComplete,
              onChanged: (on) async {
                final error = await ctl.setChildNotify(link.id, on);
                if (error != null) {
                  toast(error);
                } else {
                  onChanged();
                }
              },
            ),
          ] else if (link.pendingExpired)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Ask them for a new code, then link again.',
                style: TextStyle(color: p.dim, fontSize: 12),
              ),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (_) => AlertDialog(
                    title: Text('Unlink ${link.otherName}?'),
                    content: const Text(
                      'They keep the items you assigned as their own, and you stop '
                      'seeing their progress straight away.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Unlink'),
                      ),
                    ],
                  ),
                );
                if (ok != true) return;
                final error = await ctl.unlinkFamilyLink(link.id, link.otherId);
                if (error != null) {
                  toast(error);
                } else {
                  onChanged();
                }
              },
              child: Text(
                active || link.status == 'pending' ? 'Unlink' : 'Remove',
                style: TextStyle(color: p.pink),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The Children tab (TRACK-59): only items this parent assigned to the selected child,
/// with recent progress and the XP those items earned.
class ChildrenScreen extends ConsumerStatefulWidget {
  const ChildrenScreen({super.key});

  @override
  ConsumerState<ChildrenScreen> createState() => _ChildrenScreenState();
}

class _ChildrenScreenState extends ConsumerState<ChildrenScreen> {
  int? _selectedChildId;

  @override
  Widget build(BuildContext context) {
    final p = palOf(context);
    final children = ref.watch(linkedChildrenProvider);
    final items =
        ref.watch(assignedItemsProvider).value ?? const <AssignedItemRow>[];
    final comps =
        ref.watch(assignedCompletionsProvider).value ??
        const <AssignedCompletionRow>[];
    final today = ref.watch(todayProvider);
    final message = ref.watch(familyMessageProvider);

    if (children.isEmpty) {
      return SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
          children: [
            const Text(
              'Children',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 16),
            Panel(
              padding: const EdgeInsets.all(20),
              child: Text(
                'No children are linked. Link a child from Settings, Family.',
                style: TextStyle(color: p.dim),
              ),
            ),
          ],
        ),
      );
    }

    final selected = children.firstWhere(
      (c) => c.otherId == _selectedChildId,
      orElse: () => children.first,
    );
    final mine = [
      for (final i in items)
        if (i.childId == selected.otherId &&
            i.deletedAt == null &&
            i.pendingOp != 'delete')
          i,
    ];
    final mineComps = [
      for (final c in comps)
        if (c.childId == selected.otherId) c,
    ];
    final assignedXp = _assignedXp(mine, mineComps);

    Widget group(String title, String kind) {
      final list = mine.where((i) => i.kind == kind).toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title, trailing: '${list.length}'),
          if (list.isEmpty)
            Text('Nothing assigned here yet.', style: TextStyle(color: p.dim)),
          for (final i in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GestureDetector(
                onTap: () => showAssignedItemEditor(
                  context,
                  ref,
                  childId: selected.otherId,
                  item: i,
                ),
                child: Panel(
                  child: _AssignedItemRow(
                    item: i,
                    completions: mineComps,
                    today: today,
                  ),
                ),
              ),
            ),
        ],
      );
    }

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 96),
        children: [
          const Text(
            'Children',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              for (final child in children)
                ChoiceChip(
                  label: Text(child.otherName),
                  selected: child.otherId == selected.otherId,
                  onSelected: (_) =>
                      setState(() => _selectedChildId = child.otherId),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (message != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                message,
                style: TextStyle(color: p.pink, fontSize: 12),
              ),
            ),
          Text(
            '$assignedXp XP from items you assigned',
            style: TextStyle(color: p.dim, fontSize: 12),
          ),
          group('Chores', 'chore'),
          group('Habits', 'habit'),
          group('To-dos', 'todo'),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: () => showAssignedItemEditor(
                context,
                ref,
                childId: selected.otherId,
              ),
              icon: const Icon(Icons.add),
              label: Text('Add for ${selected.otherName}'),
            ),
          ),
        ],
      ),
    );
  }

  int _assignedXp(
    List<AssignedItemRow> items,
    List<AssignedCompletionRow> comps,
  ) {
    var xp = 0;
    for (final i in items) {
      final dates = {
        for (final c in comps)
          if (c.itemId == i.id) c.date,
      };
      xp += i.points * dates.length;
    }
    return xp;
  }
}

class _AssignedItemRow extends StatelessWidget {
  const _AssignedItemRow({
    required this.item,
    required this.completions,
    required this.today,
  });
  final AssignedItemRow item;
  final List<AssignedCompletionRow> completions;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final p = palOf(context);
    final doneDates = {
      for (final c in completions)
        if (c.itemId == item.id) c.date,
    };
    final doneToday = doneDates.contains(fmtDay(today));
    final scheduledToday =
        item.kind != 'todo' &&
        item.active &&
        (item.weekdays & (1 << weekdayIndex(today))) != 0;
    final recent = [
      for (var back = 6; back >= 0; back--)
        doneDates.contains(fmtDay(today.subtract(Duration(days: back)))),
    ];

    return Row(
      children: [
        Icon(
          item.kind == 'todo'
              ? (doneDates.isNotEmpty
                    ? Icons.check_box
                    : Icons.check_box_outline_blank)
              : doneToday
              ? Icons.check_circle
              : Icons.radio_button_unchecked,
          color: (item.kind == 'todo' ? doneDates.isNotEmpty : doneToday)
              ? p.accent
              : p.dim,
          size: 20,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.name,
                style: TextStyle(color: item.active ? p.fg : p.dim),
              ),
              Text(
                [
                  if (item.kind != 'todo') weekdaysLabel(item.weekdays),
                  if (item.kind == 'todo' && item.dueDate != null)
                    'due ${item.dueDate}',
                  if (item.kind == 'todo' && doneDates.isNotEmpty) 'done',
                  '${item.points} XP',
                  if (!item.active) 'paused',
                  if (item.pendingOp == 'create' || item.pendingOp == 'update')
                    'waiting to sync',
                  if (item.pendingOp == 'error') 'needs attention',
                ].join(' · '),
                style: TextStyle(color: p.dim, fontSize: 12),
              ),
              if (item.kind != 'todo')
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      for (final done in recent)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Icon(
                            done ? Icons.circle : Icons.circle_outlined,
                            size: 8,
                            color: done ? p.accent : p.dim,
                          ),
                        ),
                      if (scheduledToday && !doneToday)
                        Text(
                          'not done today',
                          style: TextStyle(color: p.dim, fontSize: 11),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        Icon(Icons.chevron_right, color: p.dim),
      ],
    );
  }
}
