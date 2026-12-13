// Git Ledger — 적을 걸 극한으로 줄이는 가계부 (Windows 메인 화면)
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'gh_backend.dart';
import 'ledger.dart';
import 'store.dart';

void main() => runApp(const App());

// ───────────────────────── 색 (GitHub 톤, git_todo 와 같은 계열) ─────────────────────────

class Pal {
  const Pal({
    required this.canvas,
    required this.subtle,
    required this.border,
    required this.fg,
    required this.muted,
    required this.accent,
    required this.good,
    required this.bad,
    required this.warn,
    required this.warnBg,
  });
  final Color canvas,
      subtle,
      border,
      fg,
      muted,
      accent,
      good,
      bad,
      warn,
      warnBg;

  static const light = Pal(
    canvas: Color(0xFFFFFFFF),
    subtle: Color(0xFFF6F8FA),
    border: Color(0xFFD1D9E0),
    fg: Color(0xFF1F2328),
    muted: Color(0xFF59636E),
    accent: Color(0xFF0969DA),
    good: Color(0xFF1A7F37),
    bad: Color(0xFFCF222E),
    warn: Color(0xFF9A6700),
    warnBg: Color(0xFFFFF8C5),
  );
  static const dark = Pal(
    canvas: Color(0xFF0D1117),
    subtle: Color(0xFF151B23),
    border: Color(0xFF3D444D),
    fg: Color(0xFFF0F6FC),
    muted: Color(0xFF9198A1),
    accent: Color(0xFF4493F8),
    good: Color(0xFF3FB950),
    bad: Color(0xFFFF7B72),
    warn: Color(0xFFD29922),
    warnBg: Color(0xFF272115),
  );
  static Pal of(BuildContext c) =>
      Theme.of(c).brightness == Brightness.dark ? dark : light;
}

const catColors = [
  Color(0xFF0969DA),
  Color(0xFF1A7F37),
  Color(0xFF8250DF),
  Color(0xFFBF3989),
  Color(0xFFBC4C00),
  Color(0xFF9A6700),
  Color(0xFF1B7C83),
  Color(0xFFCF222E),
];

Color catColor(Meta m, String c) {
  final i = m.categories.indexOf(c);
  return i < 0 ? const Color(0xFF818B98) : catColors[i % catColors.length];
}

ThemeData buildTheme(Pal p, Brightness b) => ThemeData(
  useMaterial3: true,
  brightness: b,
  colorScheme: ColorScheme.fromSeed(
    seedColor: p.accent,
    brightness: b,
    surface: p.canvas,
  ),
  scaffoldBackgroundColor: p.canvas,
  fontFamily: 'Pretendard',
  fontFamilyFallback: const ['Malgun Gothic', 'Yu Gothic UI', 'Segoe UI'],
  dividerColor: p.border,
);

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Git Ledger',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(Pal.light, Brightness.light),
    darkTheme: buildTheme(Pal.dark, Brightness.dark),
    locale: const Locale('ko'),
    supportedLocales: const [Locale('ko'), Locale('ja'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: const HomePage(),
  );
}

// ───────────────────────── 홈 (한 장에 전부 펼침) ─────────────────────────

class HomePage extends StatefulWidget {
  const HomePage({super.key, this.ledger});

  /// 테스트용으로 바꿔 끼울 수 있음
  final Ledger? ledger;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  LedgerConfig? cfg;
  Ledger? _lg;
  Ledger get lg => _lg!;
  bool needSetup = false;

  String ym = thisMonth();
  List<Json> items = [];
  Meta meta = Meta();
  MonthSummary? sum;
  bool busy = false;
  String? error;
  String? flash; // 방금 넣은 것 한 줄 안내

