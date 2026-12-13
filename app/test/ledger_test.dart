import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:git_ledger/ledger.dart';
import 'package:git_ledger/store_io.dart';

void main() {
  final now = DateTime(2026, 12, 13, 12);
  final meta = Meta(shortcuts: {'붕': '붕어빵'});

  group('한 줄 입력', () {
    test('붕3 → 붕어빵 3,000원', () {
      final e = parseQuick('붕3', meta, now: now)!;
      expect(e['merchant'], '붕어빵');
      expect(e['amount'], 3000);
      expect(e['currency'], 'KRW');
      expect(e['date'], '2026-12-13');
    });
    test('어제 다이소 12 → 12,000원, 어제 날짜', () {
      final e = parseQuick('어제 다이소 12', meta, now: now)!;
      expect(e['merchant'], '다이소');
      expect(e['amount'], 12000);
      expect(e['date'], '2026-12-12');
    });
    test('점심 9.5 → 9,500원', () {
      expect(parseQuick('점심 9.5', meta, now: now)!['amount'], 9500);
    });
    test('단위: 1.2만, 3500원, 12,000', () {
      expect(parseQuick('마트 1.2만', meta, now: now)!['amount'], 12000);
      expect(parseQuick('택시 3500원', meta, now: now)!['amount'], 3500);
      expect(parseQuick('쿠팡 12,000', meta, now: now)!['amount'], 12000);
    });
    test('엔화: 편의점 680엔, ¥1200 로손', () {
      final a = parseQuick('편의점 680엔', meta, now: now)!;
      expect([a['amount'], a['currency']], [680, 'JPY']);
      final b = parseQuick('¥1200 로손', meta, now: now)!;
      expect([b['amount'], b['currency'], b['merchant']], [1200, 'JPY', '로손']);
    });
    test('12/3 날짜, + 수입, > 이동', () {
      expect(parseQuick('12/3 약국 8', meta, now: now)!['date'], '2026-12-03');
      expect(parseQuick('+월급 350만', meta, now: now)!['kind'], 'income');
      expect(parseQuick('>트래블월렛 50만', meta, now: now)!['kind'], 'transfer');
    });
    test('日本語: 昨日 ダイソー 12, ローソン 680円, ホテル 2万円, 3万ウォン', () {
      final a = parseQuick('昨日 ダイソー 12', meta, now: now)!;
      expect(
        [a['date'], a['amount'], a['currency']],
        ['2026-12-12', 12000, 'KRW'],
      );
      final b = parseQuick('ローソン 680円', meta, now: now)!;
      expect([b['amount'], b['currency']], [680, 'JPY']);
      final c = parseQuick('ホテル 2万円', meta, now: now)!;
      expect([c['amount'], c['currency']], [20000, 'JPY']);
      final d = parseQuick('ご飯 3万ウォン', meta, now: now)!;
      expect([d['amount'], d['currency']], [30000, 'KRW']);
      expect(meta.guess('ローソン'), '식비');
    });
    test('#태그: 라멘 1200엔 #일본 #아이', () {
      final e = parseQuick('라멘 1200엔 #일본 #아이', meta, now: now)!;
      expect(e['merchant'], '라멘');
      expect([e['amount'], e['currency']], [1200, 'JPY']);
      expect(e['tags'], ['일본', '아이']);
    });
    test('금액 없으면 null', () {
      expect(parseQuick('다이소', meta, now: now), isNull);
    });
  });

  group('장부', () {
    late Directory tmp;
    late Ledger lg;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('ledger_test');
      lg = Ledger(LocalBackend(tmp));
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    test('아는 가게는 자동 분류, 모르는 가게는 확인 필요', () async {
      final (items, bad) = await lg.addQuick(['다이소 5', '동네빵집 7', '뭐지']);
      expect(bad, ['뭐지']);
      expect(items[0]['category'], '생활용품');
      expect(items[0]['status'], 'ok');
      expect(items[1]['category'], '');
      expect(items[1]['status'], 'pending');
    });

    test('카테고리를 고치면 학습해서 다음부터 자동', () async {
      final (items, _) = await lg.addQuick(['동네빵집 7']);
      await lg.update([
        {'id': items[0]['id'], 'category': '카페·간식'},
      ]);
      final m = await lg.meta();
      expect(m.rules['동네빵집'], '카페·간식');
      expect(m.recent.first, '카페·간식');
      final (again, _) = await lg.addQuick(['동네빵집 4']);
      expect(again[0]['category'], '카페·간식');
      expect(again[0]['status'], 'ok');
    });

    test('짧게 쓴 이름을 고치면 약어 학습', () async {
      final (items, _) = await lg.addQuick(['떡3']);
      await lg.update([
        {'id': items[0]['id'], 'merchant': '떡볶이', 'category': '식비'},
      ]);
      final m = await lg.meta();
      expect(m.shortcuts['떡'], '떡볶이');
      final (again, _) = await lg.addQuick(['떡4']);
      expect(again[0]['merchant'], '떡볶이');
      expect(again[0]['category'], '식비');
    });

    test('날짜를 다른 달로 바꾸면 그 달로 옮겨짐', () async {
      final (items, _) = await lg.addQuick(['다이소 5']);
      final id = items[0]['id'] as String;
      final ym = id.split('_').first;
      final other = shiftMonth(ym, -1);
      await lg.update([
        {'id': id, 'date': '$other-15'},
      ]);
      expect(await lg.month(ym), isEmpty);
      expect((await lg.month(other)).single['id'], id);
    });

    test('월 요약: 이동은 지출에서 빠지고 엔화는 환산', () async {
      final ym = thisMonth();
      await lg.add([
        {'date': '$ym-01', 'amount': 10000, 'merchant': '다이소'},
        {
          'date': '$ym-02',
          'amount': 1000,
          'currency': 'JPY',
          'merchant': '로손',
          'category': '식비',
        },
        {
          'date': '$ym-03',
          'amount': 500000,
          'kind': 'transfer',
          'merchant': '트래블월렛',
        },
        {
          'date': '$ym-04',
          'amount': 3000000,
          'kind': 'income',
          'merchant': '월급',
        },
      ]);
      final s = await lg.summary(ym);
      expect(s.expense, 10000 + 9500);
      expect(s.income, 3000000);
      expect(s.byCategory.first, ('생활용품', 10000));
    });

    test('다른 저장소 데이터 합치기 (로컬 → GitHub 옮기기)', () async {
      final (items, _) = await lg.addQuick(['다이소 5', '동네빵집 7']);
      await lg.update([
        {'id': items[1]['id'], 'category': '카페·간식'},
      ]);
      final files = await readLocalFiles(LedgerConfig(local: tmp.path));
      final tmp2 = Directory.systemTemp.createTempSync('ledger_test2');
      final dst = Ledger(LocalBackend(tmp2));
      expect(await dst.importData(files), 2);
      expect(await dst.importData(files), 0); // 두 번 해도 중복 없음
      expect((await dst.meta()).rules['동네빵집'], '카페·간식');
      tmp2.deleteSync(recursive: true);
    });

    test('AI 가 물어봐도 아는 가게면 질문 없이 분류', () async {
      final items = await lg.add([
        {
          'amount': 3500,
          'merchant': 'GS25 역삼점',
          'ask': {
            'q': '?',
            'options': ['식비', '기타'],
          },
        },
      ]);
      expect(items[0]['category'], '식비');
      expect(items[0]['status'], 'ok');
      expect(items[0].containsKey('ask'), false);
    });

    test('고정 수입: 그날이 되면 기록, 중복 없음, 지운 건 다시 안 생김', () async {
      await lg.mutateMeta('t', (m) {
        m.recurring.add({
          'id': 'pay',
          'name': '월급',
          'amount': 3500000,
          'kind': 'income',
          'day': 25,
          'since': '2026-11',
        });
        m.recurring.add({
          'id': 'rent',
          'name': '월세',
          'amount': 800000,
          'kind': 'expense',
          'category': '주거·공과금',
          'day': 31,
          'since': '2026-11',
        });
      });
      // 12/13: 11월 것만 (11/25 월급, 11/30 월세 — 31일이 없으면 말일)
      var got = await lg.applyRecurring(now: DateTime(2026, 12, 13));
      expect(got.map((e) => e['date']).toList()..sort(), [
        '2026-11-25',
        '2026-11-30',
      ]);
      expect(await lg.applyRecurring(now: DateTime(2026, 12, 13)), isEmpty);
      // 12/26: 12월 월급
      got = await lg.applyRecurring(now: DateTime(2026, 12, 26));
      expect(got.single['id'], '2026-12_rpay');
      expect(got.single['kind'], 'income');
      // 지워도 다시 안 생김
      await lg.delete(['2026-12_rpay']);
      expect(await lg.applyRecurring(now: DateTime(2026, 12, 27)), isEmpty);
      // 월세는 카테고리 있어서 확인 필요 아님
      final nov = await lg.month('2026-11');
      expect(nov.firstWhere((e) => e['merchant'] == '월세')['status'], 'ok');
    });

    test('고정: 주말이면 앞당김(금)·미룸(월), 전달로 넘어가도 맞는 달에 저장', () async {
      await lg.mutateMeta('t', (m) {
        // 2027-01-24 = 일요일
        m.recurring.add({
          'id': 'b',
          'name': 'B',
          'amount': 1000,
          'day': 24,
          'weekend': 'before',
          'since': '2027-01',
        });
        m.recurring.add({
          'id': 'a',
          'name': 'A',
          'amount': 1000,
          'day': 24,
          'weekend': 'after',
          'since': '2027-01',
        });
        // 2026-11-01 = 일요일 → 앞당기면 10/30(금)
        m.recurring.add({
          'id': 'c',
          'name': 'C',
          'amount': 1000,
          'day': 1,
          'weekend': 'before',
          'since': '2026-11',
        });
      });
      final got = await lg.applyRecurring(now: DateTime(2027, 1, 26));
      String dateOfName(String n) =>
          got.firstWhere((e) => e['merchant'] == n)['date'] as String;
      expect(dateOfName('B'), '2027-01-22');
      expect(dateOfName('A'), '2027-01-25');
      final c =
          got.where((e) => e['merchant'] == 'C').map((e) => e['date']).toList()
            ..sort();
      expect(c.first, '2026-10-30');
      final oct = await lg.month('2026-10');
      expect(oct.single['id'], startsWith('2026-10_'));
      // 다시 불러도 중복 없음
      expect(await lg.applyRecurring(now: DateTime(2027, 1, 26)), isEmpty);
    });

    test('태그: 자동 등록, 태그별 합계, 전체 기간 조회, 이름 바꾸기·지우기', () async {
      await lg.add([
        {
          'date': '2026-12-30',
          'amount': 1000,
          'currency': 'JPY',
          'merchant': '라멘',
          'category': '식비',
          'tags': ['#연말귀국'],
        },
        {
          'date': '2027-01-02',
          'amount': 20000,
          'merchant': '호텔',
          'category': '여행',
          'tags': ['연말귀국', '아이'],
        },
        {
          'date': '2027-01-03',
          'amount': 5000,
          'merchant': '다이소',
          'tags': ['아이'],
        },
      ]);
      expect((await lg.meta()).tags, ['연말귀국', '아이']);
      final trip = await lg.withTag('연말귀국');
      expect(trip.length, 2);
      final s = summarize('2027-01', await lg.month('2027-01'), 9.5);
      expect(s.byTag, [('아이', 25000), ('연말귀국', 20000)]);
      expect(await lg.renameTag('연말귀국', '2026연말'), 2);
      expect((await lg.withTag('2026연말')).length, 2);
      expect((await lg.meta()).tags, ['2026연말', '아이']);
      expect(await lg.deleteTag('아이'), 2);
      expect(
        (await lg.month('2027-01')).every((e) => !tagsOf(e).contains('아이')),
        true,
      );
    });

    test('카테고리: 이름 바꾸면 기록·규칙도, 지우면 기타로', () async {
      final (items, _) = await lg.addQuick(['동네빵집 7']);
      await lg.update([
        {'id': items[0]['id'], 'category': '카페·간식'},
      ]);
      expect(await lg.renameCategory('카페·간식', '간식'), 1);
      var m = await lg.meta();
      expect(m.categories.contains('간식'), true);
      expect(m.categories.contains('카페·간식'), false);
      expect(m.rules['동네빵집'], '간식');
      expect((await lg.month(thisMonth())).single['category'], '간식');
      expect(await lg.deleteCategory('간식'), 1);
      m = await lg.meta();
      expect(m.rules.containsKey('동네빵집'), false);
      expect((await lg.month(thisMonth())).single['category'], '기타');
      await lg.moveItem(false, '기타', -1);
      m = await lg.meta();
      expect(m.categories.indexOf('기타'), m.categories.length - 2);
    });

    test('지우기', () async {
      final (items, _) = await lg.addQuick(['다이소 5', '약국 3']);
      expect(await lg.delete([items[0]['id'] as String]), 1);
      expect((await lg.month(thisMonth())).length, 1);
    });
  });
}
