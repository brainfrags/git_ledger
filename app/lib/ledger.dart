// Git Ledger 핵심 로직 (순수 Dart, 플랫폼 무관 — PC 앱·웹앱·MCP가 같이 씀).
// 데이터: GitHub 저장소(또는 로컬 폴더)의
//   data/meta.json      카테고리·학습한 규칙·약어·환율
//   data/YYYY-MM.jsonl  그 달의 기록 (한 줄 = 한 건)
import 'dart:convert';

typedef Json = Map<String, dynamic>;

// ───────────────────────── 설정 ─────────────────────────

/// 저장 위치 설정.
///   GitHub: {"token": "github_pat_...", "repo": "owner/name", "branch": "main"}
///   로컬만: {"local": "D:\\...\\.git_ledger_data"}   (PC 전용)
/// PC 는 %USERPROFILE%\.git_ledger.json, 웹은 브라우저 저장소에 둠 (store_*.dart).
class LedgerConfig {
  LedgerConfig({
    this.token = '',
    this.repo = '',
    this.branch = 'main',
    this.dir = 'data',
    this.local,
  });

  final String token, repo, branch, dir;
  final String? local;

  bool get isGitHub => local == null;

  /// 쓸 수 있는 설정인지 (GitHub 면 토큰·저장소가 있어야 함)
  bool get isValid => !isGitHub || (token.isNotEmpty && repo.contains('/'));

  static LedgerConfig? fromJson(Object? v) {
    if (v is! Map) return null;
    final local = v['local'] as String?;
    final c = LedgerConfig(
      token: (v['token'] ?? '') as String,
      repo: (v['repo'] ?? '') as String,
      branch: (v['branch'] ?? 'main') as String,
      dir: (v['dir'] ?? 'data') as String,
      local: (local == null || local.isEmpty) ? null : local,
    );
    return c.isValid ? c : null;
  }

  Json toJson() => {
    if (local != null) 'local': local,
    if (local == null) ...{'token': token, 'repo': repo, 'branch': branch},
    'dir': dir,
  };
}

class LedgerError implements Exception {
  LedgerError(this.message);
  final String message;
  @override
  String toString() => message;
}

// ───────────────────────── 저장 백엔드 ─────────────────────────

/// 파일 하나 읽기/쓰기. version 이 다르면(남이 먼저 고침) write 가 null.
/// 구현: LocalBackend (store_io.dart), GhBackend (gh_backend.dart)
abstract class Backend {
  /// (내용, 버전). 파일이 없으면 (null, null)
  Future<(String?, String?)> read(String path);

  /// 성공하면 새 버전, 충돌이면 null
  Future<String?> write(
    String path,
    String text,
    String? version,
    String message,
  );

  /// 폴더 안 파일 이름들 (폴더가 없으면 빈 목록)
  Future<List<String>> list(String dir);
}

// ───────────────────────── 메타 (카테고리·학습) ─────────────────────────

const defaultCategories = [
  '식비',
  '카페·간식',
  '배달',
  '장보기',
  '생활용품',
  '교통',
  '주거·공과금',
  '통신·구독',
  '의료',
  '교육·육아',
  '쇼핑',
  '여가',
  '여행',
  '경조사·선물',
  '기타',
];

/// 처음부터 아는 가게/단어 → 카테고리 (학습한 규칙이 우선)
const builtinKeywords = {
  '스타벅스': '카페·간식',
  '스벅': '카페·간식',
  '카페': '카페·간식',
  '커피': '카페·간식',
  '메가커피': '카페·간식',
  '빽다방': '카페·간식',
  '투썸': '카페·간식',
  '붕어빵': '카페·간식',
  '배민': '배달',
  '배달의민족': '배달',
  '쿠팡이츠': '배달',
  '요기요': '배달',
  '이마트': '장보기',
  '홈플러스': '장보기',
  '롯데마트': '장보기',
  '마트': '장보기',
  '쿠팡': '쇼핑',
  '다이소': '생활용품',
  '올리브영': '생활용품',
  '택시': '교통',
  '카카오T': '교통',
  '버스': '교통',
  '지하철': '교통',
  '주유': '교통',
  '넷플릭스': '통신·구독',
  '유튜브': '통신·구독',
  '약국': '의료',
  '병원': '의료',
  '편의점': '식비',
  'GS25': '식비',
  'CU': '식비',
  '세븐일레븐': '식비',
  '점심': '식비',
  '저녁': '식비',
  '아침': '식비',
  // 日本語
  'ローソン': '식비',
  'セブン': '식비',
  'ファミマ': '식비',
  'コンビニ': '식비',
  'ランチ': '식비',
  'ご飯': '식비',
  'スタバ': '카페·간식',
  'カフェ': '카페·간식',
  'コーヒー': '카페·간식',
  'たい焼き': '카페·간식',
  'ダイソー': '생활용품',
  'タクシー': '교통',
  '電車': '교통',
  'バス': '교통',
  '地下鉄': '교통',
  'Suica': '교통',
  '病院': '의료',
  '薬局': '의료',
  // English
  'coffee': '카페·간식',
  'lunch': '식비',
  'dinner': '식비',
  'taxi': '교통',
};

