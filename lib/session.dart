import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'catalog.dart';

const roomPort = 47321;
const _query = 'retrodeck/1/find';
const _reply = 'retrodeck/1/tv';
const maxPlayers = 8;

enum Keypad {
  up('↑'),
  down('↓'),
  left('←'),
  right('→'),
  select('SELECT'),
  start('START'),
  b('B'),
  a('A'),
  x('X'),
  y('Y'),
  l('L'),
  r('R'),
  cUp('C↑'),
  cDown('C↓'),
  cLeft('C←'),
  cRight('C→');

  const Keypad(this.label);
  final String label;
  int get bit => 1 << index;
}

enum Profile {
  nes('NES', 8),
  snes('SNES', 12),
  gb('Game Boy', 8),
  gba('GBA', 12),
  n64('N64', 16),
  ds('DS', 12),
  three('3DS', 12);

  static Profile forGame(Game? game) => Profile.values.firstWhere(
    (p) => p.label == game?.system,
    orElse: () => Profile.snes,
  );

  const Profile(this.label, this.count);
  final String label;
  final int count;
  int get mask => this == Profile.gba ? 0xcff : (1 << count) - 1;
  Iterable<Keypad> get buttons =>
      Keypad.values.take(count).where((k) => k.bit & mask != 0);
}

bool localAddress(String value) {
  final ip = InternetAddress.tryParse(value);
  if (ip == null || ip.type != InternetAddressType.IPv4) return false;
  final b = ip.rawAddress;
  return ip.isLoopback ||
      b[0] == 10 ||
      (b[0] == 192 && b[1] == 168) ||
      (b[0] == 172 && b[1] >= 16 && b[1] <= 31);
}

Future<List<String>> addresses() async {
  final networks = await NetworkInterface.list(type: InternetAddressType.IPv4);
  networks.sort(
    (a, b) => (a.name.startsWith('wlan') ? 0 : 1).compareTo(
      b.name.startsWith('wlan') ? 0 : 1,
    ),
  );
  return [
    for (final network in networks)
      for (final ip in network.addresses)
        if (localAddress(ip.address)) ip.address,
  ];
}

