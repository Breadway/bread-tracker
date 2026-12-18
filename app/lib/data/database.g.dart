// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'database.dart';

// ignore_for_file: type=lint
class $ItemsTable extends Items with TableInfo<$ItemsTable, ItemRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ItemsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _weekdaysMeta = const VerificationMeta(
    'weekdays',
  );
  @override
  late final GeneratedColumn<int> weekdays = GeneratedColumn<int>(
    'weekdays',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(127),
  );
  static const VerificationMeta _remindTimeMeta = const VerificationMeta(
    'remindTime',
  );
  @override
  late final GeneratedColumn<String> remindTime = GeneratedColumn<String>(
    'remind_time',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _pointsMeta = const VerificationMeta('points');
  @override
  late final GeneratedColumn<int> points = GeneratedColumn<int>(
    'points',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dueDateMeta = const VerificationMeta(
    'dueDate',
  );
  @override
  late final GeneratedColumn<String> dueDate = GeneratedColumn<String>(
    'due_date',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sortMeta = const VerificationMeta('sort');
  @override
  late final GeneratedColumn<int> sort = GeneratedColumn<int>(
    'sort',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _activeMeta = const VerificationMeta('active');
  @override
  late final GeneratedColumn<bool> active = GeneratedColumn<bool>(
    'active',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("active" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdOnMeta = const VerificationMeta(
    'createdOn',
  );
  @override
  late final GeneratedColumn<String> createdOn = GeneratedColumn<String>(
    'created_on',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdByMeta = const VerificationMeta(
    'createdBy',
  );
  @override
  late final GeneratedColumn<int> createdBy = GeneratedColumn<int>(
    'created_by',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _effectivePermissionMeta =
      const VerificationMeta('effectivePermission');
  @override
  late final GeneratedColumn<String> effectivePermission =
      GeneratedColumn<String>(
        'effective_permission',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _seqMeta = const VerificationMeta('seq');
  @override
  late final GeneratedColumn<int> seq = GeneratedColumn<int>(
    'seq',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _dirtyMeta = const VerificationMeta('dirty');
  @override
  late final GeneratedColumn<bool> dirty = GeneratedColumn<bool>(
    'dirty',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("dirty" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    kind,
    name,
    weekdays,
    remindTime,
    points,
    dueDate,
    sort,
    active,
    updatedAt,
    deletedAt,
    createdOn,
    createdBy,
    effectivePermission,
    seq,
    dirty,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'items';
  @override
  VerificationContext validateIntegrity(
    Insertable<ItemRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('weekdays')) {
      context.handle(
        _weekdaysMeta,
        weekdays.isAcceptableOrUnknown(data['weekdays']!, _weekdaysMeta),
      );
    }
    if (data.containsKey('remind_time')) {
      context.handle(
        _remindTimeMeta,
        remindTime.isAcceptableOrUnknown(data['remind_time']!, _remindTimeMeta),
      );
    }
    if (data.containsKey('points')) {
      context.handle(
        _pointsMeta,
        points.isAcceptableOrUnknown(data['points']!, _pointsMeta),
      );
    } else if (isInserting) {
      context.missing(_pointsMeta);
    }
    if (data.containsKey('due_date')) {
      context.handle(
        _dueDateMeta,
        dueDate.isAcceptableOrUnknown(data['due_date']!, _dueDateMeta),
      );
    }
    if (data.containsKey('sort')) {
      context.handle(
        _sortMeta,
        sort.isAcceptableOrUnknown(data['sort']!, _sortMeta),
      );
    }
    if (data.containsKey('active')) {
      context.handle(
        _activeMeta,
        active.isAcceptableOrUnknown(data['active']!, _activeMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('created_on')) {
      context.handle(
        _createdOnMeta,
        createdOn.isAcceptableOrUnknown(data['created_on']!, _createdOnMeta),
      );
    }
    if (data.containsKey('created_by')) {
      context.handle(
        _createdByMeta,
        createdBy.isAcceptableOrUnknown(data['created_by']!, _createdByMeta),
      );
    }
    if (data.containsKey('effective_permission')) {
      context.handle(
        _effectivePermissionMeta,
        effectivePermission.isAcceptableOrUnknown(
          data['effective_permission']!,
          _effectivePermissionMeta,
        ),
      );
    }
    if (data.containsKey('seq')) {
      context.handle(
        _seqMeta,
        seq.isAcceptableOrUnknown(data['seq']!, _seqMeta),
      );
    }
    if (data.containsKey('dirty')) {
      context.handle(
        _dirtyMeta,
        dirty.isAcceptableOrUnknown(data['dirty']!, _dirtyMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ItemRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ItemRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      weekdays: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}weekdays'],
      )!,
      remindTime: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}remind_time'],
      ),
      points: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}points'],
      )!,
      dueDate: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}due_date'],
      ),
      sort: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort'],
      )!,
      active: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}active'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
      createdOn: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_on'],
      ),
      createdBy: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_by'],
      ),
      effectivePermission: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}effective_permission'],
      ),
      seq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}seq'],
      )!,
      dirty: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}dirty'],
      )!,
    );
  }

  @override
  $ItemsTable createAlias(String alias) {
    return $ItemsTable(attachedDatabase, alias);
  }
}

class ItemRow extends DataClass implements Insertable<ItemRow> {
  final String id;
  final String kind;
  final String name;
  final int weekdays;
  final String? remindTime;
  final int points;
  final String? dueDate;
  final int sort;
  final bool active;
  final int updatedAt;
  final int? deletedAt;

  /// `YYYY-MM-DD` local creation date, immutable once recorded. Null means the item predates
  /// TRACK-65 (no lower bound for perfect-day scheduling) or came from an old server.
  final String? createdOn;

  /// Server-set creator provenance (TRACK-60): who created this item. Equal to the owner for
  /// the user's own items; a different id means a parent assigned it. Null from old servers.
  final int? createdBy;