  final input = TextEditingController();
  final inputFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    init();
  }

  Future<void> init() async {
    if (widget.ledger != null) {
      cfg = LedgerConfig(local: '(테스트)');
      _lg = widget.ledger;
      return load();
    }
    var c = await loadConfig();
    if (c == null && supportsLocal) c = LedgerConfig(local: defaultLocalPath);
    if (c == null) {
      setState(() => needSetup = true); // 웹 첫 실행: GitHub 연결부터
      return;
    }
    use(c);
  }

  void use(LedgerConfig c) {
    setState(() {
      cfg = c;
      _lg = Ledger(makeBackend(c), dir: c.dir);
      needSetup = false;
    });
    load();
  }

  Future<void> openSettings() async {
    final r = await Navigator.push<LedgerConfig>(
      context,
      MaterialPageRoute(builder: (_) => SettingsPage(current: cfg)),
    );
    if (r != null) use(r);
  }

  @override
  void dispose() {
    input.dispose();
    inputFocus.dispose();
    super.dispose();
  }

  Future<void> load() async {
    if (_lg == null) return;
    setState(() => busy = true);
    try {
      final m = await lg.meta();
      final l = await lg.month(ym);
      final prev = await lg.month(shiftMonth(ym, -1));
      if (!mounted) return;
      setState(() {
        meta = m;
        items = l;
        sum = summarize(ym, l, m.jpyRate, prev: prev);
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> act(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
    await load();
  }

  String describe(Json e) {
    final cat = (e['category'] as String? ?? '');
    final money = e['currency'] == 'JPY'
        ? fmtMoney(e['amount'] as num, 'JPY')
        : fmtMoney(e['amount'] as num);
    final day = e['date'] == dateOf(DateTime.now())
        ? ''
        : ' (${(e['date'] as String).substring(5).replaceAll('-', '/')})';
    final k = e['kind'] == 'expense' ? '' : ' [${kindLabel[e['kind']]}]';
    return '${e['merchant']} $money$day$k · ${cat.isEmpty ? '확인 필요' : cat}';
  }

  Future<void> submitQuick() async {
    final lines = input.text
        .split(RegExp(r'[\n;]'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (lines.isEmpty) return;
    await act(() async {
      final (added, bad) = await lg.addQuick(lines);
      input.clear();
      setState(() {
        flash = [
          ...added.map(describe),
          if (bad.isNotEmpty) '금액을 못 찾음: ${bad.join(', ')}',
        ].join('   /   ');
      });
    });
    inputFocus.requestFocus();
  }

  Future<void> answer(Json e, String option) => act(() async {
    if (option == '이동') {
      await lg.update([
        {'id': e['id'], 'kind': 'transfer', 'status': 'ok', 'ask': null},
      ]);
    } else if (meta.categories.contains(option)) {
      await lg.update([
        {'id': e['id'], 'category': option},
      ]);
    } else {
      // AI 가 물어본 사정 (카테고리가 아닌 답) → 메모로 남기고 확인 끝
      final memo = [e['memo'], option].whereType<String>().join(' · ');
      await lg.update([
        {'id': e['id'], 'memo': memo, 'status': 'ok', 'ask': null},
      ]);
    }
  });

  Future<void> editEntry(Json e) async {
    final r = await showDialog<_EditResult>(
      context: context,
      builder: (_) => _EditDialog(entry: e, meta: meta),
    );
    if (r == null) return;
    if (r.delete) {
      await act(() async => lg.delete([e['id'] as String]));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '삭제함: ${e['merchant']} ${fmtMoney(e['amount'] as num, e['currency'] as String? ?? 'KRW')}',
          ),
          action: SnackBarAction(
            label: '되돌리기',
            onPressed: () => act(() async => lg.add([e])),
          ),
        ),
      );
    } else if (r.patch.isNotEmpty) {
      await act(
        () async => lg.update([
          {'id': e['id'], ...r.patch},
        ]),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    if (needSetup) return SettingsPage(onSaved: use);
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _topBar(p),
            if (busy) LinearProgressIndicator(minHeight: 2, color: p.accent),
            if (!busy) const SizedBox(height: 2),
            Expanded(
              child: LayoutBuilder(
                builder: (c, box) {
                  final wide = box.maxWidth >= 900;
                  final left = [
                    if (error != null) _errorBox(p),
                    _pendingSection(p),
                    _listSection(p),
                  ];
                  final right = [_summary(p)];
                  if (!wide) {
                    return ListView(
                      padding: const EdgeInsets.all(16),
                      // 폰: 입력 → 확인 필요 → 요약 → 내역
                      children: [
                        ...left.take(left.length - 1),
                        ...right,
                        const SizedBox(height: 20),
                        left.last,
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(24, 16, 12, 24),
                          children: left,
                        ),
                      ),
                      SizedBox(
                        width: 380,
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(12, 16, 24, 24),
                          children: right,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            _quickInput(p),
            _footer(p),
          ],
        ),
      ),
    );
  }

  Widget _topBar(Pal p) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    decoration: BoxDecoration(
      color: p.subtle,
      border: Border(bottom: BorderSide(color: p.border)),
    ),
    child: Row(
      children: [
        Icon(Icons.account_balance_wallet_outlined, color: p.fg, size: 22),
        if (MediaQuery.sizeOf(context).width >= 560) ...[
          const SizedBox(width: 8),
          Text(
            'Git Ledger',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: p.fg,
            ),
          ),
        ],
        const Spacer(),
        IconButton(
          tooltip: '지난달',
          onPressed: () {
            ym = shiftMonth(ym, -1);
            load();
          },
          icon: const Icon(Icons.chevron_left),
        ),
        Text(
          '${ym.substring(0, 4)}년 ${int.parse(ym.substring(5))}월',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: p.fg,
          ),
        ),
        IconButton(
          tooltip: '다음 달',
          onPressed: () {
            ym = shiftMonth(ym, 1);
            load();
          },
          icon: const Icon(Icons.chevron_right),
        ),
        if (ym != thisMonth())
          TextButton(
            onPressed: () {
              ym = thisMonth();
              load();
            },
            child: const Text('이번 달'),
          ),
        IconButton(
          tooltip: '새로고침',
          onPressed: busy ? null : load,
          icon: const Icon(Icons.refresh),
        ),
        IconButton(
          tooltip: '저장 위치 (GitHub 연결)',
          onPressed: openSettings,
          icon: const Icon(Icons.settings_outlined),
        ),
      ],
    ),
  );

  // 하단 고정 입력창 (채팅앱처럼 — 폰에선 엄지 위치, 키보드 바로 위)
  Widget _quickInput(Pal p) => Container(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
    decoration: BoxDecoration(
      color: p.canvas,
      border: Border(top: BorderSide(color: p.border)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
          child: Text(
            flash ?? '숫자만 쓰면 천 원 단위 (3 = 3,000원) · 만/원/엔 단위 OK · 앞에 어제/12/3 = 날짜 · + 수입 · > 이동(충전·인출) · ; 로 여러 건',
            style: TextStyle(
              fontSize: 13,
              color: flash != null ? p.good : p.muted,
              fontWeight: flash != null ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
        TextField(
          controller: input,
          focusNode: inputFocus,
          autofocus: true,
          style: const TextStyle(fontSize: 18),
          decoration: InputDecoration(
            hintText: '붕3   어제 다이소 12   편의점 680엔   +월급 350만   >트래블월렛 50만',
            hintStyle: TextStyle(color: p.muted, fontSize: 15),
            prefixIcon: const Icon(Icons.edit_note),
            suffixIcon: IconButton(
              tooltip: '기록 (Enter)',
              onPressed: submitQuick,
              icon: const Icon(Icons.keyboard_return),
            ),
            filled: true,
            fillColor: p.subtle,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: p.border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: p.border),
            ),
          ),
          onSubmitted: (_) => submitQuick(),
        ),
      ],
    ),
  );

  Widget _errorBox(Pal p) => Container(
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      border: Border.all(color: p.bad),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text('오류: $error', style: TextStyle(color: p.bad)),
  );

  Widget _sectionTitle(Pal p, String t, {Widget? trailing}) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Text(
          t,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: p.fg,
          ),
        ),
        const Spacer(),
        ?trailing,
      ],
    ),
  );

  Widget _pendingSection(Pal p) {
    final pend = items.where((e) => e['status'] == 'pending').toList();
    if (pend.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(p, '확인 필요 ${pend.length}건 — 버튼 1번이면 끝'),
        for (final e in pend) _pendingCard(p, e),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _pendingCard(Pal p, Json e) {
    final ask = e['ask'] is Map ? (e['ask'] as Map) : null;
    final q = (ask?['q'] as String?) ?? '어떤 지출이에요?';
    final opts = ask?['options'] is List
        ? (ask!['options'] as List).map((x) => '$x').toList()
        : meta.quickOptions(7);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.warnBg,
        border: Border.all(color: p.warn.withValues(alpha: .5)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '${(e['date'] as String).substring(5).replaceAll('-', '/')}  ',
                style: TextStyle(color: p.muted),
              ),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        '${e['merchant'] ?? ''}',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: p.fg,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _money(e),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: p.fg,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '고치기',
                visualDensity: VisualDensity.compact,
                onPressed: () => editEntry(e),
                icon: Icon(Icons.edit_outlined, size: 18, color: p.muted),
              ),
            ],
          ),
          Text(
            q,
            style: TextStyle(color: p.warn, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final o in opts)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: meta.categories.contains(o)
                        ? catColor(meta, o)
                        : p.fg,
                    side: BorderSide(color: p.border),
                    backgroundColor: p.canvas,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => answer(e, o),
                  child: Text(o),
                ),
              if (ask == null)
                TextButton(
                  onPressed: () => answer(e, '이동'),
                  child: Text('지출 아님 (이동)', style: TextStyle(color: p.muted)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _money(Json e) {
    final a = e['amount'] as num;
    if (e['currency'] == 'JPY') {
      return '${fmtMoney(a, 'JPY')} (≈${fmtMoney(krwOf(e, meta.jpyRate))})';
    }
    return fmtMoney(a);
  }

  Widget _listSection(Pal p) {
    final byDate = <String, List<Json>>{};
    for (final e in items) {
      byDate.putIfAbsent(e['date'] as String, () => []).add(e);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(p, '전체 내역 ${items.length}건'),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              '아직 기록이 없어요. 위에 "붕3" 처럼 쳐 보세요.',
              style: TextStyle(color: p.muted),
            ),
          ),
        for (final MapEntry(key: d, value: l) in byDate.entries) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: p.subtle,
              border: Border.all(color: p.border),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(6),
              ),
            ),
            child: Row(
              children: [
                Text(
                  _dayLabel(d),
                  style: TextStyle(fontWeight: FontWeight.w600, color: p.fg),
                ),
                const Spacer(),
                Text(
                  fmtMoney(
                    l
                        .where((e) => e['kind'] == 'expense')
                        .fold<int>(0, (a, e) => a + krwOf(e, meta.jpyRate)),
                  ),
                  style: TextStyle(color: p.muted),
                ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: p.border),
                right: BorderSide(color: p.border),
                bottom: BorderSide(color: p.border),
              ),
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(6),
              ),
            ),
            child: Column(
              children: [for (final (i, e) in l.indexed) _row(p, e, i > 0)],
            ),
          ),
        ],
      ],
    );
  }

  String _dayLabel(String d) {
    const wd = ['월', '화', '수', '목', '금', '토', '일'];
    final t = DateTime.parse(d);
    final today = dateOf(DateTime.now());
    final yest = dateOf(DateTime.now().subtract(const Duration(days: 1)));
    final tag = d == today ? '  오늘' : (d == yest ? '  어제' : '');
    return '${t.month}/${t.day} (${wd[t.weekday - 1]})$tag';
  }

  Widget _row(Pal p, Json e, bool topLine) {
    final cat = e['category'] as String? ?? '';
    final kind = e['kind'] as String? ?? 'expense';
    final pending = e['status'] == 'pending';
    final memo = e['memo'] as String? ?? '';
    final amountColor = kind == 'income'
        ? p.good
        : (kind == 'transfer' ? p.muted : p.fg);
    return InkWell(
      onTap: () => editEntry(e),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          border: topLine ? Border(top: BorderSide(color: p.border)) : null,
        ),
        child: Row(
          children: [
            if (e['time'] != null)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  '${e['time']}',
                  style: TextStyle(color: p.muted, fontSize: 13),
                ),
              ),
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      '${e['merchant'] ?? ''}',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.fg,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (kind != 'expense')
                    _chip(kindLabel[kind]!, kind == 'income' ? p.good : p.muted)
                  else if (pending)
                    _chip('확인 필요', p.warn)
                  else if (cat.isNotEmpty)
                    _chip(cat, catColor(meta, cat)),
                  if (memo.isNotEmpty)
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          memo,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: p.muted, fontSize: 13),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              '${kind == 'income' ? '+' : ''}${_money(e)}',
              style: TextStyle(
                color: amountColor,
                fontWeight: FontWeight.w600,
                decoration: kind == 'transfer'
                    ? TextDecoration.lineThrough
                    : null,
                decorationColor: p.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String t, Color c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: c.withValues(alpha: .12),
      border: Border.all(color: c.withValues(alpha: .45)),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      t,
      style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w600),
    ),
  );

  Widget _summary(Pal p) {
    final s = sum;
    if (s == null) return const SizedBox.shrink();
    final diff = s.expense - s.prevExpense;
    final maxCat = s.byCategory.isEmpty ? 1 : s.byCategory.first.$2;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${int.parse(s.month.substring(5))}월 지출',
            style: TextStyle(color: p.muted),
          ),
          const SizedBox(height: 2),
          Text(
            fmtMoney(s.expense),
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w700,
              color: p.fg,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            s.prevExpense == 0
                ? '지난달 기록 없음'
                : '지난달보다 ${fmtMoney(diff.abs())} ${diff >= 0 ? '더 씀' : '덜 씀'}',
            style: TextStyle(
              color: s.prevExpense == 0 ? p.muted : (diff > 0 ? p.bad : p.good),
              fontWeight: FontWeight.w600,
            ),
          ),
          if (s.income > 0) ...[
            const SizedBox(height: 4),
            Text('수입 ${fmtMoney(s.income)}', style: TextStyle(color: p.good)),
          ],
          if (s.pending > 0) ...[
            const SizedBox(height: 4),
            Text(
              '확인 필요 ${s.pending}건',
              style: TextStyle(color: p.warn, fontWeight: FontWeight.w600),
            ),
          ],
          const SizedBox(height: 16),
          Divider(height: 1, color: p.border),
          const SizedBox(height: 12),
          Text('카테고리별', style: TextStyle(color: p.muted)),
          const SizedBox(height: 8),
          if (s.byCategory.isEmpty) Text('—', style: TextStyle(color: p.muted)),
          for (final (c, v) in s.byCategory)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        c,
                        style: TextStyle(
                          color: p.fg,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        s.expense == 0
                            ? ''
                            : '${(v * 100 / s.expense).round()}%',
                        style: TextStyle(color: p.muted, fontSize: 12),
                      ),
                      const Spacer(),
                      Text(
                        fmtMoney(v),
                        style: TextStyle(
                          color: p.fg,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: v / maxCat,
                      minHeight: 6,
                      backgroundColor: p.subtle,
                      color: c == '확인 필요' ? p.warn : catColor(meta, c),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _footer(Pal p) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    decoration: BoxDecoration(
      color: p.subtle,
      border: Border(top: BorderSide(color: p.border)),
    ),
    child: Text(
      '${cfg == null
          ? ''
          : cfg!.isGitHub
          ? '저장: GitHub ${cfg!.repo}'
          : '저장: 이 PC (${cfg!.local})'}  ·  엔화 환율 1엔 = ${meta.jpyRate}원',
      style: TextStyle(color: p.muted, fontSize: 12),
    ),
  );
}

