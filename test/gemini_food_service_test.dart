import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'dart:typed_data';

import 'package:fitpulse/data/services/gemini_food_service.dart';
import 'package:fitpulse/domain/nutrition.dart';
import 'package:fitpulse/domain/voice_clip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Wraps [items] the way the Gemini REST API does: the model's JSON payload
/// arrives as text inside candidates[0].content.parts.
String geminiEnvelope(Object items) {
  return jsonEncode(<String, Object?>{
    'candidates': <Object>[
      <String, Object?>{
        'finishReason': 'STOP',
        'content': <String, Object?>{
          'role': 'model',
          'parts': <Object>[
            <String, Object?>{'text': jsonEncode(items)},
          ],
        },
      },
    ],
  });
}

void main() {
  const String key = 'test-key';

  GeminiFoodService serviceReturning(
    String body, {
    int status = 200,
    void Function(http.Request)? onRequest,
  }) {
    return GeminiFoodService(
      client: MockClient((http.Request request) async {
        onRequest?.call(request);
        return http.Response(
          body,
          status,
          headers: <String, String>{'content-type': 'application/json'},
        );
      }),
    );
  }

  group('parseMeal', () {
    test('turns the model reply into food items', () async {
      final GeminiFoodService service = serviceReturning(
        geminiEnvelope(<Object>[
          <String, Object?>{
            'name': 'Scrambled eggs',
            'mealType': 'Breakfast',
            'calories': 210,
            'proteinG': 18.5,
            'carbsG': 1.2,
            'fatG': 15,
          },
          <String, Object?>{
            'name': 'Black coffee',
            'mealType': 'Breakfast',
            'calories': 2,
            'proteinG': 0,
            'carbsG': 0,
            'fatG': 0,
          },
        ]),
      );
      addTearDown(service.dispose);

      final List<ParsedFood> items = await service.parseMeal(
        '3 eggs and a black coffee',
        apiKey: key,
        defaultMeal: MealType.breakfast,
      );

      expect(items, hasLength(2));
      expect(items.first.name, 'Scrambled eggs');
      expect(items.first.mealType, MealType.breakfast);
      expect(items.first.calories, 210);
      expect(items.first.proteinG, 18.5);
      // Local ids must be unique so the review list can key rows by them.
      expect(items.map((ParsedFood f) => f.localId).toSet(), hasLength(2));
    });

    test('asks for structured JSON and keeps the key out of the URL', () async {
      http.Request? captured;
      final GeminiFoodService service = serviceReturning(
        geminiEnvelope(<Object>[
          <String, Object?>{
            'name': 'Toast',
            'mealType': 'Breakfast',
            'calories': 90,
            'proteinG': 3,
            'carbsG': 17,
            'fatG': 1,
          },
        ]),
        onRequest: (http.Request request) => captured = request,
      );
      addTearDown(service.dispose);

      await service.parseMeal(
        'a slice of toast',
        apiKey: key,
        defaultMeal: MealType.breakfast,
      );

      final http.Request request = captured!;
      expect(request.url.path, contains(GeminiFoodService.model));
      expect(request.url.query, isEmpty, reason: 'no key in the query string');
      expect(request.headers['x-goog-api-key'], key);

      final Map<String, Object?> body =
          jsonDecode(request.body) as Map<String, Object?>;
      final Map<String, Object?> config =
          body['generationConfig']! as Map<String, Object?>;
      expect(config['responseMimeType'], 'application/json');
      expect(config['responseSchema'], isNotNull);
      // The default meal has to reach the model, not just the local fallback.
      expect(request.body, contains('Breakfast'));
    });

    test('falls back to the default meal when the model omits one', () async {
      final GeminiFoodService service = serviceReturning(
        geminiEnvelope(<Object>[
          <String, Object?>{'name': 'Rice', 'calories': 200},
        ]),
      );
      addTearDown(service.dispose);

      final List<ParsedFood> items = await service.parseMeal(
        'rice',
        apiKey: key,
        defaultMeal: MealType.dinner,
      );

      expect(items.single.mealType, MealType.dinner);
      expect(items.single.calories, 200);
      expect(items.single.proteinG, 0);
    });
  });

  group('model deprecation', () {
    test('follows the successor a 404 names, then succeeds', () async {
      final List<String> pathsTried = <String>[];
      final GeminiFoodService service = GeminiFoodService(
        client: MockClient((http.Request request) async {
          pathsTried.add(request.url.path);
          if (pathsTried.length == 1) {
            return http.Response(
              jsonEncode(<String, Object?>{
                'error': <String, Object?>{
                  'code': 404,
                  'message': 'This model models/gemini-2.5-flash is no longer '
                      'available to new users. Please update your code to use '
                      'models/gemini-9.9-flash for the latest features.',
                },
              }),
              404,
            );
          }
          return http.Response(
            geminiEnvelope(<Object>[
              <String, Object?>{
                'name': 'Rice',
                'mealType': 'Dinner',
                'calories': 200,
                'proteinG': 4,
                'carbsG': 44,
                'fatG': 0,
              },
            ]),
            200,
          );
        }),
      );
      addTearDown(service.dispose);

      final List<ParsedFood> items = await service.parseMeal(
        'rice',
        apiKey: key,
        defaultMeal: MealType.dinner,
      );

      expect(items.single.name, 'Rice');
      expect(pathsTried, hasLength(2));
      expect(pathsTried.first, contains(GeminiFoodService.model));
      expect(pathsTried.last, contains('gemini-9.9-flash'));
      expect(service.activeModel, 'gemini-9.9-flash');
    });

    test('retries the successor once, never in a loop', () async {
      final List<String> tried = <String>[];
      final GeminiFoodService service = GeminiFoodService(
        client: MockClient((http.Request request) async {
          tried.add(request.url.path);
          return http.Response(
            jsonEncode(<String, Object?>{
              'error': <String, Object?>{
                'message': 'Please update your code to use '
                    'models/gemini-9.9-flash.',
              },
            }),
            404,
          );
        }),
      );
      addTearDown(service.dispose);

      await expectLater(
        service.parseMeal('rice', apiKey: key, defaultMeal: MealType.dinner),
        throwsA(isA<FoodParseException>()),
      );
      expect(tried.toSet(), hasLength(tried.length),
          reason: 'no model is asked twice');
      expect(tried, hasLength(GeminiFoodService.models.length + 1));
    });

    test('a 404 that names no successor is reported as-is', () async {
      final GeminiFoodService service = serviceReturning(
        jsonEncode(<String, Object?>{
          'error': <String, Object?>{'message': 'Not found'},
        }),
        status: 404,
      );
      addTearDown(service.dispose);

      await expectLater(
        service.parseMeal('rice', apiKey: key, defaultMeal: MealType.dinner),
        throwsA(
          isA<FoodParseException>().having(
            (FoodParseException e) => e.message,
            'message',
            contains('404'),
          ),
        ),
      );
    });
  });

  group('backup models', () {
    final String rice = geminiEnvelope(<Object>[
      <String, Object?>{'name': 'Rice', 'calories': 200},
    ]);

    /// Answers with [first] for the preferred model and rice for any other.
    (GeminiFoodService, List<String>) firstModel(
      Future<http.Response> Function() first,
    ) {
      final List<String> tried = <String>[];
      final GeminiFoodService service = GeminiFoodService(
        attemptTimeout: const Duration(milliseconds: 50),
        client: MockClient((http.Request request) async {
          tried.add(request.url.path);
          return tried.length == 1 ? first() : http.Response(rice, 200);
        }),
      );
      addTearDown(service.dispose);
      return (service, tried);
    }

    Future<List<ParsedFood>> parse(GeminiFoodService service) => service
        .parseMeal('rice', apiKey: key, defaultMeal: MealType.dinner);

    for (final int status in <int>[429, 500, 503]) {
      test('a $status moves on to the next model', () async {
        final (GeminiFoodService service, List<String> tried) =
            firstModel(() async => http.Response('{}', status));
        expect((await parse(service)).single.name, 'Rice');
        expect(tried, hasLength(2));
        expect(tried.last, contains(GeminiFoodService.models[1]));
      });
    }

    test('a model that hangs is abandoned for the next one', () async {
      final (GeminiFoodService service, List<String> tried) =
          firstModel(() => Completer<http.Response>().future);
      expect((await parse(service)).single.name, 'Rice');
      expect(tried, hasLength(2));
    });

    test('a refused key stops at once: no model would accept it', () async {
      final (GeminiFoodService service, List<String> tried) =
          firstModel(() async => http.Response('{}', 403));
      await expectLater(parse(service), throwsA(isA<FoodParseException>()));
      expect(tried, hasLength(1));
    });

    test('being offline stops at once', () async {
      final (GeminiFoodService service, List<String> tried) =
          firstModel(() async => throw const SocketException('offline'));
      await expectLater(parse(service), throwsA(isA<FoodParseException>()));
      expect(tried, hasLength(1));
    });
  });

  group('failures', () {
    test('never touches the network without an API key', () async {
      bool called = false;
      final GeminiFoodService service = GeminiFoodService(
        client: MockClient((http.Request request) async {
          called = true;
          return http.Response('{}', 200);
        }),
      );
      addTearDown(service.dispose);

      await expectLater(
        service.parseMeal('eggs', apiKey: '', defaultMeal: MealType.breakfast),
        throwsA(
          isA<FoodParseException>()
              .having((FoodParseException e) => e.canRetry, 'canRetry', isFalse),
        ),
      );
      expect(called, isFalse, reason: 'opt-in means no request at all');
    });

    test('a rejected key is not offered as retryable', () async {
      final GeminiFoodService service = serviceReturning(
        jsonEncode(<String, Object?>{
          'error': <String, Object?>{'message': 'API key not valid'},
        }),
        status: 403,
      );
      addTearDown(service.dispose);

      await expectLater(
        service.parseMeal('eggs', apiKey: key, defaultMeal: MealType.breakfast),
        throwsA(
          isA<FoodParseException>()
              .having((FoodParseException e) => e.canRetry, 'canRetry', isFalse)
              .having(
                (FoodParseException e) => e.message,
                'message',
                contains('Settings'),
              ),
        ),
      );
    });

    test('a rate limit is retryable', () async {
      final GeminiFoodService service =
          serviceReturning('{"error":{"message":"quota"}}', status: 429);
      addTearDown(service.dispose);

      await expectLater(
        service.parseMeal('eggs', apiKey: key, defaultMeal: MealType.breakfast),
        throwsA(
          isA<FoodParseException>()
              .having((FoodParseException e) => e.canRetry, 'canRetry', isTrue),
        ),
      );
    });

    test('a server error is reported without leaking the body', () async {
      final GeminiFoodService service =
          serviceReturning('<html>502 Bad Gateway</html>', status: 502);
      addTearDown(service.dispose);

      await expectLater(
        service.parseMeal('eggs', apiKey: key, defaultMeal: MealType.breakfast),
        throwsA(
          isA<FoodParseException>().having(
            (FoodParseException e) => e.message,
            'message',
            isNot(contains('html')),
          ),
        ),
      );
    });

    test('prose instead of JSON becomes a readable error', () async {
      final GeminiFoodService service = serviceReturning(
        jsonEncode(<String, Object?>{
          'candidates': <Object>[
            <String, Object?>{
              'content': <String, Object?>{
                'parts': <Object>[
                  <String, Object?>{'text': 'I am not sure what you ate.'},
                ],
              },
            },
          ],
        }),
      );
      addTearDown(service.dispose);

      await expectLater(
        service.parseMeal('???', apiKey: key, defaultMeal: MealType.snack),
        throwsA(isA<FoodParseException>()),
      );
    });

    test('an empty array asks the user to rephrase', () async {
      final GeminiFoodService service =
          serviceReturning(geminiEnvelope(<Object>[]));
      addTearDown(service.dispose);

      await expectLater(
        service.parseMeal('hello', apiKey: key, defaultMeal: MealType.snack),
        throwsA(
          isA<FoodParseException>()
              .having((FoodParseException e) => e.canRetry, 'canRetry', isFalse),
        ),
      );
    });

    test('a blocked prompt is not retried', () async {
      final GeminiFoodService service = serviceReturning(
        jsonEncode(<String, Object?>{
          'promptFeedback': <String, Object?>{'blockReason': 'SAFETY'},
        }),
      );
      addTearDown(service.dispose);

      await expectLater(
        service.parseMeal('...', apiKey: key, defaultMeal: MealType.snack),
        throwsA(
          isA<FoodParseException>()
              .having((FoodParseException e) => e.canRetry, 'canRetry', isFalse),
        ),
      );
    });

    test('blank input is rejected before any request', () async {
      bool called = false;
      final GeminiFoodService service = GeminiFoodService(
        client: MockClient((http.Request request) async {
          called = true;
          return http.Response('{}', 200);
        }),
      );
      addTearDown(service.dispose);

      await expectLater(
        service.parseMeal('   ', apiKey: key, defaultMeal: MealType.snack),
        throwsA(isA<FoodParseException>()),
      );
      expect(called, isFalse);
    });
  });

  group('parseSpokenMeal', () {
    final VoiceClip clip =
        VoiceClip(Uint8List.fromList(List<int>.filled(32000, 40)));
    final Map<String, Object?> eggs = <String, Object?>{
      'name': 'Eggs',
      'mealType': 'Lunch',
      'calories': 210,
      'proteinG': 18,
      'carbsG': 1,
      'fatG': 15,
    };

    Future<SpokenMeal> speak(GeminiFoodService service) {
      addTearDown(service.dispose);
      return service.parseSpokenMeal(
        clip,
        apiKey: key,
        defaultMeal: MealType.lunch,
      );
    }

    test('sends the recording as WAV and returns what was heard', () async {
      late http.Request sent;
      final SpokenMeal meal = await speak(serviceReturning(
        geminiEnvelope(<String, Object?>{
          'heard': 'three eggs',
          'items': <Object>[eggs],
        }),
        onRequest: (http.Request r) => sent = r,
      ));

      expect(meal.heard, 'three eggs');
      expect(meal.items.single.calories, 210);

      final Map<String, Object?> body =
          jsonDecode(sent.body) as Map<String, Object?>;
      final List<Object?> parts =
          ((body['contents']! as List<Object?>).single!
              as Map<String, Object?>)['parts']! as List<Object?>;
      final Map<String, Object?> audio = (parts.first!
          as Map<String, Object?>)['inlineData']! as Map<String, Object?>;
      expect(audio['mimeType'], 'audio/wav');
      expect(base64Decode(audio['data']! as String), clip.toWav());
      expect(sent.url.toString(), isNot(contains(key)));
    });

    test('tells unclear speech from speech without food', () async {
      Future<String> failure(String heard) async {
        try {
          await speak(serviceReturning(geminiEnvelope(<String, Object?>{
            'heard': heard,
            'items': <Object>[],
          })));
        } on FoodParseException catch (e) {
          expect(e.canRetry, isFalse);
          return e.message;
        }
        fail('expected a FoodParseException');
      }

      expect(await failure(''), contains('Could not make out'));
      expect(await failure('good morning'), contains('"good morning"'));
    });

    test('moves on from a model that is busy or cannot hear', () async {
      final List<String> asked = <String>[];
      final SpokenMeal meal = await speak(GeminiFoodService(
        client: MockClient((http.Request request) async {
          asked.add(request.url.path);
          if (asked.length == 1) return http.Response('{}', 503);
          if (asked.length == 2) {
            return http.Response(
              '{"error":{"message":"Audio input modality is not enabled"}}',
              400,
            );
          }
          return http.Response(
            geminiEnvelope(<String, Object?>{
              'heard': 'eggs',
              'items': <Object>[eggs],
            }),
            200,
          );
        }),
      ));
      expect(asked.toSet(), hasLength(3));
      expect(meal.items, hasLength(1));
    });
  });
}
