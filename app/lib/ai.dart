// AI(LLM) 연결 — git_todo 와 같은 방식. 키는 이 기기에만 저장 (PC: ~/.git_ledger_ai.json, 웹: 브라우저)
// 하는 일: ① 모르는 가게 분류 ② 카드 문자·명세서 붙여넣기를 여러 건으로 읽기
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'ledger.dart';
import 'store.dart';

const _isWeb = bool.fromEnvironment('dart.library.js_interop');

class AiConfig {
  AiConfig({
    this.provider = 'anthropic',
    this.key = '',
    this.model = '',
    this.autoCategory = true,
    this.readPaste = true,
    Map<String, List<String>>? models,
  }) : models = models ?? {};

  /// 'anthropic' / 'openai' / 'gemini'
  String provider;
  String key;

  /// 비우면 기본 모델
  String model;

  /// 카테고리를 모르는 새 기록은 AI 가 분류 (애매하면 버튼 질문)
  bool autoCategory;

  /// 카드 문자·명세서·여러 줄 붙여넣기를 AI 가 읽어서 기록
  bool readPaste;

  /// 서비스별로 받아 둔 모델 목록 (↻ 눌렀을 때만 새로 받음)
  final Map<String, List<String>> models;

  static const providers = {
    'anthropic': 'Anthropic (Claude)',
    'openai': 'OpenAI',
    'gemini': 'Google Gemini',
  };
  static const defaultModels = {
    'anthropic': 'claude-haiku-5-5',
    'openai': 'gpt-4o-mini',
    'gemini': 'gemini-2.5-flash',
  };

  String get modelOrDefault =>
      model.trim().isEmpty ? defaultModels[provider]! : model.trim();
  bool get ready => key.trim().isNotEmpty;

  static AiConfig current = AiConfig();

  static AiConfig fromJson(Object? v) {
    if (v is! Map) return AiConfig();
    return AiConfig(
      provider: (v['provider'] ?? 'anthropic') as String,
      key: (v['key'] ?? '') as String,
      model: (v['model'] ?? '') as String,
      autoCategory: (v['autoCategory'] ?? true) as bool,
      readPaste: (v['readPaste'] ?? true) as bool,
      models: {
        for (final e in ((v['models'] ?? {}) as Map).entries)
          '${e.key}': (e.value as List).cast<String>(),
      },
    );
  }

  Json toJson() => {
    'provider': provider,
    'key': key,
    'model': model,
    'autoCategory': autoCategory,
    'readPaste': readPaste,
    'models': models,
  };

  /// 저장된 설정 읽기 (PC 는 없으면 Git ToDo 의 키를 가져옴)
  static Future<AiConfig> load() async =>
      current = AiConfig.fromJson(await loadAiJson());

  Future<void> save() async {
    current = this;
    await saveAiJson(toJson());
  }
}

class AiError implements Exception {
  AiError(this.message);
  final String message;
  @override
  String toString() => message;
}

String _errMsg(String body) {
  try {
    final e = (jsonDecode(body) as Json)['error'];
    return e is Map ? '${e['message'] ?? e}' : '$e';
  } catch (_) {
    return body.length > 300 ? body.substring(0, 300) : body;
  }
}

