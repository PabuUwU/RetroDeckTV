import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';
import 'package:crypto/crypto.dart';

const formats = {
  'nes': 'NES',
  'sfc': 'SNES',
  'smc': 'SNES',
  'gb': 'Game Boy',
  'gbc': 'Game Boy',
  'gba': 'GBA',
  'z64': 'N64',
  'n64': 'N64',
  'v64': 'N64',
  'nds': 'DS',
  '3ds': '3DS',
  'cci': '3DS',
  'cxi': '3DS',
  '3dsx': '3DS',
};

String randomId() =>
    base64Url.encode(List.generate(24, (_) => Random.secure().nextInt(256)));
Future<SecurityContext>? _tls;
Future<SecurityContext> roomTLS() => _tls ??= _generateTLS();
Future<SecurityContext> _generateTLS() async {
  final (pem, chain) = await Isolate.run(() {
    final pair = CryptoUtils.generateRSAKeyPair();
    final key = pair.privateKey as RSAPrivateKey;
    final csr = X509Utils.generateRsaCsrPem(
      {'CN': 'RetroDeck TV'},
      key,
      pair.publicKey as RSAPublicKey,
    );
    return (
      CryptoUtils.encodeRSAPrivateKeyToPem(key),
      X509Utils.generateSelfSignedCertificate(key, csr, 30),
    );
  });
  return SecurityContext()
    ..useCertificateChainBytes(utf8.encode(chain))
    ..usePrivateKeyBytes(utf8.encode(pem));
}

class Game {
  const Game(
    this.id,
    this.title,
    this.ext, {
    this.art,
    this.star = false,
    this.blocked = false,
  });
  final String id, title, ext;
  final String? art;
  final bool star, blocked;
  String get system => formats[ext]!;
  String get filename => '$id.$ext';
  Map<String, dynamic> get json => {
    'id': id,
    'title': title,
    'ext': ext,
    'art': art,
    'star': star,
    'blocked': blocked,
  };
  factory Game.parse(Map m) => Game(
    m['id'],
    m['title'],
    m['ext'],
    art: m['art'],
    star: m['star'] == true,
    blocked: m['blocked'] == true,
  );
}

class Catalog {
  Catalog(this.root, {required this.is64});
  final Directory root;
  final bool is64;
  List<Game> games = [];
  String? selected;
  bool writing = false;
  File file(String name) => File('${root.path}/$name');
  Game? get current =>
      games.where((g) => g.id == selected).firstOrNull ?? games.firstOrNull;
  String? get cover => current?.art == null ? null : file(current!.art!).path;

  bool _transferring = false;
  Future<void> transfer(
    HttpRequest req,
    Game game,
    bool Function() allowed,
  ) async {
    final response = req.response;
    if (_transferring) {
      response.statusCode = 409;
      await response.close();
      return;
    }
    _transferring = true;
    final temp = file('incoming.save');
    try {
      if (req.method == 'GET') {
        final source = file('${game.filename}.manual');
        if (!await source.exists()) {
          response.statusCode = 404;
          response.write('Primero elige Guardar estado en el menú.');
          return;
        }
        response.contentLength = await source.length();
        await response.addStream(source.openRead());
      } else if (req.method == 'POST' &&
          req.contentLength > 0 &&
          req.contentLength <= 34 << 20) {
        final sink = temp.openWrite();
        try {
          await sink.addStream(
            req.timeout(const Duration(seconds: 20)).map((chunk) {
              if (!allowed()) throw const FormatException();
              return chunk;
            }),
          );
        } finally {
          await sink.close();
        }
        if (await temp.length() != req.contentLength ||
            (await sha256.bind(temp.openRead()).first).toString() !=
                req.headers.value('X-Checksum') ||
            !allowed()) {
          throw const FormatException();
        }
        await temp.rename(file('${game.filename}.import').path);
      } else {
        response.statusCode = 400;
      }
    } catch (_) {
      try {
        response.statusCode = 400;
        response.write('No se pudo transferir el guardado');
      } catch (_) {}
    } finally {
      try {
        await temp.delete();
      } on FileSystemException {
        /* No temporary upload on download. */
      }
      _transferring = false;
      try {
        await response.close();
      } catch (_) {}
    }
  }

  Future<void> load() async {
    await root.create(recursive: true);
    final index = file('library.json');
    if (await index.exists()) {
      final data = jsonDecode(await index.readAsString());
      selected = data['selected'];
      for (final item in data['games']) {
        final game = Game.parse(item);
        if (await file(game.filename).exists()) games.add(game);
      }
    } else if (await file('game.sfc').exists()) {
      final title = file('title.txt');
      games = [
        Game(
          'game',
          await title.exists()
              ? (await title.readAsString()).trim()
              : 'Juego SNES',
          'sfc',
          art: await file('cover.jpeg').exists() ? 'cover.jpeg' : null,
        ),
      ];
      await _save(games, 'game');
    }
    final partial = file('incoming.part');
    if (await partial.exists()) await partial.delete();
  }

