import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'wire.dart';

final _hash = RegExp(r'^[a-f0-9]{64}$');
final _id = RegExp(r'^[a-f0-9]{32}$');
String safeName(String input) {
  final name = input
      .replaceAll(
        RegExp(r'[\x00-\x1f\x7f<>:"/\\|?*\u202a-\u202e\u2066-\u2069]'),
        '_',
      )
      .trim()
      .replaceAll(RegExp(r'^\.+|[. ]+$'), '');
  if (name.isEmpty) return 'file';
  final prefix =
      RegExp(
        r'^(con|prn|aux|nul|com\d|lpt\d)(\.|$)',
        caseSensitive: false,
      ).hasMatch(name)
      ? '_'
      : '';
  return prefix + String.fromCharCodes(name.runes.take(160));
}

Future<String> digest(File f) async =>
    (await sha256.bind(f.openRead()).first).toString();

class Source {
  final String name;
  final Stream<List<int>> Function() open;
  final DateTime? modified;
  final Future<void> Function()? cleanup;
  Source(this.name, this.open, {this.modified, this.cleanup});
  factory Source.file(File f) =>
      Source(p.basename(f.path), f.openRead, modified: f.lastModifiedSync());
}

class Store {
  final Directory dir;
  final String self;
  late final Json data;
  late final File index = File(p.join(dir.path, 'index.json'));
  final peers = <String, Peer>{};
  List get messages => data['messages'];
  Json get progress => data['progress'];
  Json get cursors => data['cursors'];
  Json get receipts => data['receipts'];
  String get name => data['name'];

  Store(this.dir, this.self, String alias) {
    dir.createSync(recursive: true);
    data = index.existsSync()
        ? jsonDecode(index.readAsStringSync())
        : {
            'name': alias,
            'self': self,
            'peers': <String, dynamic>{},
            'messages': [],
            'progress': <String, dynamic>{},
            'cursors': <String, dynamic>{},
            'receipts': <String, dynamic>{},
            'sequence': 0,
          };
    if (data['self'] != self) throw StateError('identity');
    for (final value in data['peers'].values) {
      final peer = Peer.from(value);
      peers[peer.id] = peer;
    }
  }
  void save() {
    data['peers'] = peers.map((k, v) => MapEntry(k, v.json));
    final tmp = File('${index.path}.new');
    tmp.writeAsStringSync(jsonEncode(data), flush: true);
    tmp.renameSync(index.path);
  }

  File blob(String hash) {
    if (!_hash.hasMatch(hash)) throw const FormatException();
    return File(p.join(dir.path, hash));
  }

  File partial(Json m, Json file) =>
      File(p.join(dir.path, '${m['from']}-${m['id']}-${file['id']}.part'));
  String key(Json m) => "${m['from']}:${m['id']}";
  int total(Json m) =>
      (m['files'] as List).fold<int>(0, (s, f) => s + (f['size'] as int));
  bool mine(Json m) => m['from'] == self;
  bool target(Json m) => m['to'].contains(self);
  String status(Json m) => progress[key(m)] ?? 'offer';

  Future<Json> publish(
    String text,
    List<Source> sources,
    Set<String> recipients, {
    bool shared = false,
    bool dates = false,
    bool Function()? cancelled,
  }) async {
    if (recipients.isEmpty ||
        recipients.length > 32 ||
        sources.length > 40 ||
        text.length > 4000 ||
        (text.trim().isEmpty && sources.isEmpty)) {
      throw const FormatException();
    }
    final to = recipients.toList();
    final files = <Json>[];
    final staged = <String, File>{};
    final temp = <File>[];
    try {
      for (final src in sources) {
        final f = File(p.join(dir.path, '${randomId()}.import'));
        temp.add(f);
        final out = f.openWrite();
        try {
          await out.addStream(
            src.open().map((bytes) {
              if (cancelled?.call() == true) throw StateError('cancel');
              return bytes;
            }),
          );
        } finally {
          await out.close();
        }
        final hash = await digest(f);
        staged[hash] = f;
        files.add({
          'name': safeName(src.name),
          'size': await f.length(),
          'id': randomId(),
          'hash': hash,
          if (dates && src.modified != null)
            'date': src.modified!.millisecondsSinceEpoch,
        });
      }
      if (cancelled?.call() == true || !to.every(peers.containsKey)) {
        throw StateError('cancel');
      }
      for (final entry in staged.entries) {
        final dest = blob(entry.key);
        if (!dest.existsSync()) entry.value.renameSync(dest.path);
      }
      final m = <String, dynamic>{
        'from': self,
        'name': name,
        'id': randomId(),
        'time': DateTime.now().millisecondsSinceEpoch,
        'body': text,
        'to': to,
        'labels': to.map((i) => peers[i]!.name).toList(),
        'shared': shared,
        'files': files,
        'seq': ++data['sequence'],
      };
      messages.add(m);
      save();
      return m;
    } finally {
      for (final f in temp) {
        if (f.existsSync()) f.deleteSync();
      }
    }
  }