// ───────────────────────── 고치기 창 ─────────────────────────

class _EditResult {
  _EditResult(this.patch, {this.delete = false});
  final Json patch;
  final bool delete;
}

class _EditDialog extends StatefulWidget {
  const _EditDialog({required this.entry, required this.meta});
  final Json entry;
  final Meta meta;
  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late final e = widget.entry;
  late final date = TextEditingController(text: e['date'] as String);
  late final merchant = TextEditingController(
    text: e['merchant'] as String? ?? '',
  );
  late final amount = TextEditingController(text: '${e['amount']}');
  late final memo = TextEditingController(text: e['memo'] as String? ?? '');
  late String currency = e['currency'] as String? ?? 'KRW';
  late String kind = e['kind'] as String? ?? 'expense';
  late String category = e['category'] as String? ?? '';
  String? err;

  @override
  void dispose() {
    for (final c in [date, merchant, amount, memo]) {
      c.dispose();
    }
    super.dispose();
  }

  void save() {
    final a = int.tryParse(amount.text.replaceAll(',', '').trim());
    if (a == null || a <= 0) return setState(() => err = '금액은 0보다 큰 숫자');
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date.text.trim())) {
      return setState(() => err = '날짜는 YYYY-MM-DD');
    }
    final patch = <String, dynamic>{};
    void put(String k, Object v) {
      if (e[k] != v && !(v is String && v.isEmpty && e[k] == null))
        patch[k] = v;
    }

    put('date', date.text.trim());
    put('merchant', merchant.text.trim());
    put('amount', a);
    put('memo', memo.text.trim());
    put('currency', currency);
    put('kind', kind);
    put('category', category);
    if (kind != 'expense' && e['status'] == 'pending') patch['status'] = 'ok';
    Navigator.pop(context, _EditResult(patch));
  }

  @override
  Widget build(BuildContext context) {
    final cats = [...widget.meta.categories];
    if (category.isNotEmpty && !cats.contains(category)) cats.add(category);
    return AlertDialog(
      title: const Text('고치기'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<String>(
              segments: [
                for (final k in kinds)
                  ButtonSegment(value: k, label: Text(kindLabel[k]!)),
              ],
              selected: {kind},
              onSelectionChanged: (s) => setState(() => kind = s.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: merchant,
              decoration: const InputDecoration(labelText: '가게 / 내용'),
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: amount,
                    decoration: const InputDecoration(labelText: '금액'),
                  ),
                ),
                const SizedBox(width: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'KRW', label: Text('원')),
                    ButtonSegment(value: 'JPY', label: Text('엔')),
                  ],
                  selected: {currency},
                  onSelectionChanged: (s) => setState(() => currency = s.first),
                ),
              ],
            ),
            TextField(
              controller: date,
              decoration: const InputDecoration(labelText: '날짜 (YYYY-MM-DD)'),
            ),
            TextField(
              controller: memo,
              decoration: const InputDecoration(labelText: '메모'),
            ),
            if (kind == 'expense') ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final c in cats)
                    ChoiceChip(
                      label: Text(c),
                      selected: c == category,
                      onSelected: (_) => setState(() => category = c),
                    ),
                ],
              ),
            ],
            if (err != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(err!, style: TextStyle(color: Pal.of(context).bad)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () =>
              Navigator.pop(context, _EditResult({}, delete: true)),
          child: Text('삭제', style: TextStyle(color: Pal.of(context).bad)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        FilledButton(onPressed: save, child: const Text('저장')),
      ],
    );
  }
}

