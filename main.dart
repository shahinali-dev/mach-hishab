import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ======================================================================
//  মাছ খাতা  (Mach Khata) – v2
//  পুকুর  ->  বিক্রির হিসাব / কেনা-সেট হিসাব  ->  দিন  ->  মাছ  ->  পিস + কেজি
// ======================================================================

const double kDefaultDholon = 10; // প্রতি ১০০ কেজিতে ঢলন (প্রতিটি মাছে আলাদা বদলানো যায়)

const List<String> kSuggest = [
  'রুই', 'কাতলা', 'মৃগেল', 'সিলভার কার্প', 'তেলাপিয়া',
  'পাঙ্গাস', 'কই', 'শিং', 'মাগুর', 'চিংড়ি',
];

void main() => runApp(const MyApp());

// ---------------------------------------------------------------- Models
enum Kind { sale, buy }

extension KindX on Kind {
  String get title =>
      this == Kind.sale ? 'মাছ বিক্রির হিসাব' : 'মাছ কেনা / সেট হিসাব';
  String get short => this == Kind.sale ? 'বিক্রি' : 'কেনা';
  String get rateLabel =>
      this == Kind.sale ? 'বিক্রির দর (৳/কেজি)' : 'কেনার দর (৳/কেজি)';
  Color get color =>
      this == Kind.sale ? Colors.teal.shade700 : Colors.deepOrange.shade700;
  IconData get icon =>
      this == Kind.sale ? Icons.sell_rounded : Icons.shopping_basket_rounded;
  double get defaultDholon => this == Kind.sale ? kDefaultDholon : 0;
}

class Entry {
  int pieces;
  double kg;
  Entry(this.pieces, this.kg);
  Map<String, dynamic> toJson() => {'p': pieces, 'k': kg};
  factory Entry.fromJson(Map<String, dynamic> j) =>
      Entry((j['p'] as num).toInt(), (j['k'] as num).toDouble());
}

class Fish {
  String name;
  double rate; // ৳ per kg (পাকা ওজনের উপর)
  double dholonPer100; // প্রতি ১০০ কেজিতে বাদ
  List<Entry> entries;
  Fish(this.name,
      {this.rate = 0, this.dholonPer100 = kDefaultDholon, List<Entry>? entries})
      : entries = entries ?? [];

  int get totalPieces => entries.fold(0, (s, e) => s + e.pieces);
  double get totalKg => entries.fold(0.0, (s, e) => s + e.kg);
  double get dholon => totalKg / 100 * dholonPer100;
  double get pakkaKg => totalKg - dholon;
  double get totalTk => pakkaKg * rate;

