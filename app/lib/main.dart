// Git Ledger — 적을 걸 극한으로 줄이는 가계부 (Windows 메인 화면)
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'ai.dart';
import 'gh_backend.dart';
import 'i18n.dart';
import 'ledger.dart';
import 'store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final l = await loadLang();
  if (l != null && langs.contains(l)) lang.value = l;
  runApp(const App());
}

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

/// 태그 색 (이름으로 고정)
Color tagColor(String t) =>
    catColors[t.codeUnits.fold<int>(7, (a, c) => (a * 31 + c) & 0x7fffffff) %
        catColors.length];

ThemeData buildTheme(Pal p, Brightness b, [String l = 'ja']) => ThemeData(
  useMaterial3: true,
  brightness: b,
  colorScheme: ColorScheme.fromSeed(
    seedColor: p.accent,
    brightness: b,
    surface: p.canvas,
  ),
  scaffoldBackgroundColor: p.canvas,
  fontFamily: 'Pretendard',
  // 한자는 언어에 맞는 글꼴로 (일본어 = 일본식 자형)
  fontFamilyFallback: l == 'ja'
      ? const ['Yu Gothic UI', 'Meiryo', 'Malgun Gothic', 'Segoe UI']
      : const ['Malgun Gothic', 'Yu Gothic UI', 'Segoe UI'],
  dividerColor: p.border,
);

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: lang,
    builder: (_, l, _) => MaterialApp(
      title: 'Git Ledger',
      locale: Locale(l),
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Pal.light, Brightness.light, l),
      darkTheme: buildTheme(Pal.dark, Brightness.dark, l),
      supportedLocales: const [Locale('ja'), Locale('en'), Locale('ko')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const HomePage(),
    ),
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
  bool flashBad = false;

  final input = TextEditingController();
  final inputFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    init();
  }

  Future<void> init() async {
    await AiConfig.load();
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
      MaterialPageRoute(
        builder: (_) => SettingsPage(current: cfg, ledger: _lg),
      ),
    );
    if (r != null) {
      use(r);
    } else {
      load(); // 언어·고정 수입 등이 바뀌었을 수 있음
    }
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
      // 고정 수입·지출: 그날이 된 것 자동 기록
      final auto = await lg.applyRecurring();
      if (auto.isNotEmpty && mounted) {
        setState(() {
          flashBad = false;
          flash = '${tr('자동 기록')}: ${auto.map(describe).join('   /   ')}';
        });
      }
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
    final money = money_(e);
    final day = e['date'] == dateOf(DateTime.now())
        ? ''
        : ' (${(e['date'] as String).substring(5).replaceAll('-', '/')})';
    final k = e['kind'] == 'expense'
        ? ''
        : ' [${kindName(e['kind'] as String)}]';
    return '${e['merchant']} $money$day$k · ${cat.isEmpty ? tr('확인 필요') : nameOf(cat)}';
  }

  Future<void> submitQuick() async {
    final text = input.text;
    final lines = text
        .split(RegExp(r'[\n;]'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (lines.isEmpty) return;
    final ai = AiConfig.current;
    String? aiErr;
    await act(() async {
      var added = <Json>[];
      var bad = <String>[];
      if (ai.ready && ai.readPaste && looksLikePaste(text)) {
        // 카드 문자·명세서 → AI 가 여러 건으로 읽음
        setState(() => flash = tr('AI가 읽는 중…'));
        try {
          added = await lg.add(
            await extractEntries(text, meta, uiLang: lang.value),
            source: 'ai',
          );
        } on AiError catch (e) {
          aiErr = '$e';
          return; // 입력은 그대로 둠 (다시 시도할 수 있게)
        }
      } else {
        (added, bad) = await lg.addQuick(lines);
        if (bad.isNotEmpty && ai.ready) {
          // 규칙으로 못 읽은 줄은 AI 에게
          setState(() => flash = tr('AI가 읽는 중…'));
          try {
            final more = await extractEntries(
              bad.join('\n'),
              meta,
              uiLang: lang.value,
            );
            if (more.isNotEmpty) {
              added = [...added, ...await lg.add(more, source: 'ai')];
              bad = [];
            }
          } on AiError catch (e) {
            aiErr = '$e';
          }
        }
      }
      input.clear();
      // 카테고리를 모르는 건 AI 가 분류 (애매하면 버튼 질문으로)
      final unknown = added
          .where(
            (e) =>
                e['status'] == 'pending' &&
                e['ask'] == null &&
                e['kind'] == 'expense',
          )
          .toList();
      if (ai.ready && ai.autoCategory && unknown.isNotEmpty) {
        setState(() => flash = tr('AI가 분류하는 중…'));
        try {
          final r = await classifyEntries(unknown, meta, uiLang: lang.value);
          final patches = <Json>[];
          for (final e in unknown) {
            final x = r[e['id']];
            if (x == null) continue;
            final cat = (x['category'] as String? ?? '').trim();
            if (x['kind'] == 'transfer') {
              patches.add({'id': e['id'], 'kind': 'transfer', 'status': 'ok'});
            } else if (cat.isNotEmpty && meta.categories.contains(cat)) {
              patches.add({'id': e['id'], 'category': cat});
            } else if (x['ask'] is Map) {
              patches.add({'id': e['id'], 'ask': x['ask']});
            }
          }
          if (patches.isNotEmpty) {
            final (upd, _) = await lg.update(patches);
            final byId = {for (final u in upd) u['id']: u};
            added = [for (final e in added) byId[e['id']] ?? e];
          }
        } on AiError catch (e) {
          aiErr = '$e';
        }
      }
      setState(() {
        flash = [
          ...added.map(describe),
          if (bad.isNotEmpty) tr('금액을 못 찾음: {x}', {'x': bad.join(', ')}),
        ].join('   /   ');
      });
    });
    setState(() {
      flashBad = aiErr != null;
      if (aiErr != null) flash = aiErr;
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
          content: Text(tr('삭제함: {x}', {'x': '${e['merchant']} ${money_(e)}'})),
          action: SnackBarAction(
            label: tr('되돌리기'),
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
    Localizations.localeOf(context); // 언어가 바뀌면 다시 그림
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
          tooltip: tr('지난달'),
          onPressed: () {
            ym = shiftMonth(ym, -1);
            load();
          },
          icon: const Icon(Icons.chevron_left),
        ),
        Text(
          monthTitle(ym),
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: p.fg,
          ),
        ),
        IconButton(
          tooltip: tr('다음 달'),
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
            child: Text(tr('이번 달')),
          ),
        IconButton(
          tooltip: tr('새로고침'),
          onPressed: busy ? null : load,
          icon: const Icon(Icons.refresh),
        ),
        IconButton(
          tooltip: tr('설정'),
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
            flash ??
                tr(
                  '숫자만 쓰면 천 원 단위 (3 = 3,000원) · 만/원/엔 단위 OK · 앞에 어제/12/3 = 날짜 · #태그 · + 수입 · > 이동 · ; 로 여러 건',
                ),
            style: TextStyle(
              fontSize: 13,
              color: flash == null ? p.muted : (flashBad ? p.bad : p.good),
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
            hintText: tr('붕3   어제 다이소 12   편의점 680엔   +월급 350만   >트래블월렛 50만'),
            hintStyle: TextStyle(color: p.muted, fontSize: 15),
            prefixIcon: const Icon(Icons.edit_note),
            suffixIcon: IconButton(
              tooltip: tr('기록 (Enter)'),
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
    child: Text(tr('오류: {x}', {'x': error}), style: TextStyle(color: p.bad)),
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
        _sectionTitle(p, tr('확인 필요 {n}건 — 버튼 1번이면 끝', {'n': pend.length})),
        for (final e in pend) _pendingCard(p, e),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _pendingCard(Pal p, Json e) {
    final ask = e['ask'] is Map ? (e['ask'] as Map) : null;
    final q = (ask?['q'] as String?) ?? tr('어떤 지출이에요?');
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
                tooltip: tr('고치기'),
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
                  child: Text(nameOf(o)),
                ),
              if (ask == null)
                TextButton(
                  onPressed: () => answer(e, '이동'),
                  child: Text(
                    tr('지출 아님 (이동)'),
                    style: TextStyle(color: p.muted),
                  ),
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
      return '${money(a, 'JPY')} (≈${money(krwOf(e, meta.jpyRate))})';
    }
    return money(a);
  }

  String money_(Json e) =>
      money(e['amount'] as num, e['currency'] as String? ?? 'KRW');

  Widget _listSection(Pal p) {
    final byDate = <String, List<Json>>{};
    for (final e in items) {
      byDate.putIfAbsent(e['date'] as String, () => []).add(e);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(p, tr('전체 내역 {n}건', {'n': items.length})),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              tr('아직 기록이 없어요. 아래 입력창에 "붕3" 처럼 쳐 보세요.'),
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
                  money(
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
    final t = DateTime.parse(d);
    final today = dateOf(DateTime.now());
    final yest = dateOf(DateTime.now().subtract(const Duration(days: 1)));
    final tag = d == today
        ? '  ${tr('오늘')}'
        : (d == yest ? '  ${tr('어제')}' : '');
    return '${t.month}/${t.day} (${weekdayName(t.weekday)})$tag';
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
                    _chip(kindName(kind), kind == 'income' ? p.good : p.muted)
                  else if (pending)
                    _chip(tr('확인 필요'), p.warn)
                  else if (cat.isNotEmpty)
                    _chip(nameOf(cat), catColor(meta, cat)),
                  for (final t in tagsOf(e))
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: InkWell(
                        onTap: () => openTag(t),
                        child: _chip('#$t', tagColor(t)),
                      ),
                    ),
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
          Text(monthSpend(s.month), style: TextStyle(color: p.muted)),
          const SizedBox(height: 2),
          Text(
            money(s.expense),
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w700,
              color: p.fg,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            s.prevExpense == 0
                ? tr('지난달 기록 없음')
                : tr(diff >= 0 ? '지난달보다 {x} 더 씀' : '지난달보다 {x} 덜 씀', {
                    'x': money(diff.abs()),
                  }),
            style: TextStyle(
              color: s.prevExpense == 0 ? p.muted : (diff > 0 ? p.bad : p.good),
              fontWeight: FontWeight.w600,
            ),
          ),
          if (s.income > 0) ...[
            const SizedBox(height: 4),
            Text(
              tr('수입 {x}', {'x': money(s.income)}),
              style: TextStyle(color: p.good),
            ),
          ],
          if (s.pending > 0) ...[
            const SizedBox(height: 4),
            Text(
              tr('확인 필요 {n}건', {'n': s.pending}),
              style: TextStyle(color: p.warn, fontWeight: FontWeight.w600),
            ),
          ],
          const SizedBox(height: 16),
          Divider(height: 1, color: p.border),
          const SizedBox(height: 12),
          Text(tr('카테고리별'), style: TextStyle(color: p.muted)),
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
                        nameOf(c),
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
                        money(v),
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
          if (s.byTag.isNotEmpty) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: p.border),
            const SizedBox(height: 12),
            Text(tr('태그별'), style: TextStyle(color: p.muted)),
            const SizedBox(height: 6),
            for (final (t, v) in s.byTag)
              InkWell(
                onTap: () => openTag(t),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      _chip('#$t', tagColor(t)),
                      const Spacer(),
                      Text(
                        money(v),
                        style: TextStyle(
                          color: p.fg,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Icon(Icons.chevron_right, size: 18, color: p.muted),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Future<void> openTag(String t) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TagPage(ledger: lg, tag: t, meta: meta),
      ),
    );
  }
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
  late List<String> tags = tagsOf(e);
  final newTag = TextEditingController();
  String? err;

  @override
  void dispose() {
    for (final c in [date, merchant, amount, memo, newTag]) {
      c.dispose();
    }
    super.dispose();
  }

  void save() {
    final a = int.tryParse(amount.text.replaceAll(',', '').trim());
    if (a == null || a <= 0) return setState(() => err = tr('금액은 0보다 큰 숫자'));
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date.text.trim())) {
      return setState(() => err = tr('날짜는 YYYY-MM-DD'));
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
    if (newTag.text.trim().isNotEmpty) tags = cleanTags([...tags, newTag.text]);
    if (tags.join('\u0000') != tagsOf(e).join('\u0000')) patch['tags'] = tags;
    if (kind != 'expense' && e['status'] == 'pending') patch['status'] = 'ok';
    Navigator.pop(context, _EditResult(patch));
  }

  @override
  Widget build(BuildContext context) {
    final cats = [...widget.meta.categories];
    if (category.isNotEmpty && !cats.contains(category)) cats.add(category);
    return AlertDialog(
      title: Text(tr('고치기')),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<String>(
              segments: [
                for (final k in kinds)
                  ButtonSegment(value: k, label: Text(kindName(k))),
              ],
              selected: {kind},
              onSelectionChanged: (s) => setState(() => kind = s.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: merchant,
              decoration: InputDecoration(labelText: tr('가게 / 내용')),
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: amount,
                    decoration: InputDecoration(labelText: tr('금액')),
                  ),
                ),
                const SizedBox(width: 12),
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'KRW', label: Text(tr('원'))),
                    ButtonSegment(value: 'JPY', label: Text(tr('엔'))),
                  ],
                  selected: {currency},
                  onSelectionChanged: (s) => setState(() => currency = s.first),
                ),
              ],
            ),
            TextField(
              controller: date,
              decoration: InputDecoration(labelText: tr('날짜 (YYYY-MM-DD)')),
            ),
            TextField(
              controller: memo,
              decoration: InputDecoration(labelText: tr('메모')),
            ),
            if (kind == 'expense') ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final c in cats)
                    ChoiceChip(
                      label: Text(nameOf(c)),
                      selected: c == category,
                      onSelected: (_) => setState(() => category = c),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            Text(
              tr('태그'),
              style: TextStyle(color: Pal.of(context).muted, fontSize: 13),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in {...widget.meta.tags, ...tags})
                  FilterChip(
                    label: Text('#$t'),
                    selected: tags.contains(t),
                    onSelected: (v) => setState(() {
                      tags = v ? [...tags, t] : (tags..remove(t));
                    }),
                  ),
              ],
            ),
            TextField(
              controller: newTag,
              decoration: InputDecoration(
                labelText: tr('새 태그'),
                prefixText: '#',
              ),
              onSubmitted: (v) => setState(() {
                tags = cleanTags([...tags, v]);
                newTag.clear();
              }),
            ),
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
          child: Text(tr('삭제'), style: TextStyle(color: Pal.of(context).bad)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('취소')),
        ),
        FilledButton(onPressed: save, child: Text(tr('저장'))),
      ],
    );
  }
}

