import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ======================================================================
//  মাছ খাতা (Mach Khata) – v3
//  পুকুর -> সেশন (চাষ) -> বিক্রি / কেনা-সেট / খরচ / তারিখ রিপোর্ট
//  খরচ -> মাছের খাবার | খাজনা | অন্যান্য -> খরচকারী -> খরচ
// ======================================================================

const double kDefaultDholon = 10; // প্রতি ১০০ কেজিতে ঢলন (মাছ ভেদে বদলানো যায়)

const List<String> kSuggest = [
  'রুই', 'কাতলা', 'মৃগেল', 'সিলভার কার্প', 'তেলাপিয়া',
  'পাঙ্গাস', 'কই', 'শিং', 'মাগুর', 'চিংড়ি',
];

// "অন্যান্য" খরচের দ্রুত বেছে নেওয়ার অপশন (নিজে লিখেও দেওয়া যায়)
const List<String> kExpenseReasons = [
  'ওষুধ', 'শ্রমিক / মজুরি', 'তেল / ডিজেল', 'বিদ্যুৎ',
  'জাল / সরঞ্জাম', 'পোনা', 'চুন / সার', 'মেরামত',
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

enum ExpCat { feed, khajna, other }

const List<String> kCatTitles = ['মাছের খাবার', 'খাজনা', 'অন্যান্য'];
final List<IconData> kCatIcons = [
  Icons.restaurant_rounded,
  Icons.account_balance_rounded,
  Icons.category_rounded,
];
final List<Color> kCatColors = [
  Colors.orange.shade800,
  Colors.indigo.shade600,
  Colors.purple.shade600,
];

extension ExpCatX on ExpCat {
  String get title => kCatTitles[index];
  IconData get icon => kCatIcons[index];
  Color get color => kCatColors[index];
}

int _idSeq = 0;
String _newId() => '${DateTime.now().microsecondsSinceEpoch}_${_idSeq++}';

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
  double dholonPer100; // প্রতি ১০০ কেজিতে বাদ (অটো)
  double? dholonManual; // নিজে সেট করা প্রকৃত ঢলন (কেজি) – থাকলে এটাই ধরা হয়
  List<Entry> entries;
  Fish(this.name,
      {this.rate = 0,
      this.dholonPer100 = kDefaultDholon,
      this.dholonManual,
      List<Entry>? entries})
      : entries = entries ?? [];

  int get totalPieces => entries.fold(0, (s, e) => s + e.pieces);
  double get totalKg => entries.fold(0.0, (s, e) => s + e.kg);
  double get dholonAuto => totalKg / 100 * dholonPer100;
  bool get isManual => dholonManual != null;
  double get dholon => dholonManual ?? dholonAuto;
  double get pakkaKg => totalKg - dholon;
  double get totalTk => pakkaKg * rate;

  Map<String, dynamic> toJson() => {
        'n': name,
        'r': rate,
        'd': dholonPer100,
        if (dholonManual != null) 'dm': dholonManual,
        'e': entries.map((e) => e.toJson()).toList(),
      };
  factory Fish.fromJson(Map<String, dynamic> j) => Fish(
        j['n'] as String,
        rate: (j['r'] as num).toDouble(),
        dholonPer100: ((j['d'] ?? kDefaultDholon) as num).toDouble(),
        dholonManual: (j['dm'] as num?)?.toDouble(),
        entries: (j['e'] as List)
            .map((e) => Entry.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class Totals {
  int pieces = 0;
  double kg = 0, dholon = 0, pakka = 0, tk = 0;
  void addFish(Fish f) {
    pieces += f.totalPieces;
    kg += f.totalKg;
    dholon += f.dholon;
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

class Person {
  String id;
  String name;
  Person(this.id, this.name);
  Map<String, dynamic> toJson() => {'i': id, 'n': name};
  factory Person.fromJson(Map<String, dynamic> j) =>
      Person(j['i'] as String, j['n'] as String);
}

class Expense {
  String id;
  int cat; // ExpCat.index
  String reason; // "অন্যান্য" এ বিষয়; বাকিতে ঐচ্ছিক নোট
  String personId;
  String date; // dateKey
  double amount;
  Expense(
      {required this.id,
      required this.cat,
      required this.reason,
      required this.personId,
      required this.date,
      required this.amount});

  String get title => reason.isEmpty ? ExpCat.values[cat].title : reason;

  Map<String, dynamic> toJson() => {
        'i': id,
        'c': cat,
        'r': reason,
        'p': personId,
        'd': date,
        'a': amount,
      };
  factory Expense.fromJson(Map<String, dynamic> j) => Expense(
        id: j['i'] as String,
        cat: (j['c'] as num).toInt(),
        reason: (j['r'] ?? '') as String,
        personId: j['p'] as String,
        date: j['d'] as String,
        amount: (j['a'] as num).toDouble(),
      );
}

class Session {
  String id;
  String name;
  String start; // dateKey – কোন তারিখ থেকে শুরু
  Map<String, List<Fish>> sales; // dateKey -> fishes
  Map<String, List<Fish>> buys;
  List<Person> people; // খরচকারী
  List<Expense> expenses;
  Session(this.id, this.name, this.start,
      {Map<String, List<Fish>>? sales,
      Map<String, List<Fish>>? buys,
      List<Person>? people,
      List<Expense>? expenses})
      : sales = sales ?? {},
        buys = buys ?? {},
        people = people ?? [],
        expenses = expenses ?? [];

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

  double expenseSum(
          {ExpCat? cat, String? personId, bool Function(String d)? where}) =>
      expenses
          .where((e) =>
              (cat == null || e.cat == cat.index) &&
              (personId == null || e.personId == personId) &&
              (where == null || where(e.date)))
          .fold(0.0, (a, e) => a + e.amount);

  Person? personById(String id) {
    for (final p in people) {
      if (p.id == id) return p;
    }
    return null;
  }

  String personName(String id) => personById(id)?.name ?? 'অজানা';

  double get profit =>
      totalFor(Kind.sale).tk - totalFor(Kind.buy).tk - expenseSum();

  Map<String, dynamic> toJson() => {
        'id': id,
        'n': name,
        'st': start,
        's': _daysJson(sales),
        'b': _daysJson(buys),
        'p': people.map((p) => p.toJson()).toList(),
        'x': expenses.map((e) => e.toJson()).toList(),
      };

  static Map<String, dynamic> _daysJson(Map<String, List<Fish>> m) =>
      m.map((k, v) => MapEntry(k, v.map((f) => f.toJson()).toList()));

  static Map<String, List<Fish>> daysFrom(dynamic m) {
    final out = <String, List<Fish>>{};
    (m as Map).forEach((k, v) {
      out[k as String] = (v as List)
          .map((f) => Fish.fromJson(Map<String, dynamic>.from(f)))
          .toList();
    });
    return out;
  }

  factory Session.fromJson(Map<String, dynamic> j) => Session(
        j['id'] as String,
        j['n'] as String,
        j['st'] as String,
        sales: daysFrom(j['s'] ?? {}),
        buys: daysFrom(j['b'] ?? {}),
        people: ((j['p'] ?? []) as List)
            .map((p) => Person.fromJson(Map<String, dynamic>.from(p)))
            .toList(),
        expenses: ((j['x'] ?? []) as List)
            .map((e) => Expense.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class Pond {
  String id;
  String name;
  List<Session> sessions;
  Pond(this.id, this.name, {List<Session>? sessions})
      : sessions = sessions ?? [];

  double saleTk([bool Function(String)? w]) => sessions.fold(
      0.0, (a, s) => a + s.totalFor(Kind.sale, where: w).tk);
  double buyTk([bool Function(String)? w]) =>
      sessions.fold(0.0, (a, s) => a + s.totalFor(Kind.buy, where: w).tk);
  double expTk([bool Function(String)? w]) =>
      sessions.fold(0.0, (a, s) => a + s.expenseSum(where: w));

  Map<String, dynamic> toJson() => {
        'id': id,
        'n': name,
        'ss': sessions.map((s) => s.toJson()).toList(),
      };

  factory Pond.fromJson(Map<String, dynamic> j) {
    if (j.containsKey('ss')) {
      return Pond(j['id'] as String, j['n'] as String,
          sessions: (j['ss'] as List)
              .map((s) => Session.fromJson(Map<String, dynamic>.from(s)))
              .toList());
    }
    return _legacy(j); // v2 ডেটা – সেশন ছাড়া
  }

  // v2 এর পুকুর -> একটি "আগের হিসাব" সেশনে এনে দেওয়া
  static Pond _legacy(Map<String, dynamic> j) {
    final pond = Pond(j['id'] as String, j['n'] as String);
    final sales = Session.daysFrom(j['s'] ?? {});
    final buys = Session.daysFrom(j['b'] ?? {});
    final xs = (j['x'] ?? []) as List;
    if (sales.isEmpty && buys.isEmpty && xs.isEmpty) return pond;
    final keys = <String>[
      ...sales.keys,
      ...buys.keys,
      ...xs.map((e) => (e as Map)['d'] as String),
    ]..sort();
    final s = Session(_newId(), 'আগের হিসাব', keys.first,
        sales: sales, buys: buys);
    final byName = <String, Person>{};
    for (final raw in xs) {
      final m = Map<String, dynamic>.from(raw as Map);
      final who = (m['w'] ?? 'অজানা') as String;
      final person = byName.putIfAbsent(who, () {
        final np = Person(_newId(), who);
        s.people.add(np);
        return np;
      });
      s.expenses.add(Expense(
          id: (m['i'] ?? _newId()) as String,
          cat: ExpCat.other.index,
          reason: (m['r'] ?? '') as String,
          personId: person.id,
          date: m['d'] as String,
          amount: (m['a'] as num).toDouble()));
    }
    pond.sessions.add(s);
    return pond;
  }
}

// --------------------------------------------------------------- Storage
// ডেটা ফোনের ভিতরেই (SharedPreferences) JSON হিসেবে সেভ হয়।
class Store {
  static List<Pond> ponds = [];

  static Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    final v3 = sp.getString('v3');
    if (v3 != null) {
      try {
        ponds = _decode(v3);
      } catch (_) {
        ponds = [];
      }
      return;
    }
    final v2 = sp.getString('v2'); // আগের ভার্সন – মুছে ফেলা হয় না, শুধু কপি করে আনা হয়
    if (v2 != null) {
      try {
        ponds = _decode(v2);
        await save();
      } catch (_) {
        ponds = [];
      }
      return;
    }
    final old = sp.getString('data'); // একদম প্রথম ভার্সন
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
          final first = (days.keys.toList()..sort()).first;
          ponds = [
            Pond(_newId(), 'আগের হিসাব', sessions: [
              Session(_newId(), 'আগের হিসাব', first, sales: days)
            ])
          ];
          await save();
        }
      } catch (_) {}
    }
  }

  static Future<void> save() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString('v3', _encode());
  }

  static String _encode() =>
      jsonEncode({'v': 3, 'ponds': ponds.map((p) => p.toJson()).toList()});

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

// --------------------------------------------------------------- Helpers
String dateKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
DateTime parseKey(String k) {
  final p = k.split('-');
  return DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
}

const _wd = ['সোম', 'মঙ্গল', 'বুধ', 'বৃহঃ', 'শুক্র', 'শনি', 'রবি'];
const _months = [
  'জানুয়ারি', 'ফেব্রুয়ারি', 'মার্চ', 'এপ্রিল', 'মে', 'জুন',
  'জুলাই', 'আগস্ট', 'সেপ্টেম্বর', 'অক্টোবর', 'নভেম্বর', 'ডিসেম্বর',
];
String dateShow(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
String monthYear(String key) {
  final d = parseKey(key);
  return '${_months[d.month - 1]} ${d.year}';
}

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
String kgTxt(double v) => numTxt(double.parse(v.toStringAsFixed(2)));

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
    {String initial = '',
    String hint = '',
    List<String> suggestions = const []}) {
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

void snack(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

List<String> fishNameSuggestions() {
  final set = <String>{};
  for (final p in Store.ponds) {
    for (final s in p.sessions) {
      for (final b in [s.sales, s.buys]) {
        for (final l in b.values) {
          for (final f in l) {
            set.add(f.name);
          }
        }
      }
    }
  }
  set.addAll(kSuggest);
  return set.take(14).toList();
}

PreferredSizeWidget crumbBottom(String text) => PreferredSize(
    preferredSize: const Size.fromHeight(20),
    child: Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
    ));

Widget statCell(String l, String v, Color c) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l, style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(v,
                style: TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 15, color: c)),
          ),
        ],
      ),
    );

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
      child: SingleChildScrollView(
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
  final Color? color;
  const SumRow(this.a, this.b,
      {super.key, this.bold = false, this.big = false, this.color});
  @override
  Widget build(BuildContext context) {
    final st = TextStyle(
        fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        fontSize: big ? 20 : 15,
        color: color);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(child: Text(a, style: st)),
          const SizedBox(width: 8),
          Text(b, style: st),
        ],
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
        body: 'এই পুকুরের সব সেশন ও সব হিসাব মুছে যাবে।');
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
                  await Clipboard.setData(
                      ClipboardData(text: Store.exportJson()));
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (mounted) {
                    snack(context, 'কপি হয়েছে। এখন কোথাও পেস্ট করে সেভ রাখুন।');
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
                  snack(
                      context,
                      done
                          ? 'ব্যাকআপ ফিরে এসেছে'
                          : 'ক্লিপবোর্ডে সঠিক ব্যাকআপ পাওয়া যায়নি');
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
                      fontSize: 14)),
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
      todaySale += p.saleTk((k) => k == today);
      monthSale += p.saleTk((k) => k.startsWith(month));
      monthBuy += p.buyTk((k) => k.startsWith(month));
      monthExp += p.expTk((k) => k.startsWith(month));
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
                  'প্রথমে আপনার পুকুরের নাম যোগ করুন। তারপর পুকুরে ঢুকে সেশন (চাষ) খুলে বিক্রি, কেনা ও খরচের হিসাব রাখতে পারবেন।',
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
                      const SizedBox(height: 10),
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
                for (final p in ponds) _pondCard(p, month),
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

  Widget _pondCard(Pond p, String month) {
    final latest = p.sessions.isEmpty
        ? null
        : (([...p.sessions]..sort((a, b) => b.start.compareTo(a.start))).first);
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
                    Text(
                        latest == null
                            ? 'কোনো সেশন নেই'
                            : '${p.sessions.length} টি সেশন • সর্বশেষ: ${latest.name} (${monthYear(latest.start)})',
                        style: TextStyle(color: Colors.grey.shade700)),
                    Text(
                        'এ মাস: বিক্রি ${money(p.saleTk((k) => k.startsWith(month)))} • খরচ ${money(p.expTk((k) => k.startsWith(month)))}',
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

// ------------------------------------------------- Pond page (সেশন তালিকা)
class PondPage extends StatefulWidget {
  final Pond pond;
  const PondPage({super.key, required this.pond});
  @override
  State<PondPage> createState() => _PondPageState();
}

class _PondPageState extends State<PondPage> {
  Pond get pond => widget.pond;

  Future<void> sessionForm([Session? old]) async {
    final nameC = TextEditingController(
        text: old?.name ?? 'সেশন ${pond.sessions.length + 1}');
    DateTime date = old == null ? DateTime.now() : parseKey(old.start);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(old == null ? 'নতুন সেশন (চাষ)' : 'সেশন এডিট'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameC,
                autofocus: true,
                decoration: const InputDecoration(
                    labelText: 'সেশনের নাম',
                    hintText: 'যেমন: ২০২৬ এর চাষ',
                    border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () async {
                  final d = await showDatePicker(
                      context: ctx,
                      initialDate: date,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                      helpText: 'কোন তারিখ থেকে শুরু?');
                  if (d != null) setS(() => date = d);
                },
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey.shade500),
                      borderRadius: BorderRadius.circular(8)),
                  child: Row(children: [
                    const Icon(Icons.calendar_today, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('শুরুর তারিখ',
                              style: TextStyle(fontSize: 12)),
                          Text(
                              '${dateShow(date)} • ${monthYear(dateKey(date))}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                  ]),
                ),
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
      ),
    );
    if (ok != true) return;
    var name = nameC.text.trim();
    if (name.isEmpty) name = 'সেশন ${pond.sessions.length + 1}';
    setState(() {
      if (old == null) {
        pond.sessions.add(Session(_newId(), name, dateKey(date)));
      } else {
        old.name = name;
        old.start = dateKey(date);
      }
    });
    await Store.save();
  }

  Future<void> deleteSession(Session s) async {
    final ok = await confirm(context, '"${s.name}" সেশন মুছবেন?',
        body: 'এই সেশনের সব বিক্রি, কেনা ও খরচের হিসাব মুছে যাবে।');
    if (ok) {
      setState(() => pond.sessions.remove(s));
      await Store.save();
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = [...pond.sessions]..sort((a, b) {
        final c = b.start.compareTo(a.start);
        return c != 0 ? c : b.id.compareTo(a.id);
      });
    return Scaffold(
      appBar: AppBar(title: Text(pond.name)),
      body: list.isEmpty
          ? EmptyState(
              icon: Icons.event_note_rounded,
              title: 'এখনো কোনো সেশন নেই',
              subtitle:
                  'পুকুরের চাষ সেশন অনুযায়ী চলে। সেশনের নাম দিন আর কোন তারিখ থেকে শুরু তা বেছে নিন। তারপর সেশনের ভিতরে বিক্রি, কেনা ও খরচ লিখবেন।',
              buttonLabel: 'নতুন সেশন শুরু করুন',
              onTap: () => sessionForm(),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                  child: Text('সেশন (${list.length})',
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold)),
                ),
                for (final s in list) _sessionCard(s),
              ],
            ),
      floatingActionButton: list.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => sessionForm(),
              icon: const Icon(Icons.add),
              label: const Text('নতুন সেশন')),
    );
  }

  Widget _sessionCard(Session s) {
    final profit = s.profit;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => SessionPage(pond: pond, session: s)));
          setState(() {});
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                CircleAvatar(
                    backgroundColor: Colors.teal.shade50,
                    child: Icon(Icons.event_note_rounded,
                        color: Colors.teal.shade700)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.name,
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.bold)),
                      Text(
                          'শুরু: ${dateShow(parseKey(s.start))} • ${monthYear(s.start)}',
                          style: TextStyle(
                              color: Colors.grey.shade700, fontSize: 13)),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  onSelected: (v) {
                    if (v == 'edit') sessionForm(s);
                    if (v == 'delete') deleteSession(s);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('নাম / তারিখ বদলান')),
                    PopupMenuItem(value: 'delete', child: Text('মুছুন')),
                  ],
                ),
              ]),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Row(children: [
                  statCell('বিক্রি', money(s.totalFor(Kind.sale).tk),
                      Kind.sale.color),
                  statCell('কেনা', money(s.totalFor(Kind.buy).tk),
                      Kind.buy.color),
                  statCell('খরচ', money(s.expenseSum()), Colors.red.shade700),
                  statCell('লাভ', money(profit),
                      profit >= 0 ? Colors.green.shade700 : Colors.red),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ Session page
class SessionPage extends StatefulWidget {
  final Pond pond;
  final Session session;
  const SessionPage({super.key, required this.pond, required this.session});
  @override
  State<SessionPage> createState() => _SessionPageState();
}

class _SessionPageState extends State<SessionPage> {
  Session get s => widget.session;
  String get crumb => '${widget.pond.name} • ${s.name}';

  Widget moduleCard(Kind k) {
    final today = dateKey(DateTime.now());
    final month = today.substring(0, 7);
    final tToday = s.totalFor(k, where: (x) => x == today);
    final tMonth = s.totalFor(k, where: (x) => x.startsWith(month));
    final days = s.bucket(k).length;
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) =>
                      RecordsPage(session: s, kind: k, crumb: crumb)));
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
                statCell('আজ', money(tToday.tk), k.color),
                statCell('এ মাস', money(tMonth.tk), k.color),
                statCell('মোট দিন', '$days', k.color),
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
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => ExpenseHome(session: s, crumb: crumb)));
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
                statCell('আজ', money(s.expenseSum(where: (d) => d == today)), c),
                statCell('এ মাস',
                    money(s.expenseSum(where: (d) => d.startsWith(month))), c),
                statCell('মোট', money(s.expenseSum()), c),
              ]),
              const SizedBox(height: 6),
              Text('মাছের খাবার • খাজনা • অন্যান্য',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }

  Widget reportCard() => Card(
        margin: const EdgeInsets.only(bottom: 14),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () async {
            await Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => ReportHome(session: s, crumb: crumb)));
            setState(() {});
          },
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              CircleAvatar(
                  backgroundColor: Colors.blue.withOpacity(0.12),
                  child: const Icon(Icons.event_available_rounded,
                      color: Colors.blue)),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('তারিখ অনুযায়ী রিপোর্ট',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold)),
                    SizedBox(height: 2),
                    Text('বিক্রি, কেনা ও খরচের রিপোর্ট – তারিখ ধরে ধরে',
                        style: TextStyle(fontSize: 12, color: Colors.grey)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final sale = s.totalFor(Kind.sale);
    final buy = s.totalFor(Kind.buy);
    final exp = s.expenseSum();
    final profit = sale.tk - buy.tk - exp;
    return Scaffold(
      appBar: AppBar(
        title: Text(s.name, style: const TextStyle(fontSize: 18)),
        bottom: crumbBottom(
            '${widget.pond.name} • শুরু ${dateShow(parseKey(s.start))} (${monthYear(s.start)})'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          moduleCard(Kind.sale),
          moduleCard(Kind.buy),
          expenseCard(),
          reportCard(),
          Card(
            color: Colors.teal.shade50,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('এই সেশনের সারসংক্ষেপ (শুরু থেকে এখন পর্যন্ত)',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  SumRow('মোট বিক্রি', money(sale.tk)),
                  SumRow('মোট কেনা/সেট', money(buy.tk)),
                  SumRow('মোট খরচ', money(exp)),
                  for (final c in ExpCat.values)
                    Padding(
                      padding: const EdgeInsets.only(left: 14),
                      child: SumRow('• ${c.title}', money(s.expenseSum(cat: c)),
                          color: Colors.grey.shade700),
                    ),
                  const Divider(),
                  SumRow('লাভ = বিক্রি − (কেনা + খরচ)', money(profit),
                      bold: true,
                      big: true,
                      color: profit >= 0 ? Colors.green.shade800 : Colors.red),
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
  final Session session;
  final Kind kind;
  final String crumb;
  const RecordsPage(
      {super.key,
      required this.session,
      required this.kind,
      required this.crumb});
  @override
  State<RecordsPage> createState() => _RecordsPageState();
}

class _RecordsPageState extends State<RecordsPage> {
  Map<String, List<Fish>> get days => widget.session.bucket(widget.kind);

  Future<void> openDay(String k) async {
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => DayPage(
                session: widget.session,
                kind: widget.kind,
                dayKey: k,
                crumb: widget.crumb)));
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

  Future<void> openReport(String k) async {
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => DayReportPage(
                session: widget.session,
                type: widget.kind == Kind.sale ? RType.sale : RType.buy,
                dayKey: k,
                crumb: widget.crumb)));
    if (mounted) setState(() {});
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
    final all = widget.session.totalFor(k);
    return Scaffold(
      appBar: AppBar(
          title: Text(k.title, style: const TextStyle(fontSize: 18)),
          bottom: crumbBottom(widget.crumb)),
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
                      Text(
                          'সব মিলিয়ে\n${all.pieces} পিস • পাকা ${f2(all.pakka)} কেজি',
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
                  tooltip: 'রিপোর্ট',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => openReport(key),
                  icon: Icon(Icons.assessment_outlined,
                      color: widget.kind.color)),
              IconButton(
                  visualDensity: VisualDensity.compact,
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
  final Session session;
  final Kind kind;
  final String dayKey;
  final String crumb;
  const DayPage(
      {super.key,
      required this.session,
      required this.kind,
      required this.dayKey,
      required this.crumb});
  @override
  State<DayPage> createState() => _DayPageState();
}

class _DayPageState extends State<DayPage> {
  List<Fish> get fishes =>
      widget.session.bucket(widget.kind).putIfAbsent(widget.dayKey, () => []);

  String get fullCrumb => '${widget.crumb} • ${dayLabel(widget.dayKey)}';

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
                title: fullCrumb,
                dayFishes: fishes)));
    if (mounted) setState(() {});
  }

  Future<void> openDholon() async {
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => DholonPage(
                fishes: fishes, kind: widget.kind, crumb: fullCrumb)));
    if (mounted) setState(() {});
  }

  Future<void> openReport() async {
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => DayReportPage(
                session: widget.session,
                type: widget.kind == Kind.sale ? RType.sale : RType.buy,
                dayKey: widget.dayKey,
                crumb: widget.crumb)));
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
      if (!mounted) return;
      setState(() => fishes.insert(i.clamp(0, fishes.length), f));
      Store.save();
    });
  }

  @override
  Widget build(BuildContext context) {
    final list = fishes;
    final t = sumFish(list);
    final k = widget.kind;
    final anyManual = list.any((f) => f.isManual);
    return Scaffold(
      appBar: AppBar(
        title: Text('${k.short}র হিসাব', style: const TextStyle(fontSize: 18)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.tonalIcon(
              onPressed: openReport,
              icon: const Icon(Icons.assessment_outlined, size: 18),
              label: const Text('রিপোর্ট'),
            ),
          ),
        ],
        bottom: crumbBottom(fullCrumb),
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
              padding: const EdgeInsets.fromLTRB(14, 12, 8, 4),
              child: SafeArea(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('মোট ${t.pieces} পিস\nপাকা ${f2(t.pakka)} কেজি',
                            style: const TextStyle(height: 1.4)),
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Text(money(t.tk),
                              style: const TextStyle(
                                  fontSize: 22, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                              'ঢলন বাদ: ${f2(t.dholon)} কেজি${anyManual ? ' (ম্যানুয়াল আছে)' : ''}',
                              style: const TextStyle(fontSize: 13)),
                        ),
                        TextButton.icon(
                            onPressed: openDholon,
                            icon: const Icon(Icons.tune, size: 18),
                            label: const Text('ঢলন বিস্তারিত')),
                      ],
                    ),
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

// ------------------------------------------------ ঢলন বিস্তারিত (ম্যানুয়াল)
class DholonPage extends StatefulWidget {
  final List<Fish> fishes;
  final Kind kind;
  final String crumb;
  const DholonPage(
      {super.key,
      required this.fishes,
      required this.kind,
      required this.crumb});
  @override
  State<DholonPage> createState() => _DholonPageState();
}

class _DholonPageState extends State<DholonPage> {
  late final Map<Fish, TextEditingController> cs = {
    for (final f in widget.fishes)
      f: TextEditingController(text: kgTxt(f.dholon)),
  };
  final Map<Fish, String?> errs = {};

  @override
  void dispose() {
    for (final c in cs.values) {
      c.dispose();
    }
    super.dispose();
  }

  void apply(Fish f, String v) {
    final t = v.trim();
    setState(() {
      if (t.isEmpty) {
        f.dholonManual = null;
        errs[f] = null;
        return;
      }
      final x = parseNum(t);
      if (x == null || x < 0) {
        errs[f] = 'সঠিক সংখ্যা লিখুন';
        return;
      }
      if (x > f.totalKg) {
        errs[f] = 'মোট ওজন (${f2(f.totalKg)} কেজি) এর বেশি হতে পারে না';
        return;
      }
      errs[f] = null;
      f.dholonManual = x;
    });
    Store.save();
  }

  void reset(Fish f) {
    setState(() {
      f.dholonManual = null;
      errs[f] = null;
      cs[f]!.text = kgTxt(f.dholonAuto);
    });
    Store.save();
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.kind;
    final t = sumFish(widget.fishes);
    return Scaffold(
      appBar: AppBar(
          title: const Text('ঢলন বিস্তারিত', style: TextStyle(fontSize: 18)),
          bottom: crumbBottom(widget.crumb)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: Colors.amber.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.amber.shade200)),
            child: const Text(
                'অটো হিসাবে প্রতি ১০০ কেজিতে নির্দিষ্ট ঢলন বাদ যায়। আসলে যত কেজি ঢলন বাদ দেওয়া হয়েছে তা নিচের ঘরে লিখলে সেটাই ধরা হবে এবং পাকা ওজন ও টাকা নিজে থেকে বদলে যাবে। "অটো" চাপলে আগের নিয়মে ফিরে যাবে।',
                style: TextStyle(fontSize: 13, height: 1.4)),
          ),
          const SizedBox(height: 12),
          for (final f in widget.fishes)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                        child: Text(f.name,
                            style: const TextStyle(
                                fontSize: 17, fontWeight: FontWeight.bold)),
                      ),
                      if (f.isManual)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                              color: Colors.orange.shade100,
                              borderRadius: BorderRadius.circular(10)),
                          child: const Text('ম্যানুয়াল',
                              style: TextStyle(fontSize: 12)),
                        ),
                    ]),
                    const SizedBox(height: 4),
                    Text(
                        'মোট ওজন ${f2(f.totalKg)} কেজি • ${f.totalPieces} পিস',
                        style: TextStyle(
                            color: Colors.grey.shade700, fontSize: 13)),
                    Text(
                        'অটো ঢলন: ${f2(f.dholonAuto)} কেজি (প্রতি ১০০ কেজিতে ${numTxt(f.dholonPer100)})',
                        style: TextStyle(
                            color: Colors.grey.shade700, fontSize: 13)),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: cs[f],
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: InputDecoration(
                                labelText: 'প্রকৃত ঢলন বাদ (কেজি)',
                                errorText: errs[f],
                                border: const OutlineInputBorder()),
                            onChanged: (v) => apply(f, v),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: OutlinedButton(
                              onPressed: f.isManual ? () => reset(f) : null,
                              child: const Text('অটো')),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                        'পাকা ওজন ${f2(f.pakkaKg)} কেজি • ${money(f.totalTk)}',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, color: k.color)),
                  ],
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: Container(
        color: Theme.of(context).colorScheme.primaryContainer,
        padding: const EdgeInsets.all(14),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SumRow('মোট ওজন', '${f2(t.kg)} কেজি'),
              SumRow('মোট ঢলন বাদ', '- ${f2(t.dholon)} কেজি'),
              SumRow('পাকা ওজন', '${f2(t.pakka)} কেজি', bold: true),
              const Divider(),
              SumRow('মোট টাকা', money(t.tk), bold: true, big: true),
            ],
          ),
        ),
      ),
    );
  }
}