/// 프롬프트 하나 보내고 답 글자만 받음
Future<String> askLlm(
  String prompt, {
  AiConfig? cfg,
  int maxTokens = 2000,
}) async {
  final c = cfg ?? AiConfig.current;
  if (!c.ready) throw AiError('API key?');
  final model = c.modelOrDefault;
  final key = c.key.trim();
  final (
    Uri url,
    Map<String, String> headers,
    Json body,
  ) = switch (c.provider) {
    'openai' => (
      Uri.parse('https://api.openai.com/v1/chat/completions'),
      {'authorization': 'Bearer $key'},
      {
        'model': model,
        'messages': [
          {'role': 'user', 'content': prompt},
        ],
      },
    ),
    'gemini' => (
      Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
      ),
      {'x-goog-api-key': key},
      {
        'contents': [
          {
            'parts': [
              {'text': prompt},
            ],
          },
        ],
      },
    ),
    _ => (
      Uri.parse('https://api.anthropic.com/v1/messages'),
      {
        'x-api-key': key,
        'anthropic-version': '2023-06-01',
        // 브라우저(웹앱)에서 바로 부를 때 필요
        if (_isWeb) 'anthropic-dangerous-direct-browser-access': 'true',
      },
      {
        'model': model,
        'max_tokens': maxTokens,
        'messages': [
          {'role': 'user', 'content': prompt},
        ],
      },
    ),
  };
  http.Response res;
  try {
    res = await http
        .post(
          url,
          headers: {...headers, 'content-type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 60));
  } catch (e) {
    throw AiError('AI: $e');
  }
  final text = utf8.decode(res.bodyBytes);
  if (res.statusCode >= 300) {
    throw AiError('AI ${res.statusCode}: ${_errMsg(text)}');
  }
  final j = jsonDecode(text) as Json;
  return switch (c.provider) {
    'openai' => j['choices'][0]['message']['content'] as String,
    'gemini' =>
      (j['candidates'][0]['content']['parts'] as List)
          .map((p) => p['text'] ?? '')
          .join(),
    _ =>
      (j['content'] as List)
          .where((b) => b['type'] == 'text')
          .map((b) => b['text'])
          .join(),
  };
}

/// 이 키로 쓸 수 있는 모델 id 목록
Future<List<String>> listModels(AiConfig c) async {
  if (!c.ready) throw AiError('API key?');
  final key = c.key.trim();
  final (Uri url, Map<String, String> headers) = switch (c.provider) {
    'openai' => (
      Uri.parse('https://api.openai.com/v1/models'),
      {'authorization': 'Bearer $key'},
    ),
    'gemini' => (
      Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models?pageSize=1000',
      ),
      {'x-goog-api-key': key},
    ),
    _ => (
      Uri.parse('https://api.anthropic.com/v1/models?limit=1000'),
      {
        'x-api-key': key,
        'anthropic-version': '2023-06-01',
        if (_isWeb) 'anthropic-dangerous-direct-browser-access': 'true',
      },
    ),
  };
  final res = await http
      .get(url, headers: headers)
      .timeout(const Duration(seconds: 30));
  final text = utf8.decode(res.bodyBytes);
  if (res.statusCode >= 300) {
    throw AiError('AI ${res.statusCode}: ${_errMsg(text)}');
  }
  final j = jsonDecode(text) as Json;
  return switch (c.provider) {
    'openai' => [
      for (final m in (j['data'] as List))
        if (RegExp(r'^(gpt-|o\d|chatgpt)').hasMatch('${m['id']}') &&
            !RegExp(r'(audio|realtime|tts|transcribe|image|search|embedding)')
                .hasMatch('${m['id']}'))
          '${m['id']}',
    ]..sort(),
    'gemini' => [
      for (final m in (j['models'] as List))
        if (((m['supportedGenerationMethods'] ?? []) as List).contains(
          'generateContent',
        ))
          '${m['name']}'.replaceFirst('models/', ''),
    ],
    _ => [for (final m in (j['data'] as List)) '${m['id']}'],
  };
}

/// 답에서 JSON 덩어리만 꺼냄 (```json ... ``` 이나 앞뒤 설명이 붙어도)
Json _json(String ans) {
  final a = ans.indexOf('{'), b = ans.lastIndexOf('}');
  if (a < 0 || b <= a) throw AiError('AI: JSON?\n$ans');
  return jsonDecode(ans.substring(a, b + 1)) as Json;
}

const _langNames = {'ja': 'Japanese', 'en': 'English', 'ko': 'Korean'};

String _context(Meta meta, DateTime now) {
  final rules = meta.rules.entries.take(80).map((e) => '${e.key} → ${e.value}');
  return '''
Today: ${dateOf(now)} (weekday ${now.weekday}, 1=Mon). The user lives in Seoul (KRW) and often spends in Japan (JPY).
Categories (use these exact strings): ${jsonEncode(meta.categories)}
Merchants the user already categorized: ${rules.isEmpty ? '(none yet)' : rules.join(', ')}''';
}

