import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'session.dart';
import 'style.dart';

const device = MethodChannel('retrodeck/device');

Int32List controllerFrame(Room room) => Int32List.fromList([
  for (var i = 1; i <= maxPlayers; i++) room.held(i) ?? 0,
  room.highest,
]);

class GameView extends StatefulWidget {
  const GameView({super.key, required this.room, required this.ip});
  final Room room;
  final String ip;
  @override
  State<GameView> createState() => _GameViewState();
}

class _GameViewState extends State<GameView> {
  int? texture;
  String? error;
  Int32List? previous;
  int? previousPen;
  double ratio = 4 / 3;
  bool? waiting;
  Room get room => widget.room;

  @override
  void initState() {
    super.initState();
    room.operate = (op) async {
      try {
        return (await device.invokeMethod<String>('action', op))!;
      } on PlatformException catch (e) {
        throw FormatException(e.message ?? 'Operación fallida');
      }
    };
    room.addListener(send);
    room.inputTick.addListener(send);
    send();
    start();
  }

  void send() {
    final state = controllerFrame(room);
    if (previousPen != room.pen) {
      previousPen = room.pen;
      device.invokeMethod<void>("pen", room.pen);
    }
    if (!listEquals(state, previous)) {
      previous = state;
      device.invokeMethod<void>('keys', state);
    }
    final disconnected = !room.hasAdmin;
    if (waiting != disconnected) {
      waiting = disconnected;
      device.invokeMethod<void>('waitForPad', disconnected);
    }
  }

  Future<void> start() async {
    try {
      final values = await device.invokeListMethod<num>(
        'start',
        room.catalog?.current?.filename ?? 'game.sfc',
      );
      if (mounted) {
        setState(() {
          texture = values!.first.toInt();
          ratio = switch (room.profile) {
            Profile.gb => 160 / 144,
            Profile.gba => 1.5,
            Profile.ds => 256 / 384,
            Profile.three => values[1].toDouble(),
            _ => 4 / 3,
          };
        });
      }
    } on PlatformException catch (e) {
      if (mounted) {
        setState(() => error = e.message ?? 'Error al abrir el juego');
      }
    }
  }

  @override
  void dispose() {
    room.operate = null;
    room.inputTick.removeListener(send);
    room.removeListener(send);
    device.invokeMethod<void>('stop');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) room.play(false);
    },
    child: ColoredBox(
      color: Colors.black,
      child: Stack(
        alignment: Alignment.center,
        fit: StackFit.expand,
        children: [
          if (error == null)
            Center(
              child: texture == null
                  ? const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 18),
                        Text('Preparando el juego…'),
                        Text(
                          'La primera vez se descarga y verifica el núcleo de Libretro.',
                        ),
                      ],
                    )
                  : AspectRatio(
                      aspectRatio: ratio,
                      child: Texture(
                        textureId: texture!,
                        filterQuality: FilterQuality.none,
                      ),
                    ),
            ),
          if (room.paused && waiting != true)
            const Center(
              child: Chip(
                avatar: Icon(Icons.pause),
                label: Text('En pausa · J1 puede reanudar'),
              ),
            ),
          if (waiting == true || error != null)
            ColoredBox(
              color: ink.withAlpha(225),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Brand(),
                    const SizedBox(height: 24),
                    Text(
                      error ?? 'Juego en pausa · Vincula el mando J1',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (error == null) ...[
                      Text(
                        room.pin,
                        style: const TextStyle(
                          fontSize: 46,
                          fontWeight: FontWeight.w900,
                          color: mint,
                          letterSpacing: 6,
                        ),
                      ),
                      Text(widget.ip),
                    ],
                    const SizedBox(height: 18),
                    TextButton(
                      autofocus: true,
                      onPressed: () => room.play(false),
                      child: const Text('Volver a la sala'),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