class Meta {
  Meta({
    List<String>? categories,
    Map<String, String>? rules,
    Map<String, String>? shortcuts,
    List<String>? recent,
    List<Json>? recurring,
    List<String>? tags,
    this.jpyRate = 9.5,
  }) : tags = tags ?? [],
       categories = categories ?? [...defaultCategories],
       rules = rules ?? {},
       shortcuts = shortcuts ?? {},
       recent = recent ?? [],
       recurring = recurring ?? [];

  /// 카테고리 (순서 = 표시 순서)
  final List<String> categories;

  /// 학습한 규칙: 가게 이름 → 카테고리
  final Map<String, String> rules;

  /// 학습한 약어: '붕' → '붕어빵'
  final Map<String, String> shortcuts;

  /// 최근 쓴 카테고리 (확인 버튼 순서용, 앞이 최신)
  final List<String> recent;

  /// 태그 목록 (순서 = 표시 순서). 기록에 새 태그가 붙으면 자동으로 추가됨
  final List<String> tags;

  void addTags(Iterable<String> ts) {
    for (final t in ts) {
      if (!tags.contains(t)) tags.add(t);
    }
  }

  /// 1엔 = 몇 원 (엔화 기록에 krw 가 없을 때 환산용)
  double jpyRate;

  /// 고정 수입·지출: 매달 day 일에 자동 기록
  ///   {"id","name","amount","currency","kind","category","day",
  ///    "weekend": 'none' | 'before'(금요일로 앞당김) | 'after'(월요일로 미룸),
  ///    "since": 'YYYY-MM' 등록한 달, "last": 'YYYY-MM' 마지막으로 기록한 달}
  final List<Json> recurring;

  static Meta fromJson(Object? v) {
    if (v is! Map) return Meta();
    Map<String, String> m(Object? x) =>
        x is Map ? x.map((k, v) => MapEntry('$k', '$v')) : {};
    List<String> l(Object? x) => x is List ? x.map((e) => '$e').toList() : [];
    final cats = l(v['categories']);
    return Meta(
      categories: cats.isEmpty ? null : cats,
      rules: m(v['rules']),
      shortcuts: m(v['shortcuts']),
      recent: l(v['recent']),
      tags: l(v['tags']),
      recurring: [
        for (final r in (v['recurring'] as List? ?? []))
          if (r is Map) r.cast<String, dynamic>(),
      ],
      jpyRate: (v['jpyRate'] as num?)?.toDouble() ?? 9.5,
    );
  }

  Json toJson() => {
    'categories': categories,
    'rules': rules,
    'shortcuts': shortcuts,
    'recent': recent,
    'tags': tags,
    'recurring': recurring,
    'jpyRate': jpyRate,
  };

  /// 가게 이름 → 카테고리 추측 (학습 규칙 → 기본 단어). 모르면 null
  String? guess(String merchant) {
    final k = merchant.trim();
    if (k.isEmpty) return null;
    final r = rules[k] ?? rules[k.toLowerCase()];
    if (r != null) return r;
    for (final e in builtinKeywords.entries) {
      if (k.toLowerCase().contains(e.key.toLowerCase())) return e.value;
    }
    return null;
  }

  void touch(String category) {
    recent.remove(category);
    recent.insert(0, category);
    if (recent.length > 8) recent.removeRange(8, recent.length);
    if (!categories.contains(category)) categories.add(category);
  }

  /// 확인 버튼에 띄울 카테고리 (최근 → 기본 순, 중복 없이)
  List<String> quickOptions([int n = 6]) {
    final out = <String>[];
    for (final c in [...recent, ...categories]) {
      if (c == '기타' || out.contains(c)) continue;
      out.add(c);
      if (out.length >= n - 1) break;
    }
    return [...out, '기타'];
  }
}

// ───────────────────────── 기록 한 건 ─────────────────────────
//
// {
//   "id": "2026-12_mxk3a1",
//   "date": "2026-12-13",            // 필수
//   "time": "12:30",                 // 선택
//   "amount": 9500,                  // 필수, 그 통화의 정수
//   "currency": "KRW" | "JPY",
//   "krw": 88000,                    // JPY 일 때 원화 환산 (없으면 meta.jpyRate)
//   "kind": "expense" | "income" | "transfer",   // transfer = 이동 (지출 아님)
//   "merchant": "다이소",
//   "category": "생활용품",          // 비면 확인 필요
//   "memo": "",
//   "source": "quick" | "mcp" | "notify" | "statement" | "photo" | "app",
//   "status": "ok" | "pending",      // pending = 확인 필요
//   "ask": {"q": "...", "options": ["..."]},   // AI 가 묻고 싶은 것 (선택)
//   "createdAt": "2026-12-13T12:31:02"
// }