// -------------------------------------------------------------- Fish page
class FishPage extends StatefulWidget {
  final Fish fish;
  final Kind kind;
  final String title;
  final List<Fish> dayFishes;
  const FishPage(
      {super.key,
      required this.fish,
      required this.kind,
      required this.title,
      required this.dayFishes});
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
      snack(context, 'কেজি সঠিকভাবে লিখুন');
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
      if (!mounted) return;
      setState(() => f.entries.insert(i.clamp(0, f.entries.length), e));
      Store.save();
    });
  }

  Future<void> openDholon() async {
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => DholonPage(
                fishes: widget.dayFishes,
                kind: widget.kind,
                crumb: widget.title)));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final k = widget.kind;
    final keyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;
    return Scaffold(
      appBar: AppBar(
        title: Text(f.name, style: const TextStyle(fontSize: 18)),
        bottom: crumbBottom(widget.title),
      ),
      body: Column(
        children: [
          // দর + ঢলন
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: rateC,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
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
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                            labelText: 'ঢলন/১০০ কেজি',
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder()),
                        onChanged: (v) {
                          setState(() {
                            f.dholonPer100 = parseNum(v) ?? 0;
                            f.dholonManual = null; // নতুন নিয়ম দিলে অটো হিসাব
                          });
                          Store.save();
                        },
                      ),
                    ),
                  ],
                ),
                if (f.isManual)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                          'ম্যানুয়াল ঢলন ${f2(f.dholon)} কেজি ধরা হচ্ছে (উপরের ঢলন ঘর বদলালে অটো হয়ে যাবে)',
                          style: TextStyle(
                              fontSize: 12, color: Colors.orange.shade900)),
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
            padding: EdgeInsets.fromLTRB(16, 10, 16, keyboardOpen ? 10 : 8),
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
                        SumRow(
                            f.isManual
                                ? 'ঢলন (ম্যানুয়াল)'
                                : 'ঢলন (${numTxt(f.dholonPer100)}/১০০ কেজি)',
                            '- ${f2(f.dholon)} কেজি'),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                              style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact),
                              onPressed: openDholon,
                              icon: const Icon(Icons.tune, size: 18),
                              label: const Text('ঢলন বিস্তারিত / ম্যানুয়াল সেট')),
                        ),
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

