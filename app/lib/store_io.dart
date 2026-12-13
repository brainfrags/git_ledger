// PC(Windows)·Android·MCP 용: 설정은 %USERPROFILE%\.git_ledger.json, 로컬 저장 가능
import 'dart:convert';
import 'dart:io';

import 'gh_backend.dart';
import 'ledger.dart';

const supportsLocal = true;

String? homeOverride;

String get homeDir =>
    homeOverride ??
    Platform.environment['USERPROFILE'] ??
    Platform.environment['HOME'] ??
    '.';

final _sep = Platform.pathSeparator;

File get configFile => File('$homeDir$_sep.git_ledger.json');

/// 설정이 없을 때 쓰는 로컬 저장 폴더
String get defaultLocalPath => '$homeDir$_sep.git_ledger_data';

LedgerConfig? loadConfigSync() {
  try {
    return LedgerConfig.fromJson(jsonDecode(configFile.readAsStringSync()));
  } catch (_) {
    return null;
  }
}

Future<LedgerConfig?> loadConfig() async => loadConfigSync();

Future<void> saveConfig(LedgerConfig c) async => configFile.writeAsStringSync(
  const JsonEncoder.withIndent('  ').convert(c.toJson()),
);

Backend makeBackend(LedgerConfig c) =>
    c.isGitHub ? GhBackend(c) : LocalBackend(Directory(c.local!));

/// 로컬 저장 폴더의 데이터 파일들 (이름 → 내용). GitHub 로 옮길 때 씀
Future<Map<String, String>> readLocalFiles(LedgerConfig c) async {
  if (c.local == null) return {};
  final d = Directory('${c.local}$_sep${c.dir}');
  if (!d.existsSync()) return {};
  return {
    for (final f in d.listSync().whereType<File>())
      f.uri.pathSegments.last: await f.readAsString(),
  };
}

class LocalBackend implements Backend {
  LocalBackend(this.root);
  final Directory root;

  File _f(String path) =>
      File('${root.path}$_sep${path.replaceAll('/', _sep)}');

  static String _ver(String t) => '${t.length}-${t.hashCode.toRadixString(36)}';

  @override
  Future<(String?, String?)> read(String path) async {
    final f = _f(path);
    if (!f.existsSync()) return (null, null);
    final t = await f.readAsString();
    return (t, _ver(t));
  }

  @override
  Future<String?> write(
    String path,
    String text,
    String? version,
    String message,
  ) async {
    final (cur, curVer) = await read(path);
    if (cur != null && curVer != version) return null;
    final f = _f(path);
    await f.parent.create(recursive: true);
    await f.writeAsString(text);
    return _ver(text);
  }

  @override
  Future<List<String>> list(String dir) async {
    final d = Directory('${root.path}$_sep${dir.replaceAll('/', _sep)}');
    if (!d.existsSync()) return [];
    return [
      for (final f in d.listSync().whereType<File>()) f.uri.pathSegments.last,
    ];
  }
}

File get _langFile => File('$homeDir$_sep.git_ledger_ui.json');

/// 화면 언어 ('ja' / 'en' / 'ko'). 없으면 null
Future<String?> loadLang() async {
  try {
    return (jsonDecode(_langFile.readAsStringSync()) as Map)['lang'] as String?;
  } catch (_) {
    return null;
  }
}

Future<void> saveLang(String l) async =>
    _langFile.writeAsStringSync(jsonEncode({'lang': l}));

File get _aiFile => File('$homeDir$_sep.git_ledger_ai.json');

/// AI 설정 (키 포함, 이 PC 에만). 없으면 Git ToDo 의 AI 설정을 가져옴
Future<Object?> loadAiJson() async {
  for (final f in [_aiFile, File('$homeDir$_sep.git_todo_ai.json')]) {
    try {
      if (f.existsSync()) return jsonDecode(f.readAsStringSync());
    } catch (_) {}
  }
  return null;
}

Future<void> saveAiJson(Map<String, dynamic> j) async =>
    _aiFile.writeAsStringSync(jsonEncode(j));
