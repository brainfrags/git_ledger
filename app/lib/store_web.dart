// 웹(iPhone 홈 화면 앱) 용: 설정은 브라우저 저장소, 저장은 GitHub 만
import 'dart:convert';

import 'package:web/web.dart' as web;

import 'gh_backend.dart';
import 'ledger.dart';

const supportsLocal = false;
const _key = 'git_ledger_config';

String get defaultLocalPath => '';

Future<LedgerConfig?> loadConfig() async {
  try {
    final s = web.window.localStorage.getItem(_key);
    return s == null ? null : LedgerConfig.fromJson(jsonDecode(s));
  } catch (_) {
    return null;
  }
}

Future<void> saveConfig(LedgerConfig c) async =>
    web.window.localStorage.setItem(_key, jsonEncode(c.toJson()));

Backend makeBackend(LedgerConfig c) => GhBackend(c);

Future<Map<String, String>> readLocalFiles(LedgerConfig c) async => {};

/// 화면 언어 ('ja' / 'en' / 'ko'). 없으면 null
Future<String?> loadLang() async =>
    web.window.localStorage.getItem('git_ledger_lang');

Future<void> saveLang(String l) async =>
    web.window.localStorage.setItem('git_ledger_lang', l);

/// AI 설정 (키 포함, 이 브라우저에만)
Future<Object?> loadAiJson() async {
  final s = web.window.localStorage.getItem('git_ledger_ai');
  return s == null ? null : jsonDecode(s);
}

Future<void> saveAiJson(Map<String, dynamic> j) async =>
    web.window.localStorage.setItem('git_ledger_ai', jsonEncode(j));
