import 'dart:io';

import 'package:retrodecktv/game.dart';
import 'package:retrodecktv/catalog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:retrodecktv/session.dart';

Future<void> until(bool Function() check) async {
  for (var i = 0; i < 100; i++) {
    if (check()) return;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  fail('No se recibió el cambio');
}

void main() {
  late Room room;
  setUp(() async {
    room = await Room.open(port: 0, address: InternetAddress.loopbackIPv4);
    addTearDown(room.dispose);
  });
  Future<PadLink> join([String? pin]) async {
    final link = await PadLink.join(
      '127.0.0.1',
      pin ?? room.pin,
      port: room.port,
    );
    addTearDown(link.dispose);
    return link;
  }

  test(
    'Ocho entradas, J3 se reconecta, ningún mando pisa el bit de J2',
    () async {
      final pads = [
        for (int i = 0; i < 8; i++)
          i == 2
              ? await PadLink.join('127.0.0.1', room.pin, port: room.port)
              : await join(),
      ];
      pads.first.select(Profile.n64);
      await until(() => pads.every((p) => p.profile == Profile.n64));
      final masks = [1, 32768, 4, 8, 16, 32, 64, 128];
      for (int i = 0; i < 8; i++) {
        pads[i].press(masks[i]);
      }
      await until(
        () =>
            controllerFrame(room).take(8).toList().join(',') == masks.join(','),
      );
      expect(controllerFrame(room), [...masks, 8]);
      pads[2].dispose();
      await until(() => room.held(3) == null);
      expect(controllerFrame(room)[2], 0);
      expect((await join()).player, 3);
      expect(room.held(8), 128);
    },
  );

  test(
    'J1 puede reservar en pausa y volver a transferir el guardado',
    () async {
      final dir = await Directory.systemTemp.createTemp('deck');
      addTearDown(() => dir.delete(recursive: true));
      final catalog = Catalog(dir, is64: true)
        ..games = [const Game('test', 'Juego', 'nes')];
      await catalog.file('test.nes.manual').writeAsBytes([1, 3, 5, 7]);
      final tv = await Room.open(
        port: 0,
        address: InternetAddress.loopbackIPv4,
        catalog: catalog,
      );
      addTearDown(tv.dispose);
      tv.operate = (op) async => op;
      final admin = await PadLink.join('127.0.0.1', tv.pin, port: tv.port);
      final guest = await PadLink.join('127.0.0.1', tv.pin, port: tv.port);
      addTearDown(admin.dispose);
      addTearDown(guest.dispose);
      admin.play(true);
      await until(() => guest.playing && admin.playing);
      await expectLater(guest.action('reset'), throwsFormatException);
      await expectLater(admin.remote!.snapshot('test'), throwsFormatException);
      expect(await admin.action('pause'), 'pause');
      await until(() => guest.paused);
      final old = admin.remote!;
      await admin.withPicker(() async {
        expect(tv.hasAdmin, isFalse);
        expect(tv.paused, isTrue);
      });
      expect(tv.hasAdmin, isTrue);
      await expectLater(old.snapshot('test'), throwsFormatException);
      expect(await admin.remote!.snapshot('test'), [1, 3, 5, 7]);
      await admin.remote!.snapshot(
        'test',
        upload: catalog.file('test.nes.manual'),
      );
      expect(await catalog.file('test.nes.import').readAsBytes(), [1, 3, 5, 7]);
      expect(await admin.action('resume'), 'resume');
      expect(tv.paused, isFalse);
    },
  );
  test('Solo acepta IPv4 privadas o de bucle local', () {
    expect(localAddress('192.168.1.1'), isTrue);
    expect(localAddress('172.16.0.2'), isTrue);
    expect(localAddress('172.32.0.2'), isFalse);
    expect(localAddress('8.8.8.8'), isFalse);
    expect(localAddress('192.168.0.1@example.com'), isFalse);
  });
  test('Detecta el puente USB sin ocupar un mando ni gastar el PIN', () async {
    final pin = room.pin;
    expect(await hasBridge(port: room.port), isTrue);
    expect(room.players, 0);
    expect(pin, room.pin);
  });
  test(
    'J1 inicia SNES, puede reconectarse y J2 no puede cerrar la partida',
    () async {
      final tv = await Room.open(
        port: 0,
        address: InternetAddress.loopbackIPv4,
        game: 'Prueba',
      );
      addTearDown(tv.dispose);
      Future<PadLink> connect() =>
          PadLink.join('127.0.0.1', tv.pin, port: tv.port);
      final admin = await connect();
      final guest = await connect();
      addTearDown(guest.dispose);
      admin.play(true);
      await until(() => guest.playing && admin.playing);
      expect(guest.profile, Profile.snes);
      expect(admin.game, 'Prueba');
      admin.select(Profile.nes);
      guest.play(false);
      guest.press(Keypad.b.bit);
      await until(() => tv.held(2) == Keypad.b.bit);
      admin.dispose();
      await until(() => tv.held(1) == null);
      final returning = await connect();
      addTearDown(returning.dispose);
      expect(returning.player, 1);
      expect(returning.playing, isTrue);
      expect(returning.profile, Profile.snes);
      returning.play(false);
      await until(() => !guest.playing);
      expect(tv.held(2), 0);
    },
  );
  test('Un PIN usado caduca y la sala admite ocho mandos', () async {
    final first = room.pin;
    expect((await join()).player, 1);
    expect(room.pin, isNot(first));
    await expectLater(join(first), throwsFormatException);
    for (var i = 2; i <= 8; i++) {
      expect((await join()).player, i);
    }
    await expectLater(join(), throwsFormatException);
    expect(room.players, 8);
  });
  test(
    'El administrador sincroniza el perfil y limpia entradas antiguas',
    () async {
      final admin = await join();
      final guest = await join();
      guest.select(Profile.snes);
      guest.press(Keypad.a.bit | Keypad.left.bit);
      await until(() => room.held(2) == Keypad.a.bit | Keypad.left.bit);
      expect(room.profile, Profile.nes);
      expect(room.held(1), 0);
      admin.select(Profile.snes);
      await until(
        () => guest.profile == Profile.snes && admin.profile == Profile.snes,
      );
      expect(room.held(2), 0);
      guest.press(Keypad.r.bit);
      await until(() => room.held(2) == Keypad.r.bit);
      guest.press(0);
      await until(() => room.held(2) == 0);
    },
  );
  test('Libera la plaza de J1 sin cambiar el rol de J2', () async {
    final admin = await PadLink.join('127.0.0.1', room.pin, port: room.port);
    final guest = await join();
    admin.press(Keypad.a.bit);
    await until(() => room.held(1) != 0);
    admin.dispose();
    await until(() => room.held(1) == null);
    expect(guest.player, 2);
    expect((await join()).player, 1);
  });
}
