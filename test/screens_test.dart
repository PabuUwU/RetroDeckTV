import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:retrodecktv/pad.dart';
import 'package:retrodecktv/options.dart';
import 'package:retrodecktv/session.dart';
import 'package:retrodecktv/style.dart';
import 'package:retrodecktv/tv.dart';

void main() {
  testWidgets(
    'Cada botón tiene un centro accesible con tamaño máximo, voz y ritmo',
    (tester) async {
      const channel = MethodChannel('retrodeck/device');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final pulses = <int>[];
      final spoken = <String>[];
      messenger.setMockMethodCallHandler(channel, (c) async {
        if (c.method == 'pulse') pulses.add(c.arguments);
        if (c.method == 'speak') spoken.add(c.arguments);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      for (final profile in Profile.values) {
        final events = <int>[];
        final prefs = LayoutPrefs()
          ..size = 1.08
          ..swap = true
          ..voice = true
          ..reach = 1
          ..vertical = 1;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PadSurface(
                profile: profile,
                prefs: prefs,
                onInput: events.add,
              ),
            ),
          ),
        );
        for (final key in profile.buttons) {
          final finder = find.byKey(ValueKey(key));
          if (finder.evaluate().isEmpty) continue;
          final start = events.length;
          await tester.tapAt(tester.getCenter(finder));
          expect(events.skip(start), [
            key.bit,
            0,
          ], reason: '${profile.label} ${key.label}');
          expect(pulses.last, key.index);
          expect(spoken.length, pulses.length);
        }
      }
    },
  );
  testWidgets(
    'Vibración al pulsar y deslizar, sin repetición al mantener o soltar',
    (tester) async {
      final feedback = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          feedback.add(call.arguments as String);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      Future<void> build(bool enabled) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PadSurface(
              profile: Profile.snes,
              onInput: (_) {},
              haptics: enabled,
            ),
          ),
        ),
      );
      await build(true);
      Offset key(Keypad button) =>
          tester.getCenter(find.byKey(ValueKey(button)));
      final press = await tester.startGesture(key(Keypad.b));
      await press.moveBy(const Offset(1, 0));
      await tester.pump(const Duration(milliseconds: 500));
      await press.up();
      expect(feedback, ['HapticFeedbackType.mediumImpact']);
      final direction = await tester.startGesture(key(Keypad.right));
      await direction.moveTo(key(Keypad.up));
      await direction.up();
      expect(feedback.last, 'HapticFeedbackType.lightImpact');
      expect(feedback.length, 3);
      await build(false);
      await tester.tapAt(key(Keypad.a));
      expect(feedback.length, 3);
    },
  );
  testWidgets('Todos los perfiles muestran los controles correspondientes', (
    tester,
  ) async {
    for (final p in Profile.values) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PadSurface(profile: p, onInput: (_) {}),
          ),
        ),
      );
      for (final k in p.buttons) {
        if (p == Profile.n64 && (k == Keypad.x || k == Keypad.y)) continue;
        expect(find.byKey(ValueKey(k)), findsOneWidget, reason: p.label);
      }
    }
  });
  testWidgets('Cruceta diagonal, multitáctil, arrastre y cancelación', (
    tester,
  ) async {
    final events = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PadSurface(profile: Profile.snes, onInput: events.add),
        ),
      ),
    );
    Offset key(Keypad button) => tester.getCenter(find.byKey(ValueKey(button)));
    final left = await tester.startGesture(key(Keypad.left), pointer: 1);
    expect(events.last, Keypad.left.bit);
    final right = await tester.startGesture(key(Keypad.x), pointer: 2);
    expect(events.last, Keypad.left.bit | Keypad.x.bit);
    await left.moveTo((key(Keypad.left) + key(Keypad.up)) / 2);
    expect(events.last, Keypad.left.bit | Keypad.up.bit | Keypad.x.bit);
    await left.cancel();
    expect(events.last, Keypad.x.bit);
    await right.moveTo(key(Keypad.a));
    expect(events.last, Keypad.a.bit);
    await right.up();
    expect(events.last, 0);
  });
  testWidgets('La TV muestra las ocho plazas y el indicador de cada tecla', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: deckTheme(),
        home: Scaffold(
          body: RoomView(
            ips: const ['192.168.0.1'],
            pin: '096231',
            profile: Profile.snes,
            held: [Keypad.a.bit, 0, 0, null, null, null, null, null],
            select: (_) {},
          ),
        ),
      ),
    );
    expect(find.text('096 231'), findsOneWidget);
    expect(find.text('Administrador'), findsOneWidget);
    expect(find.text('X'), findsNWidgets(3));
    expect(find.text('Mando disponible'), findsNWidgets(5));
    expect(find.text('J8'), findsOneWidget);
  });
}