// ================================================================ খরচ
// খরচ -> ক্যাটাগরি (মাছের খাবার / খাজনা / অন্যান্য) -> খরচকারী -> খরচ

// খরচ যোগ/এডিটের ফর্ম। সেভ হলে true ফেরত দেয়।
Future<bool> expenseForm(
    BuildContext context, Session s, ExpCat cat, Person person,
    {Expense? old, DateTime? initialDate}) async {
  final isOther = cat == ExpCat.other;
  final reasonC = TextEditingController(text: old?.reason ?? '');
  final amountC =
      TextEditingController(text: old == null ? '' : numTxt(old.amount));
  DateTime date = old != null ? parseKey(old.date) : (initialDate ?? DateTime.now());
  final chips = <String>[...kExpenseReasons];
  if (isOther) {
    for (final e in s.expenses) {
      if (e.cat == ExpCat.other.index &&
          e.reason.isNotEmpty &&
          !chips.contains(e.reason)) {
        chips.add(e.reason);
      }
    }
  }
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
              const SizedBox(height: 2),
              Text('${cat.title} • ${person.name}',
                  style: TextStyle(color: cat.color, fontWeight: FontWeight.w600)),
              const SizedBox(height: 14),
              TextField(
                controller: reasonC,
                autofocus: old == null && isOther,
                decoration: InputDecoration(
                    labelText: isOther
                        ? 'কী কারণে / কী বিষয়ে খরচ'
                        : 'বিবরণ (ঐচ্ছিক)',
                    hintText: cat == ExpCat.feed
                        ? 'যেমন: ২ বস্তা খাবার'
                        : (cat == ExpCat.khajna ? 'যেমন: বছরের খাজনা' : ''),
                    border: const OutlineInputBorder()),
              ),
              if (isOther) ...[
                const SizedBox(height: 6),
                Wrap(spacing: 6, children: [
                  for (final r in chips)
                    ActionChip(label: Text(r), onPressed: () => reasonC.text = r),
                ]),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: amountC,
                autofocus: old == null && !isOther,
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
              if (err != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(err!, style: const TextStyle(color: Colors.red)),
                ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    final a = parseNum(amountC.text);
                    if (isOther && reasonC.text.trim().isEmpty) {
                      setS(() => err = 'কারণ / বিষয় লিখুন');
                      return;
                    }
                    if (a == null || a <= 0) {
                      setS(() => err = 'টাকার পরিমাণ সঠিকভাবে লিখুন');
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

  if (saved != true) return false;
  final amt = parseNum(amountC.text) ?? 0;
  final reason = reasonC.text.trim();
  if (old == null) {
    s.expenses.add(Expense(
        id: _newId(),
        cat: cat.index,
        reason: reason,
        personId: person.id,
        date: dateKey(date),
        amount: amt));
  } else {
    old.reason = reason;
    old.date = dateKey(date);
    old.amount = amt;
  }
  await Store.save();
  return true;
}

List<Widget> expenseGroups(List<Expense> list, Widget Function(Expense) card) {
  final out = <Widget>[];
  String? last;
  for (final e in list) {
    if (e.date != last) {
      last = e.date;
      final dayTotal =
          list.where((x) => x.date == e.date).fold(0.0, (a, x) => a + x.amount);
      out.add(Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(dayLabel(e.date),
                style: TextStyle(
                    fontWeight: FontWeight.bold, color: Colors.grey.shade700)),
            Text(money(dayTotal),
                style: TextStyle(color: Colors.grey.shade700)),
          ],
        ),
      ));
    }
    out.add(card(e));
  }
  return out;
}