const kinds = ['expense', 'income', 'transfer'];
const kindLabel = {'expense': '지출', 'income': '수입', 'transfer': '이동'};

String stampOf(DateTime d) => d.toIso8601String().substring(0, 19);
String dateOf(DateTime d) => d.toIso8601String().substring(0, 10);
String monthOfDate(String date) => date.substring(0, 7);
String thisMonth([DateTime? now]) =>
    dateOf(now ?? DateTime.now()).substring(0, 7);

String shiftMonth(String ym, int delta) {
  final y = int.parse(ym.substring(0, 4)), m = int.parse(ym.substring(5, 7));
  final d = DateTime(y, m + delta, 1);
  return dateOf(d).substring(0, 7);
}

int _seq = 0;
String newId(String ym) =>
    '${ym}_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${(_seq++ % 36).toRadixString(36)}';

/// 원화 환산 금액
int krwOf(Json e, double jpyRate) {
  final a = (e['amount'] as num?)?.round() ?? 0;
  if (e['currency'] == 'JPY') {
    return (e['krw'] as num?)?.round() ?? (a * jpyRate).round();
  }
  return a;
}

/// '12,000원' / '¥1,200'
String fmtMoney(num v, [String currency = 'KRW']) {
  final neg = v < 0;
  final s = v.abs().round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  final n = '${neg ? '-' : ''}$b';
  return currency == 'JPY' ? '¥$n' : '$n원';
}

/// 받은 기록을 저장 모양으로 정리 (빈칸은 meta 로 채움)
Json normalize(Json raw, Meta meta, {String source = 'app', DateTime? now}) {
  final n = now ?? DateTime.now();
  final e = Json.of(raw);
  final date = (e['date'] as String?)?.trim();
  e['date'] = (date == null || date.isEmpty) ? dateOf(n) : date;
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(e['date'] as String)) {
    throw LedgerError('날짜 형식이 틀림: ${e['date']} (YYYY-MM-DD)');
  }
  final amt = e['amount'];
  if (amt is! num || amt <= 0) throw LedgerError('금액이 없거나 0 이하: $amt');
  e['amount'] = amt.round();
  e['currency'] = (e['currency'] as String?)?.toUpperCase() == 'JPY'
      ? 'JPY'
      : 'KRW';
  if (!kinds.contains(e['kind'])) e['kind'] = 'expense';
  e['merchant'] = ((e['merchant'] ?? '') as String).trim();
  var cat = ((e['category'] ?? '') as String).trim();
  if (cat.isEmpty && e['kind'] == 'expense') {
    cat = meta.guess(e['merchant'] as String) ?? '';
    if (cat.isNotEmpty) e.remove('ask'); // 아는 가게면 물어볼 필요 없음
  }
  e['category'] = cat;
  e['source'] ??= source;
  final tags = cleanTags(e['tags']);
  if (tags.isEmpty) {
    e.remove('tags');
  } else {
    e['tags'] = tags;
  }
  // 지출인데 카테고리를 모르거나, AI 가 물어볼 게 있으면 확인 필요
  final needAsk = e['ask'] is Map;
  if (e['status'] != 'ok' && e['status'] != 'pending') {
    e['status'] = (needAsk || (e['kind'] == 'expense' && cat.isEmpty))
        ? 'pending'
        : 'ok';
  }
  e['createdAt'] ??= stampOf(n);
  e['id'] ??= newId(monthOfDate(e['date'] as String));
  e.removeWhere(
    (k, v) => v == null || (v is String && v.isEmpty && k != 'category'),
  );
  return e;
}

/// 태그 목록 정리: 앞의 # 떼고, 빈 것·중복 빼기
List<String> cleanTags(Object? v) {
  if (v is! List) return [];
  final out = <String>[];
  for (final x in v) {
    final t = '$x'.trim().replaceFirst(RegExp(r'^#+'), '').trim();
    if (t.isNotEmpty && !out.contains(t)) out.add(t);
  }
  return out;
}

/// 기록의 태그
List<String> tagsOf(Json e) => cleanTags(e['tags']);

// ───────────────────────── 한 줄 입력 ("붕3", "어제 다이소 12") ─────────────────────────

final _amountRe = RegExp(
  r'([¥￥₩])?\s*(\d[\d,]*(?:\.\d+)?)\s*(만원|만|천원|천|원|엔|万円|千円|円|万|千|ウォン)?',
);

