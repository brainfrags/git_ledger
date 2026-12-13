// Git Ledger MCP 서버 (stdio). 데이터는 앱과 같은 설정(~/.git_ledger.json) 사용.
import 'dart:convert';
import 'dart:io';

// 앱과 같은 로직 공유 (순수 Dart 파일)
import '../../app/lib/ledger.dart';
import '../../app/lib/store_io.dart';

const _entryProps = {
  'date': {'type': 'string', 'description': 'YYYY-MM-DD (생략 = 오늘)'},
  'time': {'type': 'string', 'description': 'HH:MM (선택)'},
  'amount': {'type': 'number', 'description': '금액 (그 통화의 정수, 양수)'},
  'currency': {'type': 'string', 'description': "'KRW'(기본) 또는 'JPY'"},
  'krw': {'type': 'number', 'description': 'JPY 일 때 실제 원화 금액을 알면 (명세서 등)'},
  'kind': {
    'type': 'string',
    'description':
        "'expense' 지출(기본) / 'income' 수입 / 'transfer' 이동 — 내 계좌·지갑 사이 이동(트래블월렛 충전, ATM 인출, 내 일본 계좌 입금, 카드값 결제)은 반드시 transfer. 지출로 두 번 세지 않기 위함",
  },
  'merchant': {'type': 'string', 'description': '가게/상대 이름'},
  'category': {
    'type': 'string',
    'description': '카테고리 (get_meta 의 categories 중에서). 확실하지 않으면 비워 둠 → 확인 필요로 들어감',
  },
  'memo': {'type': 'string'},
  'tags': {
    'type': 'array',
    'items': {'type': 'string'},
    'description':
        '태그 (여러 개, # 없이). 카테고리와 별개로 여행·사람·용도로 묶어 보기용 (예: 2026연말귀국, 아이, 회사경비). 쓸 수 있는 태그는 get_meta 의 tags — 새 태그도 됨',
  },
  'ask': {
    'type': 'object',
    'description':
        '사람만 아는 걸 물어야 할 때: {"q": "질문", "options": ["보기1", ...]}. 앱에서 버튼 1번으로 답함. 보기는 카테고리 이름이면 누르는 즉시 분류됨',
    'properties': {
      'q': {'type': 'string'},
      'options': {
        'type': 'array',
        'items': {'type': 'string'},
      },
    },
  },
};

