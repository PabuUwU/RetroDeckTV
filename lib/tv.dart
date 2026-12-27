import 'updates.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'session.dart';
import 'catalog.dart';
import 'style.dart';
import 'game.dart';

const horizontal = [
  DeviceOrientation.landscapeLeft,
  DeviceOrientation.landscapeRight,
];

class TvScreen extends StatefulWidget {
  const TvScreen({super.key});

  @override
  State<TvScreen> createState() => _TvScreenState();
}

class _TvScreenState extends State<TvScreen> {
  Room? room;
  List<String> ips = [];
  String? error;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations(horizontal);
    device.invokeMethod<void>('awake', true);
    open();
  }

  Future<void> open() async {
    setState(() => error = null);
    try {
      ips = await addresses();
      if (await device.invokeMethod<bool>('emulator') == true) {
        ips = ['127.0.0.1'];
      }
      final library = Catalog(
        Directory((await device.invokeMethod<String>('directory'))!),
        is64: await device.invokeMethod<bool>('is64') ?? false,
      );
      await library.load();
      if (!mounted) return;
      if (ips.isEmpty) {
        setState(
          () => error = 'Conecta la TV a una red local para abrir la sala.',
        );
        return;
      }
      final result = await Room.open(catalog: library);
      if (result.game != null) result.select(Profile.forGame(library.current));
      if (!mounted) {
        result.dispose();
        return;
      }
      setState(() => room = result);
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'No se pudo abrir la sala. Revisa la red y vuelve a intentarlo.',
        );
      }
    }
  }

  @override
  void dispose() {
    room?.dispose();
    device.invokeMethod<void>('awake', false);
    SystemChrome.setPreferredOrientations([]);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = room;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: current != null
              ? ListenableBuilder(
                  listenable: current,
                  builder: (_, _) => current.playing
                      ? GameView(room: current, ip: ips.first)
                      : current.game != null
                      ? Shelf(room: current, ip: ips.first)
                      : RoomView(
                          ips: ips,
                          pin: current.pin,
                          profile: current.profile,
                          select: current.select,
                          held: List.generate(
                            maxPlayers,
                            (i) => current.held(i + 1),
                          ),
                        ),
                )
              : error == null
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(error!, textAlign: TextAlign.center),
                    const SizedBox(height: 18),
                    FilledButton(
                      autofocus: true,
                      onPressed: open,
                      child: const Text('Reintentar'),
                    ),
                    if (Navigator.canPop(context)) const BackButton(),
                  ],
                ),
        ),
      ),
    );
  }
}