/// 한 줄 → 기록 (저장 전, normalize 전). 금액이 없으면 null.
///  - 날짜: 오늘/어제/그제/그저께, 12/3, 12.3 (맨 앞)
///  - 금액: 숫자만 쓰고 1000 미만이면 천 원 단위 (3 → 3,000원, 9.5 → 9,500원)
///          만/천/원 단위, 엔·円·¥ 는 엔화
///  - 맨 앞 '+' 는 수입, '>' 는 이동
///  - 나머지 글자는 가게/내용. 학습한 약어로 펼침 (붕 → 붕어빵)
Json? parseQuick(String line, Meta meta, {DateTime? now}) {
  final n = now ?? DateTime.now();
  var s = line.trim();
  if (s.isEmpty) return null;

  // #태그
  final tagRe = RegExp(r'#(\S+)');
  final tags = [for (final m in tagRe.allMatches(s)) m[1]!];
  s = s.replaceAll(tagRe, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  var kind = 'expense';
  if (s.startsWith('+')) {
    kind = 'income';
    s = s.substring(1).trim();
  } else if (s.startsWith('>')) {
    kind = 'transfer';
    s = s.substring(1).trim();
  }

  // 날짜
  var date = dateOf(n);
  final dm = RegExp(
    r'^(오늘|어제|그저께|그제|今日|昨日|一昨日|おととい|(\d{1,2})[/.](\d{1,2}))(?=\s|$|[^\d])',
  ).firstMatch(s);
  if (dm != null) {
    final w = dm[1]!;
    final back = {
      '오늘': 0,
      '어제': 1,
      '그제': 2,
      '그저께': 2,
      '今日': 0,
      '昨日': 1,
      '一昨日': 2,
      'おととい': 2,
    }[w];
    if (back != null) {
      date = dateOf(DateTime(n.year, n.month, n.day - back));
    } else {
      final mo = int.parse(dm[2]!), d = int.parse(dm[3]!);
      var y = n.year;
      if (DateTime(y, mo, d).isAfter(n)) y -= 1; // 미래 날짜면 작년
      date = dateOf(DateTime(y, mo, d));
    }
    s = s.substring(dm.end).trim();
  }

  // 금액: 마지막 숫자 덩어리
  final ms = _amountRe.allMatches(s).toList();
  if (ms.isEmpty) return null;
  final m = ms.last;
  final unit = m[3] ?? '';
  final yen = (m[1] == '¥' || m[1] == '￥') || unit == '엔' || unit.contains('円');
  var v = double.parse(m[2]!.replaceAll(',', ''));
  if (unit.contains('만') || unit.contains('万')) {
    v *= 10000;
  } else if (unit.contains('천') || unit.contains('千')) {
    v *= 1000;
  } else if (unit.isEmpty && m[1] == null && v < 1000) {
    v *= 1000; // 숫자만 = 천 원 단위
  }
  var name = (s.substring(0, m.start) + s.substring(m.end)).trim();
  name = name.replaceAll(RegExp(r'\s+'), ' ');

  // 약어 펼치기 (전체 → 단어별)
  if (meta.shortcuts.containsKey(name)) {
    name = meta.shortcuts[name]!;
  } else {
    name = name.split(' ').map((w) => meta.shortcuts[w] ?? w).join(' ');
  }

  return {
    'date': date,
    'amount': v.round(),
    'currency': yen ? 'JPY' : 'KRW',
    'kind': kind,
    'merchant': name,
    if (tags.isNotEmpty) 'tags': tags,
    'source': 'quick',
  };
}

// ───────────────────────── 장부 (읽기·쓰기) ─────────────────────────

class MonthSummary {
  MonthSummary({
    required this.month,
    required this.expense,
    required this.income,
    required this.byCategory,
    required this.pending,
    required this.count,
    required this.prevExpense,
    this.byTag = const [],
  });
  final String month;
  final int expense, income, count, prevExpense;

  /// 카테고리별 지출 (큰 순)
  final List<(String, int)> byCategory;

  /// 태그별 지출 (큰 순). 한 기록이 여러 태그에 들어갈 수 있어서 합이 총지출보다 클 수 있음
  final List<(String, int)> byTag;
  final int pending;

  Json toJson() => {
    'month': month,
    'expense_krw': expense,
    'income_krw': income,
    'prev_month_expense_krw': prevExpense,
    'count': count,
    'pending': pending,
    'by_category': [
      for (final (c, v) in byCategory) {'category': c, 'krw': v},
    ],
    'by_tag': [
      for (final (t, v) in byTag) {'tag': t, 'krw': v},
    ],
  };
}

MonthSummary summarize(
  String ym,
  List<Json> items,
  double jpyRate, {
  List<Json> prev = const [],
}) {
  int sumExp(List<Json> l) => l
      .where((e) => e['kind'] == 'expense')
      .fold(0, (a, e) => a + krwOf(e, jpyRate));
  final byCat = <String, int>{};
  for (final e in items.where((e) => e['kind'] == 'expense')) {
    final c = (e['category'] as String?)?.isNotEmpty == true
        ? e['category'] as String
        : '확인 필요';
    byCat[c] = (byCat[c] ?? 0) + krwOf(e, jpyRate);
  }
  final sorted = byCat.entries.toList()..sort((a, b) => b.value - a.value);
  final byTag = <String, int>{};
  for (final e in items.where((e) => e['kind'] == 'expense')) {
    for (final t in tagsOf(e)) {
      byTag[t] = (byTag[t] ?? 0) + krwOf(e, jpyRate);
    }
  }
  final tagSorted = byTag.entries.toList()..sort((a, b) => b.value - a.value);
  return MonthSummary(
    month: ym,
    expense: sumExp(items),
    income: items
        .where((e) => e['kind'] == 'income')
        .fold(0, (a, e) => a + krwOf(e, jpyRate)),
    byCategory: [for (final e in sorted) (e.key, e.value)],
    pending: items.where((e) => e['status'] == 'pending').length,
    count: items.length,
    prevExpense: sumExp(prev),
    byTag: [for (final e in tagSorted) (e.key, e.value)],
  );
}

/// 날짜·시각 순 (최근이 위)
void sortEntries(List<Json> l) => l.sort((a, b) {
  final c = '${b['date']} ${b['time'] ?? ''}'.compareTo(
    '${a['date']} ${a['time'] ?? ''}',
  );
  return c != 0 ? c : '${b['createdAt']}'.compareTo('${a['createdAt']}');
});

class Ledger {
  Ledger(this.backend, {this.dir = 'data'});
  final Backend backend;
  final String dir;

  String get _metaPath => '$dir/meta.json';
  String _monthPath(String ym) => '$dir/$ym.jsonl';

  static List<Json> _parseLines(String? text) => [
    for (final l in const LineSplitter().convert(text ?? ''))
      if (l.trim().isNotEmpty) (jsonDecode(l) as Map).cast<String, dynamic>(),
  ];

  static String _toLines(List<Json> l) {
    sortEntries(l);
    return l.map(jsonEncode).map((s) => '$s\n').join();
  }

  Future<Meta> meta() async {
    final (t, _) = await backend.read(_metaPath);
    return Meta.fromJson(t == null || t.trim().isEmpty ? null : jsonDecode(t));
  }

  Future<List<Json>> month(String ym) async {
    final (t, _) = await backend.read(_monthPath(ym));
    final l = _parseLines(t);
    sortEntries(l);
    return l;
  }

  Future<T> _mutate<T>(
    String path,
    String message,
    T Function(String? text) op,
    String Function(T) render,
  ) async {
    for (var i = 0; i < 5; i++) {
      final (t, ver) = await backend.read(path);
      final r = op(t);
      if (await backend.write(path, render(r), ver, message) != null) return r;
    }
    throw LedgerError('저장 충돌이 계속됨 — 잠시 후 다시 시도');
  }

  Future<Meta> mutateMeta(String message, void Function(Meta m) op) =>
      _mutate<Meta>(_metaPath, message, (t) {
        final m = Meta.fromJson(
          t == null || t.trim().isEmpty ? null : jsonDecode(t),
        );
        op(m);
        return m;
      }, (m) => '${const JsonEncoder.withIndent('  ').convert(m.toJson())}\n');

  Future<List<Json>> mutateMonth(
    String ym,
    String message,
    void Function(List<Json> items) op,
  ) => _mutate<List<Json>>(_monthPath(ym), message, (t) {
    final l = _parseLines(t);
    op(l);
    return l;
  }, _toLines);

  /// 여러 건 추가 (달별로 나눠 저장). 저장된 기록을 돌려줌
  Future<List<Json>> add(List<Json> raws, {String source = 'app'}) async {
    final m = await meta();
    final items = [for (final r in raws) normalize(r, m, source: source)];
    final byMonth = <String, List<Json>>{};
    for (final e in items) {
      byMonth.putIfAbsent(monthOfDate(e['date'] as String), () => []).add(e);
    }
    for (final MapEntry(key: ym, value: l) in byMonth.entries) {
      await mutateMonth(ym, 'add ${l.length}', (d) {
        final ids = d.map((e) => e['id']).toSet();
        d.addAll(l.where((e) => !ids.contains(e['id'])));
      });
    }
    await _registerTags(items, m);
    return items;
  }

  /// 한 줄 입력 여러 개 추가. (저장된 기록, 못 읽은 줄)
  Future<(List<Json>, List<String>)> addQuick(
    List<String> lines, {
    String source = 'quick',
  }) async {
    final m = await meta();
    final ok = <Json>[], bad = <String>[];
    for (final l in lines) {
      if (l.trim().isEmpty) continue;
      final e = parseQuick(l, m);
      if (e == null) {
        bad.add(l);
      } else {
        ok.add(e..['source'] = source);
      }
    }
    return (ok.isEmpty ? <Json>[] : await add(ok, source: source), bad);
  }

  /// id 로 고치기. 카테고리를 정해주면 그 가게 규칙을 학습.
  /// 날짜가 다른 달로 바뀌면 그 달 파일로 옮김. (고친 기록, 못 찾은 id)
  Future<(List<Json>, List<String>)> update(
    List<Json> patches, {
    bool learn = true,
  }) async {
    final out = <Json>[], missing = <String>[];
    final learned = <String, String>{};
    final shorts = <String, String>{};
    final byMonth = <String, List<Json>>{};
    for (final p in patches) {
      final id = p['id'] as String;
      byMonth.putIfAbsent(id.split('_').first, () => []).add(p);
    }
    for (final MapEntry(key: ym, value: ps) in byMonth.entries) {
      final mOut = <Json>[], mMissing = <String>[], moves = <Json>[];
      await mutateMonth(ym, 'update ${ps.length}', (d) {
        mOut.clear();
        mMissing.clear();
        moves.clear();
        for (final p in ps) {
          final i = d.indexWhere((e) => e['id'] == p['id']);
          if (i < 0) {
            mMissing.add(p['id'] as String);
            continue;
          }
          final e = d[i];
          // 짧게 쓴 이름을 늘려 고치면 약어로 학습 (붕 → 붕어빵)
          final oldMer = (e['merchant'] as String? ?? '').trim();
          final newMer = (p['merchant'] as String? ?? '').trim();
          if (learn &&
              newMer.length > oldMer.length &&
              oldMer.isNotEmpty &&
              oldMer.length <= 3 &&
              newMer.startsWith(oldMer)) {
            shorts[oldMer] = newMer;
          }
          p.forEach((k, v) {
            if (k == 'id') return;
            if (v == null || (v is String && v.isEmpty && k != 'category')) {
              e.remove(k);
            } else {
              e[k] = v;
            }
          });
          // 카테고리가 정해지면 확인 끝 + 물어본 것 지움
          if (p.containsKey('category') &&
              (e['category'] as String? ?? '').isNotEmpty) {
            if (!p.containsKey('status')) e['status'] = 'ok';
            e.remove('ask');
            final mer = (e['merchant'] as String? ?? '').trim();
            if (learn && mer.isNotEmpty) learned[mer] = e['category'] as String;
          }
          if (monthOfDate(e['date'] as String) != ym) {
            d.removeAt(i);
            moves.add(e);
          }
          mOut.add(e);
        }
      });
      out.addAll(mOut);
      missing.addAll(mMissing);
      for (final e in moves) {
        final to = monthOfDate(e['date'] as String);
        await mutateMonth(to, 'move ${e['id']}', (d) {
          d.removeWhere((x) => x['id'] == e['id']);
          d.add(e);
        });
      }
    }
    await _registerTags(out, await meta());
    if (learned.isNotEmpty || shorts.isNotEmpty) {
      await mutateMeta('learn ${learned.length + shorts.length}', (m) {
        m.shortcuts.addAll(shorts);
        m.rules.addAll(learned);
        learned.values.forEach(m.touch);
      });
    }
    return (out, missing);
  }

  /// id 로 지우기 (지운 개수)
  Future<int> delete(List<String> ids) async {
    var n = 0;
    final byMonth = <String, Set<String>>{};
    for (final id in ids) {
      byMonth.putIfAbsent(id.split('_').first, () => {}).add(id);
    }
    for (final MapEntry(key: ym, value: s) in byMonth.entries) {
      var k = 0;
      await mutateMonth(ym, 'delete ${s.length}', (d) {
        final before = d.length;
        d.removeWhere((e) => s.contains(e['id']));
        k = before - d.length;
      });
      n += k;
    }
    return n;
  }

  /// 다른 저장소의 데이터 파일(이름 → 내용)을 합쳐 넣음. 같은 id 는 건너뜀.
  /// 로컬 → GitHub 로 옮길 때 씀. 들어간 기록 수를 돌려줌
  Future<int> importData(Map<String, String> files) async {
    var n = 0;
    for (final MapEntry(key: name, value: text) in files.entries) {
      if (name == 'meta.json') {
        final src = Meta.fromJson(
          text.trim().isEmpty ? null : jsonDecode(text),
        );
        await mutateMeta('import meta', (m) {
          for (final c in src.categories) {
            if (!m.categories.contains(c)) m.categories.add(c);
          }
          src.rules.forEach((k, v) => m.rules.putIfAbsent(k, () => v));
          src.shortcuts.forEach((k, v) => m.shortcuts.putIfAbsent(k, () => v));
          for (final c in src.recent) {
            if (!m.recent.contains(c)) m.recent.add(c);
          }
        });
      } else if (RegExp(r'^\d{4}-\d{2}\.jsonl$').hasMatch(name)) {
        final l = _parseLines(text);
        var k = 0;
        await mutateMonth(name.substring(0, 7), 'import ${l.length}', (d) {
          final ids = d.map((e) => e['id']).toSet();
          final add = l.where((e) => !ids.contains(e['id'])).toList();
          k = add.length;
          d.addAll(add);
        });
        n += k;
      }
    }
    return n;
  }

  Future<void> _registerTags(List<Json> items, Meta m) async {
    final fresh = {for (final e in items) ...tagsOf(e)}
        .where((t) => !m.tags.contains(t))
        .toList();
    if (fresh.isNotEmpty) {
      await mutateMeta('tags +${fresh.length}', (mm) => mm.addTags(fresh));
    }
  }

  /// 기록이 있는 달들 (오래된 순)
  Future<List<String>> months() async {
    final re = RegExp(r'^\d{4}-\d{2}\.jsonl$');
    return [
      for (final f in await backend.list(dir))
        if (re.hasMatch(f)) f.substring(0, 7),
    ]..sort();
  }

  /// 모든 달의 기록을 고침. change 가 true 를 돌려준 기록 수
  Future<int> _rewriteAll(String message, bool Function(Json e) change) async {
    var n = 0;
    for (final ym in await months()) {
      final cur = await month(ym);
      if (!cur.any((e) => change(Json.of(e)))) continue; // 바뀔 게 없으면 안 씀
      var k = 0;
      await mutateMonth(ym, message, (d) {
        k = 0;
        for (final e in d) {
          if (change(e)) k++;
        }
      });
      n += k;
    }
    return n;
  }

  /// 태그가 붙은 기록 전부 (모든 달, 최근이 위)
  Future<List<Json>> withTag(String tag) async {
    final out = <Json>[];
    for (final ym in await months()) {
      out.addAll((await month(ym)).where((e) => tagsOf(e).contains(tag)));
    }
    sortEntries(out);
    return out;
  }

  Future<void> addCategory(String c) => mutateMeta('category +$c', (m) {
    if (!m.categories.contains(c)) m.categories.add(c);
  });

  Future<void> addTag(String t) => mutateMeta('tag +$t', (m) => m.addTags([t]));

  /// 카테고리·태그 순서 바꾸기 (delta = -1 위로, +1 아래로)
  Future<void> moveItem(bool isTag, String name, int delta) =>
      mutateMeta('move $name', (m) {
        final l = isTag ? m.tags : m.categories;
        final i = l.indexOf(name), j = i + delta;
        if (i < 0 || j < 0 || j >= l.length) return;
        l[i] = l[j];
        l[j] = name;
      });

  /// 카테고리 이름 바꾸기 — 지난 기록·학습 규칙·고정 항목까지 같이
  Future<int> renameCategory(String from, String to) async {
    if (from == to || to.trim().isEmpty) return 0;
    await mutateMeta('category $from → $to', (m) {
      final i = m.categories.indexOf(from);
      if (m.categories.contains(to)) {
        m.categories.remove(from);
      } else if (i >= 0) {
        m.categories[i] = to;
      }
      m.rules.updateAll((k, v) => v == from ? to : v);
      for (var k = 0; k < m.recent.length; k++) {
        if (m.recent[k] == from) m.recent[k] = to;
      }
      for (final r in m.recurring) {
        if (r['category'] == from) r['category'] = to;
      }
    });
    return _rewriteAll('category $from → $to', (e) {
      if (e['category'] != from) return false;
      e['category'] = to;
      return true;
    });
  }

  /// 카테고리 지우기 — 그 기록들은 '기타'로 (기타가 없으면 확인 필요로)
  Future<int> deleteCategory(String c) async {
    final m0 = await meta();
    final to = (c != '기타' && m0.categories.contains('기타')) ? '기타' : '';
    await mutateMeta('category -$c', (m) {
      m.categories.remove(c);
      m.recent.remove(c);
      m.rules.removeWhere((k, v) => v == c);
      for (final r in m.recurring) {
        if (r['category'] == c) r['category'] = to;
      }
    });
    return _rewriteAll('category -$c', (e) {
      if (e['category'] != c) return false;
      e['category'] = to;
      if (to.isEmpty && e['kind'] == 'expense') e['status'] = 'pending';
      return true;
    });
  }

  /// 태그 이름 바꾸기 (같은 이름이 있으면 합쳐짐)
  Future<int> renameTag(String from, String to) async {
    to = to.trim().replaceFirst(RegExp(r'^#+'), '');
    if (from == to || to.isEmpty) return 0;
    await mutateMeta('tag $from → $to', (m) {
      final i = m.tags.indexOf(from);
      if (m.tags.contains(to)) {
        m.tags.remove(from);
      } else if (i >= 0) {
        m.tags[i] = to;
      }
    });
    return _rewriteAll('tag $from → $to', (e) {
      final t = tagsOf(e);
      if (!t.contains(from)) return false;
      e['tags'] = cleanTags([for (final x in t) x == from ? to : x]);
      return true;
    });
  }

  /// 태그 지우기 — 모든 기록에서 빠짐
  Future<int> deleteTag(String tag) async {
    await mutateMeta('tag -$tag', (m) => m.tags.remove(tag));
    return _rewriteAll('tag -$tag', (e) {
      final t = tagsOf(e);
      if (!t.contains(tag)) return false;
      t.remove(tag);
      if (t.isEmpty) {
        e.remove('tags');
      } else {
        e['tags'] = t;
      }
      return true;
    });
  }

  /// 고정 수입·지출 중 날짜가 된 것을 기록 (여러 기기에서 불러도 중복 없음,
  /// 지운 건 다시 안 생김). 새로 기록한 것을 돌려줌
  Future<List<Json>> applyRecurring({DateTime? now}) async {
    final n = now ?? DateTime.now();
    final m = await meta();
    if (m.recurring.isEmpty) return [];
    final today = dateOf(n), cur = thisMonth(n);
    final floor = shiftMonth(cur, -2); // 너무 옛날 건 안 채움
    final due = <String, List<Json>>{};
    final last = <String, String>{};
    for (final r in m.recurring) {
      final id = '${r['id']}';
      var ym = r['last'] is String
          ? shiftMonth(r['last'] as String, 1)
          : (r['since'] as String? ?? cur);
      if (ym.compareTo(floor) < 0) ym = floor;
      while (ym.compareTo(cur) <= 0) {
        final y = int.parse(ym.substring(0, 4)),
            mo = int.parse(ym.substring(5));
        final lastDay = DateTime(y, mo + 1, 0).day;
        final day = ((r['day'] as num?)?.round() ?? 1).clamp(1, lastDay);
        var dt = DateTime(y, mo, day);
        // 주말이면 앞당김(금요일) / 미룸(월요일)
        final wd = dt.weekday; // 6 = 토, 7 = 일
        if (wd >= 6 && r['weekend'] == 'before') {
          dt = dt.subtract(Duration(days: wd - 5));
        } else if (wd >= 6 && r['weekend'] == 'after') {
          dt = dt.add(Duration(days: 8 - wd));
        }
        final date = dateOf(dt);
        if (date.compareTo(today) > 0) break; // 아직 그날이 안 옴
        // id 앞부분 = 실제로 저장되는 달 (앞당겨서 전달로 넘어가도 맞게)
        final fileYm = monthOfDate(date);
        due
            .putIfAbsent(fileYm, () => [])
            .add(
              normalize(
                {
                  'id': fileYm == ym ? '${ym}_r$id' : '${fileYm}_r$id-$ym',
                  'date': date,
                  'amount': r['amount'],
                  'currency': r['currency'] ?? 'KRW',
                  'kind': r['kind'] ?? 'income',
                  'merchant': r['name'] ?? '',
                  'category': r['category'] ?? '',
                },
                m,
                source: 'recurring',
                now: n,
              ),
            );
        last[id] = ym;
        ym = shiftMonth(ym, 1);
      }
    }
    if (due.isEmpty) return [];
    final out = <Json>[];
    for (final MapEntry(key: ym, value: l) in due.entries) {
      final added = <Json>[];
      await mutateMonth(ym, 'recurring ${l.length}', (d) {
        added.clear();
        final ids = d.map((e) => e['id']).toSet();
        added.addAll(l.where((e) => !ids.contains(e['id'])));
        d.addAll(added);
      });
      out.addAll(added);
    }
    await mutateMeta('recurring done', (mm) {
      for (final r in mm.recurring) {
        final l = last['${r['id']}'];
        final old = r['last'] as String?;
        if (l != null && (old == null || l.compareTo(old) > 0)) r['last'] = l;
      }
    });
    return out;
  }

  Future<MonthSummary> summary(String ym) async {
    final m = await meta();
    final cur = await month(ym);
    final prev = await month(shiftMonth(ym, -1));
    return summarize(ym, cur, m.jpyRate, prev: prev);
  }
}