// ───────────────────────── 저장 위치 (GitHub 연결) ─────────────────────────

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, this.current, this.onSaved});

  /// 지금 설정 (첫 실행이면 null)
  final LedgerConfig? current;

  /// 있으면 저장 후 이걸 부름 (첫 실행 화면), 없으면 창을 닫으며 돌려줌
  final void Function(LedgerConfig)? onSaved;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final cur = widget.current;
  late bool useGh = !supportsLocal || cur == null || cur!.isGitHub;
  late final repo = TextEditingController(
    text: cur?.isGitHub == true ? cur!.repo : '',
  );
  late final token = TextEditingController(
    text: cur?.isGitHub == true ? cur!.token : '',
  );
  late final branch = TextEditingController(
    text: cur?.isGitHub == true ? cur!.branch : 'main',
  );
  bool migrate = true;
  int localCount = 0;
  bool busy = false;
  String? status;
  bool ok = false;

  @override
  void initState() {
    super.initState();
    if (cur != null && !cur!.isGitHub) {
      readLocalFiles(cur!).then((files) {
        final n = files.entries
            .where((e) => e.key.endsWith('.jsonl'))
            .fold<int>(
              0,
              (a, e) =>
                  a +
                  e.value.split('\n').where((l) => l.trim().isNotEmpty).length,
            );
        if (mounted) setState(() => localCount = n);
      });
    }
  }

  @override
  void dispose() {
    for (final c in [repo, token, branch]) {
      c.dispose();
    }
    super.dispose();
  }

  LedgerConfig _build() => useGh
      ? LedgerConfig(
          token: token.text.trim(),
          repo: repo.text
              .trim()
              .replaceFirst(RegExp(r'^https?://github.com/'), '')
              .replaceFirst(RegExp(r'\.git$'), ''),
          branch: branch.text.trim().isEmpty ? 'main' : branch.text.trim(),
        )
      : LedgerConfig(local: cur?.local ?? defaultLocalPath);

  Future<bool> _test() async {
    final c = _build();
    if (!c.isValid) {
      setState(() {
        ok = false;
        status = '저장소 이름(owner/name)과 토큰을 넣어 주세요';
      });
      return false;
    }
    setState(() {
      busy = true;
      status = '연결 확인 중…';
    });
    try {
      await GhBackend(c).read('${c.dir}/meta.json');
      setState(() {
        ok = true;
        status = '✓ 연결됨 (${c.repo})';
      });
      return true;
    } catch (e) {
      setState(() {
        ok = false;
        status = '✗ $e';
      });
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _save() async {
    final c = _build();
    if (useGh && !await _test()) return;
    setState(() => busy = true);
    try {
      if (useGh && migrate && localCount > 0) {
        setState(() => status = '이 PC 기록을 GitHub로 옮기는 중…');
        final n = await Ledger(
          GhBackend(c),
          dir: c.dir,
        ).importData(await readLocalFiles(cur!));
        setState(() => status = '✓ $n건 옮김');
      }
      await saveConfig(c);
      if (!mounted) return;
      if (widget.onSaved != null) {
        widget.onSaved!(c);
      } else {
        Navigator.pop(context, c);
      }
    } catch (e) {
      setState(() {
        ok = false;
        status = '✗ $e';
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    TextStyle step = TextStyle(color: p.fg, height: 1.6);
    return Scaffold(
      appBar: AppBar(
        title: const Text('저장 위치'),
        automaticallyImplyLeading: widget.onSaved == null,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (widget.onSaved != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    'Git Ledger 를 쓰려면 먼저 GitHub 저장소를 연결해 주세요. PC 앱·이 화면·Claude 가 같은 데이터를 봐요.',
                    style: TextStyle(color: p.fg, fontSize: 15),
                  ),
                ),
              if (supportsLocal) ...[
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('GitHub (폰·PC 같이)')),
                    ButtonSegment(value: false, label: Text('이 PC에만')),
                  ],
                  selected: {useGh},
                  onSelectionChanged: (v) => setState(() {
                    useGh = v.first;
                    status = null;
                  }),
                ),
                const SizedBox(height: 20),
              ],
              if (useGh) ...[
                Text(
                  '1. GitHub에서 private 저장소 만들기 (예: git_ledger_data)',
                  style: step,
                ),
                Text(
                  '2. GitHub → Settings → Developer settings → Fine-grained tokens → Generate new token',
                  style: step,
                ),
                Text('    · Repository access: 그 저장소만', style: step),
                Text(
                  '    · Permissions: Contents = Read and write',
                  style: step,
                ),
                Text('3. 아래에 저장소 이름과 토큰 넣기', style: step),
                const SizedBox(height: 12),
                TextField(
                  controller: repo,
                  decoration: const InputDecoration(
                    labelText: '저장소 (owner/name)',
                    hintText: 'brainfrags/git_ledger_data',
                  ),
                ),
                TextField(
                  controller: token,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: '토큰 (github_pat_…)',
                  ),
                ),
                TextField(
                  controller: branch,
                  decoration: const InputDecoration(labelText: '브랜치'),
                ),
                if (localCount > 0)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: migrate,
                    onChanged: (v) => setState(() => migrate = v ?? true),
                    title: Text('이 PC에 있던 기록 $localCount건도 GitHub로 옮기기'),
                  ),
                const SizedBox(height: 8),
                Text(
                  supportsLocal
                      ? '토큰은 이 PC의 %USERPROFILE%\\.git_ledger.json 에만 저장돼요 (Claude MCP 도 같이 씀).'
                      : '토큰은 이 브라우저에만 저장돼요.',
                  style: TextStyle(color: p.muted, fontSize: 13),
                ),
              ] else
                Text(
                  '이 PC에만 저장: ${cur?.local ?? defaultLocalPath}\n폰에서는 못 봐요.',
                  style: step,
                ),
              const SizedBox(height: 16),
              Row(
                children: [
                  if (useGh)
                    OutlinedButton(
                      onPressed: busy ? null : _test,
                      child: const Text('연결 테스트'),
                    ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: busy ? null : _save,
                    child: const Text('저장'),
                  ),
                  const SizedBox(width: 12),
                  if (busy)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
              if (status != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    status!,
                    style: TextStyle(
                      color: ok
                          ? p.good
                          : (status!.startsWith('✗') ? p.bad : p.muted),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
