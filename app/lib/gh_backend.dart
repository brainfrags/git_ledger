// GitHub 저장소를 파일 저장소로 쓰는 백엔드 (Contents API). PC·웹·MCP 공용.
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'ledger.dart';

/// 웹(브라우저)에서는 User-Agent 등 일부 헤더를 못 넣음
const _isWeb = bool.fromEnvironment('dart.library.js_interop');

class GhBackend implements Backend {
  GhBackend(this.cfg, {http.Client? client}) : _http = client ?? http.Client();
  final LedgerConfig cfg;
  final http.Client _http;

  Uri _uri(String path, [Map<String, String>? q]) =>
      Uri.https('api.github.com', '/repos/${cfg.repo}/contents/$path', q);

  Map<String, String> get _headers => {
    'Authorization': 'Bearer ${cfg.token}',
    'Accept': 'application/vnd.github+json',
    if (!_isWeb) 'X-GitHub-Api-Version': '2022-11-28',
    if (!_isWeb) 'User-Agent': 'git_ledger',
  };

  String _explain(int code, String text) {
    if (code == 401) return 'GitHub 토큰이 틀렸거나 만료됨';
    if (code == 403) return 'GitHub 토큰에 이 저장소 권한(Contents 읽기/쓰기)이 없음';
    if (code == 404) return '저장소를 못 찾음 (${cfg.repo}) — 이름·토큰 권한 확인';
    return 'GitHub 오류 $code: ${text.length > 200 ? text.substring(0, 200) : text}';
  }

  @override
  Future<(String?, String?)> read(String path) async {
    // t= : 브라우저/프록시 캐시 때문에 방금 쓴 내용이 옛날 걸로 보이는 것 방지
    final rs = await _http
        .get(
          _uri(path, {
            'ref': cfg.branch,
            't': '${DateTime.now().millisecondsSinceEpoch}',
          }),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    final text = utf8.decode(rs.bodyBytes);
    if (rs.statusCode == 404) {
      final repo = await _http.get(
        Uri.https('api.github.com', '/repos/${cfg.repo}'),
        headers: _headers,
      );
      if (repo.statusCode != 200) {
        throw LedgerError(_explain(repo.statusCode, repo.body));
      }
      return (null, null); // 저장소는 있고 파일만 없음
    }
    if (rs.statusCode != 200) throw LedgerError(_explain(rs.statusCode, text));
    final j = jsonDecode(text) as Json;
    final content = utf8.decode(
      base64.decode((j['content'] as String).replaceAll('\n', '')),
    );
    return (content, j['sha'] as String);
  }

  @override
  Future<List<String>> list(String dir) async {
    final rs = await _http
        .get(
          _uri(dir, {
            'ref': cfg.branch,
            't': '${DateTime.now().millisecondsSinceEpoch}',
          }),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    if (rs.statusCode == 404) return [];
    final text = utf8.decode(rs.bodyBytes);
    if (rs.statusCode != 200) throw LedgerError(_explain(rs.statusCode, text));
    final j = jsonDecode(text);
    if (j is! List) return [];
    return [
      for (final f in j)
        if (f is Map && f['type'] == 'file') '${f['name']}',
    ];
  }

  @override
  Future<String?> write(
    String path,
    String text,
    String? version,
    String message,
  ) async {
    final rs = await _http
        .put(
          _uri(path),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'message': message,
            'content': base64.encode(utf8.encode(text)),
            'branch': cfg.branch,
            'sha': ?version,
          }),
        )
        .timeout(const Duration(seconds: 20));
    final body = utf8.decode(rs.bodyBytes);
    if (rs.statusCode == 200 || rs.statusCode == 201) {
      return ((jsonDecode(body) as Json)['content'] as Json)['sha'] as String;
    }
    if (rs.statusCode == 409 || rs.statusCode == 422) return null;
    throw LedgerError(_explain(rs.statusCode, body));
  }
}