const _entryRules = '''
- amount: positive integer in that currency's units. currency: "KRW" or "JPY".
- kind: "expense" (default), "income", or "transfer". transfer = moving the user's OWN money (wallet top-up e.g. 트래블월렛/Travel Wallet charge, ATM withdrawal, credit-card bill payment, transfer between own accounts). Transfers are not spending.
- category: one of the categories, only when reasonably sure. Otherwise "" and add "ask".
- ask: {"q": short question, "options": 2-5 short choices}. Use category strings as options when they fit. Ask only what only the user can know (e.g. who a money transfer to a person was for).''';

/// 카드 문자·명세서·자유 문장 → 기록 목록 (저장 전)
Future<List<Json>> extractEntries(
  String text,
  Meta meta, {
  required String uiLang,
  DateTime? now,
}) async {
  final n = now ?? DateTime.now();
  final prompt =
      '''
You turn pasted text into household-ledger entries.
${_context(meta, n)}

Rules:
$_entryRules
- The text may be card approval SMS/push messages, a card statement, a receipt, or a casual sentence (Korean, Japanese or English).
- For card messages: merchant = the shop name; ignore cumulative totals (누적), balances (잔액) and card numbers. Skip cancellations (취소) and declined payments.
- Never invent entries. A plain number with no unit in casual Korean text usually means thousands of won only if very small (e.g. "커피 4.5" = 4,500 KRW).
- Write "q" and non-category options in ${_langNames[uiLang]}.
- merchant: short, as written (no card names).

Return ONLY JSON, no prose:
{"entries":[{"date":"YYYY-MM-DD","time":"HH:MM or omit","amount":0,"currency":"KRW","kind":"expense","merchant":"","category":"","memo":"","ask":null}]}

Text:
"""
$text
"""''';
  final j = _json(await askLlm(prompt));
  return [
    for (final e in (j['entries'] as List? ?? []))
      if (e is Map && e['amount'] is num && (e['amount'] as num) > 0)
        {
          for (final MapEntry(:key, :value) in e.entries)
            if (value != null && value != '') '$key': value,
        },
  ];
}

/// 카테고리 없는 기록들을 AI 가 분류. id → {category} 또는 {ask}
Future<Map<String, Json>> classifyEntries(
  List<Json> entries,
  Meta meta, {
  required String uiLang,
}) async {
  if (entries.isEmpty) return {};
  final list = [
    for (final e in entries)
      {
        'id': e['id'],
        'merchant': e['merchant'],
        'amount': e['amount'],
        'currency': e['currency'],
        if (e['memo'] != null) 'memo': e['memo'],
      },
  ];
  final prompt =
      '''
You categorize household-ledger entries.
${_context(meta, DateTime.now())}

For each entry pick one category when reasonably sure.
If you cannot tell (e.g. a person's name, an unclear shop), set "category": "" and give "ask" so the user can answer with one tap:
{"q": short question in ${_langNames[uiLang]}, "options": 2-5 choices, using category strings when they fit}.
If it is clearly the user's own money moving (top-up, ATM, card bill), set "kind": "transfer" instead.

Entries: ${jsonEncode(list)}

Return ONLY JSON: {"results":[{"id":"...","category":"...","kind":"expense","ask":null}]}''';
  final j = _json(await askLlm(prompt));
  return {
    for (final r in (j['results'] as List? ?? []))
      if (r is Map && r['id'] is String)
        r['id'] as String: r.cast<String, dynamic>(),
  };
}

/// 붙여넣은 글이 규칙 입력이 아니라 문자·명세서 같은 것인지
bool looksLikePaste(String text) {
  final t = text.trim();
  if (t.split('\n').where((l) => l.trim().isNotEmpty).length >= 3) return true;
  return RegExp(
    r'(승인|일시불|할부|결제|출금|입금|누적|Web발신|ご利用|カード|利用日|承認|approved|purchase)',
  ).hasMatch(t);
}