// ───────────────────────── 저장 위치 (GitHub 연결) ─────────────────────────

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, this.current, this.onSaved, this.ledger});

  /// 고정 수입·지출 편집용 (첫 실행 화면엔 없음)
  final Ledger? ledger;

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
        status = tr('저장소 이름(owner/name)과 토큰을 넣어 주세요');
      });
      return false;
    }
    setState(() {
      busy = true;
      status = tr('연결 확인 중…');
    });
    try {
      await GhBackend(c).read('${c.dir}/meta.json');
      setState(() {
        ok = true;
        status = tr('✓ 연결됨 ({x})', {'x': c.repo});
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
        setState(() => status = tr('이 PC 기록을 GitHub로 옮기는 중…'));
        final n = await Ledger(
          GhBackend(c),
          dir: c.dir,
        ).importData(await readLocalFiles(cur!));
        setState(() => status = tr('✓ {n}건 옮김', {'n': n}));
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
    final section = TextStyle(
      color: p.fg,
      fontSize: 16,
      fontWeight: FontWeight.w700,
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('설정')),
        automaticallyImplyLeading: widget.onSaved == null,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(tr('언어'), style: section),
              const SizedBox(height: 8),
              SegmentedButton<String>(
                segments: [
                  for (final l in langs)
                    ButtonSegment(value: l, label: Text(langNames[l]!)),
                ],
                selected: {lang.value},
                onSelectionChanged: (v) {
                  lang.value = v.first;
                  saveLang(v.first);
                  setState(() {});
                },
              ),
              const SizedBox(height: 28),
              Text(tr('저장 위치'), style: section),
              const SizedBox(height: 8),
              if (widget.onSaved != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    tr(
                      'Git Ledger 를 쓰려면 먼저 GitHub 저장소를 연결해 주세요. PC 앱·이 화면·Claude 가 같은 데이터를 봐요.',
                    ),
                    style: TextStyle(color: p.fg, fontSize: 15),
                  ),
                ),
              if (supportsLocal) ...[
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(
                      value: true,
                      label: Text(tr('GitHub (폰·PC 같이)')),
                    ),
                    ButtonSegment(value: false, label: Text(tr('이 PC에만'))),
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
                  tr('1. GitHub에서 private 저장소 만들기 (예: git_ledger_data)'),
                  style: step,
                ),
                Text(
                  '2. GitHub → Settings → Developer settings → Fine-grained tokens → Generate new token',
                  style: step,
                ),
                Text(tr('    · Repository access: 그 저장소만'), style: step),
                Text(
                  '    · Permissions: Contents = Read and write',
                  style: step,
                ),
                Text(tr('3. 아래에 저장소 이름과 토큰 넣기'), style: step),
                const SizedBox(height: 12),
                TextField(
                  controller: repo,
                  decoration: InputDecoration(
                    labelText: tr('저장소 (owner/name)'),
                    hintText: 'brainfrags/git_ledger_data',
                  ),
                ),
                TextField(
                  controller: token,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: tr('토큰 (github_pat_…)'),
                  ),
                ),
                TextField(
                  controller: branch,
                  decoration: InputDecoration(labelText: tr('브랜치')),
                ),
                if (localCount > 0)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: migrate,
                    onChanged: (v) => setState(() => migrate = v ?? true),
                    title: Text(
                      tr('이 PC에 있던 기록 {n}건도 GitHub로 옮기기', {'n': localCount}),
                    ),
                  ),
                const SizedBox(height: 8),
                Text(
                  supportsLocal
                      ? tr(
                          '토큰은 이 PC의 %USERPROFILE%\\.git_ledger.json 에만 저장돼요 (Claude MCP 도 같이 씀).',
                        )
                      : tr('토큰은 이 브라우저에만 저장돼요.'),
                  style: TextStyle(color: p.muted, fontSize: 13),
                ),
              ] else
                Text(
                  tr('이 PC에만 저장: {x}\n폰에서는 못 봐요.', {
                    'x': cur?.local ?? defaultLocalPath,
                  }),
                  style: step,
                ),
              const SizedBox(height: 16),
              Row(
                children: [
                  if (useGh)
                    OutlinedButton(
                      onPressed: busy ? null : _test,
                      child: Text(tr('연결 테스트')),
                    ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: busy ? null : _save,
                    child: Text(tr('저장')),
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
              if (widget.ledger != null) ...[
                const SizedBox(height: 32),
                Text(tr('카테고리'), style: section),
                const SizedBox(height: 8),
                NameListSection(ledger: widget.ledger!, isTag: false),
                const SizedBox(height: 32),
                Text(tr('태그'), style: section),
                const SizedBox(height: 4),
                Text(
                  tr('입력할 때 #태그 로 붙여요. 여행·사람 등 묶어 보기용 (한 기록에 여러 개)'),
                  style: TextStyle(color: p.muted, fontSize: 13),
                ),
                const SizedBox(height: 8),
                NameListSection(ledger: widget.ledger!, isTag: true),
                const SizedBox(height: 32),
                Text(tr('고정 수입·지출'), style: section),
                const SizedBox(height: 4),
                Text(
                  tr('매달 정해진 날에 자동으로 기록돼요'),
                  style: TextStyle(color: p.muted, fontSize: 13),
                ),
                const SizedBox(height: 8),
                RecurringSection(ledger: widget.ledger!),
              ],
              const SizedBox(height: 32),
              Text('AI', style: section),
              const SizedBox(height: 8),
              const AiSection(),
            ],
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── AI 설정 (Git ToDo 와 같은 방식) ─────────────────────────

class AiSection extends StatefulWidget {
  const AiSection({super.key});
  @override
  State<AiSection> createState() => _AiSectionState();
}

class _AiSectionState extends State<AiSection> {
  final ai = AiConfig.fromJson(AiConfig.current.toJson());
  late final keyCtl = TextEditingController(text: ai.key);
  bool showKey = false;
  bool loadingModels = false;
  String? status;
  bool ok = false;

  @override
  void dispose() {
    keyCtl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    ai.key = keyCtl.text.trim();
    await ai.save();
  }

  Future<void> _loadModels() async {
    ai.key = keyCtl.text.trim();
    setState(() => loadingModels = true);
    try {
      ai.models[ai.provider] = await listModels(ai);
      await _save();
      setState(() => status = null);
    } catch (e) {
      setState(() {
        ok = false;
        status = '$e';
      });
    } finally {
      if (mounted) setState(() => loadingModels = false);
    }
  }

  Future<void> _test() async {
    await _save();
    setState(() {
      ok = false;
      status = tr('확인 중…');
    });
    try {
      final r = await askLlm(
        '1+1=? Answer with the number only.',
        cfg: ai,
        maxTokens: 20,
      );
      setState(() {
        ok = true;
        status = tr('✓ 연결됨 ({x})', {'x': '${ai.modelOrDefault} → ${r.trim()}'});
      });
    } catch (e) {
      setState(() => status = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final models = ai.models[ai.provider];
    final label = TextStyle(fontSize: 13, color: p.muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(tr('서비스'), style: label),
            const SizedBox(width: 12),
            DropdownButton<String>(
              value: ai.provider,
              isDense: true,
              underline: const SizedBox.shrink(),
              items: [
                for (final e in AiConfig.providers.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) {
                if (v == null) return;
                setState(() {
                  ai.provider = v;
                  ai.model = '';
                  status = null;
                });
              },
            ),
          ],
        ),
        TextField(
          controller: keyCtl,
          obscureText: !showKey,
          decoration: InputDecoration(
            labelText: tr('API 키'),
            helperText: tr('이 기기에만 저장돼요 (GitHub에 안 올라감)'),
            suffixIcon: IconButton(
              tooltip: showKey ? tr('가리기') : tr('보기'),
              onPressed: () => setState(() => showKey = !showKey),
              icon: Icon(
                showKey
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 18,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Text(tr('모델'), style: label),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButton<String>(
                isExpanded: true,
                isDense: true,
                value: ai.model,
                underline: const SizedBox.shrink(),
                items: [
                  DropdownMenuItem(
                    value: '',
                    child: Text(
                      tr('기본 ({x})', {
                        'x': AiConfig.defaultModels[ai.provider],
                      }),
                    ),
                  ),
                  if (ai.model.isNotEmpty &&
                      !(models ?? const []).contains(ai.model))
                    DropdownMenuItem(value: ai.model, child: Text(ai.model)),
                  for (final m in models ?? const <String>[])
                    DropdownMenuItem(value: m, child: Text(m)),
                ],
                onChanged: (v) {
                  setState(() => ai.model = v ?? '');
                  _save();
                },
              ),
            ),
            IconButton(
              tooltip: tr('모델 목록 업데이트'),
              onPressed: loadingModels ? null : _loadModels,
              icon: loadingModels
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh, size: 18),
            ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: ai.autoCategory,
          title: Text(tr('모르는 가게는 AI가 분류 (애매하면 버튼으로 질문)')),
          onChanged: (v) {
            setState(() => ai.autoCategory = v);
            _save();
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: ai.readPaste,
          title: Text(tr('카드 문자·명세서를 붙여넣으면 AI가 읽어서 기록')),
          onChanged: (v) {
            setState(() => ai.readPaste = v);
            _save();
          },
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            FilledButton(onPressed: _test, child: Text(tr('저장하고 테스트'))),
          ],
        ),
        if (status != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SelectableText(
              status!,
              style: TextStyle(
                color: ok ? p.good : (status == tr('확인 중…') ? p.muted : p.bad),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }
}

// ───────────────────────── 고정 수입·지출 ─────────────────────────

class RecurringSection extends StatefulWidget {
  const RecurringSection({super.key, required this.ledger});
  final Ledger ledger;
  @override
  State<RecurringSection> createState() => _RecurringSectionState();
}

class _RecurringSectionState extends State<RecurringSection> {
  Meta? meta;
  String? err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final m = await widget.ledger.meta();
      if (mounted) setState(() => meta = m);
    } catch (e) {
      if (mounted) setState(() => err = '$e');
    }
  }

  Future<void> _edit([Json? r]) async {
    final m = meta;
    if (m == null) return;
    final res = await showDialog<Json>(
      context: context,
      builder: (_) => _RecurringDialog(rule: r, meta: m),
    );
    if (res == null) return;
    try {
      final nm = await widget.ledger.mutateMeta('recurring edit', (mm) {
        final i = mm.recurring.indexWhere((x) => x['id'] == res['id']);
        if (i < 0) {
          mm.recurring.add(res);
        } else {
          mm.recurring[i] = {...mm.recurring[i], ...res};
        }
      });
      setState(() => meta = nm);
    } catch (e) {
      setState(() => err = '$e');
    }
  }

  Future<void> _delete(Json r) async {
    try {
      final nm = await widget.ledger.mutateMeta('recurring delete', (mm) {
        mm.recurring.removeWhere((x) => x['id'] == r['id']);
      });
      setState(() => meta = nm);
    } catch (e) {
      setState(() => err = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final m = meta;
    if (m == null) {
      return Text(
        err ?? '…',
        style: TextStyle(color: err == null ? p.muted : p.bad),
      );
    }
    final list = [...m.recurring]
      ..sort(
        (a, b) => ((a['day'] as num?) ?? 0).compareTo((b['day'] as num?) ?? 0),
      );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(tr('아직 없어요'), style: TextStyle(color: p.muted)),
          ),
        for (final r in list)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
            decoration: BoxDecoration(
              border: Border.all(color: p.border),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 92,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('매달 {d}일', {'d': r['day']}),
                        style: TextStyle(color: p.muted),
                      ),
                      if ((r['weekend'] ?? 'none') != 'none')
                        Text(
                          tr(r['weekend'] == 'before' ? '주말→금' : '주말→월'),
                          style: TextStyle(color: p.muted, fontSize: 12),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${r['name']}',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.fg,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        (r['category'] as String? ?? '').isEmpty
                            ? kindName('${r['kind'] ?? 'income'}')
                            : nameOf(r['category'] as String),
                        style: TextStyle(color: p.muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Text(
                  '${r['kind'] == 'income' ? '+' : ''}${money(r['amount'] as num, '${r['currency'] ?? 'KRW'}')}',
                  style: TextStyle(
                    color: r['kind'] == 'income' ? p.good : p.fg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                IconButton(
                  tooltip: tr('고치기'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _edit(r),
                  icon: Icon(Icons.edit_outlined, size: 18, color: p.muted),
                ),
                IconButton(
                  tooltip: tr('삭제'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _delete(r),
                  icon: Icon(Icons.delete_outline, size: 18, color: p.muted),
                ),
              ],
            ),
          ),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: () => _edit(),
              icon: const Icon(Icons.add, size: 18),
              label: Text(tr('추가')),
            ),
          ],
        ),
        if (err != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(err!, style: TextStyle(color: p.bad)),
          ),
      ],
    );
  }
}

class _RecurringDialog extends StatefulWidget {
  const _RecurringDialog({this.rule, required this.meta});
  final Json? rule;
  final Meta meta;
  @override
  State<_RecurringDialog> createState() => _RecurringDialogState();
}

class _RecurringDialogState extends State<_RecurringDialog> {
  late final r = widget.rule ?? {};
  late final name = TextEditingController(text: '${r['name'] ?? ''}');
  late final amount = TextEditingController(
    text: r['amount'] == null ? '' : '${r['amount']}',
  );
  late final day = TextEditingController(text: '${r['day'] ?? 25}');
  late String kind = '${r['kind'] ?? 'income'}';
  late String currency = '${r['currency'] ?? 'KRW'}';
  late String category = '${r['category'] ?? ''}';
  late String weekend = '${r['weekend'] ?? 'none'}';
  String? err;

  @override
  void dispose() {
    for (final c in [name, amount, day]) {
      c.dispose();
    }
    super.dispose();
  }

  void save() {
    final a = int.tryParse(amount.text.replaceAll(',', '').trim());
    final d = int.tryParse(day.text.trim());
    if (name.text.trim().isEmpty) return setState(() => err = tr('이름'));
    if (a == null || a <= 0) return setState(() => err = tr('금액은 0보다 큰 숫자'));
    if (d == null || d < 1 || d > 31)
      return setState(() => err = tr('매달 며칠 (1~31)'));
    Navigator.pop(context, <String, dynamic>{
      'id': r['id'] ?? DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      'name': name.text.trim(),
      'amount': a,
      'currency': currency,
      'kind': kind,
      'category': kind == 'expense' ? category : '',
      'day': d,
      'weekend': weekend,
      'since': r['since'] ?? thisMonth(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('고정 수입·지출')),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<String>(
              segments: [
                for (final k in kinds)
                  ButtonSegment(value: k, label: Text(kindName(k))),
              ],
              selected: {kind},
              onSelectionChanged: (v) => setState(() => kind = v.first),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: name,
              decoration: InputDecoration(labelText: tr('이름')),
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: amount,
                    decoration: InputDecoration(labelText: tr('금액')),
                  ),
                ),
                const SizedBox(width: 12),
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'KRW', label: Text(tr('원'))),
                    ButtonSegment(value: 'JPY', label: Text(tr('엔'))),
                  ],
                  selected: {currency},
                  onSelectionChanged: (v) => setState(() => currency = v.first),
                ),
              ],
            ),
            TextField(
              controller: day,
              decoration: InputDecoration(
                labelText: tr('매달 며칠 (1~31)'),
                helperText: tr('그날이 없는 달은 그 달 마지막 날'),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              tr('그날이 주말이면'),
              style: TextStyle(color: Pal.of(context).muted, fontSize: 13),
            ),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              segments: [
                for (final w in ['none', 'before', 'after'])
                  ButtonSegment(value: w, label: Text(weekendName(w))),
              ],
              selected: {weekend},
              onSelectionChanged: (v) => setState(() => weekend = v.first),
            ),
            if (kind == 'expense') ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final c in widget.meta.categories)
                    ChoiceChip(
                      label: Text(nameOf(c)),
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
          onPressed: () => Navigator.pop(context),
          child: Text(tr('취소')),
        ),
        FilledButton(onPressed: save, child: Text(tr('저장'))),
      ],
    );
  }
}