const tools = [
  {
    'name': 'quick_add',
    'description':
        '한 줄 입력 여러 개를 그대로 기록. 규칙: 맨 앞 날짜(오늘/어제/그제/12/3), 숫자만 쓰고 1000 미만이면 천 원 단위(3 → 3,000원, 9.5 → 9,500원), 만/천/원 단위 가능, 엔·円·¥ 는 엔화, 맨 앞 + 는 수입, > 는 이동. 학습한 약어는 펼쳐짐. 마스터가 쓴 말을 거의 그대로 넣을 때 사용.',
    'inputSchema': {
      'type': 'object',
      'properties': {
        'lines': {
          'type': 'array',
          'items': {'type': 'string'},
        },
      },
      'required': ['lines'],
    },
  },
  {
    'name': 'add_entries',
    'description':
        '구조화된 기록 여러 건 추가 (영수증·명세서·스크린샷을 읽은 결과 등). 카테고리를 모르면 비워 두거나 ask 로 질문. 같은 결제가 이미 있는지 list_entries 로 먼저 확인할 것.',
    'inputSchema': {
      'type': 'object',
      'properties': {
        'entries': {
          'type': 'array',
          'items': {
            'type': 'object',
            'properties': _entryProps,
            'required': ['amount'],
          },
        },
      },
      'required': ['entries'],
    },
  },
  {
    'name': 'list_entries',
    'description': '한 달 기록 (최근이 위). status=pending 은 확인 필요.',
    'inputSchema': {
      'type': 'object',
      'properties': {
        'month': {'type': 'string', 'description': 'YYYY-MM (생략 = 이번 달)'},
        'pending_only': {'type': 'boolean'},
        'category': {'type': 'string'},
        'kind': {'type': 'string'},
        'query': {'type': 'string', 'description': '가게·메모에 이 글자가 든 것만'},
        'tag': {'type': 'string', 'description': '이 태그가 붙은 것만'},
      },
    },
  },
  {
    'name': 'update_entries',
    'description':
        'id 로 고치기. 넘긴 필드만 바뀜 (빈 문자열 = 지움). category 를 정하면 확인 완료 + 그 가게 규칙을 학습(learn=false 면 학습 안 함).',
    'inputSchema': {
      'type': 'object',
      'properties': {
        'updates': {
          'type': 'array',
          'items': {
            'type': 'object',
            'properties': {
              'id': {'type': 'string'},
              ..._entryProps,
              'status': {'type': 'string', 'description': "'ok' 또는 'pending'"},
            },
            'required': ['id'],
          },
        },
        'learn': {'type': 'boolean'},
      },
      'required': ['updates'],
    },
  },
  {
    'name': 'delete_entries',
    'description': 'id 로 지우기',
    'inputSchema': {
      'type': 'object',
      'properties': {
        'ids': {
          'type': 'array',
          'items': {'type': 'string'},
        },
      },
      'required': ['ids'],
    },
  },
  {
    'name': 'month_summary',
    'description': '한 달 요약: 지출·수입 합계(원화 환산, 이동 제외), 카테고리별, 지난달 지출, 확인 필요 개수',
    'inputSchema': {
      'type': 'object',
      'properties': {
        'month': {'type': 'string', 'description': 'YYYY-MM (생략 = 이번 달)'},
      },
    },
  },
  {
    'name': 'tag_total',
    'description': '태그 하나의 전체 기간 합계와 기록 (여행별 결산 등). 지출 합계는 원화 환산, 이동 제외',
    'inputSchema': {
      'type': 'object',
      'properties': {
        'tag': {'type': 'string'},
      },
      'required': ['tag'],
    },
  },
  {
    'name': 'get_meta',
    'description': '카테고리 목록, 학습한 가게 규칙, 약어, 엔화 환율(1엔=몇 원), 고정 수입·지출(recurring)',
    'inputSchema': {'type': 'object', 'properties': {}},
  },
  {
    'name': 'set_meta',
    'description':
        '학습 데이터 고치기. shortcuts: 약어 추가 {"붕":"붕어빵"}, rules: 가게→카테고리 추가, remove_*: 지우기, categories: 목록 통째로 교체, jpy_rate: 1엔=몇 원',
    'inputSchema': {
      'type': 'object',
      'properties': {
        'shortcuts': {'type': 'object'},
        'rules': {'type': 'object'},
        'remove_shortcuts': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'remove_rules': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'categories': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'jpy_rate': {'type': 'number'},
        'recurring': {
          'type': 'array',
          'description':
              '고정 수입·지출 목록 통째로 교체 (get_meta 의 recurring 을 고쳐서 넘길 것). 항목: {id, name, amount, currency, kind, category, day(1~31), since(YYYY-MM), last}',
          'items': {'type': 'object'},
        },
      },
    },
  },
];

late final Ledger lg;

Future<Object> callTool(String name, Json a) async {
  switch (name) {
    case 'quick_add':
      final (items, bad) = await lg.addQuick(
        (a['lines'] as List).cast<String>(),
        source: 'mcp',
      );
      return {
        'added': items,
        if (bad.isNotEmpty) 'not_understood': bad,
      };
    case 'add_entries':
      final items = await lg.add(
        (a['entries'] as List).map((e) => (e as Map).cast<String, dynamic>()).toList(),
        source: 'mcp',
      );
      return {'added': items};
    case 'list_entries':
      await lg.applyRecurring(); // 고정 수입·지출 중 날짜가 된 것 먼저 기록
      final ym = (a['month'] as String?) ?? thisMonth();
      var l = await lg.month(ym);
      if (a['pending_only'] == true) {
        l = l.where((e) => e['status'] == 'pending').toList();
      }
      if (a['category'] is String) {
        l = l.where((e) => e['category'] == a['category']).toList();
      }
      if (a['kind'] is String) l = l.where((e) => e['kind'] == a['kind']).toList();
      if (a['tag'] is String) {
        l = l.where((e) => tagsOf(e).contains(a['tag'])).toList();
      }
      final q = (a['query'] as String?)?.trim() ?? '';
      if (q.isNotEmpty) {
        l = l
            .where((e) => '${e['merchant']} ${e['memo'] ?? ''}'.contains(q))
            .toList();
      }
      return {'month': ym, 'count': l.length, 'entries': l};
    case 'update_entries':
      final (items, missing) = await lg.update(
        (a['updates'] as List).map((e) => (e as Map).cast<String, dynamic>()).toList(),
        learn: a['learn'] != false,
      );
      return {'updated': items, if (missing.isNotEmpty) 'not_found': missing};
    case 'delete_entries':
      return {'deleted': await lg.delete((a['ids'] as List).cast<String>())};
    case 'month_summary':
      await lg.applyRecurring();
      return (await lg.summary((a['month'] as String?) ?? thisMonth())).toJson();
    case 'tag_total':
      final m = await lg.meta();
      final l = await lg.withTag(a['tag'] as String);
      return {
        'tag': a['tag'],
        'expense_krw': l
            .where((e) => e['kind'] == 'expense')
            .fold<int>(0, (s, e) => s + krwOf(e, m.jpyRate)),
        'count': l.length,
        'entries': l,
      };
    case 'get_meta':
      return (await lg.meta()).toJson();
    case 'set_meta':
      final m = await lg.mutateMeta('meta', (m) {
        if (a['shortcuts'] is Map) {
          m.shortcuts.addAll((a['shortcuts'] as Map).map((k, v) => MapEntry('$k', '$v')));
        }
        if (a['rules'] is Map) {
          m.rules.addAll((a['rules'] as Map).map((k, v) => MapEntry('$k', '$v')));
        }
        for (final k in (a['remove_shortcuts'] as List? ?? [])) {
          m.shortcuts.remove(k);
        }
        for (final k in (a['remove_rules'] as List? ?? [])) {
          m.rules.remove(k);
        }
        if (a['categories'] is List) {
          m.categories
            ..clear()
            ..addAll((a['categories'] as List).map((e) => '$e'));
        }
        if (a['jpy_rate'] is num) m.jpyRate = (a['jpy_rate'] as num).toDouble();
        if (a['recurring'] is List) {
          m.recurring
            ..clear()
            ..addAll(
              (a['recurring'] as List).map(
                (e) => (e as Map).cast<String, dynamic>(),
              ),
            );
        }
      });
      return m.toJson();
  }
  throw LedgerError('알 수 없는 도구: $name');
}