// ---- খরচ হোম: মোট + সারসংক্ষেপ + ৩টি ক্যাটাগরি
class ExpenseHome extends StatefulWidget {
  final Session session;
  final String crumb;
  const ExpenseHome({super.key, required this.session, required this.crumb});
  @override
  State<ExpenseHome> createState() => _ExpenseHomeState();
}

class _ExpenseHomeState extends State<ExpenseHome> {
  Session get s => widget.session;

  Future<void> go(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final total = s.expenseSum();
    final month = dateKey(DateTime.now()).substring(0, 7);
    final mTotal = s.expenseSum(where: (d) => d.startsWith(month));
    return Scaffold(
      appBar: AppBar(
          title: const Text('খরচের হিসাব', style: TextStyle(fontSize: 18)),
          bottom: crumbBottom(widget.crumb)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                color: Colors.red.shade700,
                borderRadius: BorderRadius.circular(18)),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('এই সেশনের মোট খরচ\nএ মাসে ${money(mTotal)}',
                    style: const TextStyle(color: Colors.white, height: 1.5)),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(money(total),
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => go(ExpenseSummaryPage(session: s, crumb: widget.crumb)),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  CircleAvatar(
                      backgroundColor: Colors.teal.shade50,
                      child: Icon(Icons.insights_rounded,
                          color: Colors.teal.shade700)),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('খরচের সারসংক্ষেপ',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        Text('কে কোনটায় কত টাকা খরচ করেছেন',
                            style: TextStyle(fontSize: 12, color: Colors.grey)),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 14),
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text('ক্যাটাগরি',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ),
          for (final c in ExpCat.values) _catCard(c),
        ],
      ),
    );
  }

  Widget _catCard(ExpCat c) {
    final n = s.expenses.where((e) => e.cat == c.index).length;
    final who = s.expenses
        .where((e) => e.cat == c.index)
        .map((e) => e.personId)
        .toSet()
        .length;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => go(CategoryPage(session: s, cat: c, crumb: widget.crumb)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            CircleAvatar(
                radius: 24,
                backgroundColor: c.color.withOpacity(0.12),
                child: Icon(c.icon, color: c.color)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(c.title,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 2),
                  Text(n == 0 ? 'এখনো কোনো খরচ নেই' : '$n টি খরচ • $who জন',
                      style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
                ],
              ),
            ),
            Text(money(s.expenseSum(cat: c)),
                style: TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 16, color: c.color)),
            const Icon(Icons.chevron_right),
          ]),
        ),
      ),
    );
  }
}

