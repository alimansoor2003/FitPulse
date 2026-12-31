import 'dart:convert';
import 'dart:io';

import 'package:fitpulse/data/services/gemini_food_service.dart';
import 'package:fitpulse/features/nutrition/food_logger_sheet.dart';
import 'package:fitpulse/state/nutrition_providers.dart';
import 'package:fitpulse/state/settings_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fake_voice_recorder.dart';

http.Response _reply(String heard) => http.Response(
      jsonEncode(<String, Object?>{
        'candidates': <Object>[
          <String, Object?>{
            'content': <String, Object?>{
              'parts': <Object>[
                <String, Object?>{
                  'text': jsonEncode(<String, Object?>{
                    'heard': heard,
                    'items': <Object>[
                      <String, Object?>{
                        'name': 'Boiled eggs',
                        'mealType': 'Lunch',
                        'calories': 210,
                        'proteinG': 18,
                        'carbsG': 1,
                        'fatG': 15,
                      },
                    ],
                  }),
                },
              ],
            },
          },
        ],
      }),
      200,
      headers: <String, String>{
        'content-type': 'application/json; charset=utf-8',
      },
    );

/// The audio in a request, or null for a typed meal.
String? _audioIn(http.Request request) {
  final Map<String, dynamic> body =
      jsonDecode(request.body) as Map<String, dynamic>;
  // ignore: avoid_dynamic_calls
  return body['contents'][0]['parts'][0]['inlineData']?['data'] as String?;
}

