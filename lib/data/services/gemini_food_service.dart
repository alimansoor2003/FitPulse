import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:http/http.dart' as http;

import '../../domain/nutrition.dart';
import '../../domain/voice_clip.dart';

/// Where a user creates the key this service needs. Linked from Settings.
const String kGeminiKeyUrl = 'https://aistudio.google.com/app/apikey';

/// A failure the food logger can explain to the user in one line.
///
/// Everything that can go wrong on the way to a parsed meal - no key, no
/// network, a rejected request, an unreadable reply - is funnelled into this
/// so the sheet has exactly one error shape to render.
class FoodParseException implements Exception {
  const FoodParseException(this.message, {this.canRetry = true});

  /// Shown verbatim in the review sheet, so it is written for a human.
  final String message;

  /// False when retrying the identical request cannot help (a missing or
  /// rejected API key), which hides the Retry button.
  final bool canRetry;

  @override
  String toString() => 'FoodParseException: $message';
}

/// What came back for a spoken meal.
class SpokenMeal {
  const SpokenMeal({required this.heard, required this.items});

  /// The words the model made out, in the language they were spoken in.
  final String heard;
  final List<ParsedFood> items;
}

/// Turns a sentence such as "3 eggs, 2 slices of sourdough toast and a black
/// coffee" into a list of [ParsedFood].
///
/// This talks to the Gemini REST endpoint directly with `package:http` rather
/// than through an SDK: the call is a single POST, and the official Dart
/// package for it is unlisted on pub.dev while its replacement drags in the
/// whole Firebase stack for what is one HTTP request.
class GeminiFoodService {
  GeminiFoodService({
    http.Client? client,
    this.attemptTimeout = const Duration(seconds: 12),
    this.lastAttemptTimeout = const Duration(seconds: 30),
    this.voiceUploadAllowance = const Duration(seconds: 10),
  }) : _client = client ?? http.Client();

  /// Overridable so tests can drive the parser without a socket.
  final http.Client _client;

  /// How long one model gets while there is still another to fall back on.
  final Duration attemptTimeout;

  /// The last model in line gets longer: there is nothing left to switch to.
  final Duration lastAttemptTimeout;

  /// Added to either timeout for a recording, which is up to 2.6 MB to upload
  /// where a typed meal is a few hundred bytes.
  final Duration voiceUploadAllowance;

  /// The models to ask, in order of preference.
  ///
  /// One model is not enough on a free key: each is regularly overloaded
  /// (503), slow, or out of its own daily quota (429), usually while another
  /// is fine. Flash-Lite leads because it barely "thinks" before answering;
  /// gemini-3.6-flash took 20-30+ seconds for a five-word meal, which hit the
  /// timeout more often than not, so it is now the last resort.
  ///
  /// Google also retires models faster than the app ships. See
  /// [_replacementModelFrom] - a 404 that names its own successor is followed
  /// automatically rather than dead-ending on the user.
  static const List<String> models = <String>[
    'gemini-3.5-flash-lite',
    'gemini-3.1-flash-lite',
    'gemini-3.6-flash',
  ];

  /// The preferred model.
  static String get model => models.first;

  static const String _host = 'generativelanguage.googleapis.com';

  /// [models], with any retired entry swapped for the successor Google named,
  /// for the life of this service instance.
  final List<String> _lineUp = List<String>.of(models);

  String _activeModel = models.first;

  /// The model asked most recently.
  String get activeModel => _activeModel;

  bool _closed = false;

  /// Releases the underlying connection pool. Called from the provider's
  /// `onDispose`, so the socket does not outlive the app state that owns it.
  void dispose() {
    if (_closed) return;
    _closed = true;
    _client.close();
  }

  static const String _systemInstruction =
      'You are a nutrition parser for a fitness app. The user describes what '
      'they ate in plain language. Split it into individual food items and '
      'estimate the nutrition of each one.\n'
      'Rules:\n'
      '- One array entry per distinct food or drink.\n'
      '- Respect stated quantities ("3 eggs" is three eggs, not one).\n'
      '- When no quantity is given, assume one common serving.\n'
      '- calories is whole kilocalories; proteinG, carbsG and fatG are grams '
      'and may have one decimal.\n'
      '- Use 0 rather than null for anything negligible (black coffee, water).\n'
      '- name is a short human label, at most six words, in English.\n'
      '- mealType must be exactly one of Breakfast, Lunch, Dinner, Snack. '
      'Infer it from the food and any time words in the text; when it is not '
      'inferable use the meal named as the default below.\n'
      '- If the text describes no food at all, return an empty array.';