// ---- ক্যাটাগরি পেজ: খরচকারীদের তালিকা
class CategoryPage extends StatefulWidget {
  final Session session;
  final ExpCat cat;
  final String crumb;
  const CategoryPage(
      {super.key,
      required this.session,
      required this.cat,
      required this.crumb});
  @override
  State<CategoryPage> createState() => _CategoryPageState();
}

class _CategoryPageState extends State<CategoryPage> {
  Session get s => widget.session;
  ExpCat get cat => widget.cat;

  Future<void> openPerson(Person p) async {
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => PersonExpensePage(
                session: s, cat: cat, person: p, crumb: widget.crumb)));
    if (mounted) setState(() {});
  }

  Future<void> addPerson() async {
    final name = await askText(context, 'খরচকারীর নাম', hint: 'যেমন: রহিম');
    if (name == null || name.isEmpty) return;
    final dup = s.people.where((p) => p.name == name);
    if (dup.isNotEmpty) {
      if (!mounted) return;
      snack(context, 'এই নামে আগেই আছে। তালিকা থেকে বেছে নিন।');
      return;
    }
    final p = Person(_newId(), name);
    setState(() => s.people.add(p));
    await Store.save();
    if (!mounted) return;
    await openPerson(p); // সরাসরি তার নিচে খরচ যোগ করার পেজে
  }

  Future<void> renamePerson(Person p) async {
    final name = await askText(context, 'নাম বদলান', initial: p.name);
    if (name == null || name.isEmpty) return;
    if (s.people.any((x) => x.id != p.id && x.name == name)) {
      if (!mounted) return;
      snack(context, 'এই নামে আগেই আছে');
      return;
    }
    setState(() => p.name = name);
    await Store.save();
  }

  Future<void> deletePerson(Person p) async {
    final n = s.expenses.where((e) => e.personId == p.id).length;
    final ok = await confirm(context, '"${p.name}" কে মুছবেন?',
        body: n == 0
            ? null
            : 'এই ব্যক্তির সব ক্যাটাগরির মোট $n টি খরচও মুছে যাবে।');
    if (ok) {
      setState(() {
        s.people.remove(p);
        s.expenses.removeWhere((e) => e.personId == p.id);
      });
      await Store.save();
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = s.expenseSum(cat: cat);
    return Scaffold(
      appBar: AppBar(
          title: Text(cat.title, style: const TextStyle(fontSize: 18)),
          bottom: crumbBottom('খরচ • ${widget.crumb}')),
      body: s.people.isEmpty
          ? EmptyState(
              icon: Icons.person_add_alt_1_rounded,
              title: 'প্রথমে খরচকারী যোগ করুন',
              subtitle:
                  'যিনি টাকা খরচ করেছেন তার নাম আগে যোগ করুন। তারপর তার নামের ভিতরে ঢুকে ${cat.title} এর খরচ লিখতে পারবেন।',
              buttonLabel: 'খরচকারী যোগ করুন',
              onTap: addPerson,
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                      color: cat.color, borderRadius: BorderRadius.circular(16)),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('${cat.title} • মোট',
                          style: const TextStyle(color: Colors.white)),
                      Text(money(total),
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(4, 14, 4, 8),
                  child: Text('খরচকারী (নাম চাপুন, ভিতরে খরচ যোগ করুন)',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                for (final p in s.people) _personCard(p),
              ],
            ),
      floatingActionButton: s.people.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: addPerson,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('নতুন খরচকারী')),
    );
  }

  Widget _personCard(Person p) {
    final n = s.expenses
        .where((e) => e.cat == cat.index && e.personId == p.id)
        .length;
    final t = s.expenseSum(cat: cat, personId: p.id);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => openPerson(p),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
          child: Row(children: [
            CircleAvatar(
                backgroundColor: cat.color.withOpacity(0.12),
                child: Icon(Icons.person, color: cat.color)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.name,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold)),
                  Text(n == 0 ? 'এখনো খরচ নেই' : '$n টি খরচ',
                      style:
                          TextStyle(color: Colors.grey.shade600, fontSize: 12)),
                ],
              ),
            ),
            Text(money(t),
                style: TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 15, color: cat.color)),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'rename') renamePerson(p);
                if (v == 'delete') deletePerson(p);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'rename', child: Text('নাম বদলান')),
                PopupMenuItem(value: 'delete', child: Text('মুছুন')),
              ],
            ),
          ]),
        ),
      ),
    );
  }
}

