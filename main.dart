import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

// প্রতি ১০০ কেজিতে কত কেজি ঢলন বাদ যাবে (দরকার হলে এখানে বদলান)
const double kDholonPer100 = 10;

void main() => runApp(const MyApp());

// ---------------- Models ----------------
class Entry {
  int pieces;
  double kg;
  Entry(this.pieces, this.kg);
  Map<String, dynamic> toJson() => {'p': pieces, 'k': kg};
  factory Entry.fromJson(Map<String, dynamic> j) =>
      Entry(j['p'], (j['k'] as num).toDouble());
}

class Fish {
  String name;
  double rate; // tk per kg (pakka weight)
  List<Entry> entries;
  Fish(this.name, {this.rate = 0, List<Entry>? entries})
      : entries = entries ?? [];

  int get totalPieces => entries.fold(0, (s, e) => s + e.pieces);
  double get totalKg => entries.fold(0.0, (s, e) => s + e.kg);
  double get dholon => totalKg / 100 * kDholonPer100;
  double get pakkaKg => totalKg - dholon;
  double get totalTk => pakkaKg * rate;

  Map<String, dynamic> toJson() => {
        'n': name,
        'r': rate,
        'e': entries.map((e) => e.toJson()).toList(),
      };
  factory Fish.fromJson(Map<String, dynamic> j) => Fish(
        j['n'],
        rate: (j['r'] as num).toDouble(),
        entries: (j['e'] as List)
            .map((e) => Entry.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

// ---------------- Storage ----------------
class Store {
  static Map<String, List<Fish>> data = {};

  static Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    final s = sp.getString('data');
    if (s == null) return;
    final m = jsonDecode(s) as Map<String, dynamic>;
    data = m.map((k, v) => MapEntry(
        k,
        (v as List)
            .map((f) => Fish.fromJson(Map<String, dynamic>.from(f)))
            .toList()));
  }

  static Future<void> save() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
        'data',
        jsonEncode(data.map(
            (k, v) => MapEntry(k, v.map((f) => f.toJson()).toList()))));
  }
}

String dateKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String dateShow(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
String f2(double v) => v.toStringAsFixed(2);

// ---------------- App ----------------
class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Mach Hishab',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
            colorSchemeSeed: Colors.teal, useMaterial3: true),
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

// ---------------- Home ----------------
class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  DateTime date = DateTime.now();

  List<Fish> get fishes => Store.data.putIfAbsent(dateKey(date), () => []);

  Future<void> pickDate() async {
    final d = await showDatePicker(
        context: context,
        initialDate: date,
        firstDate: DateTime(2020),
        lastDate: DateTime(2100));
    if (d != null) setState(() => date = d);
  }

  Future<void> addFish() async {
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('মাছের নাম'),
        content: TextField(controller: c, autofocus: true),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, c.text.trim()),
              child: const Text('Add')),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) {
      setState(() => fishes.add(Fish(name)));
      await Store.save();
    }
  }

  Future<void> deleteFish(int i) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('"${fishes[i].name}" মুছবেন?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('না')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('হ্যাঁ')),
        ],
      ),
    );
    if (ok == true) {
      setState(() => fishes.removeAt(i));
      await Store.save();
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = fishes;
    final dayTk = list.fold(0.0, (s, f) => s + f.totalTk);
    final dayPcs = list.fold(0, (s, f) => s + f.totalPieces);
    final dayPakka = list.fold(0.0, (s, f) => s + f.pakkaKg);

    return Scaffold(
      appBar: AppBar(
        title: const Text('মাছ বিক্রির হিসাব'),
        actions: [
          TextButton.icon(
            onPressed: pickDate,
            icon: const Icon(Icons.calendar_today, size: 18),
            label: Text(dateShow(date)),
          ),
        ],
      ),
      body: list.isEmpty
          ? const Center(child: Text('+ চাপ দিয়ে মাছ যোগ করুন'))
          : ListView.builder(
              padding: const EdgeInsets.all(8),
              itemCount: list.length,
              itemBuilder: (c, i) {
                final f = list[i];
                return Card(
                  child: ListTile(
                    title: Text(f.name,
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 18)),
                    subtitle: Text(
                        '${f.totalPieces} পিস • পাকা ${f2(f.pakkaKg)} কেজি'),
                    trailing: Text('৳ ${f2(f.totalTk)}',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16)),
                    onTap: () async {
                      await Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) =>
                                  FishPage(fish: f, date: date)));
                      setState(() {});
                    },
                    onLongPress: () => deleteFish(i),
                  ),
                );
              },
            ),
      bottomNavigationBar: list.isEmpty
          ? null
          : Container(
              color: Theme.of(context).colorScheme.primaryContainer,
              padding: const EdgeInsets.all(12),
              child: SafeArea(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('মোট: $dayPcs পিস\nপাকা: ${f2(dayPakka)} কেজি'),
                    Text('৳ ${f2(dayTk)}',
                        style: const TextStyle(
                            fontSize: 22, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ),
      floatingActionButton: FloatingActionButton(
          onPressed: addFish, child: const Icon(Icons.add)),
    );
  }
}