  /// Extra rules for a recording. Writing down the words first gives the user
  /// something to check the items against, and a noisy clip an honest way out.
  static const String _voiceInstruction =
      '\nThe meal is a voice recording, possibly in Arabic, English or a mix, '
      'and possibly with background noise.\n'
      '- heard is what the speaker said, word for word, in the language they '
      'spoke. Use an empty string when there is no clear speech.\n'
      '- items follows the rules above and covers only food in heard. Never '
      'guess a food that was not said. If the speaker corrects themselves, '
      'use the correction.';

  /// The structured-output contract. Gemini validates its own reply against
  /// this, which is what lets the client `jsonDecode` without defensive
  /// unwrapping of prose or markdown fences.
  static Map<String, Object?> get responseSchema => <String, Object?>{
        'type': 'ARRAY',
        'items': <String, Object?>{
          'type': 'OBJECT',
          'properties': <String, Object?>{
            'name': <String, Object?>{'type': 'STRING'},
            'mealType': <String, Object?>{
              'type': 'STRING',
              'enum': <String>[
                for (final MealType type in MealType.values) type.label,
              ],
            },
            'calories': <String, Object?>{'type': 'INTEGER'},
            'proteinG': <String, Object?>{'type': 'NUMBER'},
            'carbsG': <String, Object?>{'type': 'NUMBER'},
            'fatG': <String, Object?>{'type': 'NUMBER'},
          },
          'propertyOrdering': <String>[
            'name',
            'mealType',
            'calories',
            'proteinG',
            'carbsG',
            'fatG',
          ],
          'required': <String>[
            'name',
            'mealType',
            'calories',
            'proteinG',
            'carbsG',
            'fatG',
          ],
        },
      };

  static Map<String, Object?> get voiceResponseSchema => <String, Object?>{
        'type': 'OBJECT',
        'properties': <String, Object?>{
          'heard': <String, Object?>{'type': 'STRING'},
          'items': responseSchema,
        },
        'propertyOrdering': <String>['heard', 'items'],
        'required': <String>['heard', 'items'],
      };

  /// Parses [description] into food items.
  ///
  /// [defaultMeal] is both sent to the model as the fallback meal and used
  /// locally for any item that still comes back without one.
  Future<List<ParsedFood>> parseMeal(
    String description, {
    required String apiKey,
    required MealType defaultMeal,
  }) async {
    final String text = description.trim();
    if (text.isEmpty) {
      throw const FoodParseException(
        'Describe what you ate first.',
        canRetry: false,
      );
    }
    return _ask(
      apiKey: apiKey,
      instruction: _systemInstruction,
      schema: responseSchema,
      parts: <Object>[
        <String, Object?>{
          'text': 'Default meal: ${defaultMeal.label}\n'
              'The user ate: $text',
        },
      ],
      read: (Object? json) {
        final List<ParsedFood> items = _foodsFrom(json, defaultMeal);
        if (items.isEmpty) {
          throw const FoodParseException(
            'No food found in that. Describe what you ate, for example '
            '"3 eggs and two slices of toast".',
            canRetry: false,
          );
        }
        return items;
      },
    );
  }

  /// Listens to [clip] and breaks it into food items, in one request.
  Future<SpokenMeal> parseSpokenMeal(
    VoiceClip clip, {
    required String apiKey,
    required MealType defaultMeal,
  }) {
    return _ask(
      apiKey: apiKey,
      instruction: _systemInstruction + _voiceInstruction,
      schema: voiceResponseSchema,
      allowance: voiceUploadAllowance,
      parts: <Object>[
        <String, Object?>{
          'inlineData': <String, Object?>{
            'mimeType': VoiceClip.mimeType,
            'data': base64Encode(clip.toWav()),
          },
        },
        <String, Object?>{
          'text': 'Default meal: ${defaultMeal.label}\n'
              'The user says what they ate in the recording.',
        },
      ],
      read: (Object? json) {
        if (json is! Map<String, Object?>) {
          throw const FoodParseException(
            'Gemini sent a reply we could not read.',
          );
        }
        final String heard = json['heard']?.toString().trim() ?? '';
        final List<ParsedFood> items = _foodsFrom(json['items'], defaultMeal);
        if (items.isEmpty) {
          throw FoodParseException(
            heard.isEmpty
                ? 'Could not make out any words. Go back and try again a '
                    'little closer to the phone.'
                : 'Heard "$heard", but no food in it. Go back and say what '
                    'you ate.',
            canRetry: false,
          );
        }
        return SpokenMeal(heard: heard, items: items);
      },
    );
  }