// ---- একজন খরচকারীর নিচে একটি ক্যাটাগরির খরচ
class PersonExpensePage extends StatefulWidget {
  final Session session;
  final ExpCat cat;
  final Person person;
  final String crumb;
  const PersonExpensePage(
      {super.key,
      required this.session,
      required this.cat,
      required this.person,
      required this.crumb});
  @override
  State<PersonExpensePage> createState() => _PersonExpensePageState();
}

class _PersonExpensePageState extends State<PersonExpensePage> {
  Session get s => widget.session;
  ExpCat get cat => widget.cat;
  Person get person => widget.person;

  Future<void> openForm([Expense? old]) async {
    final ok = await expenseForm(context, s, cat, person, old: old);
    if (ok && mounted) setState(() {});
  }

  void del(Expense e) {
    final i = s.expenses.indexOf(e);
    setState(() => s.expenses.remove(e));
    Store.save();
    showUndo(context, '"${e.title}" খরচ মোছা হয়েছে', () {
      if (!mounted) return;
      setState(() => s.expenses.insert(i.clamp(0, s.expenses.length), e));
      Store.save();
    });
  }

  Widget _card(Expense e) {
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
        child: Row(
          children: [
            Expanded(
              child: Text(e.title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold)),
            ),
            Text(money(e.amount),
                style: TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 15, color: cat.color)),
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

  @override
  Widget build(BuildContext context) {
    final list = s.expenses
        .where((e) => e.cat == cat.index && e.personId == person.id)
        .toList()
      ..sort((a, b) {
        final c = b.date.compareTo(a.date);
        return c != 0 ? c : b.id.compareTo(a.id);
      });
    final total = list.fold(0.0, (a, e) => a + e.amount);
    return Scaffold(
      appBar: AppBar(
          title: Text(person.name, style: const TextStyle(fontSize: 18)),
          bottom: crumbBottom('${cat.title} • ${widget.crumb}')),
      body: list.isEmpty
          ? EmptyState(
              icon: cat.icon,
              title: '${person.name} এর কোনো ${cat.title} খরচ নেই',
              subtitle: 'কত টাকা, কবে খরচ হয়েছে তা লিখে রাখুন।',
              buttonLabel: 'প্রথম খরচ যোগ করুন',
              onTap: () => openForm(),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                      color: cat.color, borderRadius: BorderRadius.circular(16)),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('${person.name} • ${list.length} টি খরচ',
                          style: const TextStyle(color: Colors.white)),
                      Text(money(total),
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
                ...expenseGroups(list, _card),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
          onPressed: () => openForm(),
          icon: const Icon(Icons.add),
          label: const Text('নতুন খরচ')),
    );
  }
}

// ---- খরচের সারসংক্ষেপ: ক্যাটাগরি অনুযায়ী / ব্যক্তি অনুযায়ী
class ExpenseSummaryPage extends StatefulWidget {
  final Session session;
  final String crumb;
  const ExpenseSummaryPage(
      {super.key, required this.session, required this.crumb});
  @override
  State<ExpenseSummaryPage> createState() => _ExpenseSummaryPageState();
}

class _ExpenseSummaryPageState extends State<ExpenseSummaryPage> {
  int mode = 0;
  Session get s => widget.session;

  Widget _head(IconData icon, Color c, String title, double t, double total) {
    final pct = total > 0 ? (t / total * 100).toStringAsFixed(0) : '0';
    return Row(children: [
      CircleAvatar(
          radius: 18,
          backgroundColor: c.withOpacity(0.12),
          child: Icon(icon, color: c, size: 20)),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            Text('মোট খরচের $pct%',
                style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
          ],
        ),
      ),
      Text(money(t),
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: c)),
    ]);
  }

  Widget _none() => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text('কোনো খরচ নেই',
            style: TextStyle(color: Colors.grey.shade600, fontSize: 13)),
      );

  List<Widget> _byCategory(double total) {
    final out = <Widget>[];
    for (final c in ExpCat.values) {
      final ct = s.expenseSum(cat: c);
      final rows = <Widget>[];
      final people = [...s.people]..sort((a, b) => s
          .expenseSum(cat: c, personId: b.id)
          .compareTo(s.expenseSum(cat: c, personId: a.id)));
      for (final p in people) {
        final amt = s.expenseSum(cat: c, personId: p.id);
        if (amt > 0) rows.add(SumRow(p.name, money(amt)));
      }
      // "অন্যান্য" এ বিষয় অনুযায়ী ভাগ
      final reasonRows = <Widget>[];
      if (c == ExpCat.other) {
        final map = <String, double>{};
        for (final e in s.expenses.where((e) => e.cat == c.index)) {
          map[e.title] = (map[e.title] ?? 0) + e.amount;
        }
        final keys = map.keys.toList()
          ..sort((a, b) => map[b]!.compareTo(map[a]!));
        for (final k in keys) {
          reasonRows.add(SumRow(k, money(map[k]!), color: Colors.grey.shade800));
        }
      }
      out.add(Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _head(c.icon, c.color, c.title, ct, total),
              if (rows.isEmpty)
                _none()
              else ...[
                const Divider(height: 20),
                Text(
                    c == ExpCat.khajna
                        ? 'কে কত খাজনা দিয়েছেন'
                        : (c == ExpCat.feed
                            ? 'কে কত টাকার খাবার কিনেছেন'
                            : 'কে কত খরচ করেছেন'),
                    style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                ...rows,
              ],
              if (reasonRows.isNotEmpty) ...[
                const Divider(height: 20),
                Text('বিষয় অনুযায়ী',
                    style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                ...reasonRows,
              ],
            ],
          ),
        ),
      ));
    }
    return out;
  }

  List<Widget> _byPerson(double total) {
    final out = <Widget>[];
    final people = [...s.people]..sort((a, b) =>
        s.expenseSum(personId: b.id).compareTo(s.expenseSum(personId: a.id)));
    if (people.isEmpty) {
      out.add(Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
            child: Text('এখনো কোনো খরচকারী যোগ হয়নি',
                style: TextStyle(color: Colors.grey.shade600))),
      ));
    }
    for (final p in people) {
      final pt = s.expenseSum(personId: p.id);
      final rows = <Widget>[];
      for (final c in ExpCat.values) {
        final amt = s.expenseSum(cat: c, personId: p.id);
        if (amt > 0) {
          rows.add(SumRow(c.title, money(amt), color: c.color));
        }
      }
      out.add(Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _head(Icons.person, Colors.red.shade700, p.name, pt, total),
              if (rows.isEmpty)
                _none()
              else ...[
                const Divider(height: 20),
                ...rows,
              ],
            ],
          ),
        ),
      ));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final total = s.expenseSum();
    return Scaffold(
      appBar: AppBar(
          title: const Text('খরচের সারসংক্ষেপ', style: TextStyle(fontSize: 18)),
          bottom: crumbBottom(widget.crumb)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                color: Colors.red.shade700,
                borderRadius: BorderRadius.circular(18)),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('মোট খরচ', style: TextStyle(color: Colors.white)),
                Text(money(total),
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.bold)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(
                    value: 0,
                    label: Text('ক্যাটাগরি'),
                    icon: Icon(Icons.category_outlined)),
                ButtonSegment(
                    value: 1,
                    label: Text('ব্যক্তি'),
                    icon: Icon(Icons.people_outline)),
              ],
              selected: {mode},
              onSelectionChanged: (v) => setState(() => mode = v.first),
            ),
          ),
          const SizedBox(height: 12),
          if (total <= 0)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                  child: Text('এখনো কোনো খরচ লেখা হয়নি',
                      style: TextStyle(color: Colors.grey.shade600))),
            )
          else
            ...(mode == 0 ? _byCategory(total) : _byPerson(total)),
        ],
      ),
    );
  }
}

