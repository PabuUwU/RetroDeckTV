import 'dart:io';
import 'package:flutter/material.dart';
import 'package:retrodecktv/game.dart';
import 'package:retrodecktv/session.dart';
import 'package:retrodecktv/catalog.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final root = Directory((await device.invokeMethod<String>('directory'))!);
    final catalog = Catalog(root, is64: true)
      ..games = [
        const Game('game', 'Prueba', 'sfc'),
        const Game('race', 'Carrera', 'z64'),
        const Game('dual', 'Doble', 'nds'),
        const Game('eight', 'Prueba NES', 'nes'),
        const Game('advance', 'Prueba GBA', 'gba'),
        const Game('boy', 'Prueba GB', 'gb'),
      ];
    final room = await Room.open(
      address: InternetAddress.loopbackIPv4,
      port: 0,
      catalog: catalog,
    );
    final clients = <PadLink>[];
    for (int i = 1; i <= 8; i++) {
      final link = await PadLink.join('127.0.0.1', room.pin, port: room.port);
      if (link.player != i) throw StateError('port $i');
      clients.add(link);
    }
    final admin = clients.first;
    runApp(
      MaterialApp(
        home: ListenableBuilder(
          listenable: room,
          builder: (_, _) => room.playing
              ? GameView(room: room, ip: 'local')
              : const SizedBox(),
        ),
      ),
    );
    Future<void> wait(int n) => Future.delayed(Duration(milliseconds: n));
    for (final game in catalog.games) {
      if (!catalog.file(game.filename).existsSync()) continue;
      admin.choose(game.id);
      await wait(200);
      admin.play(true);
      await wait(3400);
      final inputs = [64, 128, 32, 1024, 256, 512, 2048, 16];
      for (int i = 0; i < 8; i++) {
        clients[i].press(inputs[i] & admin.profile.mask);
      }
      await wait(650);
      String? probe;
      for (int n = 0; n < 150; n++) {
        probe = await device.invokeMethod<String>('action', 'probe');
        if (game.id != 'race' || probe!.endsWith(',15')) break;
        await wait(70);
      }
      debugPrint('LAB ${game.id} read $probe');
      if (game.id == 'race' && probe != '64,128,32,1024,0,0,0,0,15') {
        throw StateError('N64 $probe');
      }
      if (game.id == 'game' && probe != '${inputs.join(",")},255') {
        throw StateError('SNES $probe');
      }
      for (final c in clients) {
        c.press(0);
      }
      try {
        for (final op in ['pause', 'save', 'reset', 'load']) {
          debugPrint('LAB $op ${await admin.action(op)}');
        }
        final bytes = await admin.remote!.snapshot(game.id);
        final file = catalog.file('lab.rds');
        await file.writeAsBytes(bytes);
        await admin.remote!.snapshot(game.id, upload: file);
        debugPrint(
          'LAB roundtrip ${bytes.length} ${await admin.action("import")}',
        );
        await file.delete();
      } catch (e) {
        debugPrint('LAB ${game.id} ERROR $e');
        rethrow;
      }
      if (admin.paused) await admin.action('resume');
      await wait(1500);
      admin.play(false);
      await wait(2500);
      debugPrint(
        'LAB auto ${catalog.file("${game.filename}.auto").existsSync()}',
      );
    }
    debugPrint('LAB DONE');
    for (final c in clients) {
      c.dispose();
    }
    await wait(100);
    runApp(const SizedBox());
    await wait(100);
    room.dispose();
  } catch (e, st) {
    debugPrint('LAB FAIL $e $st');
  }
}