  Map<String, dynamic> toJson() => {
        'n': name,
        'r': rate,
        'd': dholonPer100,
        'e': entries.map((e) => e.toJson()).toList(),
      };
  factory Fish.fromJson(Map<String, dynamic> j) => Fish(
        j['n'] as String,
        rate: (j['r'] as num).toDouble(),
        dholonPer100: ((j['d'] ?? kDefaultDholon) as num).toDouble(),
        entries: (j['e'] as List)
            .map((e) => Entry.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class Totals {
  int pieces = 0;
  double kg = 0, pakka = 0, tk = 0;
  void addFish(Fish f) {
    pieces += f.totalPieces;
    kg += f.totalKg;
    pakka += f.pakkaKg;
    tk += f.totalTk;
  }
}

Totals sumFish(Iterable<Fish> l) {
  final t = Totals();
  for (final f in l) {
    t.addFish(f);
  }
  return t;
}

class Expense {
  String id, reason, who, date; // date = dateKey
  double amount;
  Expense(
      {required this.id,
      required this.reason,
      required this.who,
      required this.date,
      required this.amount});
  Map<String, dynamic> toJson() =>
      {'i': id, 'r': reason, 'w': who, 'd': date, 'a': amount};
  factory Expense.fromJson(Map<String, dynamic> j) => Expense(
      id: j['i'] as String,
      reason: j['r'] as String,
      who: j['w'] as String,
      date: j['d'] as String,
      amount: (j['a'] as num).toDouble());
}

class Pond {
  String id;
  String name;
  Map<String, List<Fish>> sales; // dateKey -> fishes
  Map<String, List<Fish>> buys;
  List<Expense> expenses;
  Pond(this.id, this.name,
      {Map<String, List<Fish>>? sales,
      Map<String, List<Fish>>? buys,
      List<Expense>? expenses})
      : sales = sales ?? {},
        buys = buys ?? {},
        expenses = expenses ?? [];

  double expenseWhere([bool Function(String dateKey)? where]) => expenses
      .where((e) => where == null || where(e.date))
      .fold(0.0, (s, e) => s + e.amount);

  Map<String, List<Fish>> bucket(Kind k) => k == Kind.sale ? sales : buys;

  Totals totalFor(Kind k, {bool Function(String key)? where}) {
    final t = Totals();
    bucket(k).forEach((key, list) {
      if (where == null || where(key)) {
        for (final f in list) {
          t.addFish(f);
        }
      }
    });
    return t;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'n': name,
        's': _daysJson(sales),
        'b': _daysJson(buys),
        'x': expenses.map((e) => e.toJson()).toList(),
      };

  static Map<String, dynamic> _daysJson(Map<String, List<Fish>> m) =>
      m.map((k, v) => MapEntry(k, v.map((f) => f.toJson()).toList()));

  static Map<String, List<Fish>> _daysFrom(dynamic m) {
    final out = <String, List<Fish>>{};
    (m as Map).forEach((k, v) {
      out[k as String] = (v as List)
          .map((f) => Fish.fromJson(Map<String, dynamic>.from(f)))
          .toList();
    });
    return out;
  }

  factory Pond.fromJson(Map<String, dynamic> j) => Pond(
        j['id'] as String,
        j['n'] as String,
        sales: _daysFrom(j['s'] ?? {}),
        buys: _daysFrom(j['b'] ?? {}),
        expenses: ((j['x'] ?? []) as List)
            .map((e) => Expense.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

// --------------------------------------------------------------- Storage
// ডেটা ফোনের ভিতরেই (SharedPreferences) JSON হিসেবে সেভ হয়।
class Store {
  static List<Pond> ponds = [];

  static Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    final v2 = sp.getString('v2');
    if (v2 != null) {
      try {
        ponds = _decode(v2);
      } catch (_) {
        ponds = [];
      }
      return;
    }
    // পুরনো ভার্সনের ডেটা থাকলে নতুন কাঠামোতে এনে দেওয়া হচ্ছে
    final old = sp.getString('data');
    if (old != null) {
      try {
        final m = jsonDecode(old) as Map<String, dynamic>;
        final days = <String, List<Fish>>{};
        m.forEach((date, list) {
          final fishes = (list as List)
              .map((f) => Fish.fromJson(Map<String, dynamic>.from(f)))
              .toList();
          if (fishes.isNotEmpty) days[date] = fishes;
        });
        if (days.isNotEmpty) {
          ponds = [Pond(_newId(), 'আগের হিসাব', sales: days)];
          await save();
        }
      } catch (_) {}
    }
  }

  static Future<void> save() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString('v2', _encode());
  }

  static String _encode() =>
      jsonEncode({'v': 2, 'ponds': ponds.map((p) => p.toJson()).toList()});

  static List<Pond> _decode(String s) {
    final m = jsonDecode(s) as Map<String, dynamic>;
    return (m['ponds'] as List)
        .map((p) => Pond.fromJson(Map<String, dynamic>.from(p)))
        .toList();
  }

  static String exportJson() => _encode();

  static Future<bool> importJson(String s) async {
    try {
      ponds = _decode(s.trim());
      await save();
      return true;
    } catch (_) {
      return false;
    }
  }
}

String _newId() => DateTime.now().microsecondsSinceEpoch.toString();

// --------------------------------------------------------------- Helpers
String dateKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
DateTime parseKey(String k) {
  final p = k.split('-');
  return DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
}

const _wd = ['সোম', 'মঙ্গল', 'বুধ', 'বৃহঃ', 'শুক্র', 'শনি', 'রবি'];
String dateShow(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
String dayLabel(String key) {
  final d = parseKey(key);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(d).inDays;
  final tag = diff == 0 ? 'আজ' : (diff == 1 ? 'গতকাল' : _wd[d.weekday - 1]);
  return '${dateShow(d)}  •  $tag';
}

String f2(double v) => v.toStringAsFixed(2);
String numTxt(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString();

String money(double v) {
  final s = v.abs().toStringAsFixed(2).split('.');
  final i = s[0];
  final b = StringBuffer();
  for (var k = 0; k < i.length; k++) {
    if (k > 0 && (i.length - k) % 3 == 0) b.write(',');
    b.write(i[k]);
  }
  return '${v < 0 ? '-' : ''}৳ $b.${s[1]}';
}

double? parseNum(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

Future<String?> askText(BuildContext context, String title,
    {String initial = '', String hint = '', List<String> suggestions = const []}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: c,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
                hintText: hint, border: const OutlineInputBorder()),
            onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
          ),
          if (suggestions.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 0,
              children: [
                for (final s in suggestions)
                  ActionChip(label: Text(s), onPressed: () => c.text = s),
              ],
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('বাতিল')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text.trim()),
            child: const Text('ঠিক আছে')),
      ],
    ),
  );
}

Future<bool> confirm(BuildContext context, String title, {String? body}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: body == null ? null : Text(body),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('না')),
        FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('হ্যাঁ, মুছুন')),
      ],
    ),
  );
  return r == true;
}

void showUndo(BuildContext context, String msg, VoidCallback onUndo) {
  final m = ScaffoldMessenger.of(context);
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(
    content: Text(msg),
    duration: const Duration(seconds: 5),
    action: SnackBarAction(label: 'ফিরিয়ে আনুন', onPressed: onUndo),
  ));
}

List<String> fishNameSuggestions() {
  final set = <String>{};
  for (final p in Store.ponds) {
    for (final b in [p.sales, p.buys]) {
      for (final l in b.values) {
        for (final f in l) {
          set.add(f.name);
        }
      }
    }
  }
  set.addAll(kSuggest);
  return set.take(14).toList();
}

// ------------------------------------------------------- Shared widgets
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? buttonLabel;
  final VoidCallback? onTap;
  const EmptyState(
      {super.key,
      required this.icon,
      required this.title,
      required this.subtitle,
      this.buttonLabel,
      this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 110,
              height: 110,
              decoration: BoxDecoration(
                  color: cs.primaryContainer, shape: BoxShape.circle),
              child: Icon(icon, size: 56, color: cs.primary),
            ),
            const SizedBox(height: 20),
            Text(title,
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(color: cs.onSurfaceVariant, height: 1.4)),
            if (buttonLabel != null) ...[
              const SizedBox(height: 24),
              FilledButton.icon(
                  onPressed: onTap,
                  icon: const Icon(Icons.add),
                  label: Text(buttonLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

class SumRow extends StatelessWidget {
  final String a, b;
  final bool bold, big;
  const SumRow(this.a, this.b, {super.key, this.bold = false, this.big = false});
  @override
  Widget build(BuildContext context) {
    final st = TextStyle(
        fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        fontSize: big ? 20 : 15);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [Flexible(child: Text(a, style: st)), Text(b, style: st)],
      ),
    );
  }
}

// ------------------------------------------------------------------- App
class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'মাছ খাতা',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorSchemeSeed: Colors.teal,
          useMaterial3: true,
          cardTheme: CardThemeData(
              elevation: 0,
              color: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: Colors.grey.shade300))),
          scaffoldBackgroundColor: const Color(0xFFF4F8F8),
          appBarTheme: const AppBarTheme(
              centerTitle: false, backgroundColor: Color(0xFFF4F8F8)),
        ),
        home: const Loader(),
      );
}