// Only the sender's address is used. The PIN never goes into discovery packets.
Future<bool> hasBridge({int port = roomPort}) async {
  final client = HttpClient(context: SecurityContext())
    ..badCertificateCallback = (_, host, p) {
      return host == "127.0.0.1" && p == port;
    }
    ..connectionTimeout = const Duration(milliseconds: 600);
  try {
    final request = await client.getUrl(
      Uri.https('127.0.0.1:$port', '/v1/room'),
    );
    request.followRedirects = false;
    final response = await request.close().timeout(const Duration(seconds: 1));
    return response.statusCode == HttpStatus.noContent &&
        response.headers.value('X-RetroDeck') == '1';
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}

Future<List<String>> discover() async {
  if (await hasBridge()) return ['127.0.0.1'];
  final found = <String>{};
  final udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  try {
    udp.broadcastEnabled = true;
    udp.listen((event) {
      if (event != RawSocketEvent.read) return;
      final packet = udp.receive();
      if (packet != null &&
          packet.port == roomPort &&
          localAddress(packet.address.address) &&
          listEquals(packet.data, _reply.codeUnits)) {
        found.add(packet.address.address);
      }
    }, onError: (_) {});
    for (var i = 0; i < 2; i++) {
      udp.send(_query.codeUnits, InternetAddress('255.255.255.255'), roomPort);
      await Future<void>.delayed(const Duration(milliseconds: 520));
    }
    return found.toList();
  } finally {
    udp.close();
  }
}

Map<String, dynamic>? _decode(dynamic data) {
  if (data is! String || data.length > 524288) return null;
  try {
    final value = jsonDecode(data);
    return value is Map<String, dynamic> ? value : null;
  } on FormatException {
    return null;
  }
}

class Room extends ChangeNotifier {
  Room._(this._server, this._legacy, this.catalog);
  final String? _legacy;
  final Catalog? catalog;
  String? _token, _reservation;
  Timer? _expiry;
  // Held keys and stylus move at input rate, independently of the TV UI.
  final inputTick = ValueNotifier<int>(0);
  int pen = 0;
  bool paused = false;
  int get highest => _held.keys.fold(1, max);
  bool get hasAdmin => _clients.containsValue(1);
  Future<String> Function(String)? operate;
  bool _busy = false;
  Future<void> _command(WebSocket socket, String op) async {
    String result;
    bool ok = false;
    try {
      if (_busy || operate == null) {
        throw const FormatException('Espera a que termine la operación');
      }
      if (!const {
            'pause',
            'resume',
            'reset',
            'load',
            'auto',
            'save',
            'clear',
            'import',
          }.contains(op) &&
          !RegExp(r'^cheat:[0-9a-fA-F +:\-]{2,96}$').hasMatch(op)) {
        throw const FormatException('Acción no válida');
      }
      _busy = true;
      try {
        result = await operate!(op);
        ok = true;
        if (!_closed && playing && (op == 'pause' || op == 'resume')) {
          paused = op == 'pause';
          _clients.forEach(_sync);
          notifyListeners();
        }
      } finally {
        _busy = false;
      }
    } catch (e) {
      result = e is FormatException
          ? e.message
          : 'No se pudo completar la operación';
    }
    if (socket.readyState == WebSocket.open) {
      socket.add(jsonEncode({'result': result, 'ok': ok}));
    }
  }

  String? get game => catalog?.current?.title ?? _legacy;
  void choose(String id) {
    if (playing || catalog == null || catalog!.writing) return;
    catalog!.choose(id);
    refresh();
  }

  void refresh() {
    if (catalog?.current != null) profile = Profile.forGame(catalog!.current);
    _held.updateAll((_, _) => 0);
    _clients.forEach(_sync);
    notifyListeners();
  }

  bool playing = false;

  void play(bool value) {
    if (game == null || playing == value) return;
    playing = value;
    paused = false;
    if (value &&
        (catalog?.current?.blocked == true || catalog?.writing == true)) {
      playing = false;
      return;
    }
    pen = 0;
    if (value) profile = Profile.forGame(catalog?.current);
    _held.updateAll((_, _) => 0);
    _clients.forEach(_sync);
    notifyListeners();
  }

  final HttpServer _server;
  final _random = Random.secure();
  final _clients = <WebSocket, int>{};
  final _pending = <WebSocket>{};
  final _held = <int, int>{};
  final _attempts = <DateTime>[];
  RawDatagramSocket? _beacon;
  bool _closed = false;
  late String pin = _newPin();
  Profile profile = Profile.nes;
  int get port => _server.port;
  int get players => _clients.length;
  int? held(int player) => _held[player];

  String _newPin() => _random.nextInt(1000000).toString().padLeft(6, '0');

  static Future<Room> open({
    int port = roomPort,
    InternetAddress? address,
    String? game,
    Catalog? catalog,
  }) async {
    final server = await HttpServer.bindSecure(
      address ?? InternetAddress.anyIPv4,
      port,
      await roomTLS(),
    );
    final room = Room._(server, game, catalog);
    server.idleTimeout = const Duration(seconds: 6);
    server.listen(room._accept, onError: (_) {});
    if (port == roomPort) {
      try {
        final udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port);
        room._beacon = udp;
        udp.listen((event) {
          if (event != RawSocketEvent.read) return;
          final packet = udp.receive();
          if (packet != null &&
              localAddress(packet.address.address) &&
              listEquals(packet.data, _query.codeUnits)) {
            udp.send(_reply.codeUnits, packet.address, packet.port);
          }
        }, onError: (_) {});
      } on SocketException {
        // Manual connection remains available when broadcast is unavailable.
      }
    }
    return room;
  }

  Future<void> _accept(HttpRequest request) async {
    final ip = request.connectionInfo?.remoteAddress.address;
    if (ip != null &&
        localAddress(ip) &&
        request.uri.path == '/v1/save' &&
        catalog != null) {
      final game = catalog!.current;
      final auth = request.headers.value('Authorization');
      bool allowed() =>
          !_closed &&
          playing &&
          paused &&
          _token != null &&
          auth == 'Bearer $_token' &&
          game != null &&
          request.uri.queryParameters['id'] == game.id &&
          catalog!.current == game;
      if (!allowed()) {
        request.response.statusCode = 403;
        await request.response.close();
        return;
      }
      await catalog!.transfer(request, game!, allowed);
      return;
    }
    if (ip != null &&
        localAddress(ip) &&
        request.uri.path == '/v1/catalog' &&
        catalog != null) {
      final auth = request.headers.value('Authorization');
      await catalog!.handle(
        request,
        () =>
            !_closed && !playing && _token != null && auth == 'Bearer $_token',
        refresh,
      );
      return;
    }
    if (ip != null &&
        localAddress(ip) &&
        request.uri.path == '/v1/room' &&
        request.method == 'GET') {
      request.response.headers.set('X-RetroDeck', '1');
      request.response.statusCode = HttpStatus.noContent;
      await request.response.close();
      return;
    }
    if (ip == null ||
        !localAddress(ip) ||
        request.uri.path != '/v1' ||
        !WebSocketTransformer.isUpgradeRequest(request) ||
        _pending.length >= 8) {
      request.response.statusCode = HttpStatus.forbidden;
      await request.response.close();
      return;
    }
    late final WebSocket socket;
    try {
      socket = await WebSocketTransformer.upgrade(request);
    } catch (_) {
      return;
    }
    if (_closed) {
      socket.close();
      return;
    }
    socket.pingInterval = const Duration(seconds: 4);
    _pending.add(socket);
    final timeout = Timer(const Duration(seconds: 5), () {
      _pending.remove(socket);
      socket.close();
    });
    void leave() {
      timeout.cancel();
      _pending.remove(socket);
      final number = _clients.remove(socket);
      if (number == null || _closed) return;
      if (number == 1) {
        _token = null;
        pen = 0;
      }
      if (number == 1 && _reservation != null) {
        _held[1] = 0;
      } else {
        _held.remove(number);
      }
      notifyListeners();
    }

    socket.listen(
      (data) {
        if (_closed || socket.readyState != WebSocket.open) return;
        if (data is! String || data.length > 512) return;
        final message = _decode(data);
        if (_pending.remove(socket)) {
          timeout.cancel();
          _join(socket, message?['pin']);
          return;
        }
        final player = _clients[socket];
        if (player == null || message == null) return;
        if (player == 1 && playing && message['op'] is String) {
          _command(socket, message['op']);
          return;
        }
        if (player == 1 && message['reserve'] == true && (!playing || paused)) {
          _reservation = randomId();
          _expiry?.cancel();
          _expiry = Timer(const Duration(minutes: 5), () {
            _reservation = null;
            if (!_closed && !_clients.containsValue(1)) {
              _held.remove(1);
              notifyListeners();
            }
          });
          socket.add(jsonEncode({'ticket': _reservation}));
          leave();
          socket.close();
          return;
        }
        if (player == 1 && message['choose'] is String) {
          choose(message['choose']);
          return;
        }
        if (player == 1 && playing && message['pen'] is int) {
          final value = message['pen'] as int;
          if (value >= 0 && value <= (1 << 30)) {
            pen = value;
            inputTick.value++;
          }
          return;
        }
        if (player == 1 && message['play'] is bool) {
          play(message['play'] as bool);
          return;
        }
        final choice = message['profile'];
        if (player == 1 &&
            choice is int &&
            choice >= 0 &&
            choice < Profile.values.length) {
          select(Profile.values[choice]);
        }
        final keys = message['keys'];
        if (message['layout'] == profile.index &&
            keys is int &&
            keys >= 0 &&
            keys <= profile.mask &&
            keys != _held[player]) {
          _held[player] = keys;
          if (playing) {
            inputTick.value++;
          } else {
            notifyListeners();
          }
        }
      },
      onDone: leave,
      onError: (_) => leave(),
      cancelOnError: true,
    );
  }

  void _join(WebSocket socket, Object? code) {
    void reject(String reason) {
      socket.add(jsonEncode({'error': reason}));
      socket.close();
    }

    if (_reservation != null &&
        code == _reservation &&
        !_clients.containsValue(1)) {
      _reservation = null;
      _expiry?.cancel();
      _clients[socket] = 1;
      _token = randomId();
      _held[1] = 0;
      _sync(socket, 1);
      notifyListeners();
      return;
    }
    final now = DateTime.now();
    _attempts.removeWhere((t) => now.difference(t).inSeconds >= 30);
    if (_attempts.length >= 8) {
      return reject('Espera 30 segundos e inténtalo de nuevo.');
    }
    if (code != pin) {
      _attempts.add(now);
      return reject('PIN incorrecto. Revisa el que aparece en la TV.');
    }
    if (_held.length >= maxPlayers) return reject('La sala está llena.');
    var number = 1;
    while (_held.containsKey(number)) {
      number++;
    }
    _clients[socket] = number;
    if (number == 1) _token = randomId();
    _held[number] = 0;
    final previous = pin;
    do {
      pin = _newPin();
    } while (pin == previous);
    _sync(socket, number);
    notifyListeners();
  }

  void _sync(WebSocket socket, int player) {
    socket.add(
      jsonEncode({
        'player': player,
        'profile': profile.index,
        'playing': playing,
        'paused': paused,
        'game': game,
        if (player == 1 && catalog != null) ...{
          'token': _token,
          'games': catalog!.games.map((g) => g.json).toList(),
          'selected': catalog!.current?.id,
        },
      }),
    );
  }

  void select(Profile value) {
    if (playing || profile == value) return;
    profile = value;
    _held.updateAll((_, _) => 0);
    _clients.forEach(_sync);
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    inputTick.dispose();
    _expiry?.cancel();
    _beacon?.close();
    _server.close(force: true);
    for (final ws in [..._pending, ..._clients.keys]) {
      ws.close();
    }
    super.dispose();
  }
}