void main() {
  // The placeholder test font is far wider than the real ones.
  setUpAll(() async {
    for (final String family in <String>['Sora', 'Cairo']) {
      final ByteData font = ByteData.sublistView(
        File('assets/fonts/$family.ttf').readAsBytesSync(),
      );
      await (FontLoader(family)..addFont(Future<ByteData>.value(font))).load();
    }
  });

  late List<http.Request> sent;

  Future<void> openMic(
    WidgetTester tester,
    FakeVoiceRecorder mic, {
    http.Response Function()? respond,
  }) async {
    sent = <http.Request>[];
    tester.view.physicalSize = const Size(384, 832);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'user_name': 'Ali',
      'onboarded': true,
      'gemini_api_key': 'test-key',
    });
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final GeminiFoodService service = GeminiFoodService(
      client: MockClient((http.Request request) async {
        sent.add(request);
        return respond?.call() ?? _reply('three eggs');
      }),
    );
    addTearDown(service.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          sharedPreferencesProvider.overrideWithValue(prefs),
          geminiFoodServiceProvider.overrideWithValue(service),
          voiceRecorderFactoryProvider.overrideWithValue(() => mic),
        ],
        child: const MaterialApp(home: Scaffold(body: FoodLoggerSheet())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Say what you ate'));
    await tester.pumpAndSettle();
  }

  testWidgets('a spoken meal is reviewed next to what was heard',
      (WidgetTester tester) async {
    final FakeVoiceRecorder mic = FakeVoiceRecorder()
      ..lastWords = FakeVoiceRecorder.sound(const Duration(seconds: 1));
    await openMic(tester, mic);
    expect(find.text('Listening'), findsOneWidget);

    mic.hear(const Duration(seconds: 4));
    await tester.pump();
    await tester.pump();
    expect(find.text('0:04 / 1:00'), findsOneWidget);
    expect(sent, isEmpty, reason: 'nothing leaves before Done');

    await tester.tap(find.text('DONE'));
    await tester.pumpAndSettle();

    expect(find.text('Review'), findsOneWidget);
    expect(find.text('Heard: "three eggs"'), findsOneWidget);
    expect(find.text('Boiled eggs'), findsOneWidget);
    // Five seconds: the second that arrived while stopping is included.
    expect(base64Decode(_audioIn(sent.single)!).length, 44 + 5 * 32000);
    expect(mic.disposed, isTrue);
    expect(tester.takeException(), isNull);

    // A misheard word can be corrected as text.
    await tester.ensureVisible(find.text('Start over'));
    await tester.tap(find.text('Start over'));
    await tester.pumpAndSettle();
    expect(find.text('three eggs'), findsOneWidget);
    expect(find.byTooltip('Clear'), findsOneWidget);
    await tester.tap(find.text('PARSE WITH AI'));
    await tester.pumpAndSettle();
    expect(_audioIn(sent.last), isNull);
  });

  testWidgets('Arabic speech is shown as it was said',
      (WidgetTester tester) async {
    final FakeVoiceRecorder mic = FakeVoiceRecorder();
    await openMic(tester, mic, respond: () => _reply('ثلاث بيضات وخبز'));
    mic.hear(const Duration(seconds: 2));
    await tester.pump();
    await tester.tap(find.text('DONE'));
    await tester.pumpAndSettle();
    expect(find.text('Heard: "ثلاث بيضات وخبز"'), findsOneWidget);
  });

  testWidgets('Try again resends the same recording',
      (WidgetTester tester) async {
    bool busy = true;
    final FakeVoiceRecorder mic = FakeVoiceRecorder();
    await openMic(
      tester,
      mic,
      respond: () => busy ? http.Response('{}', 503) : _reply('three eggs'),
    );
    mic.hear(const Duration(seconds: 2));
    await tester.pump();
    await tester.tap(find.text('DONE'));
    await tester.pumpAndSettle();
    expect(find.text("That didn't work"), findsOneWidget);

    busy = false;
    await tester.tap(find.text('TRY AGAIN'));
    await tester.pumpAndSettle();
    expect(find.text('Review'), findsOneWidget);
    expect(_audioIn(sent.last), isNotNull);
    expect(_audioIn(sent.last), _audioIn(sent.first));
  });

  testWidgets('refused microphone access explains itself',
      (WidgetTester tester) async {
    final FakeVoiceRecorder mic = FakeVoiceRecorder(allowed: false);
    await openMic(tester, mic);
    expect(find.textContaining('needs the microphone'), findsOneWidget);
    expect(find.text('PARSE WITH AI'), findsOneWidget);
    expect(mic.started, isFalse);
  });

  testWidgets('a microphone that will not start explains itself',
      (WidgetTester tester) async {
    await openMic(tester, FakeVoiceRecorder(failsToStart: true));
    expect(find.textContaining('could not start'), findsOneWidget);
  });

  testWidgets('silence and accidental taps are never sent',
      (WidgetTester tester) async {
    final FakeVoiceRecorder silent = FakeVoiceRecorder();
    await openMic(tester, silent);
    silent.hear(const Duration(seconds: 3), amplitude: 0);
    await tester.pump();
    await tester.tap(find.text('DONE'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No sound came through'), findsOneWidget);
    expect(sent, isEmpty);

    await tester.pumpWidget(const SizedBox());
    final FakeVoiceRecorder short = FakeVoiceRecorder();
    await openMic(tester, short);
    short.hear(const Duration(milliseconds: 200));
    await tester.pump();
    await tester.tap(find.text('DONE'));
    await tester.pumpAndSettle();
    expect(find.textContaining('too short'), findsOneWidget);
    expect(sent, isEmpty);
  });

  testWidgets('finishes by itself at one minute', (WidgetTester tester) async {
    final FakeVoiceRecorder mic = FakeVoiceRecorder();
    await openMic(tester, mic);
    mic.hear(const Duration(seconds: 60));
    await tester.pumpAndSettle();
    expect(find.text('Review'), findsOneWidget);
    expect(sent, hasLength(1));
  });

  testWidgets('Cancel discards the recording', (WidgetTester tester) async {
    final FakeVoiceRecorder mic = FakeVoiceRecorder();
    await openMic(tester, mic);
    mic.hear(const Duration(seconds: 3));
    await tester.pump();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('PARSE WITH AI'), findsOneWidget);
    expect(mic.disposed, isTrue);
    expect(sent, isEmpty);
  });

  testWidgets('leaving the app stops the microphone',
      (WidgetTester tester) async {
    final FakeVoiceRecorder mic = FakeVoiceRecorder();
    await openMic(tester, mic);
    mic.hear(const Duration(seconds: 3));
    await tester.pump();
    for (final AppLifecycleState s in <AppLifecycleState>[
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('because you left the app'), findsOneWidget);
    expect(mic.disposed, isTrue);
    expect(sent, isEmpty);
  });

  testWidgets('closing the sheet mid-recording releases the microphone',
      (WidgetTester tester) async {
    final FakeVoiceRecorder mic = FakeVoiceRecorder();
    await openMic(tester, mic);
    await tester.pumpWidget(const SizedBox());
    mic.hear(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(mic.disposed, isTrue);
    expect(sent, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('typing swaps the mic for a clear button',
      (WidgetTester tester) async {
    await openMic(tester, FakeVoiceRecorder());
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '2 eggs');
    await tester.pump();
    expect(find.byTooltip('Say what you ate'), findsNothing);
    await tester.tap(find.byTooltip('Clear'));
    await tester.pump();
    expect(find.byTooltip('Say what you ate'), findsOneWidget);
  });
}
