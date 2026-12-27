import 'updates.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'pad.dart';
import 'session.dart';
import 'style.dart';
import 'tv.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const device = MethodChannel('retrodeck/device');
  final tv = await device.invokeMethod<bool>('isTv') ?? false;
  runApp(DeckApp(tv: tv));
}

class DeckApp extends StatelessWidget {
  const DeckApp({super.key, required this.tv});
  final bool tv;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'RetroDeck TV',
    theme: deckTheme(),
    debugShowCheckedModeBanner: false,
    home: tv ? const TvScreen() : const JoinScreen(),
  );
}

class JoinScreen extends StatefulWidget {
  const JoinScreen({super.key});
  @override
  State<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends State<JoinScreen> {
  final ip = TextEditingController();
  final pin = TextEditingController();
  final codeFocus = FocusNode();
  bool busy = false;
  bool searching = false;
  String? message;

  @override
  void initState() {
    super.initState();
    search(automatic: true);
  }

  Future<void> search({bool automatic = false}) async {
    setState(() {
      searching = true;
      message = null;
    });
    try {
      final found = await discover();
      if (!mounted || busy || (automatic && ip.text.isNotEmpty)) return;
      if (found.length == 1) {
        ip.text = found.single;
        if (ip.text == '127.0.0.1') {
          message = 'TV por USB detectada. Usa el PIN actual de la sala.';
        }
      } else if (found.isNotEmpty) {
        final selected = await showDialog<String>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('Elige tu TV'),
            children: [
              for (final addr in found)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, addr),
                  child: Text(addr),
                ),
            ],
          ),
        );
        if (mounted && selected != null) ip.text = selected;
      } else if (!automatic) {
        message = 'No encontré la TV. Escribe la IP que aparece en la sala.';
      }
    } catch (_) {
      if (!automatic) {
        message = 'Escribe la dirección IP de la TV para conectar.';
      }
    } finally {
      if (mounted) setState(() => searching = false);
    }
  }

  Future<void> connect() async {
    if (busy) return;
    if (!localAddress(ip.text.trim()) || pin.text.length != 6) {
      setState(() => message = 'Revisa la IP y escribe los 6 dígitos del PIN.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      message = null;
    });
    try {
      if (ip.text.trim() == '10.0.2.15' && await hasBridge()) {
        ip.text = '127.0.0.1';
      }
      final link = await PadLink.join(ip.text.trim(), pin.text);
      if (!mounted) {
        link.dispose();
        return;
      }
      pin.clear();
      final lost = await Navigator.of(
        context,
      ).push<bool>(MaterialPageRoute(builder: (_) => PadScreen(link: link)));
      if (lost == true) {
        message = 'La sala se desconectó. Vuelve a vincular el mando.';
      }
    } on FormatException catch (e) {
      message = e.message;
    } catch (_) {
      message = 'No se pudo conectar. Revisa la IP y la red de la TV.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    ip.dispose();
    pin.dispose();
    codeFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final art = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Brand(),
        SizedBox(
          height: (MediaQuery.sizeOf(context).height * .26).clamp(125, 250),
          child: const Sunset(),
        ),
      ],
    );
    final form = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 26),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Conecta tu mando',
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w900,
              letterSpacing: -1,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Usa la misma red que tu TV e introduce el PIN de la sala.',
            style: TextStyle(color: muted, fontSize: 16),
          ),
          const SizedBox(height: 24),
          TextField(
            controller: ip,
            enabled: !busy,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              LengthLimitingTextInputFormatter(15),
            ],
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => codeFocus.requestFocus(),
            decoration: InputDecoration(
              labelText: 'Dirección IP de la TV',
              prefixIcon: const Icon(Icons.tv_rounded),
              suffixIcon: searching
                  ? const Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : IconButton(
                      tooltip: 'Buscar televisores',
                      onPressed: busy ? null : search,
                      icon: const Icon(Icons.wifi_find, color: mint),
                    ),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: pin,
            focusNode: codeFocus,
            enabled: !busy,
            keyboardType: TextInputType.number,
            onSubmitted: (_) => connect(),
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            style: const TextStyle(
              letterSpacing: 6,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
            decoration: const InputDecoration(
              labelText: 'PIN de 6 dígitos',
              prefixIcon: Icon(Icons.dialpad_rounded),
            ),
          ),
          if (message != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                message!,
                style: TextStyle(
                  color: message!.startsWith('TV por USB') ? mint : mango,
                ),
              ),
            ),
          const SizedBox(height: 22),
          FilledButton.icon(
            onPressed: busy ? null : connect,
            label: Text(busy ? 'Conectando…' : 'Vincular mando'),
            icon: const Icon(Icons.sports_esports),
          ),
          const SizedBox(height: 12),
          const UpdateButton(),
          TextButton.icon(
            onPressed: busy
                ? null
                : () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const TvScreen()),
                  ),
            icon: const Icon(Icons.connected_tv),
            label: const Text('Usar este dispositivo como TV'),
          ),
        ],
      ),
    );
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: MediaQuery.sizeOf(context).width >= 720
                ? ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 950),
                    child: Row(
                      children: [
                        Expanded(child: art),
                        Expanded(child: form),
                      ],
                    ),
                  )
                : ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: Column(children: [art, form]),
                  ),
          ),
        ),
      ),
    );
  }
}