// ---------------- Fish detail ----------------
class FishPage extends StatefulWidget {
  final Fish fish;
  final DateTime date;
  const FishPage({super.key, required this.fish, required this.date});
  @override
  State<FishPage> createState() => _FishPageState();
}

class _FishPageState extends State<FishPage> {
  late final TextEditingController rateC = TextEditingController(
      text: widget.fish.rate == 0 ? '' : widget.fish.rate.toString());
  final pcsC = TextEditingController();
  final kgC = TextEditingController();
  final pcsFocus = FocusNode();

  Fish get f => widget.fish;

  void addEntry() {
    final p = int.tryParse(pcsC.text.trim());
    final k = double.tryParse(kgC.text.trim());
    if (p == null || k == null) return;
    setState(() => f.entries.add(Entry(p, k)));
    Store.save();
    pcsC.clear();
    kgC.clear();
    pcsFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
          title: Text('${f.name} • ${dateShow(widget.date)}')),
      body: Column(
        children: [
          // Top: rate
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: rateC,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'কত টাকা কেজি দরে বিক্রি (৳/কেজি)',
                  border: OutlineInputBorder()),
              onChanged: (v) {
                setState(() => f.rate = double.tryParse(v) ?? 0);
                Store.save();
              },
            ),
          ),
          // Add row
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: pcsC,
                    focusNode: pcsFocus,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'পিস', border: OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: kgC,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true),
                    decoration: const InputDecoration(
                        labelText: 'কেজি', border: OutlineInputBorder()),
                    onSubmitted: (_) => addEntry(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                    onPressed: addEntry, icon: const Icon(Icons.add)),
              ],
            ),
          ),
          const SizedBox(height: 8),
          // Header
          Container(
            color: cs.surfaceContainerHighest,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: const Row(children: [
              SizedBox(width: 50, child: Text('নং', style: TextStyle(fontWeight: FontWeight.bold))),
              Expanded(child: Text('পিস', style: TextStyle(fontWeight: FontWeight.bold))),
              Expanded(child: Text('কেজি', style: TextStyle(fontWeight: FontWeight.bold))),
              SizedBox(width: 40),
            ]),
          ),
          // List
          Expanded(
            child: ListView.separated(
              itemCount: f.entries.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (c, i) {
                final e = f.entries[i];
                return Padding(
                  padding: const EdgeInsets.only(left: 16),
                  child: Row(children: [
                    SizedBox(width: 50, child: Text('${i + 1}')),
                    Expanded(child: Text('${e.pieces}')),
                    Expanded(child: Text(f2(e.kg))),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 20),
                      onPressed: () {
                        setState(() => f.entries.removeAt(i));
                        Store.save();
                      },
                    ),
                  ]),
                );
              },
            ),
          ),
        ],
      ),
      // Bottom summary
      bottomNavigationBar: Container(
        color: cs.primaryContainer,
        padding: const EdgeInsets.all(14),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _row('মোট পিস', '${f.totalPieces}'),
              _row('মোট ওজন', '${f2(f.totalKg)} কেজি'),
              _row('ঢলন (প্রতি ১০০ কেজিতে ${kDholonPer100.toStringAsFixed(0)})',
                  '- ${f2(f.dholon)} কেজি'),
              _row('পাকা ওজন', '${f2(f.pakkaKg)} কেজি', bold: true),
              const Divider(),
              _row('মোট টাকা (${f.rate} ৳/কেজি)', '৳ ${f2(f.totalTk)}',
                  bold: true, big: true),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(String a, String b, {bool bold = false, bool big = false}) {
    final st = TextStyle(
        fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        fontSize: big ? 20 : 15);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [Text(a, style: st), Text(b, style: st)],
      ),
    );
  }
}