void send(Json msg) => stdout.add(utf8.encode('${jsonEncode(msg)}\n'));

Future<void> main() async {
  final cfg = loadConfigSync() ?? LedgerConfig(local: defaultLocalPath);
  lg = Ledger(makeBackend(cfg), dir: cfg.dir);
  await for (final line
      in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    if (line.trim().isEmpty) continue;
    Json req;
    try {
      req = jsonDecode(line) as Json;
    } catch (_) {
      continue;
    }
    final id = req['id'];
    if (id == null) continue; // 알림
    Json ok(Object r) => {'jsonrpc': '2.0', 'id': id, 'result': r};
    switch (req['method']) {
      case 'initialize':
        final params = (req['params'] ?? {}) as Json;
        send(
          ok({
            'protocolVersion': params['protocolVersion'] ?? '2025-06-18',
            'capabilities': {'tools': {}},
            'serverInfo': {'name': 'git-ledger', 'version': '0.1.0'},
            'instructions':
                '마스터의 가계부 (Windows 앱 Git Ledger 와 같은 데이터). 원칙: 마스터가 적을 걸 극한으로 줄임 — '
                '날짜·금액·가게·분류는 최대한 알아서 채우고, 사람만 아는 것만 ask 로 버튼 질문. '
                '내 돈끼리 옮긴 건(충전·인출·카드값) kind=transfer. 엔화는 currency=JPY. 앱 화면 기본 언어는 일본어 — ask 의 질문·보기는 일본어로 쓰되, 카테고리를 보기로 줄 땐 get_meta 의 카테고리 이름(한국어 키) 그대로 (앱이 번역해 보여줌). '
                '지출 기록·조회·요약·확인 필요 처리 요청 시 사용. ${cfg.isGitHub ? '저장: GitHub ${cfg.repo}' : '저장: 로컬 ${cfg.local}'}',
          }),
        );
      case 'ping':
        send(ok({}));
      case 'tools/list':
        send(ok({'tools': tools}));
      case 'tools/call':
        final p = req['params'] as Json;
        try {
          final r = await callTool(
            p['name'] as String,
            ((p['arguments'] ?? {}) as Map).cast<String, dynamic>(),
          );
          send(
            ok({
              'content': [
                {'type': 'text', 'text': jsonEncode(r)},
              ],
            }),
          );
        } catch (e) {
          send(
            ok({
              'content': [
                {'type': 'text', 'text': '오류: $e'},
              ],
              'isError': true,
            }),
          );
        }
      default:
        send({
          'jsonrpc': '2.0',
          'id': id,
          'error': {
            'code': -32601,
            'message': 'Method not found: ${req['method']}',
          },
        });
    }
  }
}
