// 화면 언어 (日本語 기본 / English / 한국어). 원문(한국어)을 키로 씀: tr('확인 필요')
import 'package:flutter/foundation.dart';

import 'ledger.dart';

const langs = ['ja', 'en', 'ko'];
const langNames = {'ja': '日本語', 'en': 'English', 'ko': '한국어'};

final lang = ValueNotifier<String>('ja');

int get _i => lang.value == 'ja' ? 0 : 1;

/// 한국어 원문 → [日本語, English]. {n} 같은 자리는 tr 의 두 번째 인자로 채움
const _t = <String, List<String>>{
  '확인 필요': ['要確認', 'To check'],
  '금액을 못 찾음: {x}': ['金額が見つかりません: {x}', 'No amount found: {x}'],
  '삭제함: {x}': ['削除しました: {x}', 'Deleted: {x}'],
  '되돌리기': ['元に戻す', 'Undo'],
  '지난달': ['前月', 'Previous month'],
  '다음 달': ['翌月', 'Next month'],
  '이번 달': ['今月', 'This month'],
  '새로고침': ['更新', 'Refresh'],
  '설정': ['設定', 'Settings'],
  '언어': ['言語', 'Language'],
  '저장 위치': ['保存先', 'Storage'],
  '숫자만 쓰면 천 원 단위 (3 = 3,000원) · 만/원/엔 단위 OK · 앞에 어제/12/3 = 날짜 · #태그 · + 수입 · > 이동 · ; 로 여러 건':
      [
        '数字だけなら千ウォン単位（3 = 3,000ウォン）· 万/ウォン/円 OK · 先頭に 昨日・12/3 で日付 · #タグ · + 収入 · > 振替 · ; で複数件',
        'Plain numbers are thousands of won (3 = ₩3,000) · 만/원/엔/円 units OK · start with 12/3 for a date · #tag · + income · > transfer · ; for several',
      ],
  '붕3   어제 다이소 12   편의점 680엔   +월급 350만   >트래블월렛 50만': [
    'たい焼き3   昨日 ダイソー 12   ローソン 680円   +給料 350万   >トラベルウォレット 50万',
    'coffee 4.5   12/3 Daiso 12   Lawson 680円   +salary 350만   >wallet 50만',
  ],
  '기록 (Enter)': ['記録 (Enter)', 'Add (Enter)'],
  '오류: {x}': ['エラー: {x}', 'Error: {x}'],
  '확인 필요 {n}건 — 버튼 1번이면 끝': [
    '要確認 {n}件 — ボタン1回で完了',
    '{n} to check — one tap each',
  ],
  '어떤 지출이에요?': ['何の支出ですか？', 'What was this for?'],
  '고치기': ['編集', 'Edit'],
  '지출 아님 (이동)': ['支出じゃない（振替）', 'Not spending (transfer)'],
  '전체 내역 {n}건': ['すべての記録 {n}件', 'All entries ({n})'],
  '아직 기록이 없어요. 아래 입력창에 "붕3" 처럼 쳐 보세요.': [
    'まだ記録がありません。下の入力欄に「たい焼き3」のように打ってみてください。',
    'No entries yet. Try typing "coffee 4.5" in the box below.',
  ],
  '오늘': ['今日', 'Today'],
  '어제': ['昨日', 'Yesterday'],
  '지난달 기록 없음': ['前月の記録なし', 'No data for last month'],
  '지난달보다 {x} 더 씀': ['前月より {x} 多い', '{x} more than last month'],
  '지난달보다 {x} 덜 씀': ['前月より {x} 少ない', '{x} less than last month'],
  '수입 {x}': ['収入 {x}', 'Income {x}'],
  '확인 필요 {n}건': ['要確認 {n}件', '{n} to check'],
  '카테고리별': ['カテゴリ別', 'By category'],
  '저장: GitHub {x}': ['保存先: GitHub {x}', 'Saved to: GitHub {x}'],
  '저장: 이 PC ({x})': ['保存先: このPC ({x})', 'Saved to: this PC ({x})'],
  '엔화 환율 1엔 = {x}원': ['円レート 1円 = {x}ウォン', 'JPY rate ¥1 = ₩{x}'],
  '금액은 0보다 큰 숫자': ['金額は0より大きい数字で', 'Amount must be greater than 0'],
  '날짜는 YYYY-MM-DD': ['日付は YYYY-MM-DD', 'Date must be YYYY-MM-DD'],
  '가게 / 내용': ['お店・内容', 'Shop / item'],
  '금액': ['金額', 'Amount'],
  '원': ['ウォン', 'KRW'],
  '엔': ['円', 'JPY'],
  '날짜 (YYYY-MM-DD)': ['日付 (YYYY-MM-DD)', 'Date (YYYY-MM-DD)'],
  '메모': ['メモ', 'Memo'],
  '삭제': ['削除', 'Delete'],
  '취소': ['キャンセル', 'Cancel'],
  '저장': ['保存', 'Save'],
  '저장소 이름(owner/name)과 토큰을 넣어 주세요': [
    'リポジトリ名（owner/name）とトークンを入力してください',
    'Enter the repository (owner/name) and token',
  ],
  '연결 확인 중…': ['接続を確認中…', 'Checking connection…'],
  '✓ 연결됨 ({x})': ['✓ 接続OK ({x})', '✓ Connected ({x})'],
  '이 PC 기록을 GitHub로 옮기는 중…': [
    'このPCの記録をGitHubに移動中…',
    "Moving this PC's entries to GitHub…",
  ],
  '✓ {n}건 옮김': ['✓ {n}件 移動しました', '✓ Moved {n}'],
  'Git Ledger 를 쓰려면 먼저 GitHub 저장소를 연결해 주세요. PC 앱·이 화면·Claude 가 같은 데이터를 봐요.': [
    'Git Ledger を使うには、まず GitHub リポジトリを接続してください。PCアプリ・この画面・Claude が同じデータを使います。',
    'To use Git Ledger, connect a GitHub repository first. The PC app, this page and Claude all share the same data.',
  ],
  'GitHub (폰·PC 같이)': ['GitHub（スマホ・PC共通）', 'GitHub (phone + PC)'],
  '이 PC에만': ['このPCのみ', 'This PC only'],
  '1. GitHub에서 private 저장소 만들기 (예: git_ledger_data)': [
    '1. GitHub で private リポジトリを作成（例: git_ledger_data）',
    '1. Create a private repository on GitHub (e.g. git_ledger_data)',
  ],
  '    · Repository access: 그 저장소만': [
    '    · Repository access: そのリポジトリのみ',
    '    · Repository access: only that repository',
  ],
  '3. 아래에 저장소 이름과 토큰 넣기': [
    '3. 下にリポジトリ名とトークンを入力',
    '3. Enter the repository and token below',
  ],
  '저장소 (owner/name)': ['リポジトリ (owner/name)', 'Repository (owner/name)'],
  '토큰 (github_pat_…)': ['トークン (github_pat_…)', 'Token (github_pat_…)'],
  '브랜치': ['ブランチ', 'Branch'],
  '이 PC에 있던 기록 {n}건도 GitHub로 옮기기': [
    'このPCの記録 {n}件もGitHubに移す',
    'Also move {n} entries from this PC to GitHub',
  ],
  '토큰은 이 PC의 %USERPROFILE%\\.git_ledger.json 에만 저장돼요 (Claude MCP 도 같이 씀).': [
    'トークンはこのPCの %USERPROFILE%\\.git_ledger.json にだけ保存されます（Claude MCP も共用）。',
    'The token is saved only in %USERPROFILE%\\.git_ledger.json on this PC (shared with Claude MCP).',
  ],
  '토큰은 이 브라우저에만 저장돼요.': [
    'トークンはこのブラウザにだけ保存されます。',
    'The token is saved only in this browser.',
  ],
  '이 PC에만 저장: {x}\n폰에서는 못 봐요.': [
    'このPCのみに保存: {x}\nスマホでは見られません。',
    'Saved only on this PC: {x}\nNot visible on your phone.',
  ],
  '연결 테스트': ['接続テスト', 'Test connection'],
  '자동 기록': ['自動記録', 'Auto-recorded'],
  '태그': ['タグ', 'Tags'],
  '태그별': ['タグ別', 'By tag'],
  '카테고리': ['カテゴリ', 'Categories'],
  '새 태그': ['新しいタグ', 'New tag'],
  '이름 바꾸기': ['名前を変更', 'Rename'],
  '위로': ['上へ', 'Up'],
  '아래로': ['下へ', 'Down'],
  '삭제할까요?': ['削除しますか？', 'Delete?'],
  '이 태그는 모든 기록에서 빠져요': [
    'このタグはすべての記録から外れます',
    'This tag will be removed from all entries',
  ],
  '이 카테고리 기록은 "{x}"로 옮겨져요': [
    'このカテゴリの記録は「{x}」に移ります',
    'Entries in this category will move to "{x}"',
  ],
  '같은 이름이 이미 있어요': ['同じ名前がもうあります', 'That name already exists'],
  '지출 합계': ['支出合計', 'Total spending'],
  '전체 기간 {n}건': ['全期間 {n}件', '{n} entries, all time'],
  '입력할 때 #태그 로 붙여요. 여행·사람 등 묶어 보기용 (한 기록에 여러 개)': [
    '入力時に #タグ で付けます。旅行・人などでまとめて見る用（1件に複数OK）',
    'Add with #tag when typing. For grouping by trip, person, etc. (several per entry)',
  ],
  '그날이 주말이면': ['その日が土日なら', 'If that day is a weekend'],
  '주말→금': ['土日→金', 'Wknd→Fri'],
  '주말→월': ['土日→月', 'Wknd→Mon'],
  '그대로': ['そのまま', 'Keep'],
  '앞당김 (금)': ['前倒し（金）', 'Move earlier (Fri)'],
  '미룸 (월)': ['後ろ倒し（月）', 'Move later (Mon)'],
  '고정 수입·지출': ['固定収入・支出', 'Fixed income & expenses'],
  '매달 정해진 날에 자동으로 기록돼요': [
    '毎月決まった日に自動で記録されます',
    'Recorded automatically on the set day every month',
  ],
  '매달 {d}일': ['毎月{d}日', 'Monthly, day {d}'],
  '아직 없어요': ['まだありません', 'None yet'],
  '추가': ['追加', 'Add'],
  '이름': ['名前', 'Name'],
  '매달 며칠 (1~31)': ['毎月何日（1〜31）', 'Day of month (1–31)'],
  '그날이 없는 달은 그 달 마지막 날': [
    'その日がない月は月末',
    'Uses the last day if the month is shorter',
  ],
  'AI가 읽는 중…': ['AIが読み取り中…', 'AI is reading…'],
  'AI가 분류하는 중…': ['AIが分類中…', 'AI is categorizing…'],
  '서비스': ['サービス', 'Service'],
  'API 키': ['APIキー', 'API key'],
  '이 기기에만 저장돼요 (GitHub에 안 올라감)': [
    'この端末にだけ保存されます（GitHubには上がりません）',
    'Saved only on this device (never uploaded to GitHub)',
  ],
  '가리기': ['隠す', 'Hide'],
  '보기': ['表示', 'Show'],
  '모델': ['モデル', 'Model'],
  '기본 ({x})': ['デフォルト ({x})', 'Default ({x})'],
  '모델 목록 업데이트': ['モデル一覧を更新', 'Update model list'],
  '모르는 가게는 AI가 분류 (애매하면 버튼으로 질문)': [
    '知らないお店はAIが分類（あいまいならボタンで質問）',
    'AI categorizes unknown shops (asks with buttons if unsure)',
  ],
  '카드 문자·명세서를 붙여넣으면 AI가 읽어서 기록': [
    'カードの通知・明細を貼り付けるとAIが読み取って記録',
    'Paste card messages or statements and AI records them',
  ],
  '저장하고 테스트': ['保存してテスト', 'Save & test'],
  '확인 중…': ['確認中…', 'Checking…'],
};