  /// Puts one question to each model in turn until one answers.
  Future<T> _ask<T>({
    required String apiKey,
    required String instruction,
    required Map<String, Object?> schema,
    required List<Object> parts,
    required T Function(Object? json) read,
    Duration allowance = Duration.zero,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw const FoodParseException(
        'No Gemini API key yet. Add one in Settings, or log this meal '
        'manually.',
        canRetry: false,
      );
    }
    // Built once: every model gets the same request, and a recording makes it
    // too big to encode again per attempt.
    final String body = jsonEncode(<String, Object?>{
      'systemInstruction': <String, Object?>{
        'parts': <Object>[
          <String, Object?>{'text': instruction},
        ],
      },
      'contents': <Object>[
        <String, Object?>{'role': 'user', 'parts': parts},
      ],
      'generationConfig': <String, Object?>{
        'responseMimeType': 'application/json',
        'responseSchema': schema,
        'temperature': 0.2,
      },
    });

    final Set<String> tried = <String>{};
    _ModelUnavailable? failure;
    for (int i = 0; i < _lineUp.length; i++) {
      // At most twice per slot: the model itself, then the successor its 404
      // names. [tried] keeps any model from being asked again.
      while (tried.add(_lineUp[i])) {
        _activeModel = _lineUp[i];
        try {
          final String reply = await _send(
            body,
            apiKey: apiKey.trim(),
            timeout: allowance +
                (i == _lineUp.length - 1 ? lastAttemptTimeout : attemptTimeout),
          );
          return read(_payloadFrom(reply));
        } on _ModelUnavailable catch (error) {
          failure = error;
          final String? successor = error.successor;
          if (successor != null && !tried.contains(successor)) {
            _lineUp[i] = successor;
          }
        }
      }
    }
    throw failure?.reason ??
        const FoodParseException('Could not reach Gemini. Try again shortly.');
  }

  /// One request/response cycle against [_activeModel].
  ///
  /// Throws [_ModelUnavailable] when another model might still answer, and
  /// [FoodParseException] when none would (no network, a refused key).
  Future<String> _send(
    String body, {
    required String apiKey,
    required Duration timeout,
  }) async {
    // The key travels as a header, not a query parameter, so it cannot be
    // captured by anything that logs request URLs.
    final Uri uri =
        Uri.https(_host, '/v1beta/models/$_activeModel:generateContent');

    final http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: <String, String>{
              'Content-Type': 'application/json',
              'x-goog-api-key': apiKey,
            },
            body: body,
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const _ModelUnavailable(
        FoodParseException(
          'Gemini took too long to answer. Try again, or log it manually.',
        ),
      );
    } on SocketException {
      throw const FoodParseException(
        'No internet connection. You can still log this meal manually.',
      );
    } on http.ClientException catch (error) {
      throw _ModelUnavailable(
        FoodParseException('Could not reach Gemini: ${error.message}'),
      );
    }

    if (response.statusCode != 200) {
      final int code = response.statusCode;
      final FoodParseException reason = _httpFailure(response);
      // Overload and quota are per model, and so is retirement.
      // So is refusing audio, which arrives as a 400 naming the modality.
      final bool deaf = code == 400 &&
          RegExp('modality|audio', caseSensitive: false)
              .hasMatch(response.body);
      if (code == 404 || code == 429 || code >= 500 || deaf) {
        throw _ModelUnavailable(
          reason,
          successor: _replacementModelFrom(response),
        );
      }
      throw reason;
    }

