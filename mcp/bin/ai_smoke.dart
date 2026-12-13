// AI 연결 실제 확인 (데이터는 안 건드림): 저장된 AI 설정으로 문자 읽기·분류를 한 번씩 불러 봄
import 'dart:convert';

import '../../app/lib/ai.dart';
import '../../app/lib/ledger.dart';

Future<void> main() async {
  final ai = await AiConfig.load();
  if (!ai.ready) {
    print('AI 키 없음');
    return;
  }
  print('provider=${ai.provider} model=${ai.modelOrDefault}');
  final meta = Meta();
  final sms = '''[Web발신]
신한카드(1234)승인 홍*동
12,000원(일시불)
12/13 12:30 스타벅스 강남점
누적1,234,567원
[Web발신]
현대카드 승인 홍*동 3,500원 12/13 13:05 GS25 역삼점''';
  print('looksLikePaste=${looksLikePaste(sms)}');
  final ents = await extractEntries(sms, meta, uiLang: 'ja');
  print(const JsonEncoder.withIndent(' ').convert(ents));
  final r = await classifyEntries(
    [
      {'id': 'a', 'merchant': '동네빵집', 'amount': 7000, 'currency': 'KRW'},
      {'id': 'b', 'merchant': '김민수', 'amount': 30000, 'currency': 'KRW'},
    ],
    meta,
    uiLang: 'ja',
  );
  print(const JsonEncoder.withIndent(' ').convert(r));
}
