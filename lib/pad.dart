import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:math' as math;
import 'options.dart';
import 'session.dart';
import 'style.dart';
import 'tv.dart';
import 'library_view.dart';

class PadScreen extends StatefulWidget {
  const PadScreen({super.key, required this.link});
  final PadLink link;

  @override
  State<PadScreen> createState() => _PadScreenState();
}

class _PadScreenState extends State<PadScreen> {
  PadLink get link => widget.link;
  bool haptics = true;
  LayoutPrefs prefs = LayoutPrefs();
  Profile? current;
  bool busy = false;
  Future<void> readLayout() async {
    final target = current = link.profile;
    final data = await LayoutPrefs.read(target);
    if (mounted && link.profile == target) setState(() => prefs = data);
  }

  Future<void> menu() async {
    final op = await gameMenu(context, link);
    if (!mounted || op == null) return;
    if (op == 'settings') {
      await configure(context, prefs, link.profile, () {
        if (mounted) setState(() {});
      });
      return;
    }
    setState(() => busy = true);
    String? note;
    try {
      note = await operate(context, link, op);
    } on FormatException catch (e) {
      note = e.message;
    } on PlatformException catch (e) {
      note = e.message;
    } catch (_) {
      note = 'Revisa la conexión y el archivo de guardado.';
    }
    if (!mounted) return;
    setState(() => busy = false);
    if (note != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(note), duration: const Duration(seconds: 2)),
        );
    }
  }

  static const device = MethodChannel('retrodeck/device');

  void toggleFeedback() {
    setState(() => haptics = !haptics);
    device.invokeMethod<void>('haptics', haptics);
    if (haptics) HapticFeedback.mediumImpact();
  }

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations(horizontal);
    readLayout();
    link.addListener(_changed);
    device.invokeMethod<bool>('haptics').then((value) {
      if (mounted && value != null) setState(() => haptics = value);
    });
    const MethodChannel('retrodeck/device').invokeMethod<void>('awake', true);
  }

  Future<void> library() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => LibraryView(link: link)),
    );
    if (!mounted) return;
    if (!link.connected) {
      Navigator.pop(context, true);
      return;
    }
    SystemChrome.setPreferredOrientations(horizontal);
  }

  void _changed() {
    if (current != link.profile) readLayout();
    if (!link.connected) {
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.pop(context, true);
      }
    } else {
      setState(() {});
    }
  }

  @override
  void dispose() {
    link.removeListener(_changed);
    const MethodChannel('retrodeck/device').invokeMethod<void>('awake', false);
    link.dispose();
    SystemChrome.setPreferredOrientations([]);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = accents[link.player - 1];
    final ports = switch (link.profile) {
      Profile.n64 || Profile.nes => 4,
      Profile.snes => 8,
      _ => 1,
    };
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    tooltip: 'Desconectar',
                    icon: const Icon(Icons.close),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.sports_esports, color: color),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      link.player == 1
                          ? 'J1  ·  Administrador'
                          : link.player > ports && link.playing
                          ? 'J${link.player} · En espera · ${link.profile.label} admite hasta $ports'
                          : 'J${link.player}  ·  Conectado',
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w800,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: haptics
                        ? 'Desactivar vibración'
                        : 'Activar vibración',
                    onPressed: toggleFeedback,
                    icon: Icon(
                      haptics ? Icons.vibration : Icons.mobile_off,
                      color: haptics ? mint : muted,
                    ),
                  ),
                  if (link.player == 1 && link.playing)
                    IconButton(
                      onPressed: busy
                          ? null
                          : () async {
                              try {
                                await link.action(
                                  link.paused ? 'resume' : 'pause',
                                );
                              } catch (_) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'No se pudo cambiar la pausa',
                                      ),
                                    ),
                                  );
                                }
                              }
                            },
                      tooltip: link.paused ? 'Reanudar' : 'Pausar',
                      icon: Icon(
                        link.paused ? Icons.play_arrow : Icons.pause,
                        color: mint,
                      ),
                    ),
                  if (link.player == 1 && !link.playing && link.remote != null)
                    TextButton.icon(
                      onPressed: library,
                      icon: const Icon(Icons.collections_bookmark),
                      label: const Text('Biblioteca'),
                    ),
                  if (link.player == 1 && link.game != null && !link.playing)
                    TextButton.icon(
                      onPressed: () => link.play(true),
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Jugar'),
                    ),
                  if (link.player == 1 && !link.playing && link.game == null)
                    for (final profile in [Profile.nes, Profile.snes])
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: ProfileButton(
                          mode: profile,
                          selected: link.profile == profile,
                          onPressed: () => link.select(profile),
                        ),
                      )
                  else
                    Text(link.profile.label, style: small),
                  IconButton(
                    tooltip: 'Opciones',
                    icon: busy
                        ? const CircularProgressIndicator()
                        : const Icon(Icons.menu),
                    onPressed: busy ? null : menu,
                  ),
                ],
              ),
            ),
            Expanded(
              child: PadSurface(
                key: ValueKey((link.profile, link.playing)),
                profile: link.profile,
                onInput: link.press,
                onPen: link.touch,
                haptics: haptics,
                prefs: prefs,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PadSurface extends StatefulWidget {
  const PadSurface({
    super.key,
    required this.profile,
    required this.onInput,
    this.onPen,
    this.haptics = true,
    this.prefs,
  });
  final LayoutPrefs? prefs;
  final bool haptics;
  final ValueChanged<int>? onPen;
  final Profile profile;
  final ValueChanged<int> onInput;
  @override
  State<PadSurface> createState() => _PadSurfaceState();
}

class _PadSurfaceState extends State<PadSurface> with WidgetsBindingObserver {
  final pointers = <int, int>{};
  int pressed = 0;
  int? stylus;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      pointers.clear();
      stylus = null;
      widget.onPen?.call(0);
      _emit();
    }
  }

  void _emit() {
    final mask = pointers.values.fold(0, (a, b) => a | b);
    if (pressed == mask) return;
    final added = mask & ~pressed;
    setState(() => pressed = mask);
    widget.onInput(mask);
    if (added == 0) return;
    if (widget.prefs?.voice == true) {
      final words = Keypad.values
          .where((k) => mask & k.bit != 0)
          .map(
            (k) => switch (k) {
              Keypad.up => 'arriba',
              Keypad.down => 'abajo',
              Keypad.left => 'izquierda',
              Keypad.right => 'derecha',
              Keypad.cUp => 'ce arriba',
              Keypad.cDown => 'ce abajo',
              Keypad.cLeft => 'ce izquierda',
              Keypad.cRight => 'ce derecha',
              Keypad.select when widget.profile == Profile.n64 => 'zeta',
              _ => k.label,
            },
          );
      _PadScreenState.device.invokeMethod<void>('speak', words.join(', '));
    }
    if (widget.haptics && widget.prefs?.rhythm == true) {
      _PadScreenState.device.invokeMethod<void>('pulse', added.bitLength - 1);
    } else if (widget.haptics) {
      if (added & 0xff0 != 0) {
        HapticFeedback.mediumImpact();
      } else {
        HapticFeedback.lightImpact();
      }
    }
  }

  void _lift(PointerEvent e) {
    if (stylus == e.pointer) {
      stylus = null;
      widget.onPen?.call(0);
    }
    pointers.remove(e.pointer);
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    final n64 = widget.profile == Profile.n64;
    final dual =
        widget.profile == Profile.ds || widget.profile == Profile.three;
    final extended = widget.profile == Profile.snes || dual;
    return LayoutBuilder(
      builder: (context, box) {
        final prefs = widget.prefs;
        final w = math.max(760.0, 294 * box.maxWidth / box.maxHeight);
        final inset = ((w - 760) / 2 + 22) * (prefs?.reach ?? .2) - 16;
        final dy = (prefs?.vertical ?? 0) * (extended || n64 ? 10 : 28);
        final size = prefs?.size ?? 1;
        final tablet = Rect.fromLTWH(w / 2 - 96, 16, 192, 144);
        final cross = Offset(138 + inset, 160 - dy.clamp(-14, 14));
        final scale = math.min(size, 1.0);
        const directions = {
          Keypad.up: Offset(0, -68),
          Keypad.down: Offset(0, 68),
          Keypad.left: Offset(-68, 0),
          Keypad.right: Offset(68, 0),
        };
        final base = {
          Keypad.select: const Offset(323, 245),
          Keypad.start: const Offset(437, 245),
          if (extended || n64 || widget.profile == Profile.gba) ...{
            Keypad.l: const Offset(120, 25),
            Keypad.r: const Offset(585, 25),
          },
          if (n64) ...{
            Keypad.b: const Offset(524, 168),
            Keypad.a: const Offset(575, 239),
            Keypad.cUp: const Offset(652, 88),
            Keypad.cDown: const Offset(652, 204),
            Keypad.cLeft: const Offset(594, 146),
            Keypad.cRight: const Offset(710, 146),
          } else if (extended) ...{
            Keypad.y: const Offset(540, 163),
            Keypad.x: const Offset(613, 96),
            Keypad.b: const Offset(613, 231),
            Keypad.a: const Offset(686, 163),
          } else ...{
            Keypad.b: const Offset(561, 194),
            Keypad.a: const Offset(676, 135),
          },
        };
        final centers = <Keypad, Offset>{};
        for (final e in base.entries) {
          final k = e.key;
          final middle = k == Keypad.start || k == Keypad.select;
          final left = k == Keypad.l;
          final key = prefs?.swap == true && (k == Keypad.a || k == Keypad.b)
              ? (k == Keypad.a ? Keypad.b : Keypad.a)
              : k;
          final delta = middle
              ? (w - 760) / 2
              : left
              ? inset
              : w - 760 - inset;
          final y = k == Keypad.l || k == Keypad.r ? 0.0 : dy;
          centers[key] = e.value + Offset(delta, -y);
        }
        double width(Keypad key) =>
            size *
            switch (key) {
              Keypad.l || Keypad.r => 134,
              Keypad.start || Keypad.select => 82,
              _ =>
                n64
                    ? (key.index >= 12 ? 54 : 76)
                    : extended
                    ? 88
                    : 108,
            };
        double height(Keypad key) => switch (key) {
          Keypad.l || Keypad.r => 40,
          Keypad.start || Keypad.select => 42,
          _ => width(key),
        };
        void touch(PointerEvent e) {
          final pos = e.localPosition;
          if (dual &&
              (stylus == e.pointer ||
                  (tablet.contains(pos) && stylus == null))) {
            if (pointers.remove(e.pointer) != null) _emit();
            stylus = e.pointer;
            final x = ((pos.dx - tablet.left) / tablet.width * 32767)
                .round()
                .clamp(1, 32767);
            final y =
                ((pos.dy - tablet.top) / tablet.height * 16383).round().clamp(
                  0,
                  16383,
                ) +
                16384;
            widget.onPen?.call(x | (y << 15));
            return;
          }
          final d = (pos - cross) / scale;
          var mask = 0;
          if (d.dx.abs() < 112 && d.dy.abs() < 112 && pos.dy >= 48) {
            if (d.dx.abs() > math.max(18, d.dy.abs() * .46)) {
              mask |= (d.dx < 0 ? Keypad.left : Keypad.right).bit;
            }
            if (d.dy.abs() > math.max(18, d.dx.abs() * .46)) {
              mask |= (d.dy < 0 ? Keypad.up : Keypad.down).bit;
            }
          } else {
            var nearest = double.infinity;
            for (final entry in centers.entries) {
              final key = entry.key;
              if (Rect.fromCenter(
                center: entry.value,
                width: width(key) + 14,
                height: height(key) + 10,
              ).contains(pos)) {
                final distance = (pos - entry.value).distanceSquared;
                if (distance < nearest) {
                  nearest = distance;
                  mask = key.bit;
                }
              }
            }
          }
          pointers[e.pointer] = mask;
          _emit();
        }

        return Center(
          child: FittedBox(
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: touch,
              onPointerMove: touch,
              onPointerCancel: _lift,
              onPointerUp: _lift,
              child: SizedBox(
                width: w,
                height: 294,
                child: Stack(
                  children: [
                    if (dual)
                      Positioned.fromRect(
                        rect: tablet,
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: surface,
                            border: Border.all(color: line),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text('PANTALLA TÁCTIL', style: small),
                        ),
                      ),
                    if (!dual)
                      Positioned(
                        top: 86,
                        left: w / 2 - 100,
                        right: w / 2 - 100,
                        child: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Brand(),
                        ),
                      ),
                    if (!dual)
                      Positioned(
                        top: 125,
                        left: w / 2 - 100,
                        right: w / 2 - 100,
                        child: Text(
                          widget.profile.label,
                          textAlign: TextAlign.center,
                          style: small.copyWith(color: muted, letterSpacing: 5),
                        ),
                      ),
                    Positioned.fromRect(
                      rect: Rect.fromCircle(center: cross, radius: 116 * scale),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: surface,
                          border: Border.all(color: line, width: 2),
                        ),
                      ),
                    ),
                    Positioned.fromRect(
                      rect: Rect.fromCircle(center: cross, radius: 42 * scale),
                      child: const ColoredBox(color: line),
                    ),
                    for (final entry in directions.entries)
                      Positioned.fromRect(
                        rect: Rect.fromCircle(
                          center: cross + entry.value * scale,
                          radius: 36 * scale,
                        ),
                        child: _Button(
                          button: entry.key,
                          down: pressed & entry.key.bit != 0,
                          arrow: true,
                        ),
                      ),
                    for (final entry in centers.entries)
                      Positioned.fromRect(
                        rect: Rect.fromCenter(
                          center: entry.value,
                          width: width(entry.key),
                          height: height(entry.key),
                        ),
                        child: _Button(
                          button: entry.key,
                          label: n64 && entry.key == Keypad.select ? "Z" : null,
                          down: pressed & entry.key.bit != 0,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Button extends StatelessWidget {
  const _Button({
    required this.button,
    required this.down,
    this.arrow = false,
    this.label,
  });
  final String? label;
  final Keypad button;
  final bool down, arrow;
  @override
  Widget build(BuildContext context) {
    final color = switch (button) {
      Keypad.a => coral,
      Keypad.b => mango,
      Keypad.x => violet,
      Keypad.y => mint,
      _ => line,
    };
    return Container(
      key: ValueKey(button),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: down ? Colors.white : color,
        borderRadius: BorderRadius.circular(arrow ? 12 : 60),
        boxShadow: [
          BoxShadow(
            color: down ? mint.withAlpha(100) : color.withValues(alpha: .45),
            offset: Offset(0, down ? 0 : 5),
            blurRadius: down ? 22 : 0,
          ),
        ],
      ),
      child: Text(
        label ?? button.label,
        style: TextStyle(
          fontSize: button.label.length > 1
              ? 14
              : button == Keypad.l || button == Keypad.r
              ? 20
              : 34,
          fontWeight: FontWeight.w900,
          color: color == line && !down ? Colors.white : ink,
        ),
      ),
    );
  }
}