// ───────────────────────── 카테고리·태그 관리 ─────────────────────────

class NameListSection extends StatefulWidget {
  const NameListSection({super.key, required this.ledger, required this.isTag});
  final Ledger ledger;
  final bool isTag;
  @override
  State<NameListSection> createState() => _NameListSectionState();
}

class _NameListSectionState extends State<NameListSection> {
  List<String>? names;
  bool busy = false;
  String? err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final m = await widget.ledger.meta();
      if (mounted) setState(() => names = widget.isTag ? m.tags : m.categories);
    } catch (e) {
      if (mounted) setState(() => err = '$e');
    }
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() {
      busy = true;
      err = null;
    });
    try {
      await f();
    } catch (e) {
      err = '$e';
    }
    await _load();
    if (mounted) setState(() => busy = false);
  }

  Future<String?> _ask(String title, [String initial = '']) async {
    final c = TextEditingController(text: initial);
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: InputDecoration(prefixText: widget.isTag ? '#' : null),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text),
            child: Text(tr('저장')),
          ),
        ],
      ),
    );
    c.dispose();
    final v = r?.trim().replaceFirst(RegExp(r'^#+'), '').trim();
    return (v == null || v.isEmpty) ? null : v;
  }

  Future<void> _add() async {
    final v = await _ask(tr('추가'));
    if (v == null) return;
    if (names?.contains(v) == true)
      return setState(() => err = tr('같은 이름이 이미 있어요'));
    await _run(
      () =>
          widget.isTag ? widget.ledger.addTag(v) : widget.ledger.addCategory(v),
    );
  }

  Future<void> _rename(String n) async {
    final v = await _ask(tr('이름 바꾸기'), widget.isTag ? n : nameOf(n));
    if (v == null || v == n) return;
    await _run(() async {
      widget.isTag
          ? await widget.ledger.renameTag(n, v)
          : await widget.ledger.renameCategory(n, v);
    });
  }

  Future<void> _delete(String n) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('삭제할까요?')),
        content: Text(
          widget.isTag
              ? tr('이 태그는 모든 기록에서 빠져요')
              : tr('이 카테고리 기록은 "{x}"로 옮겨져요', {'x': nameOf('기타')}),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('삭제')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      widget.isTag
          ? await widget.ledger.deleteTag(n)
          : await widget.ledger.deleteCategory(n);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final l = names;
    if (l == null) {
      return Text(
        err ?? '…',
        style: TextStyle(color: err == null ? p.muted : p.bad),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (l.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(tr('아직 없어요'), style: TextStyle(color: p.muted)),
          ),
        for (final (i, n) in l.indexed)
          Container(
            padding: const EdgeInsets.only(left: 10),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: p.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.isTag ? '#$n' : nameOf(n),
                    style: TextStyle(
                      color: widget.isTag
                          ? tagColor(n)
                          : catColor(Meta(categories: l), n),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: tr('위로'),
                  visualDensity: VisualDensity.compact,
                  onPressed: busy || i == 0
                      ? null
                      : () => _run(
                          () => widget.ledger.moveItem(widget.isTag, n, -1),
                        ),
                  icon: const Icon(Icons.arrow_upward, size: 18),
                ),
                IconButton(
                  tooltip: tr('아래로'),
                  visualDensity: VisualDensity.compact,
                  onPressed: busy || i == l.length - 1
                      ? null
                      : () => _run(
                          () => widget.ledger.moveItem(widget.isTag, n, 1),
                        ),
                  icon: const Icon(Icons.arrow_downward, size: 18),
                ),
                IconButton(
                  tooltip: tr('이름 바꾸기'),
                  visualDensity: VisualDensity.compact,
                  onPressed: busy ? null : () => _rename(n),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                ),
                IconButton(
                  tooltip: tr('삭제'),
                  visualDensity: VisualDensity.compact,
                  onPressed: busy ? null : () => _delete(n),
                  icon: const Icon(Icons.delete_outline, size: 18),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: busy ? null : _add,
              icon: const Icon(Icons.add, size: 18),
              label: Text(tr('추가')),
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
        if (err != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(err!, style: TextStyle(color: p.bad)),
          ),
      ],
    );
  }
}

// ───────────────────────── 태그 한 개 전체 기간 (여행별 결산 등) ─────────────────────────

class TagPage extends StatefulWidget {
  const TagPage({
    super.key,
    required this.ledger,
    required this.tag,
    required this.meta,
  });
  final Ledger ledger;
  final String tag;
  final Meta meta;
  @override
  State<TagPage> createState() => _TagPageState();
}

class _TagPageState extends State<TagPage> {
  List<Json>? items;
  String? err;

  @override
  void initState() {
    super.initState();
    widget.ledger
        .withTag(widget.tag)
        .then(
          (l) => mounted ? setState(() => items = l) : null,
          onError: (e) => mounted ? setState(() => err = '$e') : null,
        );
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final l = items;
    final rate = widget.meta.jpyRate;
    final spend = l == null
        ? 0
        : l
              .where((e) => e['kind'] == 'expense')
              .fold<int>(0, (a, e) => a + krwOf(e, rate));
    final byCat = <String, int>{};
    for (final e in (l ?? <Json>[]).where((e) => e['kind'] == 'expense')) {
      final c = (e['category'] as String? ?? '').isEmpty
          ? '확인 필요'
          : e['category'] as String;
      byCat[c] = (byCat[c] ?? 0) + krwOf(e, rate);
    }
    final cats = byCat.entries.toList()..sort((a, b) => b.value - a.value);
    return Scaffold(
      appBar: AppBar(title: Text('#${widget.tag}')),
      body: l == null
          ? Center(
              child: Text(
                err ?? '…',
                style: TextStyle(color: err == null ? p.muted : p.bad),
              ),
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Text(tr('지출 합계'), style: TextStyle(color: p.muted)),
                    Text(
                      money(spend),
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w700,
                        color: p.fg,
                      ),
                    ),
                    Text(
                      tr('전체 기간 {n}건', {'n': l.length}),
                      style: TextStyle(color: p.muted),
                    ),
                    const SizedBox(height: 12),
                    for (final MapEntry(key: c, value: v) in cats)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Text(nameOf(c), style: TextStyle(color: p.fg)),
                            const Spacer(),
                            Text(
                              money(v),
                              style: TextStyle(
                                color: p.fg,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 16),
                    Divider(height: 1, color: p.border),
                    for (final e in l)
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        decoration: BoxDecoration(
                          border: Border(bottom: BorderSide(color: p.border)),
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 92,
                              child: Text(
                                (e['date'] as String)
                                    .substring(2)
                                    .replaceAll('-', '/'),
                                style: TextStyle(color: p.muted),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                '${e['merchant'] ?? ''}'
                                '${(e['category'] as String? ?? '').isEmpty ? '' : '  ·  ${nameOf(e['category'] as String)}'}',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: p.fg),
                              ),
                            ),
                            Text(
                              '${e['kind'] == 'income' ? '+' : ''}${e['currency'] == 'JPY' ? '${money(e['amount'] as num, 'JPY')} (≈${money(krwOf(e, rate))})' : money(e['amount'] as num)}',
                              style: TextStyle(
                                color: e['kind'] == 'income' ? p.good : p.fg,
                                fontWeight: FontWeight.w600,
                                decoration: e['kind'] == 'transfer'
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}