// ======================================================= তারিখ অনুযায়ী রিপোর্ট
// রিপোর্ট হোম -> (বিক্রি | কেনা | খরচ) -> তারিখের তালিকা -> ওই দিনের রিপোর্ট
enum RType { sale, buy, expense }

extension RTypeX on RType {
  String get title => this == RType.sale
      ? 'বিক্রির রিপোর্ট'
      : (this == RType.buy ? 'কেনার রিপোর্ট' : 'খরচের রিপোর্ট');
  IconData get icon => this == RType.sale
      ? Icons.sell_rounded
      : (this == RType.buy
          ? Icons.shopping_basket_rounded
          : Icons.receipt_long_rounded);
  Color get color => this == RType.sale
      ? Kind.sale.color
      : (this == RType.buy ? Kind.buy.color : Colors.red.shade700);
}

List<String> reportDates(Session s, RType t) {
  final set = <String>{};
  if (t == RType.sale) {
    s.sales.forEach((k, v) {
      if (v.isNotEmpty) set.add(k);
    });
  } else if (t == RType.buy) {
    s.buys.forEach((k, v) {
      if (v.isNotEmpty) set.add(k);
    });
  } else {
    for (final e in s.expenses) {
      set.add(e.date);
    }
  }
  return set.toList()..sort((a, b) => b.compareTo(a));
}

double _daySale(Session s, String k) => sumFish(s.sales[k] ?? <Fish>[]).tk;
double _dayBuy(Session s, String k) => sumFish(s.buys[k] ?? <Fish>[]).tk;
double _dayExp(Session s, String k) => s.expenseSum(where: (d) => d == k);

// ওই দিনের জন্য খরচ যোগ: ক্যাটাগরি -> খরচকারী -> ফর্ম
Future<bool> addExpenseFlow(
    BuildContext context, Session s, String dayKey) async {
  final cat = await showModalBottomSheet<ExpCat>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('কোন ধরনের খরচ?',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ),
          ),
          for (final c in ExpCat.values)
            ListTile(
              leading: CircleAvatar(
                  backgroundColor: c.color.withOpacity(0.12),
                  child: Icon(c.icon, color: c.color)),
              title: Text(c.title),
              onTap: () => Navigator.pop(ctx, c),
            ),
        ],
      ),
    ),
  );
  if (cat == null || !context.mounted) return false;

  final person = await showModalBottomSheet<Person>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('কে খরচ করেছেন?',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final p in s.people)
                    ListTile(
                      leading: const Icon(Icons.person),
                      title: Text(p.name),
                      onTap: () => Navigator.pop(ctx, p),
                    ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.person_add_alt_1),
              title: const Text('নতুন খরচকারী যোগ করুন'),
              onTap: () async {
                final name =
                    await askText(ctx, 'খরচকারীর নাম', hint: 'যেমন: রহিম');
                if (name == null || name.isEmpty) return;
                Person? found;
                for (final p in s.people) {
                  if (p.name == name) found = p;
                }
                final p = found ?? Person(_newId(), name);
                if (found == null) {
                  s.people.add(p);
                  await Store.save();
                }
                if (ctx.mounted) Navigator.pop(ctx, p);
              },
            ),
          ],
        ),
      ),
    ),
  );
  if (person == null || !context.mounted) return false;

  return expenseForm(context, s, cat, person, initialDate: parseKey(dayKey));
}

// ---- রিপোর্ট হোম: ৩টি অপশন
class ReportHome extends StatefulWidget {
  final Session session;
  final String crumb;
  const ReportHome({super.key, required this.session, required this.crumb});
  @override
  State<ReportHome> createState() => _ReportHomeState();
}

class _ReportHomeState extends State<ReportHome> {
  Session get s => widget.session;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: const Text('তারিখ অনুযায়ী রিপোর্ট',
              style: TextStyle(fontSize: 18)),
          bottom: crumbBottom(widget.crumb)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Text('কোন রিপোর্ট দেখতে চান?',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey.shade800)),
          ),
          for (final t in RType.values) _card(t),
        ],
      ),
    );
  }

  Widget _card(RType t) {
    final dates = reportDates(s, t);
    final total = t == RType.sale
        ? s.totalFor(Kind.sale).tk
        : (t == RType.buy ? s.totalFor(Kind.buy).tk : s.expenseSum());
    final desc = t == RType.sale
        ? 'দিনের বিক্রি থেকে খরচ বাদ দিয়ে হাতে পাওয়া নগদ'
        : (t == RType.buy
            ? 'দিনের কেনা/সেটের টাকা + খরচ = মোট খরচ'
            : 'দিনে দিনে কোথায় কত খরচ হয়েছে');
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => ReportDatesPage(
                      session: s, type: t, crumb: widget.crumb)));
          if (mounted) setState(() {});
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            CircleAvatar(
                radius: 24,
                backgroundColor: t.color.withOpacity(0.12),
                child: Icon(t.icon, color: t.color)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.title,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 2),
                  Text(desc,
                      style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
                  const SizedBox(height: 4),
                  Text('${dates.length} টি তারিখ • মোট ${money(total)}',
                      style: TextStyle(
                          color: t.color,
                          fontSize: 13,
                          fontWeight: FontWeight.w600)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ]),
        ),
      ),
    );
  }
}

// ---- যে যে তারিখে হিসাব আছে তার তালিকা
class ReportDatesPage extends StatefulWidget {
  final Session session;
  final RType type;
  final String crumb;
  const ReportDatesPage(
      {super.key,
      required this.session,
      required this.type,
      required this.crumb});
  @override
  State<ReportDatesPage> createState() => _ReportDatesPageState();
}

class _ReportDatesPageState extends State<ReportDatesPage> {
  Session get s => widget.session;
  RType get t => widget.type;

  Future<void> openDay(String key) async {
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => DayReportPage(
                session: s, type: t, dayKey: key, crumb: widget.crumb)));
    if (mounted) setState(() {});
  }

  double _val(String k) {
    if (t == RType.sale) return _daySale(s, k) - _dayExp(s, k);
    if (t == RType.buy) return _dayBuy(s, k) + _dayExp(s, k);
    return _dayExp(s, k);
  }

  String _sub(String k) {
    if (t == RType.sale) {
      return 'বিক্রি ${money(_daySale(s, k))} • খরচ ${money(_dayExp(s, k))}';
    }
    if (t == RType.buy) {
      return 'কেনা ${money(_dayBuy(s, k))} + খরচ ${money(_dayExp(s, k))}';
    }
    final n = s.expenses.where((e) => e.date == k).length;
    return '$n টি খরচ';
  }

  @override
  Widget build(BuildContext context) {
    final dates = reportDates(s, t);
    final label = t == RType.sale
        ? 'মোট হাতে পাওয়া নগদ'
        : (t == RType.buy ? 'মোট কেনা + খরচ' : 'মোট খরচ');
    final tag = t == RType.sale ? 'নগদ' : (t == RType.buy ? 'মোট' : 'খরচ');
    final total = dates.fold(0.0, (a, k) => a + _val(k));
    return Scaffold(
      appBar: AppBar(
          title: Text(t.title, style: const TextStyle(fontSize: 18)),
          bottom: crumbBottom(widget.crumb)),
      body: dates.isEmpty
          ? EmptyState(
              icon: t.icon,
              title: t == RType.sale
                  ? 'এখনো কোনো বিক্রির তারিখ নেই'
                  : (t == RType.buy
                      ? 'এখনো কোনো কেনার তারিখ নেই'
                      : 'এখনো কোনো খরচ নেই'),
              subtitle: t == RType.expense
                  ? 'খরচের হিসাব থেকে খরচ যোগ করলে তারিখ অনুযায়ী এখানে দেখা যাবে।'
                  : 'হিসাবে তারিখ যোগ করলে সেই তারিখগুলো এখানে দেখা যাবে। প্রতিটি তারিখে ঢুকে ওই দিনের রিপোর্ট ও খরচ দেখতে পারবেন।',
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                      color: t.color, borderRadius: BorderRadius.circular(16)),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('${dates.length} টি তারিখ\n$label',
                          style:
                              const TextStyle(color: Colors.white, height: 1.4)),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(money(total),
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                for (final k in dates)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => openDay(k),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                        child: Row(children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(dayLabel(k),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15)),
                                const SizedBox(height: 4),
                                Text(_sub(k),
                                    style: TextStyle(
                                        color: Colors.grey.shade600,
                                        fontSize: 12)),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(tag,
                                  style: TextStyle(
                                      color: Colors.grey.shade600,
                                      fontSize: 11)),
                              Text(money(_val(k)),
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: (t == RType.sale && _val(k) < 0)
                                          ? Colors.red
                                          : t.color)),
                            ],
                          ),
                          const Icon(Icons.chevron_right),
                        ]),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