class PadLink extends ChangeNotifier {
  PadLink._(this._socket);
  WebSocket _socket;
  Completer<String>? _reserving;
  Future<T> withPicker<T>(Future<T> Function() pick) async {
    final current = remote!;
    final ticket = _reserving = Completer<String>();
    _send({'reserve': true});
    try {
      final code = await ticket.future.timeout(const Duration(seconds: 5));
      try {
        return await pick();
      } finally {
        if (!_disposed) {
          await join(current.ip, code, port: current.port, restore: this);
        }
      }
    } finally {
      _reserving = null;
      if (!_disposed && _socket.readyState != WebSocket.open) {
        connected = false;
        notifyListeners();
      }
    }
  }

  bool paused = false;
  Completer<String>? _operation;
  Future<String> action(String op) async {
    if (!connected || !playing || player != 1 || _operation != null) {
      throw const FormatException('Operación no disponible');
    }
    final wait = _operation = Completer<String>();
    _send({'op': op});
    try {
      return await wait.future.timeout(const Duration(seconds: 25));
    } finally {
      _operation = null;
    }
  }

  int player = 0;
  RemoteCatalog? remote;
  List<Game> games = [];
  String? selected;
  void choose(String id) => _send({'choose': id});
  void touch(int pen) => _send({'pen': pen});
  String? game;
  bool playing = false;
  void play(bool value) => _send({'play': value});
  Profile profile = Profile.nes;
  bool connected = true;
  bool _disposed = false;

