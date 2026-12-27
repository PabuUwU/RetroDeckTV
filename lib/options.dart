import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'game.dart';
import 'session.dart';
import 'style.dart';

class LayoutPrefs {
  double size = 1, reach = 0.2, vertical = 0;
  bool swap = false, voice = false, rhythm = true;
  static Future<LayoutPrefs> read(Profile p) async {
    final raw = await device.invokeMethod<String>('controls', {'key': p.name});
    final result = LayoutPrefs();
    if (raw != null) {
      final data = jsonDecode(raw);
      result.size = data['size'].toDouble();
      result.reach = data['reach'].toDouble();
      result.vertical = data['vertical'].toDouble();
      result.swap = data['swap'];
      result.voice = data['voice'];
      result.rhythm = data['rhythm'];
    }
    return result;
  }

  Future<void> write(Profile p) async {
    await device.invokeMethod<String>('controls', {
      'key': p.name,
      'value': jsonEncode({
        'size': size,
        'reach': reach,
        'vertical': vertical,
        'swap': swap,
        'voice': voice,
        'rhythm': rhythm,
      }),
    });
  }
}

Future<void> configure(
  BuildContext context,
  LayoutPrefs prefs,
  Profile profile,
  VoidCallback preview,
) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, refresh) {
        void update(VoidCallback fn) {
          refresh(fn);
          preview();
        }

        Widget slider(
          String label,
          double value,
          double min,
          double max,
          ValueChanged<double> change,
        ) => Row(
          children: [
            SizedBox(width: 130, child: Text(label)),
            Expanded(
              child: Slider(
                value: value,
                min: min,
                max: max,
                onChanged: (n) => update(() => change(n)),
                onChangeEnd: (_) => HapticFeedback.selectionClick(),
              ),
            ),
          ],
        );
        return SafeArea(
          child: FractionallySizedBox(
            heightFactor: .78,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Controles · ${profile.label}',
                        style: Theme.of(ctx).textTheme.titleLarge,
                      ),
                    ),
                    TextButton(
                      onPressed: () => update(() {
                        prefs.size = 1;
                        prefs.reach = .2;
                        prefs.vertical = 0;
                        prefs.swap = false;
                      }),
                      child: const Text('Restablecer posición'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Listo'),
                    ),
                  ],
                ),
                slider('Tamaño', prefs.size, .76, 1.08, (n) => prefs.size = n),
                slider(
                  'Hacia el centro',
                  prefs.reach,
                  0,
                  1,
                  (n) => prefs.reach = n,
                ),
                slider(
                  'Altura',
                  prefs.vertical,
                  -1,
                  1,
                  (n) => prefs.vertical = n,
                ),
                SwitchListTile(
                  title: const Text('Intercambiar A y B'),
                  value: prefs.swap,
                  onChanged: (v) => update(() => prefs.swap = v),
                ),
                SwitchListTile(
                  title: const Text('Vibración por botón'),
                  subtitle: const Text(
                    'A · un toque   B · dos cortos   X · uno largo   Y · largo y corto',
                  ),
                  value: prefs.rhythm,
                  onChanged: (v) => update(() => prefs.rhythm = v),
                ),
                SwitchListTile(
                  title: const Text('Decir el nombre de cada botón'),
                  subtitle: const Text(
                    'Usa una voz local en español del teléfono.',
                  ),
                  value: prefs.voice,
                  onChanged: (v) {
                    update(() => prefs.voice = v);
                    if (v) device.invokeMethod<void>('speak', 'Guía activada');
                  },
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  await prefs.write(profile);
}

Future<String?> gameMenu(BuildContext context, PadLink link) {
  final items = <String, (IconData, String)>{
    if (link.player == 1 && link.playing) ...{
      if (link.paused)
        'resume': (Icons.play_arrow, 'Reanudar')
      else
        'pause': (Icons.pause, 'Pausar'),
      'reset': (Icons.restart_alt, 'Reiniciar'),
      'save': (Icons.save_outlined, 'Guardar estado'),
      'load': (Icons.history, 'Cargar estado'),
      'auto': (Icons.restore, 'Cargar automático'),
      'cheats': (Icons.bolt, 'Trucos'),
      'export': (Icons.upload_file, 'Exportar estado manual'),
      'import': (Icons.download, 'Importar guardado'),
    },
    'settings': (Icons.tune, 'Ajustes de control'),
    'cache': (Icons.cleaning_services_outlined, 'Administrar caché'),
    if (link.player == 1 && link.playing)
      'exit': (Icons.exit_to_app, 'Salir del juego'),
  };
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: Wrap(
          alignment: WrapAlignment.center,
          children: [
            for (final e in items.entries)
              SizedBox(
                width: 205,
                height: 55,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    alignment: Alignment.centerLeft,
                    foregroundColor: e.key == 'exit' ? coral : mint,
                  ),
                  onPressed: () => Navigator.pop(ctx, e.key),
                  icon: Icon(e.value.$1),
                  label: Text(e.value.$2),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

Future<String?> operate(BuildContext context, PadLink link, String op) async {
  Future<bool> confirm(String question, String label) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(question),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(label),
            ),
          ],
        ),
      ) ??
      false;
  if (op == 'cache') {
    final size = await device.invokeMethod<int>('cache', false) ?? 0;
    if (!context.mounted ||
        !await confirm(
          'Temporales del móvil · ${(size / 1048576).toStringAsFixed(2)} MB\nSe conservan juegos y partidas.',
          'Limpiar',
        )) {
      return null;
    }
    await device.invokeMethod('cache', true);
    PaintingBinding.instance.imageCache.clear();
    return 'Caché del móvil limpia';
  }
  if (op == 'exit') {
    link.play(false);
    return null;
  }
  if (op == 'cheats') {
    String code = '';
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Trucos · un código activo'),
        content: TextField(
          autofocus: true,
          maxLength: 96,
          decoration: const InputDecoration(
            hintText: 'Código compatible con el núcleo',
          ),
          onChanged: (v) => code = v.trim(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'clear'),
            child: const Text('Desactivar'),
          ),
          FilledButton(
            onPressed: () {
              if (code.isNotEmpty) Navigator.pop(ctx, 'cheat:$code');
            },
            child: const Text('Aplicar'),
          ),
        ],
      ),
    );
    if (value == null) return null;
    return link.action(value);
  }
  if ({'load', 'auto', 'reset', 'import'}.contains(op) &&
      !await confirm('¿Reemplazar el progreso actual?', 'Continuar')) {
    return null;
  }
  if (op != 'export' && op != 'import') return link.action(op);
  final exporting = op == 'export';
  final id = link.selected!;
  final resume = !link.paused;
  final tmp = File((await device.invokeMethod<String>('exchange'))!);
  if (resume) await link.action('pause');
  try {
    if (exporting) {
      await tmp.writeAsBytes(await link.remote!.snapshot(id));
    }
    final ok = await link.withPicker(
      () => device.invokeMethod<bool>(
        'document',
        exporting ? '${link.game}.rds' : null,
      ),
    );
    if (ok != true) return null;
    if (exporting) return 'Estado manual exportado';
    if (link.selected != id) throw const FormatException('Cambió el juego');
    await link.remote!.snapshot(id, upload: tmp);
    return await link.action('import');
  } finally {
    if (await tmp.exists()) await tmp.delete();
    if (resume && link.connected && link.playing && link.paused) {
      await link.action('resume');
    }
  }
}