class Loader extends StatelessWidget {
  const Loader({super.key});
  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: Store.load(),
        builder: (c, s) => s.connectionState == ConnectionState.done
            ? const HomePage()
            : const Scaffold(body: Center(child: CircularProgressIndicator())),
      );
}

// ------------------------------------------------------ Home / Dashboard
class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Future<void> addPond() async {
    final name = await askText(context, 'পুকুরের নাম', hint: 'যেমন: বড় পুকুর');
    if (name != null && name.isNotEmpty) {
      setState(() => Store.ponds.add(Pond(_newId(), name)));
      await Store.save();
    }
  }

  Future<void> renamePond(Pond p) async {
    final name = await askText(context, 'পুকুরের নাম বদলান', initial: p.name);
    if (name != null && name.isNotEmpty) {
      setState(() => p.name = name);
      await Store.save();
    }
  }

  Future<void> deletePond(Pond p) async {
    final ok = await confirm(context, '"${p.name}" মুছবেন?',
        body: 'এই পুকুরের সব বিক্রি ও কেনার হিসাব মুছে যাবে।');
    if (ok) {
      setState(() => Store.ponds.remove(p));
      await Store.save();
    }
  }

  void backupSheet() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('ব্যাকআপ',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              const Text(
                  'আপনার সব হিসাব এই ফোনেই সেভ আছে। অ্যাপ আনইনস্টল বা ফোনের ডেটা ক্লিয়ার করলে হারিয়ে যাবে। '
                  'তাই মাঝেমধ্যে ব্যাকআপ কপি করে হোয়াটসঅ্যাপ/নোটসে সেভ করে রাখুন।',
                  style: TextStyle(height: 1.4)),
              const SizedBox(height: 16),
              FilledButton.icon(
                icon: const Icon(Icons.copy),
                label: const Text('ব্যাকআপ কপি করুন'),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: Store.exportJson()));
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('কপি হয়েছে। এখন কোথাও পেস্ট করে সেভ রাখুন।')));
                  }
                },
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.restore),
                label: const Text('কপি করা ব্যাকআপ থেকে ফিরিয়ে আনুন'),
                onPressed: () async {
                  Navigator.pop(ctx);
                  final data = await Clipboard.getData(Clipboard.kTextPlain);
                  if (!mounted) return;
                  final ok = await confirm(context, 'ব্যাকআপ ফিরিয়ে আনবেন?',
                      body: 'বর্তমান সব হিসাব বদলে ব্যাকআপের হিসাব বসবে।');
                  if (!ok) return;
                  final done = await Store.importJson(data?.text ?? '');
                  if (!mounted) return;
                  setState(() {});
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(done
                          ? 'ব্যাকআপ ফিরে এসেছে'
                          : 'ক্লিপবোর্ডে সঠিক ব্যাকআপ পাওয়া যায়নি')));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  String greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'শুভ সকাল';
    if (h < 16) return 'শুভ দুপুর';
    if (h < 18) return 'শুভ বিকাল';
    if (h < 20) return 'শুভ সন্ধ্যা';
    return 'শুভ রাত্রি';
  }

  Widget mini(String label, double v) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: const TextStyle(color: Colors.white70, fontSize: 11)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(money(v),
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 15)),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final ponds = Store.ponds;
    final today = dateKey(DateTime.now());
    final month = today.substring(0, 7);
    double todaySale = 0, monthSale = 0, monthBuy = 0, monthExp = 0;
    for (final p in ponds) {
      todaySale += p.totalFor(Kind.sale, where: (k) => k == today).tk;
      monthSale += p.totalFor(Kind.sale, where: (k) => k.startsWith(month)).tk;
      monthBuy += p.totalFor(Kind.buy, where: (k) => k.startsWith(month)).tk;
      monthExp += p.expenseWhere((k) => k.startsWith(month));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Row(children: [
          Icon(Icons.set_meal_rounded),
          SizedBox(width: 8),
          Text('মাছ খাতা', style: TextStyle(fontWeight: FontWeight.bold)),
        ]),
        actions: [
          IconButton(
              tooltip: 'ব্যাকআপ',
              onPressed: backupSheet,
              icon: const Icon(Icons.cloud_upload_outlined)),
        ],
      ),
      body: ponds.isEmpty
          ? EmptyState(
              icon: Icons.water_rounded,
              title: 'এখনো কোনো পুকুর নেই',
              subtitle:
                  'প্রথমে আপনার পুকুরের নাম যোগ করুন। তারপর পুকুরে ঢুকে মাছ বিক্রি ও কেনা/সেটের হিসাব রাখতে পারবেন।',
              buttonLabel: 'প্রথম পুকুর যোগ করুন',
              onTap: addPond,
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                        colors: [Colors.teal.shade800, Colors.teal.shade500],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(greeting(),
                          style: const TextStyle(color: Colors.white70)),
                      const SizedBox(height: 10),
                      const Text('আজকের বিক্রি',
                          style: TextStyle(color: Colors.white70, fontSize: 13)),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(money(todaySale),
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 32,
                                fontWeight: FontWeight.bold)),
                      ),
                      const SizedBox(height: 14),
                      const Divider(color: Colors.white24, height: 1),
                      const SizedBox(height: 12),
                      const Text('এ মাসের হিসাব',
                          style: TextStyle(color: Colors.white70, fontSize: 12)),
                      const SizedBox(height: 6),
                      Row(children: [
                        mini('বিক্রি', monthSale),
                        mini('কেনা', monthBuy),
                        mini('খরচ', monthExp),
                        mini('লাভ', monthSale - monthBuy - monthExp),
                      ]),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Text('আপনার পুকুর (${ponds.length})',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                for (final p in ponds) _pondCard(p, today, month),
              ],
            ),
      floatingActionButton: ponds.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: addPond,
              icon: const Icon(Icons.add),
              label: const Text('নতুন পুকুর')),
    );
  }

  Widget _pondCard(Pond p, String today, String month) {
    final tSale = p.totalFor(Kind.sale, where: (k) => k == today).tk;
    final mSale = p.totalFor(Kind.sale, where: (k) => k.startsWith(month)).tk;
    final mBuy = p.totalFor(Kind.buy, where: (k) => k.startsWith(month)).tk;
    final mExp = p.expenseWhere((k) => k.startsWith(month));
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await Navigator.push(
              context, MaterialPageRoute(builder: (_) => PondPage(pond: p)));
          setState(() {});
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
          child: Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: Colors.teal.shade50,
                child: Icon(Icons.water_rounded, color: Colors.teal.shade700),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.name,
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text('আজ বিক্রি: ${money(tSale)}',
                        style: TextStyle(color: Colors.grey.shade700)),
                    Text(
                        'এ মাস: বিক্রি ${money(mSale)} • কেনা ${money(mBuy)} • খরচ ${money(mExp)}',
                        style: TextStyle(
                            color: Colors.grey.shade600, fontSize: 12)),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'rename') renamePond(p);
                  if (v == 'delete') deletePond(p);
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'rename', child: Text('নাম বদলান')),
                  PopupMenuItem(value: 'delete', child: Text('মুছুন')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ Pond page
class PondPage extends StatefulWidget {
  final Pond pond;
  const PondPage({super.key, required this.pond});
  @override
  State<PondPage> createState() => _PondPageState();
}

class _PondPageState extends State<PondPage> {
  Pond get p => widget.pond;

  Widget moduleCard(Kind k) {
    final today = dateKey(DateTime.now());
    final month = today.substring(0, 7);
    final tToday = p.totalFor(k, where: (x) => x == today);
    final tMonth = p.totalFor(k, where: (x) => x.startsWith(month));
    final days = p.bucket(k).length;
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => RecordsPage(pond: p, kind: k)));
          setState(() {});
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                CircleAvatar(
                    backgroundColor: k.color.withOpacity(0.12),
                    child: Icon(k.icon, color: k.color)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(k.title,
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                ),
                const Icon(Icons.chevron_right),
              ]),
              const SizedBox(height: 14),
              Row(children: [
                _stat('আজ', money(tToday.tk), k.color),
                _stat('এ মাস', money(tMonth.tk), k.color),
                _stat('মোট দিন', '$days', k.color),
              ]),
              const SizedBox(height: 6),
              Text(
                  'এ মাসে ${tMonth.pieces} পিস • পাকা ${f2(tMonth.pakka)} কেজি',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }

  Widget expenseCard() {
    final today = dateKey(DateTime.now());
    final month = today.substring(0, 7);
    final c = Colors.red.shade700;
    final people = p.expenses.map((e) => e.who).toSet().length;
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await Navigator.push(context,
              MaterialPageRoute(builder: (_) => ExpensePage(pond: p)));
          setState(() {});
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                CircleAvatar(
                    backgroundColor: c.withOpacity(0.12),
                    child: Icon(Icons.receipt_long_rounded, color: c)),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text('খরচের হিসাব',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                ),
                const Icon(Icons.chevron_right),
              ]),
              const SizedBox(height: 14),
              Row(children: [
                _stat('আজ', money(p.expenseWhere((d) => d == today)), c),
                _stat('এ মাস',
                    money(p.expenseWhere((d) => d.startsWith(month))), c),
                _stat('মোট', money(p.expenseWhere()), c),
              ]),
              const SizedBox(height: 6),
              Text('${p.expenses.length} টি খরচ • $people জন খরচকারী',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stat(String l, String v, Color c) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l, style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(v,
                  style: TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 16, color: c)),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final sale = p.totalFor(Kind.sale);
    final buy = p.totalFor(Kind.buy);
    final exp = p.expenseWhere();
    return Scaffold(
      appBar: AppBar(title: Text(p.name)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          moduleCard(Kind.sale),
          moduleCard(Kind.buy),
          expenseCard(),
          Card(
            color: Colors.teal.shade50,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('এই পুকুরের সারসংক্ষেপ (সব সময়)',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  SumRow('মোট বিক্রি', money(sale.tk)),
                  SumRow('মোট কেনা/সেট', money(buy.tk)),
                  SumRow('মোট অন্যান্য খরচ', money(exp)),
                  const Divider(),
                  SumRow('বিক্রি − (কেনা + খরচ)', money(sale.tk - buy.tk - exp),
                      bold: true, big: true),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// --------------------------------------------------- Records (date list)
class RecordsPage extends StatefulWidget {
  final Pond pond;
  final Kind kind;
  const RecordsPage({super.key, required this.pond, required this.kind});
  @override
  State<RecordsPage> createState() => _RecordsPageState();
}

class _RecordsPageState extends State<RecordsPage> {
  Map<String, List<Fish>> get days => widget.pond.bucket(widget.kind);

  Future<void> openDay(String k) async {
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) =>
                DayPage(pond: widget.pond, kind: widget.kind, dayKey: k)));
    if (days[k]?.isEmpty ?? false) days.remove(k); // খালি দিন রাখা হবে না
    await Store.save();
    if (mounted) setState(() {});
  }

  Future<void> newDay() async {
    final d = await showDatePicker(
        context: context,
        initialDate: DateTime.now(),
        firstDate: DateTime(2020),
        lastDate: DateTime(2100),
        helpText: 'কোন তারিখের হিসাব?');
    if (d == null) return;
    final k = dateKey(d);
    days.putIfAbsent(k, () => []);
    await openDay(k);
  }

  Future<void> deleteDay(String k) async {
    final ok = await confirm(context, '${dayLabel(k)} এর পুরো হিসাব মুছবেন?');
    if (ok) {
      setState(() => days.remove(k));
      await Store.save();
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.kind;
    final keys = days.keys.toList()..sort((a, b) => b.compareTo(a));
    final all = widget.pond.totalFor(k);
    return Scaffold(
      appBar: AppBar(
          title: Text(k.title, style: const TextStyle(fontSize: 18)),
          bottom: PreferredSize(
              preferredSize: const Size.fromHeight(20),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(widget.pond.name,
                    style: TextStyle(color: Colors.grey.shade700)),
              ))),
      body: keys.isEmpty
          ? EmptyState(
              icon: k.icon,
              title: 'এখনো কোনো ${k.short}র হিসাব নেই',
              subtitle:
                  'নিচের বোতাম চেপে তারিখ বেছে নিন, তারপর কোন মাছ কত পিস ও কত কেজি তা লিখুন।',
              buttonLabel: 'নতুন হিসাব শুরু করুন',
              onTap: newDay,
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                      color: k.color, borderRadius: BorderRadius.circular(16)),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('সব মিলিয়ে\n${all.pieces} পিস • পাকা ${f2(all.pakka)} কেজি',
                          style: const TextStyle(color: Colors.white)),
                      Text(money(all.tk),
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                for (final key in keys) _dayCard(key),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
          onPressed: newDay,
          icon: const Icon(Icons.add),
          label: const Text('নতুন হিসাব')),
    );
  }

  Widget _dayCard(String key) {
    final fishes = days[key]!;
    final t = sumFish(fishes);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => openDay(key),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(dayLabel(key),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 15)),
                    const SizedBox(height: 4),
                    Text(
                        '${fishes.length} রকম মাছ • ${t.pieces} পিস • পাকা ${f2(t.pakka)} কেজি',
                        style: TextStyle(
                            color: Colors.grey.shade600, fontSize: 12)),
                  ],
                ),
              ),
              Text(money(t.tk),
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: widget.kind.color)),
              IconButton(
                  onPressed: () => deleteDay(key),
                  icon: Icon(Icons.delete_outline, color: Colors.grey.shade500)),
            ],
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------------------- Day page
class DayPage extends StatefulWidget {
  final Pond pond;
  final Kind kind;
  final String dayKey;
  const DayPage(
      {super.key,
      required this.pond,
      required this.kind,
      required this.dayKey});
  @override
  State<DayPage> createState() => _DayPageState();
}