class RoomView extends StatelessWidget {
  const RoomView({
    super.key,
    required this.ips,
    required this.pin,
    required this.held,
    required this.profile,
    required this.select,
    this.game,
    this.cover,
    this.play,
  });
  final String? game, cover;
  final VoidCallback? play;
  final List<String> ips;
  final String pin;
  final List<int?> held;
  final Profile profile;
  final ValueChanged<Profile> select;
  @override
  Widget build(BuildContext context) {
    final count = held.whereType<int>().length;
    return FittedBox(
      child: SizedBox(
        width: 960,
        height: 540,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(42, 28, 42, 32),
          child: Column(
            children: [
              Row(
                children: [
                  if (Navigator.canPop(context)) const BackButton(),
                  const Brand(),
                  const Spacer(),
                  const UpdateButton(),
                  const SizedBox(width: 20),
                  const Icon(Icons.wifi_rounded, color: mint, size: 18),
                  const SizedBox(width: 8),
                  Text('SALA LOCAL', style: small.copyWith(color: mint)),
                ],
              ),
              const Spacer(),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 390,
                    height: 410,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SizedBox(
                        width: 390,
                        child: Column(
                          children: [
                            if (game == null)
                              const SizedBox(height: 190, child: Sunset())
                            else
                              SizedBox(
                                height: 190,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (cover != null)
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: Image.file(
                                          File(cover!),
                                          width: 165,
                                          errorBuilder: (_, _, _) =>
                                              const Icon(Icons.videogame_asset),
                                        ),
                                      ),
                                    const SizedBox(width: 16),
                                    SizedBox(
                                      width: 185,
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'SNES',
                                            style: small.copyWith(color: mango),
                                          ),
                                          Text(
                                            game!,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 23,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                          const SizedBox(height: 10),
                                          FilledButton.icon(
                                            autofocus: true,
                                            onPressed: play,
                                            icon: const Icon(Icons.play_arrow),
                                            label: const Text('Jugar'),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            Text(
                              count == maxPlayers
                                  ? 'SALA COMPLETA'
                                  : 'PIN DE VINCULACIÓN',
                              style: small.copyWith(color: mint),
                            ),
                            Text(
                              count == maxPlayers
                                  ? '$maxPlayers / $maxPlayers'
                                  : '${pin.substring(0, 3)} ${pin.substring(3)}',
                              style: const TextStyle(
                                fontSize: 60,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 6,
                                height: 1.2,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              ips.first == '127.0.0.1'
                                  ? 'USB  ·  127.0.0.1'
                                  : 'IP  ${ips.take(2).join('   ·   ')}',
                              style: const TextStyle(
                                color: muted,
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 18),
                            Text(
                              count == maxPlayers
                                  ? 'Todos los mandos están conectados.'
                                  : ips.first == '127.0.0.1'
                                  ? 'Conecta el móvil por USB al ordenador.\nUsa el PIN actual para vincular tu mando.'
                                  : 'Abre RetroDeck TV en tu móvil y usa la misma red.\nEl PIN cambia al vincular cada mando.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 14,
                                color: muted,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const Spacer(),
                  SizedBox(
                    width: 440,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  'Prueba de mandos',
                                  style: TextStyle(
                                    fontSize: 28,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -.8,
                                  ),
                                ),
                              ),
                            ),
                            Text(
                              '$count / $maxPlayers',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: mint,
                                fontSize: 18,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 15),
                        for (int i = 0; i < held.length; i += 2)
                          Row(
                            children: [
                              for (int j = i; j < i + 2 && j < held.length; j++)
                                Expanded(
                                  child: FittedBox(
                                    child: SizedBox(
                                      width: 405,
                                      child: _Slot(
                                        index: j,
                                        keys: held[j],
                                        profile: profile,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Text('PERFIL', style: small.copyWith(color: muted)),
                            const Spacer(),
                            for (final mode in [Profile.nes, Profile.snes])
                              Padding(
                                padding: const EdgeInsets.only(left: 10),
                                child: ProfileButton(
                                  mode: mode,
                                  selected: mode == profile,
                                  onPressed: () => select(mode),
                                  autofocus:
                                      game == null && mode == Profile.nes,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}

class ProfileButton extends StatelessWidget {
  const ProfileButton({
    super.key,
    required this.mode,
    required this.selected,
    required this.onPressed,
    this.autofocus = false,
  });
  final Profile mode;
  final bool selected, autofocus;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => TextButton(
    autofocus: autofocus,
    style: ButtonStyle(
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 18),
      ),
      side: WidgetStateProperty.resolveWith(
        (s) => BorderSide(
          color: s.contains(WidgetState.focused) ? mango : Colors.transparent,
          width: 3,
        ),
      ),
      foregroundColor: WidgetStatePropertyAll(selected ? ink : muted),
      backgroundColor: WidgetStatePropertyAll(selected ? mint : surface),
    ),
    onPressed: onPressed,
    child: Text(
      mode.label,
      style: const TextStyle(fontWeight: FontWeight.w900),
    ),
  );
}

class _Slot extends StatelessWidget {
  const _Slot({required this.index, required this.keys, required this.profile});
  final int index;
  final int? keys;
  final Profile profile;
  @override
  Widget build(BuildContext context) {
    final joined = keys != null;
    final color = joined ? accents[index] : muted;
    return Container(
      height: 66,
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: joined ? color.withAlpha(150) : line),
      ),
      child: Row(
        children: [
          Icon(Icons.sports_esports_rounded, color: color, size: 30),
          const SizedBox(width: 10),
          Text(
            'J${index + 1}',
            style: TextStyle(
              color: color,
              fontSize: 19,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(width: 18),
          if (!joined)
            Text(
              index == 0 ? 'Esperando al administrador' : 'Mando disponible',
              style: const TextStyle(color: muted, fontSize: 15),
            )
          else
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    index == 0 ? 'Administrador' : 'Conectado',
                    style: TextStyle(color: color, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      children: [
                        for (final key in profile.buttons)
                          Container(
                            alignment: Alignment.center,
                            margin: const EdgeInsets.only(right: 4),
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            height: 22,
                            decoration: BoxDecoration(
                              color: (keys! & key.bit) != 0 ? color : line,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              key.label,
                              style: TextStyle(
                                color: (keys! & key.bit) != 0
                                    ? ink
                                    : Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class Shelf extends StatelessWidget {
  const Shelf({super.key, required this.room, required this.ip});
  final Room room;
  final String ip;
  @override
  Widget build(BuildContext context) {
    final lib = room.catalog!, game = lib.current!;
    final idx = lib.games.indexOf(game);
    void move(int step) =>
        room.choose(lib.games[(idx + step) % lib.games.length].id);
    return Focus(
      onKeyEvent: (_, event) {
        if (event is! KeyUpEvent &&
            (event.logicalKey == LogicalKeyboardKey.arrowLeft ||
                event.logicalKey == LogicalKeyboardKey.arrowRight)) {
          move(event.logicalKey == LogicalKeyboardKey.arrowLeft ? -1 : 1);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: FittedBox(
        child: SizedBox(
          width: 960,
          height: 540,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 42, vertical: 28),
            child: Column(
              children: [
                Row(
                  children: [
                    if (Navigator.canPop(context)) const BackButton(),
                    const Brand(),
                    const Spacer(),
                    const UpdateButton(),
                    const SizedBox(width: 20),
                    Text(
                      'BIBLIOTECA    ${idx + 1} / ${lib.games.length}',
                      style: small.copyWith(color: mint),
                    ),
                  ],
                ),
                const Spacer(),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 525,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(18),
                            child: Container(
                              width: 525,
                              height: 236,
                              color: surface,
                              child: lib.cover == null
                                  ? const Sunset()
                                  : Image.file(
                                      File(lib.cover!),
                                      fit: BoxFit.contain,
                                      cacheWidth: 600,
                                      errorBuilder: (_, _, _) => const Sunset(),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            '${game.star ? "★   " : ""}${game.system}',
                            style: small.copyWith(color: mango),
                          ),
                          Text(
                            game.title,
                            style: const TextStyle(
                              fontSize: 29,
                              fontWeight: FontWeight.w900,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 15),
                          Row(
                            children: [
                              IconButton(
                                tooltip: 'Anterior',
                                onPressed: () => move(-1),
                                icon: const Icon(Icons.chevron_left),
                              ),
                              Expanded(
                                child: FilledButton.icon(
                                  autofocus: true,
                                  onPressed: game.blocked
                                      ? null
                                      : () => room.play(true),
                                  icon: const Icon(Icons.play_arrow),
                                  label: Text(
                                    game.blocked
                                        ? 'Requiere Android de 64 bits'
                                        : 'Jugar',
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Siguiente',
                                onPressed: () => move(1),
                                icon: const Icon(Icons.chevron_right),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Container(
                      width: 304,
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: surface,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        children: [
                          Text(
                            room.players == maxPlayers
                                ? 'SALA COMPLETA'
                                : 'PIN PARA VINCULAR',
                            style: small.copyWith(color: mint),
                          ),
                          Text(
                            room.players == maxPlayers
                                ? '$maxPlayers / $maxPlayers'
                                : '${room.pin.substring(0, 3)} ${room.pin.substring(3)}',
                            style: const TextStyle(
                              fontSize: 44,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 4,
                            ),
                          ),
                          Text(
                            '${ip == "127.0.0.1" ? "USB" : "IP"}  $ip',
                            style: const TextStyle(color: muted, fontSize: 16),
                          ),
                          const SizedBox(height: 12),
                          const Divider(color: line),
                          for (int i = 1; i <= maxPlayers; i += 2)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  for (int j = i; j < i + 2; j++)
                                    Expanded(
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.sports_esports_rounded,
                                            size: 20,
                                            color: room.held(j) == null
                                                ? muted
                                                : accents[j - 1],
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            'J$j  ${room.held(j) == null
                                                ? "Libre"
                                                : j == 1
                                                ? "Admin"
                                                : "Listo"}',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                              color: room.held(j) == null
                                                  ? muted
                                                  : accents[j - 1],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          const Divider(color: line),
                          const SizedBox(height: 6),
                          const Text(
                            'Desde la biblioteca de J1 puedes enviar juegos y editar carátulas.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Spacer(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
