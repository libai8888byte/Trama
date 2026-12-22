import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:async/async.dart';
import 'package:basic_utils/basic_utils.dart' as utils;
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';

typedef Json = Map<String, dynamic>;
const portDefault = 46281;
const timeout = Duration(seconds: 15);
final _random = Random.secure();
String randomId() => List.generate(
  16,
  (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();
bool local(String address) {
  final ip = InternetAddress.tryParse(address);
  if (ip == null || ip.type != InternetAddressType.IPv4) return false;
  final a = ip.rawAddress;
  return a[0] == 10 ||
      a[0] == 127 ||
      (a[0] == 192 && a[1] == 168) ||
      (a[0] == 172 && a[1] >= 16 && a[1] <= 31) ||
      (a[0] == 169 && a[1] == 254);
}

String fingerprint(List<int> der, String public) =>
    sha256.convert([...der, ...base64Decode(public)]).toString();

String compareCode(String first, String second) {
  final sorted = [first, second]..sort();
  final hex = sha256
      .convert(utf8.encode(sorted.join()))
      .toString()
      .toUpperCase();
  return [for (int i = 0; i < 20; i += 4) hex.substring(i, i + 4)].join(' ');
}

Json _makeCertificate() {
  final pair = utils.CryptoUtils.generateRSAKeyPair(keySize: 2048);
  final key = pair.privateKey as utils.RSAPrivateKey;
  final csr = utils.X509Utils.generateRsaCsrPem(
    {'CN': 'Trama'},
    key,
    pair.publicKey as utils.RSAPublicKey,
  );
  final cert = utils.X509Utils.generateSelfSignedCertificate(key, csr, 3650);
  return {'cert': cert, 'key': utils.CryptoUtils.encodeRSAPrivateKeyToPem(key)};
}

class Identity {
  final SecurityContext context;
  final String id, public;
  final SimpleKeyPair _key;
  Identity(this.context, this.id, this.public, this._key);

  static Future<String> create() async {
    final data = await Isolate.run(_makeCertificate);
    data['seed'] = base64Encode(
      await (await Ed25519().newKeyPair()).extractPrivateKeyBytes(),
    );
    return jsonEncode(data);
  }

  static Future<Identity> load(String value, {bool? pkcs12}) async {
    final data = jsonDecode(value);
    final key = await Ed25519().newKeyPairFromSeed(base64Decode(data['seed']));
    final pub = base64Encode((await key.extractPublicKey()).bytes);
    final ctx = SecurityContext()
      ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_2;
    final String pem = data['cert'];
    if (pkcs12 ?? Platform.isIOS) {
      final pass = randomId();
      final bytes = utils.Pkcs12Utils.generatePkcs12(
        data['key'],
        [pem],
        password: pass,
        certPbe: 'PBE-SHA1-3DES',
      );
      ctx.usePrivateKeyBytes(bytes, password: pass);
    } else {
      ctx.useCertificateChainBytes(utf8.encode(pem));
      ctx.usePrivateKeyBytes(utf8.encode(data['key']));
    }
    final der = base64Decode(
      pem
          .split('\n')
          .where((s) => !s.startsWith('---'))
          .map((s) => s.trim())
          .join(),
    );
    return Identity(ctx, fingerprint(der, pub), pub, key);
  }

  Future<String> sign(String server, String nonce) async => base64Encode(
    (await Ed25519().sign(
      utf8.encode('Trama/1/$server/$nonce'),
      keyPair: _key,
    )).bytes,
  );

  Future<bool> verify(String public, String nonce, String signature) =>
      Ed25519().verify(
        utf8.encode('Trama/1/$id/$nonce'),
        signature: Signature(
          base64Decode(signature),
          publicKey: SimplePublicKey(
            base64Decode(public),
            type: KeyPairType.ed25519,
          ),
        ),
      );
}

class Peer {
  final String id, public, name, host;
  final int port;
  Peer(this.id, this.public, this.name, this.host, this.port);
  Json get json => {
    'id': id,
    'public': public,
    'name': name,
    'host': host,
    'port': port,
  };
  factory Peer.from(Json m) =>
      Peer(m['id'], m['public'], m['name'], m['host'], m['port']);
}

class Wire {
  final SecureSocket socket;
  late final _reader = ChunkedStreamReader<int>(socket.timeout(timeout));
  Wire(this.socket);
  Future<List<int>> bytes(int n) async {
    final b = await _reader.readBytes(n);
    if (b.length != n) throw const SocketException('closed');
    return b;
  }

  Future<Json> read() async {
    final length = ByteData.sublistView(Uint8List.fromList(await bytes(4)))
        .getUint32(0);
    if (length > 1024 * 1024) throw const FormatException();
    return jsonDecode(utf8.decode(await bytes(length))) as Json;
  }

  Future<void> send(Json m) async {
    final b = utf8.encode(jsonEncode(m));
    socket.add((ByteData(4)..setUint32(0, b.length)).buffer.asUint8List());
    socket.add(b);
    await socket.flush().timeout(timeout);
  }

  void close() {
    socket.destroy();
    unawaited(_reader.cancel().catchError((_) {}));
  }
}

Future<T> connect<T>(
  String host,
  int port,
  Future<T> Function(Wire, Peer, String) use, {
  String? pin,
}) async {
  if (!local(host) || port < 1 || port > 65535) throw const FormatException();
  // Self-signed LAN identities are checked against the actual TLS socket
  // before sending any signature, request or private data.
  final socket = await SecureSocket.connect(
    InternetAddress(host),
    port,
    context: SecurityContext()
      ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_2,
    onBadCertificate: (_) => true,
    timeout: const Duration(seconds: 4),
  );
  final wire = Wire(socket);
  try {
    final greeting = await wire.read();
    final String public = greeting['public'],
        name = greeting['name'],
        nonce = greeting['nonce'];
    if (name.length > 42 || public.length != 44 || nonce.length != 32) {
      throw const FormatException();
    }
    final id = fingerprint(socket.peerCertificate!.der, public);
    if (pin != null && pin != id) throw const HandshakeException('identity');
    return await use(wire, Peer(id, public, name, host, port), nonce);
  } finally {
    wire.close();
  }
}