class _DayPageState extends State<DayPage> {
  List<Fish> get fishes =>
      widget.pond.bucket(widget.kind).putIfAbsent(widget.dayKey, () => []);

  Future<void> addFish() async {
    final name = await askText(context, 'মাছের নাম',
        hint: 'নাম লিখুন বা নিচ থেকে বেছে নিন',
        suggestions: fishNameSuggestions());
    if (name != null && name.isNotEmpty) {
      final f = Fish(name, dholonPer100: widget.kind.defaultDholon);
      setState(() => fishes.add(f));
      await Store.save();
      if (!mounted) return;
      await openFish(f); // সরাসরি পিস/কেজি লেখার পেজে
    }
  }

  Future<void> openFish(Fish f) async {
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => FishPage(
                fish: f,
                kind: widget.kind,
                title: '${widget.pond.name} • ${dayLabel(widget.dayKey)}')));
    if (mounted) setState(() {});
  }

  Future<void> renameFish(Fish f) async {
    final name = await askText(context, 'মাছের নাম বদলান', initial: f.name);
    if (name != null && name.isNotEmpty) {
      setState(() => f.name = name);
      await Store.save();
    }
  }

  void deleteFish(int i) {
    final f = fishes[i];
    setState(() => fishes.removeAt(i));
    Store.save();
    showUndo(context, '"${f.name}" মোছা হয়েছে', () {
      setState(() => fishes.insert(i.clamp(0, fishes.length), f));
      Store.save();
    });
  }

  @override
  Widget build(BuildContext context) {
    final list = fishes;
    final t = sumFish(list);
    final k = widget.kind;
    return Scaffold(
      appBar: AppBar(
        title: Text(k.short + 'র হিসাব', style: const TextStyle(fontSize: 18)),
        bottom: PreferredSize(
            preferredSize: const Size.fromHeight(20),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                  '${widget.pond.name} • ${dayLabel(widget.dayKey)}',
                  style: TextStyle(color: Colors.grey.shade700)),
            )),
      ),
      body: list.isEmpty
          ? EmptyState(
              icon: Icons.set_meal_rounded,
              title: 'এই দিনে কোনো মাছ যোগ হয়নি',
              subtitle:
                  'মাছের নাম যোগ করুন, তারপর তার পিস ও কেজি একটার পর একটা লিখুন।',
              buttonLabel: 'মাছ যোগ করুন',
              onTap: addFish,
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
              itemCount: list.length,
              itemBuilder: (c, i) {
                final f = list[i];
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => openFish(f),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(f.name,
                                    style: const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.bold)),
                                const SizedBox(height: 4),
                                Text(
                                    '${f.totalPieces} পিস • মোট ${f2(f.totalKg)} কেজি • পাকা ${f2(f.pakkaKg)} কেজি',
                                    style: TextStyle(
                                        color: Colors.grey.shade600,
                                        fontSize: 12)),
                                if (f.rate > 0)
                                  Text('দর ${numTxt(f.rate)} ৳/কেজি',
                                      style: TextStyle(
                                          color: Colors.grey.shade600,
                                          fontSize: 12)),
                              ],
                            ),
                          ),
                          Text(money(f.totalTk),
                              style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                  color: k.color)),
                          PopupMenuButton<String>(
                            onSelected: (v) {
                              if (v == 'rename') renameFish(f);
                              if (v == 'delete') deleteFish(i);
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                  value: 'rename', child: Text('নাম বদলান')),
                              PopupMenuItem(value: 'delete', child: Text('মুছুন')),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
      bottomNavigationBar: list.isEmpty
          ? null
          : Container(
              color: Theme.of(context).colorScheme.primaryContainer,
              padding: const EdgeInsets.all(14),
              child: SafeArea(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('মোট ${t.pieces} পিস\nপাকা ${f2(t.pakka)} কেজি',
                        style: const TextStyle(height: 1.4)),
                    Text(money(t.tk),
                        style: const TextStyle(
                            fontSize: 22, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ),
      floatingActionButton: FloatingActionButton.extended(
          onPressed: addFish,
          icon: const Icon(Icons.add),
          label: const Text('মাছ যোগ')),
    );
  }
}

// -------------------------------------------------------------- Fish page
class FishPage extends StatefulWidget {
  final Fish fish;
  final Kind kind;
  final String title;
  const FishPage(
      {super.key, required this.fish, required this.kind, required this.title});
  @override
  State<FishPage> createState() => _FishPageState();
}

class _FishPageState extends State<FishPage> {
  late final TextEditingController rateC = TextEditingController(
      text: widget.fish.rate == 0 ? '' : numTxt(widget.fish.rate));
  late final TextEditingController dholonC =
      TextEditingController(text: numTxt(widget.fish.dholonPer100));
  final pcsC = TextEditingController();
  final kgC = TextEditingController();
  final pcsFocus = FocusNode();
  final scroll = ScrollController();

  Fish get f => widget.fish;

  @override
  void dispose() {
    rateC.dispose();
    dholonC.dispose();
    pcsC.dispose();
    kgC.dispose();
    pcsFocus.dispose();
    scroll.dispose();
    super.dispose();
  }

  void addEntry() {
    final k = parseNum(kgC.text);
    final p = int.tryParse(pcsC.text.trim()) ?? 0;
    if (k == null || k <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('কেজি সঠিকভাবে লিখুন')));
      return;
    }
    setState(() => f.entries.add(Entry(p, k)));
    Store.save();
    pcsC.clear();
    kgC.clear();
    pcsFocus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) {
        scroll.animateTo(scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  Future<void> editEntry(int i) async {
    final e = f.entries[i];
    final pc = TextEditingController(text: e.pieces.toString());
    final kc = TextEditingController(text: numTxt(e.kg));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('এন্ট্রি ${i + 1} এডিট'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: pc,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'পিস', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: kc,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'কেজি', border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('বাতিল')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('সেভ')),
        ],
      ),
    );
    if (ok == true) {
      final k = parseNum(kc.text);
      if (k == null || k <= 0) return;
      setState(() {
        e.pieces = int.tryParse(pc.text.trim()) ?? e.pieces;
        e.kg = k;
      });
      Store.save();
    }
  }

  void deleteEntry(int i) {
    final e = f.entries[i];
    setState(() => f.entries.removeAt(i));
    Store.save();
    showUndo(context, 'এন্ট্রি ${i + 1} মোছা হয়েছে', () {
      setState(() => f.entries.insert(i.clamp(0, f.entries.length), e));
      Store.save();
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final k = widget.kind;
    final keyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;
    return Scaffold(
      appBar: AppBar(
        title: Text(f.name, style: const TextStyle(fontSize: 18)),
        bottom: PreferredSize(
            preferredSize: const Size.fromHeight(20),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(widget.title,
                  style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
            )),
      ),
      body: Column(
        children: [
          // দর + ঢলন
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: rateC,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                        labelText: k.rateLabel,
                        filled: true,
                        fillColor: Colors.white,
                        border: const OutlineInputBorder()),
                    onChanged: (v) {
                      setState(() => f.rate = parseNum(v) ?? 0);
                      Store.save();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: dholonC,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                        labelText: 'ঢলন/১০০ কেজি',
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder()),
                    onChanged: (v) {
                      setState(() => f.dholonPer100 = parseNum(v) ?? 0);
                      Store.save();
                    },
                  ),
                ),
              ],
            ),
          ),
          // পিস + কেজি যোগ
          Container(
            color: k.color.withOpacity(0.08),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: pcsC,
                    focusNode: pcsFocus,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                        labelText: 'পিস',
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: kgC,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                        labelText: 'কেজি',
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder()),
                    onSubmitted: (_) => addEntry(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                    style: IconButton.styleFrom(backgroundColor: k.color),
                    onPressed: addEntry,
                    icon: const Icon(Icons.add)),
              ],
            ),
          ),
          // তালিকা
          Expanded(
            child: f.entries.isEmpty
                ? const EmptyState(
                    icon: Icons.scale_rounded,
                    title: 'কোনো এন্ট্রি নেই',
                    subtitle:
                        'উপরের ঘরে পিস ও কেজি লিখে + চাপুন। প্রতিটি ওজনের পর আবার একই ঘরে লিখতে থাকুন।')
                : ListView.builder(
                    controller: scroll,
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    itemCount: f.entries.length,
                    itemBuilder: (c, i) {
                      final e = f.entries[i];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 12),
                          child: Row(children: [
                            CircleAvatar(
                                radius: 14,
                                backgroundColor: cs.primaryContainer,
                                child: Text('${i + 1}',
                                    style: const TextStyle(fontSize: 12))),
                            const SizedBox(width: 12),
                            Expanded(
                                child: Text('${e.pieces} পিস',
                                    style: const TextStyle(fontSize: 16))),
                            Text('${f2(e.kg)} কেজি',
                                style: const TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.bold)),
                            IconButton(
                                tooltip: 'এডিট',
                                icon: const Icon(Icons.edit_outlined, size: 20),
                                onPressed: () => editEntry(i)),
                            IconButton(
                                tooltip: 'মুছুন',
                                icon: Icon(Icons.delete_outline,
                                    size: 20, color: Colors.red.shade400),
                                onPressed: () => deleteEntry(i)),
                          ]),
                        ),
                      );
                    },
                  ),
          ),
          // সারসংক্ষেপ
          Container(
            width: double.infinity,
            color: cs.primaryContainer,
            padding: EdgeInsets.fromLTRB(16, 10, 16, keyboardOpen ? 10 : 14),
            child: SafeArea(
              top: false,
              child: keyboardOpen
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('পাকা ${f2(f.pakkaKg)} কেজি'),
                        Text(money(f.totalTk),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 18)),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SumRow('মোট পিস', '${f.totalPieces}'),
                        SumRow('মোট ওজন', '${f2(f.totalKg)} কেজি'),
                        SumRow('ঢলন (${numTxt(f.dholonPer100)}/১০০ কেজি)',
                            '- ${f2(f.dholon)} কেজি'),
                        SumRow('পাকা ওজন', '${f2(f.pakkaKg)} কেজি', bold: true),
                        if (f.totalPieces > 0)
                          SumRow('গড় ওজন/পিস',
                              '${(f.totalKg / f.totalPieces).toStringAsFixed(3)} কেজি'),
                        const Divider(),
                        SumRow('মোট টাকা (${numTxt(f.rate)} ৳/কেজি)',
                            money(f.totalTk),
                            bold: true, big: true),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ Expense page
const List<String> kExpenseReasons = [
  'মাছের খাবার', 'ওষুধ', 'শ্রমিক / মজুরি', 'তেল / ডিজেল', 'বিদ্যুৎ',
  'জাল / সরঞ্জাম', 'পোনা', 'চুন / সার', 'অন্যান্য',
];

class ExpensePage extends StatefulWidget {
  final Pond pond;
  const ExpensePage({super.key, required this.pond});
  @override
  State<ExpensePage> createState() => _ExpensePageState();
}

class _ExpensePageState extends State<ExpensePage> {
  Pond get p => widget.pond;

  List<String> whoNames() {
    final s = <String>{};
    for (final pd in Store.ponds) {
      for (final e in pd.expenses) {
        s.add(e.who);
      }
    }
    return s.toList();
  }

  List<String> reasonSuggest() {
    final s = <String>{};
    for (final pd in Store.ponds) {
      for (final e in pd.expenses) {
        s.add(e.reason);
      }
    }
    s.addAll(kExpenseReasons);
    return s.take(14).toList();
  }

  Future<void> openForm([Expense? old]) async {
    final reasonC = TextEditingController(text: old?.reason ?? '');
    final amountC =
        TextEditingController(text: old == null ? '' : numTxt(old.amount));
    final whoC = TextEditingController(text: old?.who ?? '');
    DateTime date = old == null ? DateTime.now() : parseKey(old.date);
    final names = whoNames();
    final reasons = reasonSuggest();
    String? err;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.fromLTRB(
              16, 0, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(old == null ? 'নতুন খরচ' : 'খরচ এডিট',
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                TextField(
                  controller: reasonC,
                  autofocus: old == null,
                  decoration: const InputDecoration(
                      labelText: 'কী কারণে / কী বিষয়ে খরচ',
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 6),
                Wrap(spacing: 6, children: [
                  for (final r in reasons)
                    ActionChip(
                        label: Text(r), onPressed: () => reasonC.text = r),
                ]),
                const SizedBox(height: 12),
                TextField(
                  controller: amountC,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                      labelText: 'কত টাকা',
                      prefixText: '৳ ',
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () async {
                    final d = await showDatePicker(
                        context: ctx,
                        initialDate: date,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2100));
                    if (d != null) setS(() => date = d);
                  },
                  icon: const Icon(Icons.calendar_today, size: 18),
                  label: Text('তারিখ: ${dayLabel(dateKey(date))}'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: whoC,
                  decoration: const InputDecoration(
                      labelText: 'কে খরচ করেছেন (নাম)',
                      border: OutlineInputBorder()),
                ),
                if (names.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, children: [
                    for (final n in names)
                      ActionChip(
                          avatar: const Icon(Icons.person_outline, size: 16),
                          label: Text(n),
                          onPressed: () => whoC.text = n),
                  ]),
                ],
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(err!,
                        style: const TextStyle(color: Colors.red)),
                  ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      final a = parseNum(amountC.text);
                      if (reasonC.text.trim().isEmpty) {
                        setS(() => err = 'কারণ / বিষয় লিখুন');
                        return;
                      }
                      if (a == null || a <= 0) {
                        setS(() => err = 'টাকার পরিমাণ সঠিকভাবে লিখুন');
                        return;
                      }
                      if (whoC.text.trim().isEmpty) {
                        setS(() => err = 'কে খরচ করেছেন তার নাম লিখুন');
                        return;
                      }
                      Navigator.pop(ctx, true);
                    },
                    child: const Text('সেভ করুন'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (saved == true && mounted) {
      final amt = parseNum(amountC.text) ?? 0;
      setState(() {
        if (old == null) {
          p.expenses.add(Expense(
              id: _newId(),
              reason: reasonC.text.trim(),
              who: whoC.text.trim(),
              date: dateKey(date),
              amount: amt));
        } else {
          old.reason = reasonC.text.trim();
          old.who = whoC.text.trim();
          old.date = dateKey(date);
          old.amount = amt;
        }
      });
      await Store.save();
    }
  }

  void del(Expense e) {
    final i = p.expenses.indexOf(e);
    setState(() => p.expenses.remove(e));
    Store.save();
    showUndo(context, '"${e.reason}" খরচ মোছা হয়েছে', () {
      if (!mounted) return;
      setState(() => p.expenses.insert(i.clamp(0, p.expenses.length), e));
      Store.save();
    });
  }

  double _sum(Iterable<Expense> l) => l.fold(0.0, (s, e) => s + e.amount);

  Widget _expenseCard(Expense e) {
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.reason,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 2),
                  Row(children: [
                    Icon(Icons.person_outline,
                        size: 14, color: Colors.grey.shade600),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(e.who,
                          style: TextStyle(
                              color: Colors.grey.shade700, fontSize: 13)),
                    ),
                  ]),
                ],
              ),
            ),
            Text(money(e.amount),
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: Colors.red.shade700)),
            IconButton(
                tooltip: 'এডিট',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.edit_outlined, size: 20),
                onPressed: () => openForm(e)),
            IconButton(
                tooltip: 'মুছুন',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.delete_outline,
                    size: 20, color: Colors.red.shade400),
                onPressed: () => del(e)),
          ],
        ),
      ),
    );
  }

  Widget _listTab(List<Expense> list, double total) {
    final month = dateKey(DateTime.now()).substring(0, 7);
    final mTotal = p.expenseWhere((d) => d.startsWith(month));
    final children = <Widget>[
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: Colors.red.shade700,
            borderRadius: BorderRadius.circular(16)),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('মোট খরচ\nএ মাসে ${money(mTotal)}',
                style: const TextStyle(color: Colors.white, height: 1.4)),
            Text(money(total),
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    ];
    String? last;
    for (final e in list) {
      if (e.date != last) {
        last = e.date;
        final dayTotal = _sum(list.where((x) => x.date == e.date));
        children.add(Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(dayLabel(e.date),
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.grey.shade700)),
              Text(money(dayTotal),
                  style: TextStyle(color: Colors.grey.shade700)),
            ],
          ),
        ));
      }
      children.add(_expenseCard(e));
    }
    return ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 100), children: children);
  }

  Widget _personTab(double total) {
    final map = <String, List<Expense>>{};
    for (final e in p.expenses) {
      map.putIfAbsent(e.who, () => []).add(e);
    }
    final names = map.keys.toList()
      ..sort((a, b) => _sum(map[b]!).compareTo(_sum(map[a]!)));
    final c = Colors.red.shade700;
    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
        child: Text('কে কত টাকা খরচ করেছেন (${names.length} জন)',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      ),
    ];
    for (final name in names) {
      final l = map[name]!;
      final t = _sum(l);
      final items = [...l]..sort((a, b) => b.date.compareTo(a.date));
      final pct = total > 0 ? t / total : 0.0;
      children.add(Card(
        margin: const EdgeInsets.only(bottom: 8),
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          shape: const Border(),
          collapsedShape: const Border(),
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          leading: CircleAvatar(
              backgroundColor: Colors.red.shade50,
              child: Icon(Icons.person, color: c)),
          title: Text(name,
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${l.length} বার • ${(pct * 100).toStringAsFixed(0)}%',
                    style:
                        TextStyle(color: Colors.grey.shade600, fontSize: 12)),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                      value: pct,
                      minHeight: 6,
                      color: c,
                      backgroundColor: Colors.red.shade50),
                ),
              ],
            ),
          ),
          trailing: Text(money(t),
              style: TextStyle(
                  fontWeight: FontWeight.bold, fontSize: 15, color: c)),
          children: [
            for (final e in items)
              ListTile(
                dense: true,
                title: Text(e.reason),
                subtitle: Text(dayLabel(e.date)),
                trailing: Text(money(e.amount),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
          ],
        ),
      ));
    }
    return ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100), children: children);
  }

  @override
  Widget build(BuildContext context) {
    final list = [...p.expenses]..sort((a, b) {
        final c = b.date.compareTo(a.date);
        return c != 0 ? c : b.id.compareTo(a.id);
      });
    final titleW = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('খরচের হিসাব', style: TextStyle(fontSize: 18)),
        Text(p.name,
            style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
      ],
    );
    if (list.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: titleW),
        body: EmptyState(
          icon: Icons.receipt_long_rounded,
          title: 'এখনো কোনো খরচ লেখা হয়নি',
          subtitle:
              'কী কারণে, কত টাকা, কবে এবং কে খরচ করেছেন তা লিখে রাখুন। পরে কার কত খরচ হয়েছে তাও দেখতে পাবেন।',
          buttonLabel: 'প্রথম খরচ যোগ করুন',
          onTap: () => openForm(),
        ),
      );
    }
    final total = _sum(list);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: titleW,
          bottom: const TabBar(tabs: [
            Tab(text: 'খরচের তালিকা'),
            Tab(text: 'কার কত খরচ'),
          ]),
        ),
        body: TabBarView(children: [
          _listTab(list, total),
          _personTab(total),
        ]),
        floatingActionButton: FloatingActionButton.extended(
            onPressed: () => openForm(),
            icon: const Icon(Icons.add),
            label: const Text('নতুন খরচ')),
      ),
    );
  }
}