// ---- একটি নির্দিষ্ট দিনের রিপোর্ট (বিক্রি / কেনা / খরচ)
class DayReportPage extends StatefulWidget {
  final Session session;
  final RType type;
  final String dayKey;
  final String crumb;
  const DayReportPage(
      {super.key,
      required this.session,
      required this.type,
      required this.dayKey,
      required this.crumb});
  @override
  State<DayReportPage> createState() => _DayReportPageState();
}

class _DayReportPageState extends State<DayReportPage> {
  Session get s => widget.session;
  RType get t => widget.type;
  String get key => widget.dayKey;

  Future<void> add() async {
    final ok = await addExpenseFlow(context, s, key);
    if (ok && mounted) setState(() {});
  }

  Future<void> edit(Expense e) async {
    final p = s.personById(e.personId);
    if (p == null) return;
    final ok = await expenseForm(context, s, ExpCat.values[e.cat], p, old: e);
    if (ok && mounted) setState(() {});
  }

  void del(Expense e) {
    final i = s.expenses.indexOf(e);
    setState(() => s.expenses.remove(e));
    Store.save();
    showUndo(context, '"${e.title}" খরচ মোছা হয়েছে', () {
      if (!mounted) return;
      setState(() => s.expenses.insert(i.clamp(0, s.expenses.length), e));
      Store.save();
    });
  }

  List<Widget> _catLines(List<Expense> exps) {
    final out = <Widget>[];
    for (final c in ExpCat.values) {
      final amt =
          exps.where((e) => e.cat == c.index).fold(0.0, (a, e) => a + e.amount);
      if (amt > 0) {
        out.add(Padding(
          padding: const EdgeInsets.only(left: 14),
          child: SumRow('• ${c.title}', money(amt), color: Colors.grey.shade700),
        ));
      }
    }
    return out;
  }

  Widget _expTile(Expense e) {
    final c = ExpCat.values[e.cat];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Icon(c.icon, size: 20, color: c.color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(e.title,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 15)),
              Text('${c.title} • ${s.personName(e.personId)}',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
            ],
          ),
        ),
        Text(money(e.amount),
            style: TextStyle(fontWeight: FontWeight.bold, color: c.color)),
        IconButton(
            tooltip: 'এডিট',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.edit_outlined, size: 20),
            onPressed: () => edit(e)),
        IconButton(
            tooltip: 'মুছুন',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.delete_outline,
                size: 20, color: Colors.red.shade400),
            onPressed: () => del(e)),
      ]),
    );
  }

  Widget _card(String title, List<Widget> rows, {Color? color}) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 15, color: color)),
              const SizedBox(height: 6),
              ...rows,
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final fishes = t == RType.sale
        ? (s.sales[key] ?? <Fish>[])
        : (t == RType.buy ? (s.buys[key] ?? <Fish>[]) : <Fish>[]);
    final ft = sumFish(fishes);
    final exps = s.expenses.where((e) => e.date == key).toList()
      ..sort((a, b) => a.cat != b.cat
          ? a.cat.compareTo(b.cat)
          : a.id.compareTo(b.id));
    final exp = exps.fold(0.0, (a, e) => a + e.amount);

    // হিরো কার্ড
    String heroLabel;
    double heroVal;
    Color heroColor;
    if (t == RType.sale) {
      heroLabel = 'এই দিনে হাতে পাওয়া নগদ (বিক্রি − খরচ)';
      heroVal = ft.tk - exp;
      heroColor = heroVal >= 0 ? Colors.green.shade700 : Colors.red.shade700;
    } else if (t == RType.buy) {
      heroLabel = 'এই দিনের মোট খরচ (কেনা + খরচ)';
      heroVal = ft.tk + exp;
      heroColor = Kind.buy.color;
    } else {
      heroLabel = 'এই দিনের মোট খরচ';
      heroVal = exp;
      heroColor = Colors.red.shade700;
    }

    // হিসাবের ভাগ
    final breakdown = <Widget>[];
    if (t == RType.sale) {
      breakdown.add(SumRow('মোট বিক্রি (+)', money(ft.tk),
          color: Kind.sale.color));
      breakdown.add(SumRow('মোট খরচ (−)', money(exp), color: Colors.red.shade700));
      breakdown.addAll(_catLines(exps));
      breakdown.add(const Divider());
      breakdown.add(SumRow('হাতে পাওয়া নগদ', money(heroVal),
          bold: true, big: true, color: heroColor));
    } else if (t == RType.buy) {
      breakdown.add(
          SumRow('কেনা/সেট (+)', money(ft.tk), color: Kind.buy.color));
      breakdown.add(SumRow('খরচ (+)', money(exp), color: Colors.red.shade700));
      breakdown.addAll(_catLines(exps));
      breakdown.add(const Divider());
      breakdown.add(SumRow('মোট (কেনা + খরচ)', money(heroVal),
          bold: true, big: true, color: heroColor));
    } else {
      breakdown.addAll(_catLines(exps));
      if (exps.isEmpty) {
        breakdown.add(Text('এই দিনে কোনো খরচ নেই',
            style: TextStyle(color: Colors.grey.shade600)));
      }
      breakdown.add(const Divider());
      breakdown.add(SumRow('মোট খরচ', money(exp),
          bold: true, big: true, color: heroColor));
    }

    // ব্যক্তি অনুযায়ী (খরচ রিপোর্টে)
    final byPerson = <String, double>{};
    for (final e in exps) {
      byPerson[e.personId] = (byPerson[e.personId] ?? 0) + e.amount;
    }
    final personKeys = byPerson.keys.toList()
      ..sort((a, b) => byPerson[b]!.compareTo(byPerson[a]!));

    return Scaffold(
      appBar: AppBar(
        title: Text(t.title, style: const TextStyle(fontSize: 18)),
        bottom: crumbBottom('${dayLabel(key)} • ${widget.crumb}'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                color: heroColor, borderRadius: BorderRadius.circular(18)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(heroLabel,
                    style: const TextStyle(color: Colors.white70, fontSize: 13)),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(money(heroVal),
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 30,
                          fontWeight: FontWeight.bold)),
                ),
                if (t == RType.sale && exp == 0) ...[
                  const SizedBox(height: 6),
                  const Text(
                      'নিচে খরচ যোগ করলে বিক্রি থেকে বাদ গিয়ে হাতে পাওয়া নগদ বদলে যাবে',
                      style: TextStyle(color: Colors.white, fontSize: 12)),
                ],
                if (t == RType.buy && exp == 0) ...[
                  const SizedBox(height: 6),
                  const Text('নিচে খরচ যোগ করলে কেনার টাকার সাথে যোগ হবে',
                      style: TextStyle(color: Colors.white, fontSize: 12)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          _card('হিসাব', breakdown),
          if (fishes.isNotEmpty)
            _card(
                t == RType.sale ? 'বিক্রির বিবরণ' : 'কেনা/সেটের বিবরণ',
                [
                  for (final f in fishes)
                    SumRow(
                        '${f.name} • ${f.totalPieces} পিস • পাকা ${f2(f.pakkaKg)} কেজি',
                        money(f.totalTk)),
                  const Divider(),
                  SumRow('মোট ${ft.pieces} পিস • পাকা ${f2(ft.pakka)} কেজি',
                      money(ft.tk),
                      bold: true),
                  Text('ঢলন বাদ: ${f2(ft.dholon)} কেজি',
                      style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
                ],
                color: t.color),
          if (t == RType.expense && personKeys.isNotEmpty)
            _card('কে কত খরচ করেছেন', [
              for (final id in personKeys)
                SumRow(s.personName(id), money(byPerson[id]!)),
            ]),
          _card(
              'খরচের বিবরণ (${exps.length})',
              [
                if (exps.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text('এই দিনে এখনো কোনো খরচ যোগ হয়নি',
                        style: TextStyle(color: Colors.grey.shade600)),
                  ),
                for (final e in exps) _expTile(e),
              ],
              color: Colors.red.shade700),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
          onPressed: add,
          icon: const Icon(Icons.add),
          label: const Text('খরচ যোগ করুন')),
    );
  }
}