  Future<void> _save(List<Game> next, String? id) async {
    final temp = file('library.tmp');
    await temp.writeAsString(
      jsonEncode({'selected': id, 'games': next.map((e) => e.json).toList()}),
      flush: true,
    );
    await temp.rename(file('library.json').path);
    games = next;
    selected = id;
  }

  void choose(String id) {
    if (!writing && games.any((g) => g.id == id)) selected = id;
  }

  Future<void> _validate(File f, String ext) async {
    final stream = await f.open();
    final header = await stream.read(512);
    await stream.close();
    bool match(List<int> bytes, [int offset = 0]) =>
        header.length >= offset + bytes.length &&
        bytes.asMap().entries.every((e) => e.value == header[offset + e.key]);
    final len = await f.length();
    final valid = switch (ext) {
      'jpg' => match([255, 216, 255]) && len > 32,
      'nes' => match([78, 69, 83, 26]) && len >= 16384,
      'gb' || 'gbc' => match([206, 237, 102, 102], 260),
      'gba' => match([36, 255, 174, 81], 4),
      'nds' => len >= 32768 && header.length == 512 && header[0x12] <= 3,
      'sfc' || 'smc' => len >= 32768 && (len % 1024 == 0 || len % 1024 == 512),
      'z64' || 'v64' || 'n64' =>
        match([128, 55, 18, 64]) ||
            match([55, 128, 64, 18]) ||
            match([64, 18, 55, 128]),
      '3dsx' => match(ascii.encode('3DSX')),
      '3ds' || 'cci' || 'cxi' =>
        match(ascii.encode('NCSD'), 256) || match(ascii.encode('NCCH'), 256),
      _ => false,
    };
    if (!valid) {
      throw const FormatException(
        'El archivo no coincide con el sistema detectado.',
      );
    }
  }

  Future<void> handle(
    HttpRequest req,
    bool Function() allowed,
    void Function() changed,
  ) async {
    final response = req.response;
    void fail(int status, String message) {
      response.statusCode = status;
      response.write(message);
    }

    bool acquired = false;
    try {
      if (!allowed()) {
        fail(403, 'Solo J1 puede gestionar la biblioteca.');
        return;
      }
      final q = req.uri.queryParameters;
      final action = q['action'];
      final id = q['id'];
      final item = games.where((g) => g.id == id).firstOrNull;
      if (action == 'cover' && req.method == 'GET' && item?.art != null) {
        response.headers.contentType = ContentType('image', 'jpeg');
        await response.addStream(file(item!.art!).openRead());
        return;
      }
      if (req.method != 'POST' ||
          !['add', 'art', 'edit', 'remove', 'clear'].contains(action)) {
        fail(400, 'Acción inválida');
        return;
      }
      if (writing) {
        fail(409, 'Hay otra transferencia en curso.');
        return;
      }
      if (action != 'add' && item == null) {
        fail(404, 'El juego ya no existe.');
        return;
      }
      writing = acquired = true;
      final temp = file('incoming.part');
      final title = (q['title'] ?? item?.title ?? '').trim();
      if (title.isEmpty || title.length > 80) {
        fail(400, 'Escribe un título de hasta 80 caracteres.');
        return;
      }
      final ext = action == 'art' ? 'jpg' : item?.ext ?? q['ext'] ?? '';
      String? digest;
      if (action == 'add' || action == 'art') {
        if (action == 'add' && !formats.containsKey(ext)) {
          fail(400, 'Formato de ROM inválido.');
          return;
        }
        final maxBytes = switch (formats[ext]) {
          '3DS' => 4 << 30,
          'DS' => 512 << 20,
          'N64' => 64 << 20,
          null => 5 << 20,
          _ => 32 << 20,
        };
        if (req.contentLength <= 0 || req.contentLength > maxBytes) {
          fail(413, 'Tamaño de archivo no permitido.');
          return;
        }
        final out = temp.openWrite();
        try {
          await out.addStream(
            req.timeout(const Duration(seconds: 30)).map((bytes) {
              if (!allowed()) {
                throw const FormatException('Transferencia cancelada.');
              }
              return bytes;
            }),
          );
        } finally {
          await out.close();
        }
        if (await temp.length() != req.contentLength) {
          throw const FormatException('Transferencia incompleta.');
        }
        await _validate(temp, ext);
        digest = (await sha256.bind(temp.openRead()).first).toString();
        if (digest != req.headers.value('X-Checksum')) {
          throw const FormatException(
            'La copia no coincide. Reintenta el envío.',
          );
        }
      }
      if (!allowed()) {
        fail(403, 'La sala cambió.');
        return;
      }
      final next = [...games];
      Game? updated;
      if (action == 'remove') {
        next.remove(item);
      } else if (action == 'add') {
        if (games.length >= 256) {
          throw const FormatException('Biblioteca llena.');
        }
        if (games.any((g) => g.id == digest) ||
            (games.any((g) => g.id == 'game') &&
                (await sha256.bind(file('game.sfc').openRead()).first)
                        .toString() ==
                    digest)) {
          fail(409, 'Esta ROM ya está en la TV.');
          return;
        }
        updated = Game(
          digest!,
          title,
          ext,
          blocked: !is64 && formats[ext] == '3DS',
        );
        await temp.rename(file(updated.filename).path);
        next.add(updated);
      } else {
        if (item == null) return;
        final art = action == 'clear'
            ? null
            : action == 'art'
            ? '${item.id}-$digest.jpg'
            : item.art;
        if (action == 'art') await temp.rename(file(art!).path);
        updated = Game(
          item.id,
          title,
          item.ext,
          art: art,
          blocked: item.blocked,
          star: q.containsKey('star') ? q['star'] == 'true' : item.star,
        );
        next[next.indexOf(item)] = updated;
      }
      next.sort(
        (a, b) => a.star == b.star
            ? a.title.toLowerCase().compareTo(b.title.toLowerCase())
            : a.star
            ? -1
            : 1,
      );
      await _save(
        next,
        updated?.id ?? (id == selected ? next.firstOrNull?.id : selected),
      );
      changed();
      if (item != null) {
        for (final name in [
          if (updated == null) item.filename,
          if (item.art != null && item.art != updated?.art) item.art!,
        ]) {
          try {
            await file(name).delete();
          } on FileSystemException {
            /* Already removed. */
          }
        }
      }
      response.write(updated?.id ?? 'ok');
    } on FormatException catch (e) {
      fail(400, e.message);
    } on FileSystemException {
      fail(507, 'No se pudo guardar. Comprueba el espacio libre en la TV.');
    } catch (_) {
      if (!response.headers.chunkedTransferEncoding) {
        fail(400, 'Error de transferencia.');
      }
    } finally {
      if (acquired) {
        try {
          await file('incoming.part').delete();
        } on FileSystemException {
          /* Already committed. */
        }
        writing = false;
      }
      try {
        await response.close();
      } catch (_) {}
    }
  }
}