  // A peer only receives original entries. No relaying of someone else's history.
  Json page(String who, int cursor) {
    final visible = messages
        .cast<Json>()
        .where(
          (m) =>
              mine(m) &&
              m['seq'] > cursor &&
              (m['shared'] || m['to'].contains(who)),
        )
        .take(8)
        .toList();
    return {
      'items': visible,
      'next': visible.length == 8 ? visible.last['seq'] : data['sequence'],
    };
  }

  void merge(Peer origin, Json page) {
    final List entries = page['items'];
    final int next = page['next'];
    if (entries.length > 8 || next < 0) throw const FormatException();
    for (final Json m in entries) {
      if (m['from'] != origin.id ||
          !_id.hasMatch(m['id']) ||
          (m['name'] as String).length > 42 ||
          (m['body'] as String).length > 4000 ||
          (m['files'] as List).length > 40 ||
          (m['to'] as List).length > 32 ||
          (m['labels'] as List).length > 32 ||
          !(m['labels'] as List).every((s) => s is String && s.length <= 42) ||
          !(m['to'] as List).every((s) => s is String && _hash.hasMatch(s)) ||
          (m['shared'] != true && !target(m)) ||
          (m['time'] as int).abs() > 8640000000000000) {
        throw const FormatException();
      }
      final ids = <String>{};
      for (final Json f in m['files']) {
        if (!_id.hasMatch(f['id']) ||
            !ids.add(f['id']) ||
            !_hash.hasMatch(f['hash']) ||
            (f['size'] as int) < 0 ||
            f['size'] > 1 << 48 ||
            (f['name'] as String).length > 400 ||
            (f['date'] != null &&
                (f['date'] as int).abs() > 8640000000000000)) {
          throw const FormatException();
        }
        f['name'] = safeName(f['name']);
      }
    }
    for (final Json m in entries) {
      if (!messages.any((x) => key(x) == key(m))) messages.add(m);
    }
    if (cursors[origin.id] != next || entries.isNotEmpty) {
      cursors[origin.id] = next;
      save();
    }
  }

  Json authorized(String peer, String id) => messages.cast<Json>().firstWhere(
    (m) => mine(m) && m['id'] == id && m['to'].contains(peer),
  );

  Future<File> export(Json f, Directory folder) async {
    final name = safeName(f['name']);
    final src = blob(f['hash']);
    if (await digest(src) != f['hash']) throw StateError('integrity');
    for (int i = 0; i < 10000; i++) {
      final path = p.join(
        folder.path,
        i == 0
            ? name
            : '${p.basenameWithoutExtension(name)} ($i)${p.extension(name)}',
      );
      final dest = File(path);
      if (await FileSystemEntity.type(path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        continue;
      }
      await dest.create(exclusive: true);
      try {
        await src.openRead().pipe(dest.openWrite());
        if (f['date'] != null) {
          try {
            await dest.setLastModified(
              DateTime.fromMillisecondsSinceEpoch(f['date']),
            );
          } on FileSystemException {
            /* best effort */
          }
        }
        return dest;
      } catch (_) {
        await dest.delete();
        rethrow;
      }
    }
    throw FileSystemException();
  }

  void clear() {
    for (final file in dir.listSync().whereType<File>()) {
      final n = p.basename(file.path);
      if (_hash.hasMatch(n) || n.endsWith('.part') || n.endsWith('.import')) {
        file.deleteSync();
      }
    }
    messages.clear();
    receipts.clear();
    progress.clear();
    save();
  }
}
