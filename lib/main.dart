import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import 'wire.dart';
import 'store.dart';
import 'node.dart';

const ink = Color(0xff122f35),
    sea = Color(0xff006c61),
    mint = Color(0xffdef5ea),
    mist = Color(0xfff4f7f6);
const small = TextStyle(fontSize: 12, color: Color(0xff4a6867));
const heading = TextStyle(
  fontSize: 20,
  fontWeight: FontWeight.w700,
  letterSpacing: -.6,
  color: ink,
);
const bridge = MethodChannel('casa.trama/files');

Future<Node> boot() async {
  const keys = FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );
  String? secret = await keys.read(key: 'identity-v1');
  if (secret == null) {
    secret = await Identity.create();
    await keys.write(key: 'identity-v1', value: secret);
    if (await keys.read(key: 'identity-v1') != secret) {
      throw StateError('storage');
    }
  }
  final id = await Identity.load(secret);
  final root = Directory(
    path.join((await getApplicationSupportDirectory()).path, 'trama-v1'),
  );
  final store = Store(
    root,
    id.id,
    '${Platform.operatingSystem} · ${id.id.substring(0, 4)}',
  );
  if (Platform.isIOS) await bridge.invokeMethod('excludeBackup', root.path);
  final node = Node(id, store);
  await node.start();
  return node;
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(Trama(boot()));
}

class Trama extends StatefulWidget {
  final Future<Node> start;
  const Trama(this.start, {super.key});
  @override
  State<Trama> createState() => _TramaState();
}

class _TramaState extends State<Trama> {
  bool es = true;
  Node? node;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    widget.start
        .then((n) {
          if (mounted) {
            setState(() {
              node = n;
              es = n.store.data['es'] ?? true;
            });
          }
        })
        .catchError((_) {
          if (mounted) setState(() => failed = true);
        });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Trama',
      debugShowCheckedModeBanner: false,
      locale: Locale(es ? 'es' : 'en'),
      supportedLocales: const [Locale('es'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: sea,
          primary: sea,
          surface: Colors.white,
        ),
        scaffoldBackgroundColor: mist,
        dividerColor: const Color(0xffdbe6e3),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: ink,
          scrolledUnderElevation: 0,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(14)),
          ),
        ),
      ),
      home: node == null
          ? Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: failed
                      ? const Text(
                          'No se pudo abrir Trama. Revisa el llavero, el espacio y el puerto TCP 46281.\n\nCould not start. Check secure storage, disk space and TCP port 46281.',
                        )
                      : const CircularProgressIndicator(),
                ),
              ),
            )
          : Home(node!, es, () {
              setState(() => es = !es);
              node!.store.data['es'] = es;
              node!.store.save();
            }),
    );
  }
}