    return response.body;
  }

  /// The successor model named in a deprecation 404, if there is one.
  ///
  /// Google's own message spells it out - "This model models/gemini-2.5-flash
  /// is no longer available to new users. Please update your code to use
  /// models/gemini-3.6-flash" - so the retirement carries its own fix. Taking
  /// it means the app keeps working the day a model is pulled instead of
  /// showing the user a 404 they cannot act on.
  String? _replacementModelFrom(http.Response response) {
    if (response.statusCode != 404) return null;
    final Iterable<RegExpMatch> matches =
        RegExp(r'models/([A-Za-z0-9._-]+)').allMatches(response.body);
    for (final RegExpMatch match in matches.toList().reversed) {
      final String name = match.group(1)!;
      if (name != _activeModel) return name;
    }
    return null;
  }

  FoodParseException _httpFailure(http.Response response) {
    final int code = response.statusCode;
    // Gemini reports errors as {"error": {"message": ...}}; fall back to the
    // status line when the body is not the shape we expect.
    String? detail;
    try {
      final Object? decoded = jsonDecode(response.body);
      if (decoded is Map<String, Object?>) {
        final Object? error = decoded['error'];
        if (error is Map<String, Object?>) {
          detail = error['message']?.toString();
        }
      }
    } on FormatException {
      detail = null;
    }

    switch (code) {
      case 400:
        return FoodParseException(
          'Gemini rejected the request${detail == null ? '' : ': $detail'}',
        );
      case 401:
      case 403:
        return const FoodParseException(
          'That API key was refused. Check it in Settings - it needs the '
          'Generative Language API enabled.',
          canRetry: false,
        );
      case 429:
        return const FoodParseException(
          'The free Gemini limit is used up for now. Try again later, or log '
          'it manually.',
        );
      default:
        if (code >= 500) {
          return const FoodParseException(
            'Gemini is having a moment (server error). Try again shortly.',
          );
        }
        return FoodParseException(
          'Gemini returned $code${detail == null ? '' : ': $detail'}',
        );
    }
  }

  /// Unwraps the envelope around the model's own JSON.
  Object? _payloadFrom(String responseBody) {
    final Object? envelope;
    try {
      envelope = jsonDecode(responseBody);
    } on FormatException {
      throw const FoodParseException('Gemini sent a reply we could not read.');
    }
    if (envelope is! Map<String, Object?>) {
      throw const FoodParseException('Gemini sent a reply we could not read.');
    }

    final Object? blockReason =
        (envelope['promptFeedback'] as Map<String, Object?>?)?['blockReason'];
    if (blockReason != null) {
      throw const FoodParseException(
        'Gemini declined to answer that one. Reword it, or log it manually.',
        canRetry: false,
      );
    }

    final Object? candidates = envelope['candidates'];
    if (candidates is! List || candidates.isEmpty) {
      throw const FoodParseException(
        'Gemini returned nothing. Try again, or log it manually.',
      );
    }
    final Object? first = candidates.first;
    if (first is! Map<String, Object?>) {
      throw const FoodParseException('Gemini sent a reply we could not read.');
    }
    if (first['finishReason'] == 'MAX_TOKENS') {
      throw const FoodParseException(
        'That meal was too long to parse in one go. Split it up and try '
        'again.',
      );
    }

    final StringBuffer payload = StringBuffer();
    final Object? content = first['content'];
    if (content is Map<String, Object?>) {
      final Object? parts = content['parts'];
      if (parts is List) {
        for (final Object? part in parts) {
          if (part is Map<String, Object?> && part['text'] is String) {
            payload.write(part['text'] as String);
          }
        }
      }
    }
    if (payload.isEmpty) {
      throw const FoodParseException(
        'Gemini returned an empty answer. Try again, or log it manually.',
      );
    }

    try {
      return jsonDecode(payload.toString());
    } on FormatException {
      throw const FoodParseException(
        'Gemini did not return valid JSON. Try again, or log it manually.',
      );
    }
  }

  List<ParsedFood> _foodsFrom(Object? items, MealType defaultMeal) {
    if (items is! List) {
      throw const FoodParseException(
        'Gemini did not return a list of foods. Try rephrasing it.',
      );
    }
    int nextId = 0;
    return <ParsedFood>[
      for (final Object? item in items)
        if (item is Map<String, Object?>)
          ParsedFood.fromJson(
            item,
            localId: nextId++,
            fallbackMeal: defaultMeal,
          ),
    ];
  }
}

/// This model could not answer, but another one still might.
class _ModelUnavailable implements Exception {
  const _ModelUnavailable(this.reason, {this.successor});

  /// What the user is told if no other model answers either.
  final FoodParseException reason;

  /// The model Google said to use instead, when a 404 named one.
  final String? successor;
}