/// 기본 카테고리·종류 이름 (저장은 한국어 그대로, 화면만 바꿈)
const _names = <String, List<String>>{
  '식비': ['食費', 'Food'],
  '카페·간식': ['カフェ・おやつ', 'Cafe & snacks'],
  '배달': ['デリバリー', 'Delivery'],
  '장보기': ['食料品', 'Groceries'],
  '생활용품': ['日用品', 'Household'],
  '교통': ['交通', 'Transport'],
  '주거·공과금': ['住居・光熱費', 'Housing & utilities'],
  '통신·구독': ['通信・サブスク', 'Phone & subscriptions'],
  '의료': ['医療', 'Medical'],
  '교육·육아': ['教育・育児', 'Education & kids'],
  '쇼핑': ['ショッピング', 'Shopping'],
  '여가': ['レジャー', 'Leisure'],
  '여행': ['旅行', 'Travel'],
  '경조사·선물': ['冠婚葬祭・ギフト', 'Gifts & occasions'],
  '기타': ['その他', 'Other'],
  '확인 필요': ['要確認', 'To check'],
  '지출': ['支出', 'Expense'],
  '수입': ['収入', 'Income'],
  '이동': ['振替', 'Transfer'],
};

String tr(String ko, [Map<String, Object?> a = const {}]) {
  var s = lang.value == 'ko' ? ko : (_t[ko]?[_i] ?? ko);
  a.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
  return s;
}