class RemoteCatalog {
  RemoteCatalog(this.ip, this.port, this.token, this.fingerprint);
  final String ip, token, fingerprint;
  final int port;
  Future<Uint8List> _request(
    Map<String, String> query, {
    File? upload,
    void Function(double)? progress,
  }) async {
    final save = query['action'] == 'save';
    final http = HttpClient(context: SecurityContext())
      ..connectionTimeout = const Duration(seconds: 5)
      ..badCertificateCallback = (cert, host, p) =>
          host == ip && p == port && base64Encode(cert.der) == fingerprint;
    try {
      final hash = upload == null
          ? null
          : (await sha256.bind(upload.openRead()).first).toString();
      final request = await http.openUrl(
        (save && upload == null || query['action'] == 'cover') ? 'GET' : 'POST',
        Uri(
          scheme: 'https',
          host: ip,
          port: port,
          path: save ? '/v1/save' : '/v1/catalog',
          queryParameters: query,
        ),
      );
      request.followRedirects = false;
      request.headers.set('Authorization', 'Bearer $token');
      if (upload != null) {
        request.headers.set('X-Checksum', hash!);
        final size = await upload.length();
        request.contentLength = size;
        var sent = 0;
        await request.addStream(
          upload.openRead().map((bytes) {
            sent += bytes.length;
            progress?.call(sent / size);
            return bytes;
          }),
        );
      } else {
        request.contentLength = 0;
      }
      final response = await request.close().timeout(
        const Duration(minutes: 3),
      );
      final bytes = BytesBuilder(copy: false);
      await for (final data in response.timeout(const Duration(seconds: 30))) {
        if (bytes.length + data.length > (save ? 34 : 5) << 20) {
          throw const FormatException('Respuesta inválida');
        }
        bytes.add(data);
      }
      if (response.statusCode != 200) {
        throw FormatException(
          utf8.decode(bytes.takeBytes(), allowMalformed: true),
        );
      }
      return bytes.takeBytes();
    } finally {
      http.close(force: true);
    }
  }

  Future<String> update(
    String action, {
    String? id,
    String? title,
    bool? star,
    File? upload,
    void Function(double)? progress,
  }) async {
    return utf8.decode(
      await _request(
        {
          'action': action,
          'id': ?id,
          'title': ?title,
          if (star != null) 'star': '$star',
          if (upload != null) 'ext': upload.path.split('.').last.toLowerCase(),
        },
        upload: upload,
        progress: progress,
      ),
    );
  }

  Future<Uint8List> snapshot(String id, {File? upload}) =>
      _request({'action': 'save', 'id': id}, upload: upload);
  Future<Uint8List> art(Game game) =>
      _request({'action': 'cover', 'id': game.id});
}