class Home extends StatefulWidget {
  final Node node;
  final bool es;
  final VoidCallback language;
  const Home(this.node, this.es, this.language, {super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  Node get n => widget.node;
  Store get s => n.store;
  String t(String es, String en) => widget.es ? es : en;
  final compose = TextEditingController(),
      search = TextEditingController(),
      address = TextEditingController();
  final selected = <String>{};
  final attachments = <Source>[];
  bool shared = false,
      dates = false,
      searching = false,
      devices = false,
      busy = false,
      cancelled = false;
  String? filter;
  Timer? redraw;
  @override
  void initState() {
    super.initState();
    shared = s.data['shared'] ?? false;
    dates = s.data['dates'] ?? false;
    WidgetsBinding.instance.addObserver(this);
    n.changed = () {
      if (!mounted || redraw != null) return;
      redraw = Timer(const Duration(milliseconds: 80), () {
        redraw = null;
        if (mounted) setState(() {});
      });
    };
    if (Platform.isAndroid) {
      bridge.setMethodCallHandler((call) async {
        if (call.method == 'incoming') await imports();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => imports());
    }
  }

  Future<void> imports() async {
    try {
      final count = await bridge.invokeMethod<int>('count') ?? 0;
      if (count == 0 || !mounted) return;
      if (count + attachments.length > 40 ||
          !await confirm(
            t('Importar adjuntos', 'Import attachments'),
            Text(
              t(
                'Se copiarán $count archivos a la caché. Revisa su origen antes de continuar.',
                'Copy $count files to cache. Check their source before continuing.',
              ),
            ),
            t('Importar', 'Import'),
          )) {
        await bridge.invokeMethod('discard');
        return;
      }
      final list = await bridge.invokeListMethod<String>('pending');
      if (!mounted || list == null || list.isEmpty) return;
      setState(() {
        attachments.addAll(
          list.map((a) {
            final f = File(a);
            return Source(
              path.basename(a),
              f.openRead,
              cleanup: () async {
                try {
                  await f.delete();
                  await f.parent.delete();
                } on FileSystemException {
                  /* cache evicted */
                }
              },
            );
          }),
        );
        devices = false;
      });
      notice(
        t(
          'Revisa los adjuntos y elige a quién enviarlos.',
          'Check the files and choose recipients.',
        ),
      );
    } catch (_) {
      notice(
        t(
          'No se pudo importar. Usa el selector.',
          'Import failed. Use the picker.',
        ),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(n.refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    n.changed = () {};
    redraw?.cancel();
    compose.dispose();
    address.dispose();
    search.dispose();
    if (Platform.isAndroid) bridge.setMethodCallHandler(null);
    super.dispose();
  }

  void notice(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<bool> confirm(String title, Widget body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t('Cancelar', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> rename() async {
    final c = TextEditingController(text: s.name);
    if (await confirm(
          t('Nombre de este equipo', 'Device name'),
          TextField(controller: c, maxLength: 36),
          t('Guardar', 'Save'),
        ) &&
        c.text.trim().isNotEmpty) {
      setState(() {
        s.data['name'] = c.text.trim();
        s.save();
      });
    }
  }

  Future<void> verify(Peer peer) async {
    if (await confirm(
      peer.name,
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t(
              'Abre Dispositivos en ambos equipos y toca el otro. Compara los cinco grupos.',
              'Open Devices on both and select the other device. Compare all five groups.',
            ),
          ),
          const SizedBox(height: 14),
          SelectableText(
            compareCode(s.self, peer.id),
            style: const TextStyle(
              fontFamily: 'monospace',
              fontWeight: FontWeight.bold,
              color: sea,
              fontSize: 19,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            t(
              'Confirma en ambos solo si coinciden. Este equipo podrá leer tus notas compartidas y los nombres de sus archivos, también los anteriores. Los adjuntos se aceptan aparte.',
              'Confirm on both only if they match. This device may read shared notes and filenames, including past ones. Attachments require separate acceptance.',
            ),
          ),
        ],
      ),
      t('Coinciden · vincular', 'Match · link'),
    )) {
      n.trust(peer);
      await n.sync(peer);
    }
  }

  Future<void> manual() async {
    try {
      final parts = address.text.trim().split(':');
      final p = await n.probe(
        parts.first,
        parts.length > 1 ? int.parse(parts.last) : portDefault,
      );
      if (!mounted) return;
      if (!s.peers.containsKey(p.id)) {
        await verify(p);
      } else {
        await n.sync(s.peers[p.id]!);
      }
    } catch (_) {
      notice(
        t(
          'No se pudo conectar. Comprueba la dirección, el wifi y el firewall.',
          'Could not connect. Check address, Wi-Fi and firewall.',
        ),
      );
    }
  }

  Future<void> pick(bool media) async {
    try {
      final files = await FilePicker.pickFiles(
        type: media ? FileType.media : FileType.any,
      );
      if (files.length + attachments.length > 40) throw const FormatException();
      if (mounted) {
        setState(() {
          for (final f in files) {
            final localPath = f.path;
            attachments.add(
              Source(
                f.name,
                f.readAsByteStream,
                modified: localPath == null
                    ? null
                    : File(localPath).statSync().modified,
              ),
            );
          }
        });
      }
    } catch (_) {
      notice(
        t(
          'Elige hasta 40 archivos disponibles en el dispositivo.',
          'Choose up to 40 files available on this device.',
        ),
      );
    }
  }

  Future<void> send() async {
    if (selected.isEmpty || busy) return;
    if (attachments.isEmpty && compose.text.trim().isEmpty) return;
    setState(() {
      busy = true;
      cancelled = false;
    });
    final batch = attachments.toList();
    try {
      await s.publish(
        compose.text,
        batch,
        selected,
        shared: shared,
        dates: dates,
        cancelled: () => cancelled,
      );
      compose.clear();
      attachments.removeWhere(batch.contains);
      search.clear();
      filter = null;
      searching = false;
      if (Platform.isAndroid) {
        for (final file in batch) {
          await file.cleanup?.call();
        }
      }
    } catch (_) {
      notice(
        cancelled
            ? t('Envío cancelado.', 'Cancelled.')
            : t(
                'No se pudo preparar. Comprueba espacio, acceso y destinatarios.',
                'Could not prepare. Check space, access and recipients.',
              ),
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> exportFiles(Json m) async {
    try {
      final files = (m['files'] as List).cast<Json>();
      if (Platform.isIOS) {
        final temp = await (await getTemporaryDirectory()).createTemp('trama-');
        try {
          final paths = <String>[];
          for (final f in files) {
            paths.add((await s.export(f, temp)).path);
          }
          if (await bridge.invokeMethod<bool>('save', paths) != true) return;
        } finally {
          await temp.delete(recursive: true);
        }
      } else if (FilePicker.supportsSaveFileFromStream) {
        for (final f in files) {
          final out = await FilePicker.saveFileFromStream(
            fileName: f['name'],
            data: s
                .blob(f['hash'])
                .openRead()
                .map((b) => Uint8List.fromList(b)),
          );
          if (out == null) return;
        }
      } else {
        final folder = await FilePicker.pickDirectory();
        if (folder == null) return;
        for (final f in files) {
          await s.export(f, Directory.fromUri(folder));
        }
      }
      notice(t('Exportación completada.', 'Export complete.'));
    } catch (_) {
      notice(
        t(
          'No se guardó todo. Revisa el espacio y la carpeta de destino.',
          'Some files were not saved. Check space and destination.',
        ),
      );
    }
  }

  Widget panel() {
    return Material(
      color: Colors.white,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  t('Mis dispositivos', 'My devices'),
                  style: heading,
                ),
              ),
              IconButton(
                onPressed: n.refresh,
                icon: const Icon(Icons.refresh),
                tooltip: t('Actualizar', 'Refresh'),
              ),
            ],
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const CircleAvatar(
              backgroundColor: mint,
              child: Icon(Icons.devices, color: sea),
            ),
            title: Text(s.name),
            subtitle: Text(t('Este dispositivo', 'This device')),
            trailing: const Icon(Icons.edit_outlined, size: 18),
            onTap: rename,
          ),
          SelectableText(
            n.addresses.map((ip) => '$ip:${n.port}').join('\n'),
            style: small,
          ),
          const Divider(height: 30),
          for (final p in s.peers.values)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.circle,
                size: 11,
                color: n.online.contains(p.id) ? sea : Colors.blueGrey.shade200,
              ),
              title: Text(p.name),
              subtitle: Text(
                n.online.contains(p.id)
                    ? t('En línea', 'Online')
                    : t(
                        'Sin conexión o sin confirmar',
                        'Offline or unconfirmed',
                      ),
              ),
              trailing: IconButton(
                icon: const Icon(Icons.link_off),
                tooltip: t('Desvincular', 'Unlink'),
                onPressed: () async {
                  if (await confirm(
                    p.name,
                    Text(
                      t(
                        'Se impedirá el acceso futuro. Los archivos ya copiados se conservan. Desvincula también en el otro dispositivo.',
                        'Blocks future access. Existing copies remain. Unlink on the other device too.',
                      ),
                    ),
                    t('Desvincular', 'Unlink'),
                  )) {
                    n.revoke(p.id);
                    setState(() {
                      selected.remove(p.id);
                      if (filter == p.id) filter = null;
                    });
                  }
                },
              ),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: n.visible,
            onChanged: (v) {
              setState(() {
                n.visible = v;
                s.data['visible'] = v;
                s.save();
              });
              unawaited(n.refresh());
            },
            title: Text(t('Buscar en esta red', 'Discover on this network')),
            subtitle: Text(
              t(
                'Actívalo en ambos. Anuncia tu identificador local.',
                'Enable on both. Broadcasts your local ID.',
              ),
            ),
          ),
          for (final p in n.nearby.values)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(p.name),
              subtitle: Text(p.host),
              trailing: const Icon(Icons.add_link, color: sea),
              onTap: () => verify(p),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: address,
            onSubmitted: (_) => manual(),
            decoration: InputDecoration(
              labelText: t('Dirección local', 'Local address'),
              hintText: '192.168.1.24',
              suffixIcon: IconButton(
                onPressed: manual,
                icon: const Icon(Icons.arrow_forward),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            t(
              'Si no aparecen, escribe la dirección del otro equipo. Evita redes de invitados. Permite red local y TCP 46281 en la red privada. Algunos routers aíslan los dispositivos.',
              'If missing, enter the other address. Avoid guest networks. Allow local network and TCP 46281 on your private network. Some routers isolate devices.',
            ),
            style: small,
          ),
          const Divider(height: 32),
          Text(t('Privacidad', 'Privacy'), style: heading),
          const SizedBox(height: 10),
          Text(
            t(
              'Las notas, nombres y copias quedan en este equipo. Al elegir fotos o archivos pueden incluirse ubicación y otros metadatos. Mantén la app abierta para transferir.',
              'Notes, names and copies remain here. Photos or files may include location and other metadata. Keep the app open during transfers.',
            ),
            style: small,
          ),
          TextButton(
            onPressed: busy || n.active.isNotEmpty
                ? null
                : () async {
                    if (await confirm(
                      t('¿Vaciar este historial?', 'Clear local history?'),
                      Text(
                        t(
                          'Se borran las notas y copias internas, incluidas las pendientes de entrega. Las exportaciones y copias en otros dispositivos se conservan.',
                          'Deletes notes and internal copies, including pending sends. Exports and copies on other devices remain.',
                        ),
                      ),
                      t('Borrar', 'Delete'),
                    )) {
                      try {
                        setState(s.clear);
                      } catch (_) {
                        notice(
                          t(
                            'No se pudo borrar todo.',
                            'Unable to clear everything.',
                          ),
                        );
                      }
                    }
                  },
            child: Text(t('Vaciar historial local', 'Clear local history')),
          ),
        ],
      ),
    );
  }

  String size(int num) {
    if (num < 1024) return '$num B';
    if (num < 1048576) return '${(num / 1024).toStringAsFixed(1)} KB';
    if (num < 1073741824) return '${(num / 1048576).toStringAsFixed(1)} MB';
    return '${(num / 1073741824).toStringAsFixed(2)} GB';
  }

  Widget bubble(Json m) {
    final mine = s.mine(m), k = s.key(m), status = s.status(m);
    final when = DateTime.fromMillisecondsSinceEpoch(m['time']).toLocal();
    final List files = m['files'], to = m['to'], labels = m['labels'];
    final canGet = s.target(m);
    final active = n.active.contains(k);
    final author = mine ? t('Yo', 'Me') : s.peers[m['from']]?.name ?? m['name'];
    final total = s.total(m);
    final pct = (n.transferred[k] ?? 0) / max(1, total);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 480),
        margin: EdgeInsets.only(
          top: 8,
          bottom: 6,
          left: mine ? 32 : 0,
          right: mine ? 0 : 32,
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
        decoration: BoxDecoration(
          color: mine ? mint : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xffd9e9e3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$author  ·  ${t('Para', 'To')} ${labels.join(', ')}',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: sea,
              ),
            ),
            if (m['body'] != '')
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: SelectableText(
                  m['body'],
                  style: const TextStyle(fontSize: 16, color: ink),
                ),
              ),
            for (final f in files)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.insert_drive_file_outlined, color: sea),
                    const SizedBox(width: 8),
                    Flexible(child: Text(f['name'])),
                    const SizedBox(width: 8),
                    Text(size(f['size']), style: small),
                  ],
                ),
              ),
            if (files.isNotEmpty) ...[
              if (!mine && !canGet)
                Text(
                  t(
                    'Solo historial · sin acceso al archivo',
                    'History only · file not shared with you',
                  ),
                  style: small,
                ),
              if (mine) ...[
                for (int i = 0; i < to.length; i++) ...[
                  if (n.sending.containsKey("${m['id']}:${to[i]}"))
                    LinearProgressIndicator(
                      value: n.sending["${m['id']}:${to[i]}"],
                    ),
                  Text(
                    '${labels[i]} · ${switch (s.receipts["${m['id']}:${to[i]}"]) {
                      'done' => t('Recibido', 'Received'),
                      'declined' => t('Rechazado', 'Declined'),
                      _ => status == 'withdrawn' ? t('Retirado', 'Withdrawn') : t('Pendiente', 'Pending'),
                    }}',
                    style: small,
                  ),
                ],
                if (status != 'withdrawn' &&
                    to.any((id) => s.receipts["${m['id']}:$id"] == null))
                  TextButton(
                    onPressed: () => n.withdraw(m),
                    child: Text(t('Retirar archivos', 'Withdraw files')),
                  ),
              ],
              if (active) ...[
                LinearProgressIndicator(value: pct.clamp(0, 1)),
                TextButton.icon(
                  icon: const Icon(Icons.pause),
                  label: Text(
                    '${t('Pausar', 'Pause')} · ${(100 * pct).round()}%',
                  ),
                  onPressed: () => n.pause(m),
                ),
              ] else if (canGet && status != 'done') ...[
                Text(switch (status) {
                  'disk' => t(
                    'Revisa el espacio disponible.',
                    'Check free space.',
                  ),
                  'failed' => t(
                    'Revisa la red y pide al origen que confirme que aún comparte el archivo.',
                    'Check network and ask whether the file is still shared.',
                  ),
                  'declined' => t('Rechazado', 'Declined'),
                  'paused' => t('En pausa', 'Paused'),
                  _ => t(
                    'Al aceptar se guarda una copia en Trama.',
                    'Accept to keep a copy in Trama.',
                  ),
                }, style: small),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton(
                      onPressed: () => n.receive(m),
                      child: Text(
                        '${status == 'offer' || status == 'declined' ? t('Aceptar', 'Accept') : t('Reintentar', 'Retry')} · ${size(total)}',
                      ),
                    ),
                    if (status != 'declined')
                      TextButton(
                        onPressed: () => n.decline(m),
                        child: Text(t('Rechazar', 'Decline')),
                      ),
                  ],
                ),
              ],
              if (mine || status == 'done')
                TextButton.icon(
                  onPressed: () => exportFiles(m),
                  icon: const Icon(Icons.save_alt),
                  label: Text(t('Guardar en…', 'Save to…')),
                ),
            ],
            Text(
              '${widget.es ? "${when.day}/${when.month}" : "${when.month}/${when.day}"}/${when.year}  ·  ${when.hour}:${when.minute.toString().padLeft(2, '0')}  ·  ${m['shared'] == true ? t('Historial común', 'Shared history') : t('Solo destinos', 'Recipients only')}',
              style: small,
            ),
          ],
        ),
      ),
    );
  }

  Widget history(bool wide) {
    final q = search.text.toLowerCase();
    final rows =
        s.messages
            .cast<Json>()
            .where(
              (m) =>
                  (filter == null ||
                      m['from'] == filter ||
                      m['to'].contains(filter)) &&
                  (q.isEmpty ||
                      [
                        m['body'],
                        m['name'],
                        ...m['labels'],
                        for (final f in m['files']) f['name'],
                      ].join(' ').toLowerCase().contains(q)),
            )
            .toList()
          ..sort((a, b) => (b['time'] as int).compareTo(a['time']));
    if (rows.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  color: mint,
                ),
                child: Icon(
                  q.isEmpty ? Icons.forum_outlined : Icons.search_off,
                  size: 38,
                  color: sea,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                s.messages.isEmpty
                    ? t('Tu chat de archivos', 'Your file chat')
                    : t('Sin resultados', 'No matches'),
                style: heading,
              ),
              const SizedBox(height: 8),
              if (s.messages.isEmpty)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 340),
                  child: Text(
                    s.peers.isEmpty
                        ? t(
                            'Vincula tus equipos en la misma red para compartir archivos y notas.',
                            'Link your devices on the same network to share files and notes.',
                          )
                        : t(
                            'Elige uno o varios destinos y escribe una nota o adjunta archivos.',
                            'Pick one or more recipients, then write a note or attach files.',
                          ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xff476361),
                      height: 1.5,
                    ),
                  ),
                ),
              if (!wide && s.peers.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 18),
                  child: FilledButton.icon(
                    onPressed: () => setState(() => devices = true),
                    icon: const Icon(Icons.add_link),
                    label: Text(t('Vincular equipo', 'Link device')),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      itemCount: rows.length,
      itemBuilder: (_, i) => bubble(rows[i]),
    );
  }

  Widget composer() {
    return Material(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  Center(child: Text(t('Para   ', 'To   '), style: small)),
                  for (final p in s.peers.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        selectedColor: mint,
                        selected: selected.contains(p.id),
                        label: Text(p.name),
                        avatar: selected.contains(p.id)
                            ? null
                            : Icon(
                                Icons.circle,
                                size: 10,
                                color: n.online.contains(p.id)
                                    ? sea
                                    : Colors.grey,
                              ),
                        onSelected: busy
                            ? null
                            : (v) => setState(() {
                                if (v) {
                                  selected.add(p.id);
                                } else {
                                  selected.remove(p.id);
                                }
                              }),
                      ),
                    ),
                ],
              ),
            ),
            if (attachments.isNotEmpty)
              SizedBox(
                height: 46,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final f in attachments)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: InputChip(
                          label: Text(f.name),
                          onDeleted: busy
                              ? null
                              : () {
                                  setState(() => attachments.remove(f));
                                  f.cleanup?.call();
                                },
                        ),
                      ),
                  ],
                ),
              ),
            Row(
              children: [
                PopupMenuButton<int>(
                  enabled: !busy,
                  tooltip: t('Adjuntar', 'Attach'),
                  icon: const Icon(Icons.add_circle_outline, color: sea),
                  onSelected: (i) => pick(i == 1),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 1,
                      child: Text(t('Fotos y vídeos', 'Photos and videos')),
                    ),
                    PopupMenuItem(
                      value: 2,
                      child: Text(t('Archivos', 'Files')),
                    ),
                  ],
                ),
                Expanded(
                  child: TextField(
                    controller: compose,
                    minLines: 1,
                    maxLines: 3,
                    enabled: !busy,
                    inputFormatters: [LengthLimitingTextInputFormatter(4000)],
                    decoration: InputDecoration(
                      hintText: t('Escribe una nota', 'Write a note'),
                      isDense: true,
                      filled: true,
                      fillColor: mist,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                busy
                    ? IconButton(
                        onPressed: () => cancelled = true,
                        icon: const Icon(Icons.cancel_outlined),
                        tooltip: t('Cancelar', 'Cancel'),
                      )
                    : IconButton.filled(
                        onPressed: selected.isEmpty ? null : send,
                        tooltip: t('Enviar', 'Send'),
                        icon: const Icon(Icons.send_rounded),
                      ),
              ],
            ),
            if (busy) const LinearProgressIndicator(),
            Row(
              children: [
                Expanded(
                  child: Text(
                    shared
                        ? t(
                            'Todos los vinculados verán nota y nombres',
                            'All linked devices see note and names',
                          )
                        : t(
                            'Solo los destinos verán la entrada',
                            'Only recipients see this entry',
                          ),
                    style: small,
                  ),
                ),
                TextButton.icon(
                  onPressed: busy ? null : () => options(),
                  icon: Icon(
                    shared ? Icons.groups_outlined : Icons.lock_outline,
                    size: 16,
                  ),
                  label: Text(t('Opciones', 'Options')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> options() async {
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: Text(t('Próximos envíos', 'Next sends')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(t('Historial común', 'Shared history')),
                  value: shared,
                  onChanged: (v) => update(() => shared = v),
                ),
                Text(
                  t(
                    'Comparte el texto, los nombres y los datos de la entrada con todos tus equipos vinculados, incluidos los futuros. Solo los destinos pueden descargar los archivos.',
                    'Share text, filenames and entry details with all linked devices, including future ones. Only recipients can download attachments.',
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    t(
                      'Incluir fecha de modificación',
                      'Include modification date',
                    ),
                  ),
                  value: dates,
                  onChanged: (v) => update(() => dates = v),
                ),
                Text(
                  t(
                    'Las copias conservan los metadatos internos, incluida la ubicación si existe.',
                    'Copies retain embedded metadata, including location if present.',
                  ),
                  style: small,
                ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(t('Listo', 'Done')),
            ),
          ],
        ),
      ),
    );
    if (mounted) {
      s.data['shared'] = shared;
      s.data['dates'] = dates;
      s.save();
      setState(() {});
    }
  }

  Widget chat(bool wide) => Column(
    children: [
      if (searching)
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              TextField(
                autofocus: true,
                controller: search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: t('Buscar nota o archivo', 'Search notes or files'),
                  prefixIcon: const Icon(Icons.search),
                ),
              ),
              SizedBox(
                height: 46,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final p in s.peers.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(p.name),
                          selected: filter == p.id,
                          onSelected: (v) =>
                              setState(() => filter = v ? p.id : null),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      Expanded(child: history(wide)),
      if (!searching && (s.peers.isNotEmpty || attachments.isNotEmpty))
        composer(),
    ],
  );
  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 850;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        titleSpacing: 16,
        title: Row(
          children: [
            const Icon(Icons.all_inclusive, size: 30, color: sea),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                !wide && devices ? t('Equipos', 'Devices') : 'Trama',
                style: heading,
              ),
            ),
          ],
        ),
        actions: [
          if (wide || !devices)
            IconButton(
              onPressed: () => setState(() {
                searching = !searching;
                search.clear();
                filter = null;
              }),
              tooltip: t('Buscar', 'Search'),
              icon: Icon(searching ? Icons.close : Icons.search),
            ),
          if (!wide)
            IconButton(
              onPressed: () => setState(() => devices = !devices),
              tooltip: devices
                  ? t('Chat', 'Chat')
                  : t('Dispositivos', 'Devices'),
              icon: Icon(devices ? Icons.chat_bubble_outline : Icons.devices),
            ),
          TextButton(
            onPressed: widget.language,
            child: Text(widget.es ? 'EN' : 'ES'),
          ),
        ],
      ),
      body: SafeArea(
        child: wide
            ? Row(
                children: [
                  SizedBox(width: 310, child: panel()),
                  const VerticalDivider(width: 1),
                  Expanded(child: chat(true)),
                ],
              )
            : devices
            ? panel()
            : chat(false),
      ),
    );
  }
}
