import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'game.dart';

const repository = 'https://github.com/PabuUwU/RetroDeckTV';

bool newerVersion(String current, String latest) {
  final a = current.split('.').map(int.tryParse).toList();
  final b = latest.split('.').map(int.tryParse).toList();
  if (a.length != 3 || b.length != 3 || a.contains(null) || b.contains(null)) {
    return false;
  }
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return b[i]! > a[i]!;
  }
  return false;
}

class UpdateButton extends StatelessWidget {
  const UpdateButton({super.key});
  @override
  Widget build(BuildContext context) => TextButton.icon(
    icon: const Icon(Icons.system_update_alt, size: 19),
    label: const Text('Actualizaciones'),
    onPressed: () =>
        showDialog<void>(context: context, builder: (_) => const _About()),
  );
}

class _About extends StatefulWidget {
  const _About();
  @override
  State<_About> createState() => _AboutState();
}

class _AboutState extends State<_About> {
  String version = '',
      message = 'Consulta la última versión en GitHub.',
      next = '';
  bool busy = false;
  @override
  void initState() {
    super.initState();
    request('version');
  }

  Future<void> request(String operation) async {
    setState(() => busy = true);
    try {
      final result = (await device.invokeMethod<String>('update', operation))!;
      if (!mounted) return;
      if (operation == 'version') {
        version = result;
      } else if (operation == 'check') {
        next = newerVersion(version, result) ? result : '';
        message = next.isEmpty
            ? 'Estás al día.'
            : 'Versión $next disponible. Android pedirá confirmación.';
      } else {
        message = 'Confirma la instalación en Android.';
      }
    } on PlatformException catch (e) {
      message = e.message ?? 'No se pudo actualizar.';
      next = '';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text('RetroDeck TV  $version'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('RetroDeck TV by PabuUwU — $repository'),
        const Text('Downloader · 6109107'),
        const SizedBox(height: 14),
        if (busy) const LinearProgressIndicator() else Text(message),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () async {
          final notices = await Future.wait(
            ['LICENSE', 'THIRD_PARTY.md'].map((s) => rootBundle.loadString(s)),
          );
          if (context.mounted) {
            showLicensePage(
              context: context,
              applicationName: 'RetroDeck TV',
              applicationVersion: version,
              applicationLegalese: notices.join('\n\n'),
            );
          }
        },
        child: const Text('Licencias'),
      ),
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Cerrar'),
      ),
      FilledButton(
        autofocus: true,
        onPressed: () {
          if (!busy) request(next.isEmpty ? 'check' : next);
        },
        child: Text(
          next.isEmpty ? 'Buscar actualización' : 'Descargar e instalar',
        ),
      ),
    ],
  );
}
