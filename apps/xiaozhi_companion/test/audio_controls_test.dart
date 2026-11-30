import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xiaozhi_companion/services/conversation_session.dart';
import 'package:xiaozhi_companion/widgets/audio_controls_dialog.dart';

void main() {
  testWidgets(
    'media volume read/write/readback and persistent P90 callback on a square screen',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 320);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var systemVolume = 4;
      int? persisted;
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('xiaozhi/audio'), (
            call,
          ) async {
            calls.add(call);
            if (call.method == 'setVolume') {
              systemVolume = call.arguments['value'];
            }
            if (call.method == 'getVolume' || call.method == 'setVolume') {
              return {'value': systemVolume, 'max': 10, 'fixed': false};
            }
            return null;
          });
      final session = ConversationSession();
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AudioControlsDialog(
              session: session,
              onThresholdChanged: (v) => persisted = v,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('媒体音量  40%'), findsOneWidget);
      tester
          .widget<Slider>(find.byKey(const ValueKey('media-volume')))
          .onChanged!(7);
      await tester.pumpAndSettle();
      expect(systemVolume, 7);
      expect(find.text('媒体音量  70%'), findsOneWidget);
      tester
          .widget<Slider>(find.byKey(const ValueKey('input-threshold')))
          .onChanged!(2400);
      await tester.pump();
      expect(persisted, 2400);
      expect(session.inputThreshold, 2400);
      expect(session.effectiveContinueP90, 1800);
      systemVolume = 2;
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(find.text('媒体音量  20%'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