/// 카테고리·종류 표시 이름 (마스터가 만든 카테고리는 그대로)
String nameOf(String c) => lang.value == 'ko' ? c : (_names[c]?[_i] ?? c);

String kindName(String kind) => nameOf(kindLabel[kind] ?? kind);

/// 금액: 한국어 '12,000원', 그 외 '₩12,000'. 엔화는 '¥680'
String money(num v, [String currency = 'KRW']) {
  if (currency == 'JPY' || lang.value == 'ko') return fmtMoney(v, currency);
  final s = fmtMoney(v.abs()).replaceAll('원', '');
  return '${v < 0 ? '-' : ''}₩$s';
}

const _monthsEn = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
const _monthsEnLong = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// '2026년 12월' / '2026年12月' / 'Dec 2026'
String monthTitle(String ym) {
  final y = ym.substring(0, 4), m = int.parse(ym.substring(5));
  return switch (lang.value) {
    'ja' => '$y年$m月',
    'en' => '${_monthsEn[m - 1]} $y',
    _ => '$y년 $m월',
  };
}

/// '12월 지출' / '12月の支出' / 'December spending'
String monthSpend(String ym) {
  final m = int.parse(ym.substring(5));
  return switch (lang.value) {
    'ja' => '$m月の支出',
    'en' => '${_monthsEnLong[m - 1]} spending',
    _ => '$m월 지출',
  };
}

/// 요일 (1 = 월요일)
String weekdayName(int wd) => switch (lang.value) {
  'ja' => '月火水木金土日'[wd - 1],
  'en' => const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][wd - 1],
  _ => '월화수목금토일'[wd - 1],
};

/// 주말 처리 이름
String weekendName(String w) => switch (w) {
  'before' => tr('앞당김 (금)'),
  'after' => tr('미룸 (월)'),
  _ => tr('그대로'),
};