  /// The permission this user effectively has for the item, as the server computed it
  /// (TRACK-60). Null for own items and when no parent link is active.
  final String? effectivePermission;
  final int seq;
  final bool dirty;
  const ItemRow({
    required this.id,
    required this.kind,
    required this.name,
    required this.weekdays,
    this.remindTime,
    required this.points,
    this.dueDate,
    required this.sort,
    required this.active,
    required this.updatedAt,
    this.deletedAt,
    this.createdOn,
    this.createdBy,
    this.effectivePermission,
    required this.seq,
    required this.dirty,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['kind'] = Variable<String>(kind);
    map['name'] = Variable<String>(name);
    map['weekdays'] = Variable<int>(weekdays);
    if (!nullToAbsent || remindTime != null) {
      map['remind_time'] = Variable<String>(remindTime);
    }
    map['points'] = Variable<int>(points);
    if (!nullToAbsent || dueDate != null) {
      map['due_date'] = Variable<String>(dueDate);
    }
    map['sort'] = Variable<int>(sort);
    map['active'] = Variable<bool>(active);
    map['updated_at'] = Variable<int>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    if (!nullToAbsent || createdOn != null) {
      map['created_on'] = Variable<String>(createdOn);
    }
    if (!nullToAbsent || createdBy != null) {
      map['created_by'] = Variable<int>(createdBy);
    }
    if (!nullToAbsent || effectivePermission != null) {
      map['effective_permission'] = Variable<String>(effectivePermission);
    }
    map['seq'] = Variable<int>(seq);
    map['dirty'] = Variable<bool>(dirty);
    return map;
  }

  ItemsCompanion toCompanion(bool nullToAbsent) {
    return ItemsCompanion(
      id: Value(id),
      kind: Value(kind),
      name: Value(name),
      weekdays: Value(weekdays),
      remindTime: remindTime == null && nullToAbsent
          ? const Value.absent()
          : Value(remindTime),
      points: Value(points),
      dueDate: dueDate == null && nullToAbsent
          ? const Value.absent()
          : Value(dueDate),
      sort: Value(sort),
      active: Value(active),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      createdOn: createdOn == null && nullToAbsent
          ? const Value.absent()
          : Value(createdOn),
      createdBy: createdBy == null && nullToAbsent
          ? const Value.absent()
          : Value(createdBy),
      effectivePermission: effectivePermission == null && nullToAbsent
          ? const Value.absent()
          : Value(effectivePermission),
      seq: Value(seq),
      dirty: Value(dirty),
    );
  }

  factory ItemRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ItemRow(
      id: serializer.fromJson<String>(json['id']),
      kind: serializer.fromJson<String>(json['kind']),
      name: serializer.fromJson<String>(json['name']),
      weekdays: serializer.fromJson<int>(json['weekdays']),
      remindTime: serializer.fromJson<String?>(json['remindTime']),
      points: serializer.fromJson<int>(json['points']),
      dueDate: serializer.fromJson<String?>(json['dueDate']),
      sort: serializer.fromJson<int>(json['sort']),
      active: serializer.fromJson<bool>(json['active']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
      createdOn: serializer.fromJson<String?>(json['createdOn']),
      createdBy: serializer.fromJson<int?>(json['createdBy']),
      effectivePermission: serializer.fromJson<String?>(
        json['effectivePermission'],
      ),
      seq: serializer.fromJson<int>(json['seq']),
      dirty: serializer.fromJson<bool>(json['dirty']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'kind': serializer.toJson<String>(kind),
      'name': serializer.toJson<String>(name),
      'weekdays': serializer.toJson<int>(weekdays),
      'remindTime': serializer.toJson<String?>(remindTime),
      'points': serializer.toJson<int>(points),
      'dueDate': serializer.toJson<String?>(dueDate),
      'sort': serializer.toJson<int>(sort),
      'active': serializer.toJson<bool>(active),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'deletedAt': serializer.toJson<int?>(deletedAt),
      'createdOn': serializer.toJson<String?>(createdOn),
      'createdBy': serializer.toJson<int?>(createdBy),
      'effectivePermission': serializer.toJson<String?>(effectivePermission),
      'seq': serializer.toJson<int>(seq),
      'dirty': serializer.toJson<bool>(dirty),
    };
  }

  ItemRow copyWith({
    String? id,
    String? kind,
    String? name,
    int? weekdays,
    Value<String?> remindTime = const Value.absent(),
    int? points,
    Value<String?> dueDate = const Value.absent(),
    int? sort,
    bool? active,
    int? updatedAt,
    Value<int?> deletedAt = const Value.absent(),
    Value<String?> createdOn = const Value.absent(),
    Value<int?> createdBy = const Value.absent(),
    Value<String?> effectivePermission = const Value.absent(),
    int? seq,
    bool? dirty,
  }) => ItemRow(
    id: id ?? this.id,
    kind: kind ?? this.kind,
    name: name ?? this.name,
    weekdays: weekdays ?? this.weekdays,
    remindTime: remindTime.present ? remindTime.value : this.remindTime,
    points: points ?? this.points,
    dueDate: dueDate.present ? dueDate.value : this.dueDate,
    sort: sort ?? this.sort,
    active: active ?? this.active,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    createdOn: createdOn.present ? createdOn.value : this.createdOn,
    createdBy: createdBy.present ? createdBy.value : this.createdBy,
    effectivePermission: effectivePermission.present
        ? effectivePermission.value
        : this.effectivePermission,
    seq: seq ?? this.seq,
    dirty: dirty ?? this.dirty,
  );
  ItemRow copyWithCompanion(ItemsCompanion data) {
    return ItemRow(
      id: data.id.present ? data.id.value : this.id,
      kind: data.kind.present ? data.kind.value : this.kind,
      name: data.name.present ? data.name.value : this.name,
      weekdays: data.weekdays.present ? data.weekdays.value : this.weekdays,
      remindTime: data.remindTime.present
          ? data.remindTime.value
          : this.remindTime,
      points: data.points.present ? data.points.value : this.points,
      dueDate: data.dueDate.present ? data.dueDate.value : this.dueDate,
      sort: data.sort.present ? data.sort.value : this.sort,
      active: data.active.present ? data.active.value : this.active,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      createdOn: data.createdOn.present ? data.createdOn.value : this.createdOn,
      createdBy: data.createdBy.present ? data.createdBy.value : this.createdBy,
      effectivePermission: data.effectivePermission.present
          ? data.effectivePermission.value
          : this.effectivePermission,
      seq: data.seq.present ? data.seq.value : this.seq,
      dirty: data.dirty.present ? data.dirty.value : this.dirty,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ItemRow(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('name: $name, ')
          ..write('weekdays: $weekdays, ')
          ..write('remindTime: $remindTime, ')
          ..write('points: $points, ')
          ..write('dueDate: $dueDate, ')
          ..write('sort: $sort, ')
          ..write('active: $active, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('createdOn: $createdOn, ')
          ..write('createdBy: $createdBy, ')
          ..write('effectivePermission: $effectivePermission, ')
          ..write('seq: $seq, ')
          ..write('dirty: $dirty')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    kind,
    name,
    weekdays,
    remindTime,
    points,
    dueDate,
    sort,
    active,
    updatedAt,
    deletedAt,
    createdOn,
    createdBy,
    effectivePermission,
    seq,
    dirty,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ItemRow &&
          other.id == this.id &&
          other.kind == this.kind &&
          other.name == this.name &&
          other.weekdays == this.weekdays &&
          other.remindTime == this.remindTime &&
          other.points == this.points &&
          other.dueDate == this.dueDate &&
          other.sort == this.sort &&
          other.active == this.active &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt &&
          other.createdOn == this.createdOn &&
          other.createdBy == this.createdBy &&
          other.effectivePermission == this.effectivePermission &&
          other.seq == this.seq &&
          other.dirty == this.dirty);
}

class ItemsCompanion extends UpdateCompanion<ItemRow> {
  final Value<String> id;
  final Value<String> kind;
  final Value<String> name;
  final Value<int> weekdays;
  final Value<String?> remindTime;
  final Value<int> points;
  final Value<String?> dueDate;
  final Value<int> sort;
  final Value<bool> active;
  final Value<int> updatedAt;
  final Value<int?> deletedAt;
  final Value<String?> createdOn;
  final Value<int?> createdBy;
  final Value<String?> effectivePermission;
  final Value<int> seq;
  final Value<bool> dirty;
  final Value<int> rowid;
  const ItemsCompanion({
    this.id = const Value.absent(),
    this.kind = const Value.absent(),
    this.name = const Value.absent(),
    this.weekdays = const Value.absent(),
    this.remindTime = const Value.absent(),
    this.points = const Value.absent(),
    this.dueDate = const Value.absent(),
    this.sort = const Value.absent(),
    this.active = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.createdOn = const Value.absent(),
    this.createdBy = const Value.absent(),
    this.effectivePermission = const Value.absent(),
    this.seq = const Value.absent(),
    this.dirty = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ItemsCompanion.insert({
    required String id,
    required String kind,
    required String name,
    this.weekdays = const Value.absent(),
    this.remindTime = const Value.absent(),
    required int points,
    this.dueDate = const Value.absent(),
    this.sort = const Value.absent(),
    this.active = const Value.absent(),
    required int updatedAt,
    this.deletedAt = const Value.absent(),
    this.createdOn = const Value.absent(),
    this.createdBy = const Value.absent(),
    this.effectivePermission = const Value.absent(),
    this.seq = const Value.absent(),
    this.dirty = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       kind = Value(kind),
       name = Value(name),
       points = Value(points),
       updatedAt = Value(updatedAt);
  static Insertable<ItemRow> custom({
    Expression<String>? id,
    Expression<String>? kind,
    Expression<String>? name,
    Expression<int>? weekdays,
    Expression<String>? remindTime,
    Expression<int>? points,
    Expression<String>? dueDate,
    Expression<int>? sort,
    Expression<bool>? active,
    Expression<int>? updatedAt,
    Expression<int>? deletedAt,
    Expression<String>? createdOn,
    Expression<int>? createdBy,
    Expression<String>? effectivePermission,
    Expression<int>? seq,
    Expression<bool>? dirty,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (kind != null) 'kind': kind,
      if (name != null) 'name': name,
      if (weekdays != null) 'weekdays': weekdays,
      if (remindTime != null) 'remind_time': remindTime,
      if (points != null) 'points': points,
      if (dueDate != null) 'due_date': dueDate,
      if (sort != null) 'sort': sort,
      if (active != null) 'active': active,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (createdOn != null) 'created_on': createdOn,
      if (createdBy != null) 'created_by': createdBy,
      if (effectivePermission != null)
        'effective_permission': effectivePermission,
      if (seq != null) 'seq': seq,
      if (dirty != null) 'dirty': dirty,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ItemsCompanion copyWith({
    Value<String>? id,
    Value<String>? kind,
    Value<String>? name,
    Value<int>? weekdays,
    Value<String?>? remindTime,
    Value<int>? points,
    Value<String?>? dueDate,
    Value<int>? sort,
    Value<bool>? active,
    Value<int>? updatedAt,
    Value<int?>? deletedAt,
    Value<String?>? createdOn,
    Value<int?>? createdBy,
    Value<String?>? effectivePermission,
    Value<int>? seq,
    Value<bool>? dirty,
    Value<int>? rowid,
  }) {
    return ItemsCompanion(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      name: name ?? this.name,
      weekdays: weekdays ?? this.weekdays,
      remindTime: remindTime ?? this.remindTime,
      points: points ?? this.points,
      dueDate: dueDate ?? this.dueDate,
      sort: sort ?? this.sort,
      active: active ?? this.active,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      createdOn: createdOn ?? this.createdOn,
      createdBy: createdBy ?? this.createdBy,
      effectivePermission: effectivePermission ?? this.effectivePermission,
      seq: seq ?? this.seq,
      dirty: dirty ?? this.dirty,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (weekdays.present) {
      map['weekdays'] = Variable<int>(weekdays.value);
    }
    if (remindTime.present) {
      map['remind_time'] = Variable<String>(remindTime.value);
    }
    if (points.present) {
      map['points'] = Variable<int>(points.value);
    }
    if (dueDate.present) {
      map['due_date'] = Variable<String>(dueDate.value);
    }
    if (sort.present) {
      map['sort'] = Variable<int>(sort.value);
    }
    if (active.present) {
      map['active'] = Variable<bool>(active.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (createdOn.present) {
      map['created_on'] = Variable<String>(createdOn.value);
    }
    if (createdBy.present) {
      map['created_by'] = Variable<int>(createdBy.value);
    }
    if (effectivePermission.present) {
      map['effective_permission'] = Variable<String>(effectivePermission.value);
    }
    if (seq.present) {
      map['seq'] = Variable<int>(seq.value);
    }
    if (dirty.present) {
      map['dirty'] = Variable<bool>(dirty.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ItemsCompanion(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('name: $name, ')
          ..write('weekdays: $weekdays, ')
          ..write('remindTime: $remindTime, ')
          ..write('points: $points, ')
          ..write('dueDate: $dueDate, ')
          ..write('sort: $sort, ')
          ..write('active: $active, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('createdOn: $createdOn, ')
          ..write('createdBy: $createdBy, ')
          ..write('effectivePermission: $effectivePermission, ')
          ..write('seq: $seq, ')
          ..write('dirty: $dirty, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CompletionsTable extends Completions
    with TableInfo<$CompletionsTable, CompletionRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CompletionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _itemIdMeta = const VerificationMeta('itemId');
  @override
  late final GeneratedColumn<String> itemId = GeneratedColumn<String>(
    'item_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dateMeta = const VerificationMeta('date');
  @override
  late final GeneratedColumn<String> date = GeneratedColumn<String>(
    'date',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _completedAtMeta = const VerificationMeta(
    'completedAt',
  );
  @override
  late final GeneratedColumn<int> completedAt = GeneratedColumn<int>(
    'completed_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _seqMeta = const VerificationMeta('seq');
  @override
  late final GeneratedColumn<int> seq = GeneratedColumn<int>(
    'seq',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _dirtyMeta = const VerificationMeta('dirty');
  @override
  late final GeneratedColumn<bool> dirty = GeneratedColumn<bool>(
    'dirty',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("dirty" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    itemId,
    date,
    completedAt,
    updatedAt,
    deletedAt,
    seq,
    dirty,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'completions';
  @override
  VerificationContext validateIntegrity(
    Insertable<CompletionRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('item_id')) {
      context.handle(
        _itemIdMeta,
        itemId.isAcceptableOrUnknown(data['item_id']!, _itemIdMeta),
      );
    } else if (isInserting) {
      context.missing(_itemIdMeta);
    }
    if (data.containsKey('date')) {
      context.handle(
        _dateMeta,
        date.isAcceptableOrUnknown(data['date']!, _dateMeta),
      );
    } else if (isInserting) {
      context.missing(_dateMeta);
    }
    if (data.containsKey('completed_at')) {
      context.handle(
        _completedAtMeta,
        completedAt.isAcceptableOrUnknown(
          data['completed_at']!,
          _completedAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_completedAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('seq')) {
      context.handle(
        _seqMeta,
        seq.isAcceptableOrUnknown(data['seq']!, _seqMeta),
      );
    }
    if (data.containsKey('dirty')) {
      context.handle(
        _dirtyMeta,
        dirty.isAcceptableOrUnknown(data['dirty']!, _dirtyMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {itemId, date};
  @override
  CompletionRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CompletionRow(
      itemId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}item_id'],
      )!,
      date: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}date'],
      )!,
      completedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}completed_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
      seq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}seq'],
      )!,
      dirty: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}dirty'],
      )!,
    );
  }

  @override
  $CompletionsTable createAlias(String alias) {
    return $CompletionsTable(attachedDatabase, alias);
  }
}

class CompletionRow extends DataClass implements Insertable<CompletionRow> {
  final String itemId;
  final String date;
  final int completedAt;
  final int updatedAt;
  final int? deletedAt;
  final int seq;
  final bool dirty;
  const CompletionRow({
    required this.itemId,
    required this.date,
    required this.completedAt,
    required this.updatedAt,
    this.deletedAt,
    required this.seq,
    required this.dirty,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['item_id'] = Variable<String>(itemId);
    map['date'] = Variable<String>(date);
    map['completed_at'] = Variable<int>(completedAt);
    map['updated_at'] = Variable<int>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    map['seq'] = Variable<int>(seq);
    map['dirty'] = Variable<bool>(dirty);
    return map;
  }

  CompletionsCompanion toCompanion(bool nullToAbsent) {
    return CompletionsCompanion(
      itemId: Value(itemId),
      date: Value(date),
      completedAt: Value(completedAt),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      seq: Value(seq),
      dirty: Value(dirty),
    );
  }

  factory CompletionRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CompletionRow(
      itemId: serializer.fromJson<String>(json['itemId']),
      date: serializer.fromJson<String>(json['date']),
      completedAt: serializer.fromJson<int>(json['completedAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
      seq: serializer.fromJson<int>(json['seq']),
      dirty: serializer.fromJson<bool>(json['dirty']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'itemId': serializer.toJson<String>(itemId),
      'date': serializer.toJson<String>(date),
      'completedAt': serializer.toJson<int>(completedAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'deletedAt': serializer.toJson<int?>(deletedAt),
      'seq': serializer.toJson<int>(seq),
      'dirty': serializer.toJson<bool>(dirty),
    };
  }

  CompletionRow copyWith({
    String? itemId,
    String? date,
    int? completedAt,
    int? updatedAt,
    Value<int?> deletedAt = const Value.absent(),
    int? seq,
    bool? dirty,
  }) => CompletionRow(
    itemId: itemId ?? this.itemId,
    date: date ?? this.date,
    completedAt: completedAt ?? this.completedAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    seq: seq ?? this.seq,
    dirty: dirty ?? this.dirty,
  );
  CompletionRow copyWithCompanion(CompletionsCompanion data) {
    return CompletionRow(
      itemId: data.itemId.present ? data.itemId.value : this.itemId,
      date: data.date.present ? data.date.value : this.date,
      completedAt: data.completedAt.present
          ? data.completedAt.value
          : this.completedAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      seq: data.seq.present ? data.seq.value : this.seq,
      dirty: data.dirty.present ? data.dirty.value : this.dirty,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CompletionRow(')
          ..write('itemId: $itemId, ')
          ..write('date: $date, ')
          ..write('completedAt: $completedAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('seq: $seq, ')
          ..write('dirty: $dirty')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(itemId, date, completedAt, updatedAt, deletedAt, seq, dirty);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CompletionRow &&
          other.itemId == this.itemId &&
          other.date == this.date &&
          other.completedAt == this.completedAt &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt &&
          other.seq == this.seq &&
          other.dirty == this.dirty);
}

class CompletionsCompanion extends UpdateCompanion<CompletionRow> {
  final Value<String> itemId;
  final Value<String> date;
  final Value<int> completedAt;
  final Value<int> updatedAt;
  final Value<int?> deletedAt;
  final Value<int> seq;
  final Value<bool> dirty;
  final Value<int> rowid;
  const CompletionsCompanion({
    this.itemId = const Value.absent(),
    this.date = const Value.absent(),
    this.completedAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.seq = const Value.absent(),
    this.dirty = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CompletionsCompanion.insert({
    required String itemId,
    required String date,
    required int completedAt,
    required int updatedAt,
    this.deletedAt = const Value.absent(),
    this.seq = const Value.absent(),
    this.dirty = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : itemId = Value(itemId),
       date = Value(date),
       completedAt = Value(completedAt),
       updatedAt = Value(updatedAt);
  static Insertable<CompletionRow> custom({
    Expression<String>? itemId,
    Expression<String>? date,
    Expression<int>? completedAt,
    Expression<int>? updatedAt,
    Expression<int>? deletedAt,
    Expression<int>? seq,
    Expression<bool>? dirty,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (itemId != null) 'item_id': itemId,
      if (date != null) 'date': date,
      if (completedAt != null) 'completed_at': completedAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (seq != null) 'seq': seq,
      if (dirty != null) 'dirty': dirty,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CompletionsCompanion copyWith({
    Value<String>? itemId,
    Value<String>? date,
    Value<int>? completedAt,
    Value<int>? updatedAt,
    Value<int?>? deletedAt,
    Value<int>? seq,
    Value<bool>? dirty,
    Value<int>? rowid,
  }) {
    return CompletionsCompanion(
      itemId: itemId ?? this.itemId,
      date: date ?? this.date,
      completedAt: completedAt ?? this.completedAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      seq: seq ?? this.seq,
      dirty: dirty ?? this.dirty,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (itemId.present) {
      map['item_id'] = Variable<String>(itemId.value);
    }
    if (date.present) {
      map['date'] = Variable<String>(date.value);
    }
    if (completedAt.present) {
      map['completed_at'] = Variable<int>(completedAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (seq.present) {
      map['seq'] = Variable<int>(seq.value);
    }
    if (dirty.present) {
      map['dirty'] = Variable<bool>(dirty.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CompletionsCompanion(')
          ..write('itemId: $itemId, ')
          ..write('date: $date, ')
          ..write('completedAt: $completedAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('seq: $seq, ')
          ..write('dirty: $dirty, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AssignedItemsTable extends AssignedItems
    with TableInfo<$AssignedItemsTable, AssignedItemRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AssignedItemsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _childIdMeta = const VerificationMeta(
    'childId',
  );
  @override
  late final GeneratedColumn<int> childId = GeneratedColumn<int>(
    'child_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _weekdaysMeta = const VerificationMeta(
    'weekdays',
  );
  @override
  late final GeneratedColumn<int> weekdays = GeneratedColumn<int>(
    'weekdays',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(127),
  );
  static const VerificationMeta _remindTimeMeta = const VerificationMeta(
    'remindTime',
  );
  @override
  late final GeneratedColumn<String> remindTime = GeneratedColumn<String>(
    'remind_time',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _pointsMeta = const VerificationMeta('points');
  @override
  late final GeneratedColumn<int> points = GeneratedColumn<int>(
    'points',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dueDateMeta = const VerificationMeta(
    'dueDate',
  );
  @override
  late final GeneratedColumn<String> dueDate = GeneratedColumn<String>(
    'due_date',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sortMeta = const VerificationMeta('sort');
  @override
  late final GeneratedColumn<int> sort = GeneratedColumn<int>(
    'sort',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _activeMeta = const VerificationMeta('active');
  @override
  late final GeneratedColumn<bool> active = GeneratedColumn<bool>(
    'active',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("active" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _permissionOverrideMeta =
      const VerificationMeta('permissionOverride');
  @override
  late final GeneratedColumn<String> permissionOverride =
      GeneratedColumn<String>(
        'permission_override',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _effectivePermissionMeta =
      const VerificationMeta('effectivePermission');
  @override
  late final GeneratedColumn<String> effectivePermission =
      GeneratedColumn<String>(
        'effective_permission',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _seqMeta = const VerificationMeta('seq');
  @override
  late final GeneratedColumn<int> seq = GeneratedColumn<int>(
    'seq',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _pendingOpMeta = const VerificationMeta(
    'pendingOp',
  );
  @override
  late final GeneratedColumn<String> pendingOp = GeneratedColumn<String>(
    'pending_op',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _dirtyMeta = const VerificationMeta('dirty');
  @override
  late final GeneratedColumn<bool> dirty = GeneratedColumn<bool>(
    'dirty',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("dirty" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    childId,
    kind,
    name,
    weekdays,
    remindTime,
    points,
    dueDate,
    sort,
    active,
    updatedAt,
    deletedAt,
    permissionOverride,
    effectivePermission,
    seq,
    pendingOp,
    dirty,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'assigned_items';
  @override
  VerificationContext validateIntegrity(
    Insertable<AssignedItemRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('child_id')) {
      context.handle(
        _childIdMeta,
        childId.isAcceptableOrUnknown(data['child_id']!, _childIdMeta),
      );
    } else if (isInserting) {
      context.missing(_childIdMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('weekdays')) {
      context.handle(
        _weekdaysMeta,
        weekdays.isAcceptableOrUnknown(data['weekdays']!, _weekdaysMeta),
      );
    }
    if (data.containsKey('remind_time')) {
      context.handle(
        _remindTimeMeta,
        remindTime.isAcceptableOrUnknown(data['remind_time']!, _remindTimeMeta),
      );
    }
    if (data.containsKey('points')) {
      context.handle(
        _pointsMeta,
        points.isAcceptableOrUnknown(data['points']!, _pointsMeta),
      );
    } else if (isInserting) {
      context.missing(_pointsMeta);
    }
    if (data.containsKey('due_date')) {
      context.handle(
        _dueDateMeta,
        dueDate.isAcceptableOrUnknown(data['due_date']!, _dueDateMeta),
      );
    }
    if (data.containsKey('sort')) {
      context.handle(
        _sortMeta,
        sort.isAcceptableOrUnknown(data['sort']!, _sortMeta),
      );
    }
    if (data.containsKey('active')) {
      context.handle(
        _activeMeta,
        active.isAcceptableOrUnknown(data['active']!, _activeMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('permission_override')) {
      context.handle(
        _permissionOverrideMeta,
        permissionOverride.isAcceptableOrUnknown(
          data['permission_override']!,
          _permissionOverrideMeta,
        ),
      );
    }
    if (data.containsKey('effective_permission')) {
      context.handle(
        _effectivePermissionMeta,
        effectivePermission.isAcceptableOrUnknown(
          data['effective_permission']!,
          _effectivePermissionMeta,
        ),
      );
    }
    if (data.containsKey('seq')) {
      context.handle(
        _seqMeta,
        seq.isAcceptableOrUnknown(data['seq']!, _seqMeta),
      );
    }
    if (data.containsKey('pending_op')) {
      context.handle(
        _pendingOpMeta,
        pendingOp.isAcceptableOrUnknown(data['pending_op']!, _pendingOpMeta),
      );
    }
    if (data.containsKey('dirty')) {
      context.handle(
        _dirtyMeta,
        dirty.isAcceptableOrUnknown(data['dirty']!, _dirtyMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {childId, id};
  @override
  AssignedItemRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AssignedItemRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      childId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}child_id'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      weekdays: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}weekdays'],
      )!,
      remindTime: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}remind_time'],
      ),
      points: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}points'],
      )!,
      dueDate: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}due_date'],
      ),
      sort: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort'],
      )!,
      active: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}active'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
      permissionOverride: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}permission_override'],
      ),
      effectivePermission: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}effective_permission'],
      ),
      seq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}seq'],
      )!,
      pendingOp: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}pending_op'],
      ),
      dirty: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}dirty'],
      )!,
    );
  }

  @override
  $AssignedItemsTable createAlias(String alias) {
    return $AssignedItemsTable(attachedDatabase, alias);
  }
}

class AssignedItemRow extends DataClass implements Insertable<AssignedItemRow> {
  final String id;
  final int childId;
  final String kind;
  final String name;
  final int weekdays;
  final String? remindTime;
  final int points;
  final String? dueDate;
  final int sort;
  final bool active;
  final int updatedAt;
  final int? deletedAt;
  final String? permissionOverride;
  final String? effectivePermission;
  final int seq;
  final String? pendingOp;
  final bool dirty;
  const AssignedItemRow({
    required this.id,
    required this.childId,
    required this.kind,
    required this.name,
    required this.weekdays,
    this.remindTime,
    required this.points,
    this.dueDate,
    required this.sort,
    required this.active,
    required this.updatedAt,
    this.deletedAt,
    this.permissionOverride,
    this.effectivePermission,
    required this.seq,
    this.pendingOp,
    required this.dirty,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['child_id'] = Variable<int>(childId);
    map['kind'] = Variable<String>(kind);
    map['name'] = Variable<String>(name);
    map['weekdays'] = Variable<int>(weekdays);
    if (!nullToAbsent || remindTime != null) {
      map['remind_time'] = Variable<String>(remindTime);
    }
    map['points'] = Variable<int>(points);
    if (!nullToAbsent || dueDate != null) {
      map['due_date'] = Variable<String>(dueDate);
    }
    map['sort'] = Variable<int>(sort);
    map['active'] = Variable<bool>(active);
    map['updated_at'] = Variable<int>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    if (!nullToAbsent || permissionOverride != null) {
      map['permission_override'] = Variable<String>(permissionOverride);
    }
    if (!nullToAbsent || effectivePermission != null) {
      map['effective_permission'] = Variable<String>(effectivePermission);
    }
    map['seq'] = Variable<int>(seq);
    if (!nullToAbsent || pendingOp != null) {
      map['pending_op'] = Variable<String>(pendingOp);
    }
    map['dirty'] = Variable<bool>(dirty);
    return map;
  }

  AssignedItemsCompanion toCompanion(bool nullToAbsent) {
    return AssignedItemsCompanion(
      id: Value(id),
      childId: Value(childId),
      kind: Value(kind),
      name: Value(name),
      weekdays: Value(weekdays),
      remindTime: remindTime == null && nullToAbsent
          ? const Value.absent()
          : Value(remindTime),
      points: Value(points),
      dueDate: dueDate == null && nullToAbsent
          ? const Value.absent()
          : Value(dueDate),
      sort: Value(sort),
      active: Value(active),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      permissionOverride: permissionOverride == null && nullToAbsent
          ? const Value.absent()
          : Value(permissionOverride),
      effectivePermission: effectivePermission == null && nullToAbsent
          ? const Value.absent()
          : Value(effectivePermission),
      seq: Value(seq),
      pendingOp: pendingOp == null && nullToAbsent
          ? const Value.absent()
          : Value(pendingOp),
      dirty: Value(dirty),
    );
  }

  factory AssignedItemRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AssignedItemRow(
      id: serializer.fromJson<String>(json['id']),
      childId: serializer.fromJson<int>(json['childId']),
      kind: serializer.fromJson<String>(json['kind']),
      name: serializer.fromJson<String>(json['name']),
      weekdays: serializer.fromJson<int>(json['weekdays']),
      remindTime: serializer.fromJson<String?>(json['remindTime']),
      points: serializer.fromJson<int>(json['points']),
      dueDate: serializer.fromJson<String?>(json['dueDate']),
      sort: serializer.fromJson<int>(json['sort']),
      active: serializer.fromJson<bool>(json['active']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
      permissionOverride: serializer.fromJson<String?>(
        json['permissionOverride'],
      ),
      effectivePermission: serializer.fromJson<String?>(
        json['effectivePermission'],
      ),
      seq: serializer.fromJson<int>(json['seq']),
      pendingOp: serializer.fromJson<String?>(json['pendingOp']),
      dirty: serializer.fromJson<bool>(json['dirty']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'childId': serializer.toJson<int>(childId),
      'kind': serializer.toJson<String>(kind),
      'name': serializer.toJson<String>(name),
      'weekdays': serializer.toJson<int>(weekdays),
      'remindTime': serializer.toJson<String?>(remindTime),
      'points': serializer.toJson<int>(points),
      'dueDate': serializer.toJson<String?>(dueDate),
      'sort': serializer.toJson<int>(sort),
      'active': serializer.toJson<bool>(active),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'deletedAt': serializer.toJson<int?>(deletedAt),
      'permissionOverride': serializer.toJson<String?>(permissionOverride),
      'effectivePermission': serializer.toJson<String?>(effectivePermission),
      'seq': serializer.toJson<int>(seq),
      'pendingOp': serializer.toJson<String?>(pendingOp),
      'dirty': serializer.toJson<bool>(dirty),
    };
  }

  AssignedItemRow copyWith({
    String? id,
    int? childId,
    String? kind,
    String? name,
    int? weekdays,
    Value<String?> remindTime = const Value.absent(),
    int? points,
    Value<String?> dueDate = const Value.absent(),
    int? sort,
    bool? active,
    int? updatedAt,
    Value<int?> deletedAt = const Value.absent(),
    Value<String?> permissionOverride = const Value.absent(),
    Value<String?> effectivePermission = const Value.absent(),
    int? seq,
    Value<String?> pendingOp = const Value.absent(),
    bool? dirty,
  }) => AssignedItemRow(
    id: id ?? this.id,
    childId: childId ?? this.childId,
    kind: kind ?? this.kind,
    name: name ?? this.name,
    weekdays: weekdays ?? this.weekdays,
    remindTime: remindTime.present ? remindTime.value : this.remindTime,
    points: points ?? this.points,
    dueDate: dueDate.present ? dueDate.value : this.dueDate,
    sort: sort ?? this.sort,
    active: active ?? this.active,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    permissionOverride: permissionOverride.present
        ? permissionOverride.value
        : this.permissionOverride,
    effectivePermission: effectivePermission.present
        ? effectivePermission.value
        : this.effectivePermission,
    seq: seq ?? this.seq,
    pendingOp: pendingOp.present ? pendingOp.value : this.pendingOp,
    dirty: dirty ?? this.dirty,
  );
  AssignedItemRow copyWithCompanion(AssignedItemsCompanion data) {
    return AssignedItemRow(
      id: data.id.present ? data.id.value : this.id,
      childId: data.childId.present ? data.childId.value : this.childId,
      kind: data.kind.present ? data.kind.value : this.kind,
      name: data.name.present ? data.name.value : this.name,
      weekdays: data.weekdays.present ? data.weekdays.value : this.weekdays,
      remindTime: data.remindTime.present
          ? data.remindTime.value
          : this.remindTime,
      points: data.points.present ? data.points.value : this.points,
      dueDate: data.dueDate.present ? data.dueDate.value : this.dueDate,
      sort: data.sort.present ? data.sort.value : this.sort,
      active: data.active.present ? data.active.value : this.active,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      permissionOverride: data.permissionOverride.present
          ? data.permissionOverride.value
          : this.permissionOverride,
      effectivePermission: data.effectivePermission.present
          ? data.effectivePermission.value
          : this.effectivePermission,
      seq: data.seq.present ? data.seq.value : this.seq,
      pendingOp: data.pendingOp.present ? data.pendingOp.value : this.pendingOp,
      dirty: data.dirty.present ? data.dirty.value : this.dirty,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AssignedItemRow(')
          ..write('id: $id, ')
          ..write('childId: $childId, ')
          ..write('kind: $kind, ')
          ..write('name: $name, ')
          ..write('weekdays: $weekdays, ')
          ..write('remindTime: $remindTime, ')
          ..write('points: $points, ')
          ..write('dueDate: $dueDate, ')
          ..write('sort: $sort, ')
          ..write('active: $active, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('permissionOverride: $permissionOverride, ')
          ..write('effectivePermission: $effectivePermission, ')
          ..write('seq: $seq, ')
          ..write('pendingOp: $pendingOp, ')
          ..write('dirty: $dirty')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    childId,
    kind,
    name,
    weekdays,
    remindTime,
    points,
    dueDate,
    sort,
    active,
    updatedAt,
    deletedAt,
    permissionOverride,
    effectivePermission,
    seq,
    pendingOp,
    dirty,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AssignedItemRow &&
          other.id == this.id &&
          other.childId == this.childId &&
          other.kind == this.kind &&
          other.name == this.name &&
          other.weekdays == this.weekdays &&
          other.remindTime == this.remindTime &&
          other.points == this.points &&
          other.dueDate == this.dueDate &&
          other.sort == this.sort &&
          other.active == this.active &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt &&
          other.permissionOverride == this.permissionOverride &&
          other.effectivePermission == this.effectivePermission &&
          other.seq == this.seq &&
          other.pendingOp == this.pendingOp &&
          other.dirty == this.dirty);
}

class AssignedItemsCompanion extends UpdateCompanion<AssignedItemRow> {
  final Value<String> id;
  final Value<int> childId;
  final Value<String> kind;
  final Value<String> name;
  final Value<int> weekdays;
  final Value<String?> remindTime;
  final Value<int> points;
  final Value<String?> dueDate;
  final Value<int> sort;
  final Value<bool> active;
  final Value<int> updatedAt;
  final Value<int?> deletedAt;
  final Value<String?> permissionOverride;
  final Value<String?> effectivePermission;
  final Value<int> seq;
  final Value<String?> pendingOp;
  final Value<bool> dirty;
  final Value<int> rowid;
  const AssignedItemsCompanion({
    this.id = const Value.absent(),
    this.childId = const Value.absent(),
    this.kind = const Value.absent(),
    this.name = const Value.absent(),
    this.weekdays = const Value.absent(),
    this.remindTime = const Value.absent(),
    this.points = const Value.absent(),
    this.dueDate = const Value.absent(),
    this.sort = const Value.absent(),
    this.active = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.permissionOverride = const Value.absent(),
    this.effectivePermission = const Value.absent(),
    this.seq = const Value.absent(),
    this.pendingOp = const Value.absent(),
    this.dirty = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AssignedItemsCompanion.insert({
    required String id,
    required int childId,
    required String kind,
    required String name,
    this.weekdays = const Value.absent(),
    this.remindTime = const Value.absent(),
    required int points,
    this.dueDate = const Value.absent(),
    this.sort = const Value.absent(),
    this.active = const Value.absent(),
    required int updatedAt,
    this.deletedAt = const Value.absent(),
    this.permissionOverride = const Value.absent(),
    this.effectivePermission = const Value.absent(),
    this.seq = const Value.absent(),
    this.pendingOp = const Value.absent(),
    this.dirty = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       childId = Value(childId),
       kind = Value(kind),
       name = Value(name),
       points = Value(points),
       updatedAt = Value(updatedAt);
  static Insertable<AssignedItemRow> custom({
    Expression<String>? id,
    Expression<int>? childId,
    Expression<String>? kind,
    Expression<String>? name,
    Expression<int>? weekdays,
    Expression<String>? remindTime,
    Expression<int>? points,
    Expression<String>? dueDate,
    Expression<int>? sort,
    Expression<bool>? active,
    Expression<int>? updatedAt,
    Expression<int>? deletedAt,
    Expression<String>? permissionOverride,
    Expression<String>? effectivePermission,
    Expression<int>? seq,
    Expression<String>? pendingOp,
    Expression<bool>? dirty,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (childId != null) 'child_id': childId,
      if (kind != null) 'kind': kind,
      if (name != null) 'name': name,
      if (weekdays != null) 'weekdays': weekdays,
      if (remindTime != null) 'remind_time': remindTime,
      if (points != null) 'points': points,
      if (dueDate != null) 'due_date': dueDate,
      if (sort != null) 'sort': sort,
      if (active != null) 'active': active,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (permissionOverride != null) 'permission_override': permissionOverride,
      if (effectivePermission != null)
        'effective_permission': effectivePermission,
      if (seq != null) 'seq': seq,
      if (pendingOp != null) 'pending_op': pendingOp,
      if (dirty != null) 'dirty': dirty,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AssignedItemsCompanion copyWith({
    Value<String>? id,
    Value<int>? childId,
    Value<String>? kind,
    Value<String>? name,
    Value<int>? weekdays,
    Value<String?>? remindTime,
    Value<int>? points,
    Value<String?>? dueDate,
    Value<int>? sort,
    Value<bool>? active,
    Value<int>? updatedAt,
    Value<int?>? deletedAt,
    Value<String?>? permissionOverride,
    Value<String?>? effectivePermission,
    Value<int>? seq,
    Value<String?>? pendingOp,
    Value<bool>? dirty,
    Value<int>? rowid,
  }) {
    return AssignedItemsCompanion(
      id: id ?? this.id,
      childId: childId ?? this.childId,
      kind: kind ?? this.kind,
      name: name ?? this.name,
      weekdays: weekdays ?? this.weekdays,
      remindTime: remindTime ?? this.remindTime,
      points: points ?? this.points,
      dueDate: dueDate ?? this.dueDate,
      sort: sort ?? this.sort,
      active: active ?? this.active,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      permissionOverride: permissionOverride ?? this.permissionOverride,
      effectivePermission: effectivePermission ?? this.effectivePermission,
      seq: seq ?? this.seq,
      pendingOp: pendingOp ?? this.pendingOp,
      dirty: dirty ?? this.dirty,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (childId.present) {
      map['child_id'] = Variable<int>(childId.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (weekdays.present) {
      map['weekdays'] = Variable<int>(weekdays.value);
    }
    if (remindTime.present) {
      map['remind_time'] = Variable<String>(remindTime.value);
    }
    if (points.present) {
      map['points'] = Variable<int>(points.value);
    }
    if (dueDate.present) {
      map['due_date'] = Variable<String>(dueDate.value);
    }
    if (sort.present) {
      map['sort'] = Variable<int>(sort.value);
    }
    if (active.present) {
      map['active'] = Variable<bool>(active.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (permissionOverride.present) {
      map['permission_override'] = Variable<String>(permissionOverride.value);
    }
    if (effectivePermission.present) {
      map['effective_permission'] = Variable<String>(effectivePermission.value);
    }
    if (seq.present) {
      map['seq'] = Variable<int>(seq.value);
    }
    if (pendingOp.present) {
      map['pending_op'] = Variable<String>(pendingOp.value);
    }
    if (dirty.present) {
      map['dirty'] = Variable<bool>(dirty.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AssignedItemsCompanion(')
          ..write('id: $id, ')
          ..write('childId: $childId, ')
          ..write('kind: $kind, ')
          ..write('name: $name, ')
          ..write('weekdays: $weekdays, ')
          ..write('remindTime: $remindTime, ')
          ..write('points: $points, ')
          ..write('dueDate: $dueDate, ')
          ..write('sort: $sort, ')
          ..write('active: $active, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('permissionOverride: $permissionOverride, ')
          ..write('effectivePermission: $effectivePermission, ')
          ..write('seq: $seq, ')
          ..write('pendingOp: $pendingOp, ')
          ..write('dirty: $dirty, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AssignedCompletionsTable extends AssignedCompletions
    with TableInfo<$AssignedCompletionsTable, AssignedCompletionRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AssignedCompletionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _childIdMeta = const VerificationMeta(
    'childId',
  );
  @override
  late final GeneratedColumn<int> childId = GeneratedColumn<int>(
    'child_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _itemIdMeta = const VerificationMeta('itemId');
  @override
  late final GeneratedColumn<String> itemId = GeneratedColumn<String>(
    'item_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dateMeta = const VerificationMeta('date');
  @override
  late final GeneratedColumn<String> date = GeneratedColumn<String>(
    'date',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [childId, itemId, date];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'assigned_completions';
  @override
  VerificationContext validateIntegrity(
    Insertable<AssignedCompletionRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('child_id')) {
      context.handle(
        _childIdMeta,
        childId.isAcceptableOrUnknown(data['child_id']!, _childIdMeta),
      );
    } else if (isInserting) {
      context.missing(_childIdMeta);
    }
    if (data.containsKey('item_id')) {
      context.handle(
        _itemIdMeta,
        itemId.isAcceptableOrUnknown(data['item_id']!, _itemIdMeta),
      );
    } else if (isInserting) {
      context.missing(_itemIdMeta);
    }
    if (data.containsKey('date')) {
      context.handle(
        _dateMeta,
        date.isAcceptableOrUnknown(data['date']!, _dateMeta),
      );
    } else if (isInserting) {
      context.missing(_dateMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {childId, itemId, date};
  @override
  AssignedCompletionRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AssignedCompletionRow(
      childId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}child_id'],
      )!,
      itemId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}item_id'],
      )!,
      date: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}date'],
      )!,
    );
  }

  @override
  $AssignedCompletionsTable createAlias(String alias) {
    return $AssignedCompletionsTable(attachedDatabase, alias);
  }
}

class AssignedCompletionRow extends DataClass
    implements Insertable<AssignedCompletionRow> {
  final int childId;
  final String itemId;
  final String date;
  const AssignedCompletionRow({
    required this.childId,
    required this.itemId,
    required this.date,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['child_id'] = Variable<int>(childId);
    map['item_id'] = Variable<String>(itemId);
    map['date'] = Variable<String>(date);
    return map;
  }

  AssignedCompletionsCompanion toCompanion(bool nullToAbsent) {
    return AssignedCompletionsCompanion(
      childId: Value(childId),
      itemId: Value(itemId),
      date: Value(date),
    );
  }

  factory AssignedCompletionRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AssignedCompletionRow(
      childId: serializer.fromJson<int>(json['childId']),
      itemId: serializer.fromJson<String>(json['itemId']),
      date: serializer.fromJson<String>(json['date']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'childId': serializer.toJson<int>(childId),
      'itemId': serializer.toJson<String>(itemId),
      'date': serializer.toJson<String>(date),
    };
  }

  AssignedCompletionRow copyWith({
    int? childId,
    String? itemId,
    String? date,
  }) => AssignedCompletionRow(
    childId: childId ?? this.childId,
    itemId: itemId ?? this.itemId,
    date: date ?? this.date,
  );
  AssignedCompletionRow copyWithCompanion(AssignedCompletionsCompanion data) {
    return AssignedCompletionRow(
      childId: data.childId.present ? data.childId.value : this.childId,
      itemId: data.itemId.present ? data.itemId.value : this.itemId,
      date: data.date.present ? data.date.value : this.date,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AssignedCompletionRow(')
          ..write('childId: $childId, ')
          ..write('itemId: $itemId, ')
          ..write('date: $date')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(childId, itemId, date);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AssignedCompletionRow &&
          other.childId == this.childId &&
          other.itemId == this.itemId &&
          other.date == this.date);
}

class AssignedCompletionsCompanion
    extends UpdateCompanion<AssignedCompletionRow> {
  final Value<int> childId;
  final Value<String> itemId;
  final Value<String> date;
  final Value<int> rowid;
  const AssignedCompletionsCompanion({
    this.childId = const Value.absent(),
    this.itemId = const Value.absent(),
    this.date = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AssignedCompletionsCompanion.insert({
    required int childId,
    required String itemId,
    required String date,
    this.rowid = const Value.absent(),
  }) : childId = Value(childId),
       itemId = Value(itemId),
       date = Value(date);
  static Insertable<AssignedCompletionRow> custom({
    Expression<int>? childId,
    Expression<String>? itemId,
    Expression<String>? date,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (childId != null) 'child_id': childId,
      if (itemId != null) 'item_id': itemId,
      if (date != null) 'date': date,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AssignedCompletionsCompanion copyWith({
    Value<int>? childId,
    Value<String>? itemId,
    Value<String>? date,
    Value<int>? rowid,
  }) {
    return AssignedCompletionsCompanion(
      childId: childId ?? this.childId,
      itemId: itemId ?? this.itemId,
      date: date ?? this.date,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (childId.present) {
      map['child_id'] = Variable<int>(childId.value);
    }
    if (itemId.present) {
      map['item_id'] = Variable<String>(itemId.value);
    }
    if (date.present) {
      map['date'] = Variable<String>(date.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AssignedCompletionsCompanion(')
          ..write('childId: $childId, ')
          ..write('itemId: $itemId, ')
          ..write('date: $date, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FamilyLinksTable extends FamilyLinks
    with TableInfo<$FamilyLinksTable, FamilyLinkRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FamilyLinksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _directionMeta = const VerificationMeta(
    'direction',
  );
  @override
  late final GeneratedColumn<String> direction = GeneratedColumn<String>(
    'direction',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _permissionMeta = const VerificationMeta(
    'permission',
  );
  @override
  late final GeneratedColumn<String> permission = GeneratedColumn<String>(
    'permission',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _notifyOnCompleteMeta = const VerificationMeta(
    'notifyOnComplete',
  );
  @override
  late final GeneratedColumn<bool> notifyOnComplete = GeneratedColumn<bool>(
    'notify_on_complete',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("notify_on_complete" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _otherIdMeta = const VerificationMeta(
    'otherId',
  );
  @override
  late final GeneratedColumn<int> otherId = GeneratedColumn<int>(
    'other_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _otherNameMeta = const VerificationMeta(
    'otherName',
  );
  @override
  late final GeneratedColumn<String> otherName = GeneratedColumn<String>(
    'other_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pendingExpiresAtMeta = const VerificationMeta(
    'pendingExpiresAt',
  );
  @override
  late final GeneratedColumn<int> pendingExpiresAt = GeneratedColumn<int>(
    'pending_expires_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _pendingExpiredMeta = const VerificationMeta(
    'pendingExpired',
  );
  @override
  late final GeneratedColumn<bool> pendingExpired = GeneratedColumn<bool>(
    'pending_expired',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("pending_expired" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    direction,
    status,
    permission,
    notifyOnComplete,
    otherId,
    otherName,
    pendingExpiresAt,
    pendingExpired,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'family_links';
  @override
  VerificationContext validateIntegrity(
    Insertable<FamilyLinkRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('direction')) {
      context.handle(
        _directionMeta,
        direction.isAcceptableOrUnknown(data['direction']!, _directionMeta),
      );
    } else if (isInserting) {
      context.missing(_directionMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    } else if (isInserting) {
      context.missing(_statusMeta);
    }
    if (data.containsKey('permission')) {
      context.handle(
        _permissionMeta,
        permission.isAcceptableOrUnknown(data['permission']!, _permissionMeta),
      );
    } else if (isInserting) {
      context.missing(_permissionMeta);
    }
    if (data.containsKey('notify_on_complete')) {
      context.handle(
        _notifyOnCompleteMeta,
        notifyOnComplete.isAcceptableOrUnknown(
          data['notify_on_complete']!,
          _notifyOnCompleteMeta,
        ),
      );
    }
    if (data.containsKey('other_id')) {
      context.handle(
        _otherIdMeta,
        otherId.isAcceptableOrUnknown(data['other_id']!, _otherIdMeta),
      );
    } else if (isInserting) {
      context.missing(_otherIdMeta);
    }
    if (data.containsKey('other_name')) {
      context.handle(
        _otherNameMeta,
        otherName.isAcceptableOrUnknown(data['other_name']!, _otherNameMeta),
      );
    } else if (isInserting) {
      context.missing(_otherNameMeta);
    }
    if (data.containsKey('pending_expires_at')) {
      context.handle(
        _pendingExpiresAtMeta,
        pendingExpiresAt.isAcceptableOrUnknown(
          data['pending_expires_at']!,
          _pendingExpiresAtMeta,
        ),
      );
    }
    if (data.containsKey('pending_expired')) {
      context.handle(
        _pendingExpiredMeta,
        pendingExpired.isAcceptableOrUnknown(
          data['pending_expired']!,
          _pendingExpiredMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  FamilyLinkRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FamilyLinkRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      direction: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}direction'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      permission: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}permission'],
      )!,
      notifyOnComplete: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}notify_on_complete'],
      )!,
      otherId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}other_id'],
      )!,
      otherName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}other_name'],
      )!,
      pendingExpiresAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}pending_expires_at'],
      ),
      pendingExpired: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}pending_expired'],
      )!,
    );
  }

  @override
  $FamilyLinksTable createAlias(String alias) {
    return $FamilyLinksTable(attachedDatabase, alias);
  }
}

class FamilyLinkRow extends DataClass implements Insertable<FamilyLinkRow> {
  final int id;
  final String direction;
  final String status;
  final String permission;
  final bool notifyOnComplete;
  final int otherId;
  final String otherName;
  final int? pendingExpiresAt;
  final bool pendingExpired;
  const FamilyLinkRow({
    required this.id,
    required this.direction,
    required this.status,
    required this.permission,
    required this.notifyOnComplete,
    required this.otherId,
    required this.otherName,
    this.pendingExpiresAt,
    required this.pendingExpired,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['direction'] = Variable<String>(direction);
    map['status'] = Variable<String>(status);
    map['permission'] = Variable<String>(permission);
    map['notify_on_complete'] = Variable<bool>(notifyOnComplete);
    map['other_id'] = Variable<int>(otherId);
    map['other_name'] = Variable<String>(otherName);
    if (!nullToAbsent || pendingExpiresAt != null) {
      map['pending_expires_at'] = Variable<int>(pendingExpiresAt);
    }
    map['pending_expired'] = Variable<bool>(pendingExpired);
    return map;
  }

  FamilyLinksCompanion toCompanion(bool nullToAbsent) {
    return FamilyLinksCompanion(
      id: Value(id),
      direction: Value(direction),
      status: Value(status),
      permission: Value(permission),
      notifyOnComplete: Value(notifyOnComplete),
      otherId: Value(otherId),
      otherName: Value(otherName),
      pendingExpiresAt: pendingExpiresAt == null && nullToAbsent
          ? const Value.absent()
          : Value(pendingExpiresAt),
      pendingExpired: Value(pendingExpired),
    );
  }

  factory FamilyLinkRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FamilyLinkRow(
      id: serializer.fromJson<int>(json['id']),
      direction: serializer.fromJson<String>(json['direction']),
      status: serializer.fromJson<String>(json['status']),
      permission: serializer.fromJson<String>(json['permission']),
      notifyOnComplete: serializer.fromJson<bool>(json['notifyOnComplete']),
      otherId: serializer.fromJson<int>(json['otherId']),
      otherName: serializer.fromJson<String>(json['otherName']),
      pendingExpiresAt: serializer.fromJson<int?>(json['pendingExpiresAt']),
      pendingExpired: serializer.fromJson<bool>(json['pendingExpired']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'direction': serializer.toJson<String>(direction),
      'status': serializer.toJson<String>(status),
      'permission': serializer.toJson<String>(permission),
      'notifyOnComplete': serializer.toJson<bool>(notifyOnComplete),
      'otherId': serializer.toJson<int>(otherId),
      'otherName': serializer.toJson<String>(otherName),
      'pendingExpiresAt': serializer.toJson<int?>(pendingExpiresAt),
      'pendingExpired': serializer.toJson<bool>(pendingExpired),
    };
  }

  FamilyLinkRow copyWith({
    int? id,
    String? direction,
    String? status,
    String? permission,
    bool? notifyOnComplete,
    int? otherId,
    String? otherName,
    Value<int?> pendingExpiresAt = const Value.absent(),
    bool? pendingExpired,
  }) => FamilyLinkRow(
    id: id ?? this.id,
    direction: direction ?? this.direction,
    status: status ?? this.status,
    permission: permission ?? this.permission,
    notifyOnComplete: notifyOnComplete ?? this.notifyOnComplete,
    otherId: otherId ?? this.otherId,
    otherName: otherName ?? this.otherName,
    pendingExpiresAt: pendingExpiresAt.present
        ? pendingExpiresAt.value
        : this.pendingExpiresAt,
    pendingExpired: pendingExpired ?? this.pendingExpired,
  );
  FamilyLinkRow copyWithCompanion(FamilyLinksCompanion data) {
    return FamilyLinkRow(
      id: data.id.present ? data.id.value : this.id,
      direction: data.direction.present ? data.direction.value : this.direction,
      status: data.status.present ? data.status.value : this.status,
      permission: data.permission.present
          ? data.permission.value
          : this.permission,
      notifyOnComplete: data.notifyOnComplete.present
          ? data.notifyOnComplete.value
          : this.notifyOnComplete,
      otherId: data.otherId.present ? data.otherId.value : this.otherId,
      otherName: data.otherName.present ? data.otherName.value : this.otherName,
      pendingExpiresAt: data.pendingExpiresAt.present
          ? data.pendingExpiresAt.value
          : this.pendingExpiresAt,
      pendingExpired: data.pendingExpired.present
          ? data.pendingExpired.value
          : this.pendingExpired,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FamilyLinkRow(')
          ..write('id: $id, ')
          ..write('direction: $direction, ')
          ..write('status: $status, ')
          ..write('permission: $permission, ')
          ..write('notifyOnComplete: $notifyOnComplete, ')
          ..write('otherId: $otherId, ')
          ..write('otherName: $otherName, ')
          ..write('pendingExpiresAt: $pendingExpiresAt, ')
          ..write('pendingExpired: $pendingExpired')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    direction,
    status,
    permission,
    notifyOnComplete,
    otherId,
    otherName,
    pendingExpiresAt,
    pendingExpired,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FamilyLinkRow &&
          other.id == this.id &&
          other.direction == this.direction &&
          other.status == this.status &&
          other.permission == this.permission &&
          other.notifyOnComplete == this.notifyOnComplete &&
          other.otherId == this.otherId &&
          other.otherName == this.otherName &&
          other.pendingExpiresAt == this.pendingExpiresAt &&
          other.pendingExpired == this.pendingExpired);
}

class FamilyLinksCompanion extends UpdateCompanion<FamilyLinkRow> {
  final Value<int> id;
  final Value<String> direction;
  final Value<String> status;
  final Value<String> permission;
  final Value<bool> notifyOnComplete;
  final Value<int> otherId;
  final Value<String> otherName;
  final Value<int?> pendingExpiresAt;
  final Value<bool> pendingExpired;
  const FamilyLinksCompanion({
    this.id = const Value.absent(),
    this.direction = const Value.absent(),
    this.status = const Value.absent(),
    this.permission = const Value.absent(),
    this.notifyOnComplete = const Value.absent(),
    this.otherId = const Value.absent(),
    this.otherName = const Value.absent(),
    this.pendingExpiresAt = const Value.absent(),
    this.pendingExpired = const Value.absent(),
  });
  FamilyLinksCompanion.insert({
    this.id = const Value.absent(),
    required String direction,
    required String status,
    required String permission,
    this.notifyOnComplete = const Value.absent(),
    required int otherId,
    required String otherName,
    this.pendingExpiresAt = const Value.absent(),
    this.pendingExpired = const Value.absent(),
  }) : direction = Value(direction),
       status = Value(status),
       permission = Value(permission),
       otherId = Value(otherId),
       otherName = Value(otherName);
  static Insertable<FamilyLinkRow> custom({
    Expression<int>? id,
    Expression<String>? direction,
    Expression<String>? status,
    Expression<String>? permission,
    Expression<bool>? notifyOnComplete,
    Expression<int>? otherId,
    Expression<String>? otherName,
    Expression<int>? pendingExpiresAt,
    Expression<bool>? pendingExpired,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (direction != null) 'direction': direction,
      if (status != null) 'status': status,
      if (permission != null) 'permission': permission,
      if (notifyOnComplete != null) 'notify_on_complete': notifyOnComplete,
      if (otherId != null) 'other_id': otherId,
      if (otherName != null) 'other_name': otherName,
      if (pendingExpiresAt != null) 'pending_expires_at': pendingExpiresAt,
      if (pendingExpired != null) 'pending_expired': pendingExpired,
    });
  }

  FamilyLinksCompanion copyWith({
    Value<int>? id,
    Value<String>? direction,
    Value<String>? status,
    Value<String>? permission,
    Value<bool>? notifyOnComplete,
    Value<int>? otherId,
    Value<String>? otherName,
    Value<int?>? pendingExpiresAt,
    Value<bool>? pendingExpired,
  }) {
    return FamilyLinksCompanion(
      id: id ?? this.id,
      direction: direction ?? this.direction,
      status: status ?? this.status,
      permission: permission ?? this.permission,
      notifyOnComplete: notifyOnComplete ?? this.notifyOnComplete,
      otherId: otherId ?? this.otherId,
      otherName: otherName ?? this.otherName,
      pendingExpiresAt: pendingExpiresAt ?? this.pendingExpiresAt,
      pendingExpired: pendingExpired ?? this.pendingExpired,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (direction.present) {
      map['direction'] = Variable<String>(direction.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (permission.present) {
      map['permission'] = Variable<String>(permission.value);
    }
    if (notifyOnComplete.present) {
      map['notify_on_complete'] = Variable<bool>(notifyOnComplete.value);
    }
    if (otherId.present) {
      map['other_id'] = Variable<int>(otherId.value);
    }
    if (otherName.present) {
      map['other_name'] = Variable<String>(otherName.value);
    }
    if (pendingExpiresAt.present) {
      map['pending_expires_at'] = Variable<int>(pendingExpiresAt.value);
    }
    if (pendingExpired.present) {
      map['pending_expired'] = Variable<bool>(pendingExpired.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FamilyLinksCompanion(')
          ..write('id: $id, ')
          ..write('direction: $direction, ')
          ..write('status: $status, ')
          ..write('permission: $permission, ')
          ..write('notifyOnComplete: $notifyOnComplete, ')
          ..write('otherId: $otherId, ')
          ..write('otherName: $otherName, ')
          ..write('pendingExpiresAt: $pendingExpiresAt, ')
          ..write('pendingExpired: $pendingExpired')
          ..write(')'))
        .toString();
  }
}

class $ScoredPerfectDaysTable extends ScoredPerfectDays
    with TableInfo<$ScoredPerfectDaysTable, ScoredPerfectDayRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ScoredPerfectDaysTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _dateMeta = const VerificationMeta('date');
  @override
  late final GeneratedColumn<String> date = GeneratedColumn<String>(
    'date',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [date];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'scored_perfect_days';
  @override
  VerificationContext validateIntegrity(
    Insertable<ScoredPerfectDayRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('date')) {
      context.handle(
        _dateMeta,
        date.isAcceptableOrUnknown(data['date']!, _dateMeta),
      );
    } else if (isInserting) {
      context.missing(_dateMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {date};
  @override
  ScoredPerfectDayRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ScoredPerfectDayRow(
      date: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}date'],
      )!,
    );
  }

  @override
  $ScoredPerfectDaysTable createAlias(String alias) {
    return $ScoredPerfectDaysTable(attachedDatabase, alias);
  }
}

class ScoredPerfectDayRow extends DataClass
    implements Insertable<ScoredPerfectDayRow> {
  final String date;
  const ScoredPerfectDayRow({required this.date});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['date'] = Variable<String>(date);
    return map;
  }

  ScoredPerfectDaysCompanion toCompanion(bool nullToAbsent) {
    return ScoredPerfectDaysCompanion(date: Value(date));
  }

  factory ScoredPerfectDayRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ScoredPerfectDayRow(date: serializer.fromJson<String>(json['date']));
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{'date': serializer.toJson<String>(date)};
  }

  ScoredPerfectDayRow copyWith({String? date}) =>
      ScoredPerfectDayRow(date: date ?? this.date);
  ScoredPerfectDayRow copyWithCompanion(ScoredPerfectDaysCompanion data) {
    return ScoredPerfectDayRow(
      date: data.date.present ? data.date.value : this.date,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ScoredPerfectDayRow(')
          ..write('date: $date')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => date.hashCode;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ScoredPerfectDayRow && other.date == this.date);
}

class ScoredPerfectDaysCompanion extends UpdateCompanion<ScoredPerfectDayRow> {
  final Value<String> date;
  final Value<int> rowid;
  const ScoredPerfectDaysCompanion({
    this.date = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ScoredPerfectDaysCompanion.insert({
    required String date,
    this.rowid = const Value.absent(),
  }) : date = Value(date);
  static Insertable<ScoredPerfectDayRow> custom({
    Expression<String>? date,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (date != null) 'date': date,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ScoredPerfectDaysCompanion copyWith({
    Value<String>? date,
    Value<int>? rowid,
  }) {
    return ScoredPerfectDaysCompanion(
      date: date ?? this.date,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (date.present) {
      map['date'] = Variable<String>(date.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ScoredPerfectDaysCompanion(')
          ..write('date: $date, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ScoredStateTable extends ScoredState
    with TableInfo<$ScoredStateTable, ScoredStateRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ScoredStateTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _scoredThroughMeta = const VerificationMeta(
    'scoredThrough',
  );
  @override
  late final GeneratedColumn<String> scoredThrough = GeneratedColumn<String>(
    'scored_through',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [id, scoredThrough];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'scored_state';
  @override
  VerificationContext validateIntegrity(
    Insertable<ScoredStateRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('scored_through')) {
      context.handle(
        _scoredThroughMeta,
        scoredThrough.isAcceptableOrUnknown(
          data['scored_through']!,
          _scoredThroughMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ScoredStateRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ScoredStateRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      scoredThrough: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}scored_through'],
      ),
    );
  }

  @override
  $ScoredStateTable createAlias(String alias) {
    return $ScoredStateTable(attachedDatabase, alias);
  }
}

class ScoredStateRow extends DataClass implements Insertable<ScoredStateRow> {
  final int id;
  final String? scoredThrough;
  const ScoredStateRow({required this.id, this.scoredThrough});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    if (!nullToAbsent || scoredThrough != null) {
      map['scored_through'] = Variable<String>(scoredThrough);
    }
    return map;
  }

  ScoredStateCompanion toCompanion(bool nullToAbsent) {
    return ScoredStateCompanion(
      id: Value(id),
      scoredThrough: scoredThrough == null && nullToAbsent
          ? const Value.absent()
          : Value(scoredThrough),
    );
  }

  factory ScoredStateRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ScoredStateRow(
      id: serializer.fromJson<int>(json['id']),
      scoredThrough: serializer.fromJson<String?>(json['scoredThrough']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'scoredThrough': serializer.toJson<String?>(scoredThrough),
    };
  }

  ScoredStateRow copyWith({
    int? id,
    Value<String?> scoredThrough = const Value.absent(),
  }) => ScoredStateRow(
    id: id ?? this.id,
    scoredThrough: scoredThrough.present
        ? scoredThrough.value
        : this.scoredThrough,
  );
  ScoredStateRow copyWithCompanion(ScoredStateCompanion data) {
    return ScoredStateRow(
      id: data.id.present ? data.id.value : this.id,
      scoredThrough: data.scoredThrough.present
          ? data.scoredThrough.value
          : this.scoredThrough,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ScoredStateRow(')
          ..write('id: $id, ')
          ..write('scoredThrough: $scoredThrough')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, scoredThrough);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ScoredStateRow &&
          other.id == this.id &&
          other.scoredThrough == this.scoredThrough);
}

class ScoredStateCompanion extends UpdateCompanion<ScoredStateRow> {
  final Value<int> id;
  final Value<String?> scoredThrough;
  const ScoredStateCompanion({
    this.id = const Value.absent(),
    this.scoredThrough = const Value.absent(),
  });
  ScoredStateCompanion.insert({
    this.id = const Value.absent(),
    this.scoredThrough = const Value.absent(),
  });
  static Insertable<ScoredStateRow> custom({
    Expression<int>? id,
    Expression<String>? scoredThrough,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (scoredThrough != null) 'scored_through': scoredThrough,
    });
  }

  ScoredStateCompanion copyWith({
    Value<int>? id,
    Value<String?>? scoredThrough,
  }) {
    return ScoredStateCompanion(
      id: id ?? this.id,
      scoredThrough: scoredThrough ?? this.scoredThrough,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (scoredThrough.present) {
      map['scored_through'] = Variable<String>(scoredThrough.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ScoredStateCompanion(')
          ..write('id: $id, ')
          ..write('scoredThrough: $scoredThrough')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDb extends GeneratedDatabase {
  _$AppDb(QueryExecutor e) : super(e);
  $AppDbManager get managers => $AppDbManager(this);
  late final $ItemsTable items = $ItemsTable(this);
  late final $CompletionsTable completions = $CompletionsTable(this);
  late final $AssignedItemsTable assignedItems = $AssignedItemsTable(this);
  late final $AssignedCompletionsTable assignedCompletions =
      $AssignedCompletionsTable(this);
  late final $FamilyLinksTable familyLinks = $FamilyLinksTable(this);
  late final $ScoredPerfectDaysTable scoredPerfectDays =
      $ScoredPerfectDaysTable(this);
  late final $ScoredStateTable scoredState = $ScoredStateTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    items,
    completions,
    assignedItems,
    assignedCompletions,
    familyLinks,
    scoredPerfectDays,
    scoredState,
  ];
}

typedef $$ItemsTableCreateCompanionBuilder = ItemsCompanion Function({
  required String id,
  required String kind,
  required String name,
  Value<int> weekdays,
  Value<String?> remindTime,
  required int points,
  Value<String?> dueDate,
  Value<int> sort,
  Value<bool> active,
  required int updatedAt,
  Value<int?> deletedAt,
  Value<String?> createdOn,
  Value<int?> createdBy,
  Value<String?> effectivePermission,
  Value<int> seq,
  Value<bool> dirty,
  Value<int> rowid,
});
typedef $$ItemsTableUpdateCompanionBuilder = ItemsCompanion Function({
  Value<String> id,
  Value<String> kind,
  Value<String> name,
  Value<int> weekdays,
  Value<String?> remindTime,
  Value<int> points,
  Value<String?> dueDate,
  Value<int> sort,
  Value<bool> active,
  Value<int> updatedAt,
  Value<int?> deletedAt,
  Value<String?> createdOn,
  Value<int?> createdBy,
  Value<String?> effectivePermission,
  Value<int> seq,
  Value<bool> dirty,
  Value<int> rowid,
});

class $$ItemsTableFilterComposer extends Composer<_$AppDb, $ItemsTable> {
  $$ItemsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get weekdays => $composableBuilder(
    column: $table.weekdays,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get remindTime => $composableBuilder(
    column: $table.remindTime,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get points => $composableBuilder(
    column: $table.points,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dueDate => $composableBuilder(
    column: $table.dueDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sort => $composableBuilder(
    column: $table.sort,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get active => $composableBuilder(
    column: $table.active,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdOn => $composableBuilder(
    column: $table.createdOn,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get effectivePermission => $composableBuilder(
    column: $table.effectivePermission,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get seq => $composableBuilder(
    column: $table.seq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get dirty => $composableBuilder(
    column: $table.dirty,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ItemsTableOrderingComposer extends Composer<_$AppDb, $ItemsTable> {
  $$ItemsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get weekdays => $composableBuilder(
    column: $table.weekdays,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get remindTime => $composableBuilder(
    column: $table.remindTime,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get points => $composableBuilder(
    column: $table.points,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dueDate => $composableBuilder(
    column: $table.dueDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sort => $composableBuilder(
    column: $table.sort,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get active => $composableBuilder(
    column: $table.active,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdOn => $composableBuilder(
    column: $table.createdOn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get effectivePermission => $composableBuilder(
    column: $table.effectivePermission,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get seq => $composableBuilder(
    column: $table.seq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get dirty => $composableBuilder(
    column: $table.dirty,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ItemsTableAnnotationComposer extends Composer<_$AppDb, $ItemsTable> {
  $$ItemsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<int> get weekdays =>
      $composableBuilder(column: $table.weekdays, builder: (column) => column);

  GeneratedColumn<String> get remindTime => $composableBuilder(
    column: $table.remindTime,
    builder: (column) => column,
  );

  GeneratedColumn<int> get points =>
      $composableBuilder(column: $table.points, builder: (column) => column);

  GeneratedColumn<String> get dueDate =>
      $composableBuilder(column: $table.dueDate, builder: (column) => column);

  GeneratedColumn<int> get sort =>
      $composableBuilder(column: $table.sort, builder: (column) => column);

  GeneratedColumn<bool> get active =>
      $composableBuilder(column: $table.active, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get createdOn =>
      $composableBuilder(column: $table.createdOn, builder: (column) => column);

  GeneratedColumn<int> get createdBy =>
      $composableBuilder(column: $table.createdBy, builder: (column) => column);

  GeneratedColumn<String> get effectivePermission => $composableBuilder(
    column: $table.effectivePermission,
    builder: (column) => column,
  );

  GeneratedColumn<int> get seq =>
      $composableBuilder(column: $table.seq, builder: (column) => column);

  GeneratedColumn<bool> get dirty =>
      $composableBuilder(column: $table.dirty, builder: (column) => column);
}

class $$ItemsTableTableManager
    extends
        RootTableManager<
          _$AppDb,
          $ItemsTable,
          ItemRow,
          $$ItemsTableFilterComposer,
          $$ItemsTableOrderingComposer,
          $$ItemsTableAnnotationComposer,
          $$ItemsTableCreateCompanionBuilder,
          $$ItemsTableUpdateCompanionBuilder,
          (ItemRow, BaseReferences<_$AppDb, $ItemsTable, ItemRow>),
          ItemRow,
          PrefetchHooks Function()
        > {
  $$ItemsTableTableManager(_$AppDb db, $ItemsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ItemsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ItemsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ItemsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<int> weekdays = const Value.absent(),
                Value<String?> remindTime = const Value.absent(),
                Value<int> points = const Value.absent(),
                Value<String?> dueDate = const Value.absent(),
                Value<int> sort = const Value.absent(),
                Value<bool> active = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<String?> createdOn = const Value.absent(),
                Value<int?> createdBy = const Value.absent(),
                Value<String?> effectivePermission = const Value.absent(),
                Value<int> seq = const Value.absent(),
                Value<bool> dirty = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ItemsCompanion(
                id: id,
                kind: kind,
                name: name,
                weekdays: weekdays,
                remindTime: remindTime,
                points: points,
                dueDate: dueDate,
                sort: sort,
                active: active,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                createdOn: createdOn,
                createdBy: createdBy,
                effectivePermission: effectivePermission,
                seq: seq,
                dirty: dirty,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String kind,
                required String name,
                Value<int> weekdays = const Value.absent(),
                Value<String?> remindTime = const Value.absent(),
                required int points,
                Value<String?> dueDate = const Value.absent(),
                Value<int> sort = const Value.absent(),
                Value<bool> active = const Value.absent(),
                required int updatedAt,
                Value<int?> deletedAt = const Value.absent(),
                Value<String?> createdOn = const Value.absent(),
                Value<int?> createdBy = const Value.absent(),
                Value<String?> effectivePermission = const Value.absent(),
                Value<int> seq = const Value.absent(),
                Value<bool> dirty = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ItemsCompanion.insert(
                id: id,
                kind: kind,
                name: name,
                weekdays: weekdays,
                remindTime: remindTime,
                points: points,
                dueDate: dueDate,
                sort: sort,
                active: active,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                createdOn: createdOn,
                createdBy: createdBy,
                effectivePermission: effectivePermission,
                seq: seq,
                dirty: dirty,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ItemsTable, ItemRow>(table),
                  BaseReferences<_$AppDb, $ItemsTable, ItemRow>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ItemsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDb,
      $ItemsTable,
      ItemRow,
      $$ItemsTableFilterComposer,
      $$ItemsTableOrderingComposer,
      $$ItemsTableAnnotationComposer,
      $$ItemsTableCreateCompanionBuilder,
      $$ItemsTableUpdateCompanionBuilder,
      (ItemRow, BaseReferences<_$AppDb, $ItemsTable, ItemRow>),
      ItemRow,
      PrefetchHooks Function()
    >;
typedef $$CompletionsTableCreateCompanionBuilder =
    CompletionsCompanion Function({
      required String itemId,
      required String date,
      required int completedAt,
      required int updatedAt,
      Value<int?> deletedAt,
      Value<int> seq,
      Value<bool> dirty,
      Value<int> rowid,
    });
typedef $$CompletionsTableUpdateCompanionBuilder =
    CompletionsCompanion Function({
      Value<String> itemId,
      Value<String> date,
      Value<int> completedAt,
      Value<int> updatedAt,
      Value<int?> deletedAt,
      Value<int> seq,
      Value<bool> dirty,
      Value<int> rowid,
    });

class $$CompletionsTableFilterComposer
    extends Composer<_$AppDb, $CompletionsTable> {
  $$CompletionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get itemId => $composableBuilder(
    column: $table.itemId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get date => $composableBuilder(
    column: $table.date,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get seq => $composableBuilder(
    column: $table.seq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get dirty => $composableBuilder(
    column: $table.dirty,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CompletionsTableOrderingComposer
    extends Composer<_$AppDb, $CompletionsTable> {
  $$CompletionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get itemId => $composableBuilder(
    column: $table.itemId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get date => $composableBuilder(
    column: $table.date,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get seq => $composableBuilder(
    column: $table.seq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get dirty => $composableBuilder(
    column: $table.dirty,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CompletionsTableAnnotationComposer
    extends Composer<_$AppDb, $CompletionsTable> {
  $$CompletionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get itemId =>
      $composableBuilder(column: $table.itemId, builder: (column) => column);

  GeneratedColumn<String> get date =>
      $composableBuilder(column: $table.date, builder: (column) => column);

  GeneratedColumn<int> get completedAt => $composableBuilder(
    column: $table.completedAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<int> get seq =>
      $composableBuilder(column: $table.seq, builder: (column) => column);

  GeneratedColumn<bool> get dirty =>
      $composableBuilder(column: $table.dirty, builder: (column) => column);
}

class $$CompletionsTableTableManager
    extends
        RootTableManager<
          _$AppDb,
          $CompletionsTable,
          CompletionRow,
          $$CompletionsTableFilterComposer,
          $$CompletionsTableOrderingComposer,
          $$CompletionsTableAnnotationComposer,
          $$CompletionsTableCreateCompanionBuilder,
          $$CompletionsTableUpdateCompanionBuilder,
          (
            CompletionRow,
            BaseReferences<_$AppDb, $CompletionsTable, CompletionRow>,
          ),
          CompletionRow,
          PrefetchHooks Function()
        > {
  $$CompletionsTableTableManager(_$AppDb db, $CompletionsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CompletionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CompletionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CompletionsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> itemId = const Value.absent(),
                Value<String> date = const Value.absent(),
                Value<int> completedAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<int> seq = const Value.absent(),
                Value<bool> dirty = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CompletionsCompanion(
                itemId: itemId,
                date: date,
                completedAt: completedAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                seq: seq,
                dirty: dirty,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String itemId,
                required String date,
                required int completedAt,
                required int updatedAt,
                Value<int?> deletedAt = const Value.absent(),
                Value<int> seq = const Value.absent(),
                Value<bool> dirty = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CompletionsCompanion.insert(
                itemId: itemId,
                date: date,
                completedAt: completedAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                seq: seq,
                dirty: dirty,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CompletionsTable, CompletionRow>(table),
                  BaseReferences<_$AppDb, $CompletionsTable, CompletionRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CompletionsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDb,
      $CompletionsTable,
      CompletionRow,
      $$CompletionsTableFilterComposer,
      $$CompletionsTableOrderingComposer,
      $$CompletionsTableAnnotationComposer,
      $$CompletionsTableCreateCompanionBuilder,
      $$CompletionsTableUpdateCompanionBuilder,
      (
        CompletionRow,
        BaseReferences<_$AppDb, $CompletionsTable, CompletionRow>,
      ),
      CompletionRow,
      PrefetchHooks Function()
    >;
typedef $$AssignedItemsTableCreateCompanionBuilder =
    AssignedItemsCompanion Function({
      required String id,
      required int childId,
      required String kind,
      required String name,
      Value<int> weekdays,
      Value<String?> remindTime,
      required int points,
      Value<String?> dueDate,
      Value<int> sort,
      Value<bool> active,
      required int updatedAt,
      Value<int?> deletedAt,
      Value<String?> permissionOverride,
      Value<String?> effectivePermission,
      Value<int> seq,
      Value<String?> pendingOp,
      Value<bool> dirty,
      Value<int> rowid,
    });
typedef $$AssignedItemsTableUpdateCompanionBuilder =
    AssignedItemsCompanion Function({
      Value<String> id,
      Value<int> childId,
      Value<String> kind,
      Value<String> name,
      Value<int> weekdays,
      Value<String?> remindTime,
      Value<int> points,
      Value<String?> dueDate,
      Value<int> sort,
      Value<bool> active,
      Value<int> updatedAt,
      Value<int?> deletedAt,
      Value<String?> permissionOverride,
      Value<String?> effectivePermission,
      Value<int> seq,
      Value<String?> pendingOp,
      Value<bool> dirty,
      Value<int> rowid,
    });

class $$AssignedItemsTableFilterComposer
    extends Composer<_$AppDb, $AssignedItemsTable> {
  $$AssignedItemsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get childId => $composableBuilder(
    column: $table.childId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get weekdays => $composableBuilder(
    column: $table.weekdays,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get remindTime => $composableBuilder(
    column: $table.remindTime,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get points => $composableBuilder(
    column: $table.points,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dueDate => $composableBuilder(
    column: $table.dueDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sort => $composableBuilder(
    column: $table.sort,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get active => $composableBuilder(
    column: $table.active,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get permissionOverride => $composableBuilder(
    column: $table.permissionOverride,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get effectivePermission => $composableBuilder(
    column: $table.effectivePermission,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get seq => $composableBuilder(
    column: $table.seq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pendingOp => $composableBuilder(
    column: $table.pendingOp,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get dirty => $composableBuilder(
    column: $table.dirty,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AssignedItemsTableOrderingComposer
    extends Composer<_$AppDb, $AssignedItemsTable> {
  $$AssignedItemsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get childId => $composableBuilder(
    column: $table.childId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get weekdays => $composableBuilder(
    column: $table.weekdays,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get remindTime => $composableBuilder(
    column: $table.remindTime,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get points => $composableBuilder(
    column: $table.points,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dueDate => $composableBuilder(
    column: $table.dueDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sort => $composableBuilder(
    column: $table.sort,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get active => $composableBuilder(
    column: $table.active,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get permissionOverride => $composableBuilder(
    column: $table.permissionOverride,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get effectivePermission => $composableBuilder(
    column: $table.effectivePermission,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get seq => $composableBuilder(
    column: $table.seq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pendingOp => $composableBuilder(
    column: $table.pendingOp,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get dirty => $composableBuilder(
    column: $table.dirty,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AssignedItemsTableAnnotationComposer
    extends Composer<_$AppDb, $AssignedItemsTable> {
  $$AssignedItemsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get childId =>
      $composableBuilder(column: $table.childId, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<int> get weekdays =>
      $composableBuilder(column: $table.weekdays, builder: (column) => column);

  GeneratedColumn<String> get remindTime => $composableBuilder(
    column: $table.remindTime,
    builder: (column) => column,
  );

  GeneratedColumn<int> get points =>
      $composableBuilder(column: $table.points, builder: (column) => column);

  GeneratedColumn<String> get dueDate =>
      $composableBuilder(column: $table.dueDate, builder: (column) => column);

  GeneratedColumn<int> get sort =>
      $composableBuilder(column: $table.sort, builder: (column) => column);

  GeneratedColumn<bool> get active =>
      $composableBuilder(column: $table.active, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get permissionOverride => $composableBuilder(
    column: $table.permissionOverride,
    builder: (column) => column,
  );

  GeneratedColumn<String> get effectivePermission => $composableBuilder(
    column: $table.effectivePermission,
    builder: (column) => column,
  );

  GeneratedColumn<int> get seq =>
      $composableBuilder(column: $table.seq, builder: (column) => column);

  GeneratedColumn<String> get pendingOp =>
      $composableBuilder(column: $table.pendingOp, builder: (column) => column);

  GeneratedColumn<bool> get dirty =>
      $composableBuilder(column: $table.dirty, builder: (column) => column);
}

class $$AssignedItemsTableTableManager
    extends
        RootTableManager<
          _$AppDb,
          $AssignedItemsTable,
          AssignedItemRow,
          $$AssignedItemsTableFilterComposer,
          $$AssignedItemsTableOrderingComposer,
          $$AssignedItemsTableAnnotationComposer,
          $$AssignedItemsTableCreateCompanionBuilder,
          $$AssignedItemsTableUpdateCompanionBuilder,
          (
            AssignedItemRow,
            BaseReferences<_$AppDb, $AssignedItemsTable, AssignedItemRow>,
          ),
          AssignedItemRow,
          PrefetchHooks Function()
        > {
  $$AssignedItemsTableTableManager(_$AppDb db, $AssignedItemsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AssignedItemsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AssignedItemsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AssignedItemsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<int> childId = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<int> weekdays = const Value.absent(),
                Value<String?> remindTime = const Value.absent(),
                Value<int> points = const Value.absent(),
                Value<String?> dueDate = const Value.absent(),
                Value<int> sort = const Value.absent(),
                Value<bool> active = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<String?> permissionOverride = const Value.absent(),
                Value<String?> effectivePermission = const Value.absent(),
                Value<int> seq = const Value.absent(),
                Value<String?> pendingOp = const Value.absent(),
                Value<bool> dirty = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AssignedItemsCompanion(
                id: id,
                childId: childId,
                kind: kind,
                name: name,
                weekdays: weekdays,
                remindTime: remindTime,
                points: points,
                dueDate: dueDate,
                sort: sort,
                active: active,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                permissionOverride: permissionOverride,
                effectivePermission: effectivePermission,
                seq: seq,
                pendingOp: pendingOp,
                dirty: dirty,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required int childId,
                required String kind,
                required String name,
                Value<int> weekdays = const Value.absent(),
                Value<String?> remindTime = const Value.absent(),
                required int points,
                Value<String?> dueDate = const Value.absent(),
                Value<int> sort = const Value.absent(),
                Value<bool> active = const Value.absent(),
                required int updatedAt,
                Value<int?> deletedAt = const Value.absent(),
                Value<String?> permissionOverride = const Value.absent(),
                Value<String?> effectivePermission = const Value.absent(),
                Value<int> seq = const Value.absent(),
                Value<String?> pendingOp = const Value.absent(),
                Value<bool> dirty = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AssignedItemsCompanion.insert(
                id: id,
                childId: childId,
                kind: kind,
                name: name,
                weekdays: weekdays,
                remindTime: remindTime,
                points: points,
                dueDate: dueDate,
                sort: sort,
                active: active,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                permissionOverride: permissionOverride,
                effectivePermission: effectivePermission,
                seq: seq,
                pendingOp: pendingOp,
                dirty: dirty,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AssignedItemsTable, AssignedItemRow>(table),
                  BaseReferences<_$AppDb, $AssignedItemsTable, AssignedItemRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AssignedItemsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDb,
      $AssignedItemsTable,
      AssignedItemRow,
      $$AssignedItemsTableFilterComposer,
      $$AssignedItemsTableOrderingComposer,
      $$AssignedItemsTableAnnotationComposer,
      $$AssignedItemsTableCreateCompanionBuilder,
      $$AssignedItemsTableUpdateCompanionBuilder,
      (
        AssignedItemRow,
        BaseReferences<_$AppDb, $AssignedItemsTable, AssignedItemRow>,
      ),
      AssignedItemRow,
      PrefetchHooks Function()
    >;
typedef $$AssignedCompletionsTableCreateCompanionBuilder =
    AssignedCompletionsCompanion Function({
      required int childId,
      required String itemId,
      required String date,
      Value<int> rowid,
    });
typedef $$AssignedCompletionsTableUpdateCompanionBuilder =
    AssignedCompletionsCompanion Function({
      Value<int> childId,
      Value<String> itemId,
      Value<String> date,
      Value<int> rowid,
    });

class $$AssignedCompletionsTableFilterComposer
    extends Composer<_$AppDb, $AssignedCompletionsTable> {
  $$AssignedCompletionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get childId => $composableBuilder(
    column: $table.childId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get itemId => $composableBuilder(
    column: $table.itemId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get date => $composableBuilder(
    column: $table.date,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AssignedCompletionsTableOrderingComposer
    extends Composer<_$AppDb, $AssignedCompletionsTable> {
  $$AssignedCompletionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get childId => $composableBuilder(
    column: $table.childId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get itemId => $composableBuilder(
    column: $table.itemId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get date => $composableBuilder(
    column: $table.date,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AssignedCompletionsTableAnnotationComposer
    extends Composer<_$AppDb, $AssignedCompletionsTable> {
  $$AssignedCompletionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get childId =>
      $composableBuilder(column: $table.childId, builder: (column) => column);

  GeneratedColumn<String> get itemId =>
      $composableBuilder(column: $table.itemId, builder: (column) => column);

  GeneratedColumn<String> get date =>
      $composableBuilder(column: $table.date, builder: (column) => column);
}

class $$AssignedCompletionsTableTableManager
    extends
        RootTableManager<
          _$AppDb,
          $AssignedCompletionsTable,
          AssignedCompletionRow,
          $$AssignedCompletionsTableFilterComposer,
          $$AssignedCompletionsTableOrderingComposer,
          $$AssignedCompletionsTableAnnotationComposer,
          $$AssignedCompletionsTableCreateCompanionBuilder,
          $$AssignedCompletionsTableUpdateCompanionBuilder,
          (
            AssignedCompletionRow,
            BaseReferences<
              _$AppDb,
              $AssignedCompletionsTable,
              AssignedCompletionRow
            >,
          ),
          AssignedCompletionRow,
          PrefetchHooks Function()
        > {
  $$AssignedCompletionsTableTableManager(
    _$AppDb db,
    $AssignedCompletionsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AssignedCompletionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AssignedCompletionsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$AssignedCompletionsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> childId = const Value.absent(),
                Value<String> itemId = const Value.absent(),
                Value<String> date = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AssignedCompletionsCompanion(
                childId: childId,
                itemId: itemId,
                date: date,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required int childId,
                required String itemId,
                required String date,
                Value<int> rowid = const Value.absent(),
              }) => AssignedCompletionsCompanion.insert(
                childId: childId,
                itemId: itemId,
                date: date,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AssignedCompletionsTable, AssignedCompletionRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDb,
                    $AssignedCompletionsTable,
                    AssignedCompletionRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AssignedCompletionsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDb,
      $AssignedCompletionsTable,
      AssignedCompletionRow,
      $$AssignedCompletionsTableFilterComposer,
      $$AssignedCompletionsTableOrderingComposer,
      $$AssignedCompletionsTableAnnotationComposer,
      $$AssignedCompletionsTableCreateCompanionBuilder,
      $$AssignedCompletionsTableUpdateCompanionBuilder,
      (
        AssignedCompletionRow,
        BaseReferences<
          _$AppDb,
          $AssignedCompletionsTable,
          AssignedCompletionRow
        >,
      ),
      AssignedCompletionRow,
      PrefetchHooks Function()
    >;
typedef $$FamilyLinksTableCreateCompanionBuilder =
    FamilyLinksCompanion Function({
      Value<int> id,
      required String direction,
      required String status,
      required String permission,
      Value<bool> notifyOnComplete,
      required int otherId,
      required String otherName,
      Value<int?> pendingExpiresAt,
      Value<bool> pendingExpired,
    });
typedef $$FamilyLinksTableUpdateCompanionBuilder =
    FamilyLinksCompanion Function({
      Value<int> id,
      Value<String> direction,
      Value<String> status,
      Value<String> permission,
      Value<bool> notifyOnComplete,
      Value<int> otherId,
      Value<String> otherName,
      Value<int?> pendingExpiresAt,
      Value<bool> pendingExpired,
    });

class $$FamilyLinksTableFilterComposer
    extends Composer<_$AppDb, $FamilyLinksTable> {
  $$FamilyLinksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get permission => $composableBuilder(
    column: $table.permission,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get notifyOnComplete => $composableBuilder(
    column: $table.notifyOnComplete,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get otherId => $composableBuilder(
    column: $table.otherId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get otherName => $composableBuilder(
    column: $table.otherName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get pendingExpiresAt => $composableBuilder(
    column: $table.pendingExpiresAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get pendingExpired => $composableBuilder(
    column: $table.pendingExpired,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FamilyLinksTableOrderingComposer
    extends Composer<_$AppDb, $FamilyLinksTable> {
  $$FamilyLinksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get permission => $composableBuilder(
    column: $table.permission,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get notifyOnComplete => $composableBuilder(
    column: $table.notifyOnComplete,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get otherId => $composableBuilder(
    column: $table.otherId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get otherName => $composableBuilder(
    column: $table.otherName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get pendingExpiresAt => $composableBuilder(
    column: $table.pendingExpiresAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get pendingExpired => $composableBuilder(
    column: $table.pendingExpired,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FamilyLinksTableAnnotationComposer
    extends Composer<_$AppDb, $FamilyLinksTable> {
  $$FamilyLinksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get direction =>
      $composableBuilder(column: $table.direction, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<String> get permission => $composableBuilder(
    column: $table.permission,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get notifyOnComplete => $composableBuilder(
    column: $table.notifyOnComplete,
    builder: (column) => column,
  );

  GeneratedColumn<int> get otherId =>
      $composableBuilder(column: $table.otherId, builder: (column) => column);

  GeneratedColumn<String> get otherName =>
      $composableBuilder(column: $table.otherName, builder: (column) => column);

  GeneratedColumn<int> get pendingExpiresAt => $composableBuilder(
    column: $table.pendingExpiresAt,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get pendingExpired => $composableBuilder(
    column: $table.pendingExpired,
    builder: (column) => column,
  );
}

class $$FamilyLinksTableTableManager
    extends
        RootTableManager<
          _$AppDb,
          $FamilyLinksTable,
          FamilyLinkRow,
          $$FamilyLinksTableFilterComposer,
          $$FamilyLinksTableOrderingComposer,
          $$FamilyLinksTableAnnotationComposer,
          $$FamilyLinksTableCreateCompanionBuilder,
          $$FamilyLinksTableUpdateCompanionBuilder,
          (
            FamilyLinkRow,
            BaseReferences<_$AppDb, $FamilyLinksTable, FamilyLinkRow>,
          ),
          FamilyLinkRow,
          PrefetchHooks Function()
        > {
  $$FamilyLinksTableTableManager(_$AppDb db, $FamilyLinksTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FamilyLinksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FamilyLinksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FamilyLinksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> direction = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<String> permission = const Value.absent(),
                Value<bool> notifyOnComplete = const Value.absent(),
                Value<int> otherId = const Value.absent(),
                Value<String> otherName = const Value.absent(),
                Value<int?> pendingExpiresAt = const Value.absent(),
                Value<bool> pendingExpired = const Value.absent(),
              }) => FamilyLinksCompanion(
                id: id,
                direction: direction,
                status: status,
                permission: permission,
                notifyOnComplete: notifyOnComplete,
                otherId: otherId,
                otherName: otherName,
                pendingExpiresAt: pendingExpiresAt,
                pendingExpired: pendingExpired,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String direction,
                required String status,
                required String permission,
                Value<bool> notifyOnComplete = const Value.absent(),
                required int otherId,
                required String otherName,
                Value<int?> pendingExpiresAt = const Value.absent(),
                Value<bool> pendingExpired = const Value.absent(),
              }) => FamilyLinksCompanion.insert(
                id: id,
                direction: direction,
                status: status,
                permission: permission,
                notifyOnComplete: notifyOnComplete,
                otherId: otherId,
                otherName: otherName,
                pendingExpiresAt: pendingExpiresAt,
                pendingExpired: pendingExpired,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$FamilyLinksTable, FamilyLinkRow>(table),
                  BaseReferences<_$AppDb, $FamilyLinksTable, FamilyLinkRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FamilyLinksTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDb,
      $FamilyLinksTable,
      FamilyLinkRow,
      $$FamilyLinksTableFilterComposer,
      $$FamilyLinksTableOrderingComposer,
      $$FamilyLinksTableAnnotationComposer,
      $$FamilyLinksTableCreateCompanionBuilder,
      $$FamilyLinksTableUpdateCompanionBuilder,
      (
        FamilyLinkRow,
        BaseReferences<_$AppDb, $FamilyLinksTable, FamilyLinkRow>,
      ),
      FamilyLinkRow,
      PrefetchHooks Function()
    >;
typedef $$ScoredPerfectDaysTableCreateCompanionBuilder =
    ScoredPerfectDaysCompanion Function({
      required String date,
      Value<int> rowid,
    });
typedef $$ScoredPerfectDaysTableUpdateCompanionBuilder =
    ScoredPerfectDaysCompanion Function({Value<String> date, Value<int> rowid});

class $$ScoredPerfectDaysTableFilterComposer
    extends Composer<_$AppDb, $ScoredPerfectDaysTable> {
  $$ScoredPerfectDaysTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get date => $composableBuilder(
    column: $table.date,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ScoredPerfectDaysTableOrderingComposer
    extends Composer<_$AppDb, $ScoredPerfectDaysTable> {
  $$ScoredPerfectDaysTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get date => $composableBuilder(
    column: $table.date,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ScoredPerfectDaysTableAnnotationComposer
    extends Composer<_$AppDb, $ScoredPerfectDaysTable> {
  $$ScoredPerfectDaysTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get date =>
      $composableBuilder(column: $table.date, builder: (column) => column);
}

class $$ScoredPerfectDaysTableTableManager
    extends
        RootTableManager<
          _$AppDb,
          $ScoredPerfectDaysTable,
          ScoredPerfectDayRow,
          $$ScoredPerfectDaysTableFilterComposer,
          $$ScoredPerfectDaysTableOrderingComposer,
          $$ScoredPerfectDaysTableAnnotationComposer,
          $$ScoredPerfectDaysTableCreateCompanionBuilder,
          $$ScoredPerfectDaysTableUpdateCompanionBuilder,
          (
            ScoredPerfectDayRow,
            BaseReferences<
              _$AppDb,
              $ScoredPerfectDaysTable,
              ScoredPerfectDayRow
            >,
          ),
          ScoredPerfectDayRow,
          PrefetchHooks Function()
        > {
  $$ScoredPerfectDaysTableTableManager(
    _$AppDb db,
    $ScoredPerfectDaysTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ScoredPerfectDaysTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ScoredPerfectDaysTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ScoredPerfectDaysTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback: ({
            Value<String> date = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => ScoredPerfectDaysCompanion(date: date, rowid: rowid),
          createCompanionCallback: ({
            required String date,
            Value<int> rowid = const Value.absent(),
          }) => ScoredPerfectDaysCompanion.insert(date: date, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ScoredPerfectDaysTable, ScoredPerfectDayRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDb,
                    $ScoredPerfectDaysTable,
                    ScoredPerfectDayRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ScoredPerfectDaysTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDb,
      $ScoredPerfectDaysTable,
      ScoredPerfectDayRow,
      $$ScoredPerfectDaysTableFilterComposer,
      $$ScoredPerfectDaysTableOrderingComposer,
      $$ScoredPerfectDaysTableAnnotationComposer,
      $$ScoredPerfectDaysTableCreateCompanionBuilder,
      $$ScoredPerfectDaysTableUpdateCompanionBuilder,
      (
        ScoredPerfectDayRow,
        BaseReferences<_$AppDb, $ScoredPerfectDaysTable, ScoredPerfectDayRow>,
      ),
      ScoredPerfectDayRow,
      PrefetchHooks Function()
    >;
typedef $$ScoredStateTableCreateCompanionBuilder =
    ScoredStateCompanion Function({
      Value<int> id,
      Value<String?> scoredThrough,
    });
typedef $$ScoredStateTableUpdateCompanionBuilder =
    ScoredStateCompanion Function({
      Value<int> id,
      Value<String?> scoredThrough,
    });

class $$ScoredStateTableFilterComposer
    extends Composer<_$AppDb, $ScoredStateTable> {
  $$ScoredStateTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get scoredThrough => $composableBuilder(
    column: $table.scoredThrough,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ScoredStateTableOrderingComposer
    extends Composer<_$AppDb, $ScoredStateTable> {
  $$ScoredStateTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get scoredThrough => $composableBuilder(
    column: $table.scoredThrough,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ScoredStateTableAnnotationComposer
    extends Composer<_$AppDb, $ScoredStateTable> {
  $$ScoredStateTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get scoredThrough => $composableBuilder(
    column: $table.scoredThrough,
    builder: (column) => column,
  );
}

class $$ScoredStateTableTableManager
    extends
        RootTableManager<
          _$AppDb,
          $ScoredStateTable,
          ScoredStateRow,
          $$ScoredStateTableFilterComposer,
          $$ScoredStateTableOrderingComposer,
          $$ScoredStateTableAnnotationComposer,
          $$ScoredStateTableCreateCompanionBuilder,
          $$ScoredStateTableUpdateCompanionBuilder,
          (
            ScoredStateRow,
            BaseReferences<_$AppDb, $ScoredStateTable, ScoredStateRow>,
          ),
          ScoredStateRow,
          PrefetchHooks Function()
        > {
  $$ScoredStateTableTableManager(_$AppDb db, $ScoredStateTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ScoredStateTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ScoredStateTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ScoredStateTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<int> id = const Value.absent(),
            Value<String?> scoredThrough = const Value.absent(),
          }) => ScoredStateCompanion(id: id, scoredThrough: scoredThrough),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String?> scoredThrough = const Value.absent(),
              }) => ScoredStateCompanion.insert(
                id: id,
                scoredThrough: scoredThrough,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ScoredStateTable, ScoredStateRow>(table),
                  BaseReferences<_$AppDb, $ScoredStateTable, ScoredStateRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ScoredStateTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDb,
      $ScoredStateTable,
      ScoredStateRow,
      $$ScoredStateTableFilterComposer,
      $$ScoredStateTableOrderingComposer,
      $$ScoredStateTableAnnotationComposer,
      $$ScoredStateTableCreateCompanionBuilder,
      $$ScoredStateTableUpdateCompanionBuilder,
      (
        ScoredStateRow,
        BaseReferences<_$AppDb, $ScoredStateTable, ScoredStateRow>,
      ),
      ScoredStateRow,
      PrefetchHooks Function()
    >;

class $AppDbManager {
  final _$AppDb _db;
  $AppDbManager(this._db);
  $$ItemsTableTableManager get items =>
      $$ItemsTableTableManager(_db, _db.items);
  $$CompletionsTableTableManager get completions =>
      $$CompletionsTableTableManager(_db, _db.completions);
  $$AssignedItemsTableTableManager get assignedItems =>
      $$AssignedItemsTableTableManager(_db, _db.assignedItems);
  $$AssignedCompletionsTableTableManager get assignedCompletions =>
      $$AssignedCompletionsTableTableManager(_db, _db.assignedCompletions);
  $$FamilyLinksTableTableManager get familyLinks =>
      $$FamilyLinksTableTableManager(_db, _db.familyLinks);
  $$ScoredPerfectDaysTableTableManager get scoredPerfectDays =>
      $$ScoredPerfectDaysTableTableManager(_db, _db.scoredPerfectDays);
  $$ScoredStateTableTableManager get scoredState =>
      $$ScoredStateTableTableManager(_db, _db.scoredState);
}