  static Future<PadLink> join(
    String ip,
    String pin, {
    int port = roomPort,
    PadLink? restore,
  }) async {
    if (!localAddress(ip)) {
      throw const FormatException('Usa una IP de tu red local.');
    }
    String? fingerprint = restore?.remote?.fingerprint;
    final client = HttpClient(context: SecurityContext())
      ..badCertificateCallback = (cert, host, p) {
        if (host != ip || p != port) return false;
        fingerprint ??= base64Encode(cert.der);
        return fingerprint == base64Encode(cert.der);
      }
      ..connectionTimeout = const Duration(seconds: 4);
    try {
      final ws = await WebSocket.connect(
        'wss://$ip:$port/v1',
        customClient: client,
      ).timeout(const Duration(seconds: 6));
      final link = restore ?? PadLink._(ws);
      link._socket = ws;
      final ready = Completer<PadLink>();
      void lost() {
        if (!ready.isCompleted) {
          ready.completeError(const FormatException('La TV no respondió.'));
        }
        if (link._socket != ws || link._reserving != null || link._disposed) {
          return;
        }
        if (link.connected && !link._disposed) {
          link.connected = false;
          link.notifyListeners();
        }
      }

      ws.pingInterval = const Duration(seconds: 4);
      ws.listen(
        (data) {
          if (link._disposed) return;
          final msg = _decode(data);
          if (msg?['ticket'] is String && link._reserving != null) {
            link._reserving!.complete(msg!['ticket']);
            return;
          }
          if (msg?['result'] is String) {
            final pending = link._operation;
            if (pending != null && !pending.isCompleted) {
              if (msg!['ok'] == true) {
                pending.complete(msg['result']);
              } else {
                pending.completeError(FormatException(msg['result']));
              }
            }
            return;
          }
          link.paused = msg?['paused'] == true;
          final number = msg?['player'];
          final layout = msg?['profile'];
          if (number is! int ||
              number < 1 ||
              number > maxPlayers ||
              layout is! int ||
              layout < 0 ||
              layout >= Profile.values.length) {
            if (!ready.isCompleted) {
              ready.completeError(
                FormatException(
                  msg?['error'] is String
                      ? msg!['error']
                      : 'Respuesta de sala inválida.',
                ),
              );
            }
            ws.close();
            return;
          }
          link.player = number;
          if (number == 1 && msg?['token'] is String && fingerprint != null) {
            link.remote = RemoteCatalog(ip, port, msg!['token'], fingerprint!);
            link.games = (msg['games'] as List)
                .map((g) => Game.parse(g))
                .toList();
            link.selected = msg['selected'];
          }
          link.playing = msg?['playing'] == true;
          link.game = msg?['game'] is String ? msg!['game'] as String : null;
          link.profile = Profile.values[layout];
          if (!ready.isCompleted) ready.complete(link);
          link.notifyListeners();
        },
        onDone: lost,
        onError: (_) => lost(),
        cancelOnError: true,
      );
      ws.add(jsonEncode({'pin': pin}));
      try {
        return await ready.future.timeout(const Duration(seconds: 6));
      } catch (_) {
        if (restore == null) {
          link.dispose();
        } else {
          ws.close();
        }
        rethrow;
      }
    } finally {
      client.close();
    }
  }

  void press(int mask) => _send({'keys': mask, 'layout': profile.index});
  void select(Profile value) => _send({'profile': value.index});
  void _send(Map<String, dynamic> message) {
    if (connected && !_disposed) _socket.add(jsonEncode(message));
  }

  @override
  void dispose() {
    _disposed = true;
    _socket.close();
    super.dispose();
  }
}
