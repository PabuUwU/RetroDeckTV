import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:retrodecktv/catalog.dart';
import 'package:retrodecktv/session.dart';

void main() {
  test(
    'Transferencia TLS, permisos, edición, persistencia y eliminación',
    () async {
      final root = await Directory.systemTemp.createTemp('retrodeck-');
      addTearDown(() => root.delete(recursive: true));
      final library = Catalog(Directory('${root.path}/tv'), is64: false);
      await library.load();
      final tv = await Room.open(
        address: InternetAddress.loopbackIPv4,
        port: 0,
        catalog: library,
      );
      addTearDown(tv.dispose);
      Future<PadLink> connect() =>
          PadLink.join('127.0.0.1', tv.pin, port: tv.port);
      final j1 = await connect();
      final j2 = await connect();
      addTearDown(j2.dispose);
      expect(j2.remote, isNull);
      await j1.withPicker(() async {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(tv.held(1), 0);
      });
      expect(j1.connected, true);
      expect(j1.player, 1);
      final api = j1.remote!;
      final file = File('${root.path}/cart.nes');
      final image = File('${root.path}/cover.jpg');
      await file.writeAsBytes([78, 69, 83, 26, ...List.filled(32768, 0)]);
      await image.writeAsBytes([255, 216, 255, ...List.filled(200, 0)]);
      final id = await api.update('add', title: 'Uno', upload: file);
      expect(tv.game, 'Uno');
      expect(library.current!.system, 'NES');
      await expectLater(
        api.update('add', title: 'Copia', upload: file),
        throwsFormatException,
      );
      await api.update('art', id: id, upload: image);
      expect(await api.art(library.current!), await image.readAsBytes());
      await api.update('edit', id: id, title: 'Dos', star: true);
      final reloaded = Catalog(library.root, is64: false);
      await reloaded.load();
      expect(reloaded.current!.title, 'Dos');
      expect(reloaded.current!.star, isTrue);
      await api.update('clear', id: id);
      expect(library.current!.art, isNull);
      j1.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      final next = await connect();
      addTearDown(next.dispose);
      await expectLater(api.update('remove', id: id), throwsFormatException);
      await next.remote!.update('remove', id: id);
      expect(library.games, isEmpty);
    },
  );
}
