import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const UpiCalcApp());

// ---------- Theme ----------
const kRed = Color(0xFFC81E1E);
const kDarkRed = Color(0xFF991B1B);
const kInk = Color(0xFF141414);
const kBg = Color(0xFFF8F8F8);
const kLow = Color(0xFFF3F3F3);
const kHigh = Color(0xFFE5E5E5);
const kOutline = Color(0xFFD4D4D4);
const kMuted = Color(0xFF4A4A4A);
const kErrBg = Color(0xFFFEE2E2);

class UpiCalcApp extends StatelessWidget {
  const UpiCalcApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'UPI Calculator',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          scaffoldBackgroundColor: kBg,
          colorScheme: ColorScheme.fromSeed(seedColor: kRed, primary: kRed),
        ),
        home: const CalculatorScreen(),
      );
}

// ---------- Helpers ----------
String rupees(double v) {
  if (v == 0) return '₹0';
  final whole = (v - v.roundToDouble()).abs() < 0.001;
  final s = v.toStringAsFixed(whole ? 0 : 2);
  final parts = s.split('.');
  var i = parts[0];
  // Indian digit grouping: last 3, then groups of 2
  if (i.length > 3) {
    final last3 = i.substring(i.length - 3);
    var rest = i.substring(0, i.length - 3);
    final groups = <String>[];
    while (rest.length > 2) {
      groups.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) groups.insert(0, rest);
    i = '${groups.join(',')},$last3';
  }
  return '₹$i${parts.length > 1 ? '.${parts[1]}' : ''}';
}

String timeNow() {
  final n = DateTime.now();
  final h = n.hour % 12 == 0 ? 12 : n.hour % 12;
  final m = n.minute.toString().padLeft(2, '0');
  return '$h:$m ${n.hour >= 12 ? 'PM' : 'AM'}';
}

/// Evaluates "120 + 45 × 2" with correct precedence. Returns 0 on bad input.
double evaluate(String expr) {
  final cleaned = expr.replaceAll(RegExp(r'[+\-−×÷.\s]+$'), '');
  if (cleaned.isEmpty) return 0;
  final tokens = RegExp(r'\d*\.?\d+|[+−\-×÷]')
      .allMatches(cleaned)
      .map((m) => m.group(0)!)
      .toList();
  if (tokens.isEmpty || double.tryParse(tokens.first) == null) return 0;
  // Pass 1: × and ÷
  final nums = <double>[double.parse(tokens.first)];
  final ops = <String>[];
  for (var i = 1; i + 1 < tokens.length; i += 2) {
    final op = tokens[i];
    final n = double.tryParse(tokens[i + 1]);
    if (n == null) return 0;
    if (op == '×') {
      nums[nums.length - 1] *= n;
    } else if (op == '÷') {
      if (n == 0) return 0;
      nums[nums.length - 1] /= n;
    } else {
      ops.add(op);
      nums.add(n);
    }
  }
  // Pass 2: + and −
  var total = nums.first;
  for (var i = 0; i < ops.length; i++) {
    total = ops[i] == '+' ? total + nums[i + 1] : total - nums[i + 1];
  }
  if (!total.isFinite) return 0;
  return total < 0 ? 0 : (total * 100).round() / 100;
}

class Tx {
  final String id, expression, upiId, time;
  final double amount;
  Tx(this.id, this.amount, this.expression, this.upiId, this.time);
  Map<String, dynamic> toJson() =>
      {'id': id, 'amount': amount, 'expression': expression, 'upiId': upiId, 'time': time};
  factory Tx.fromJson(Map<String, dynamic> j) => Tx(j['id'], (j['amount'] as num).toDouble(),
      j['expression'], j['upiId'], j['time']);
}

class Store {
  static Future<SharedPreferences> get _p => SharedPreferences.getInstance();
  static Future<List<Tx>> loadTx() async {
    final raw = (await _p).getString('transactions');
    if (raw == null) return [];
    return (jsonDecode(raw) as List).map((e) => Tx.fromJson(e)).toList();
  }

  static Future<void> saveTx(List<Tx> l) async =>
      (await _p).setString('transactions', jsonEncode(l.map((e) => e.toJson()).toList()));
}

// ---------- Calculator ----------
class CalculatorScreen extends StatefulWidget {
  const CalculatorScreen({super.key});
  @override
  State<CalculatorScreen> createState() => _CalculatorScreenState();
}

class _CalculatorScreenState extends State<CalculatorScreen> {
  String expr = '0';
  String upiId = 'sharma.kirana@okicici';
  String shop = 'Sharma Kirana';
  bool showError = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) => setState(() {
          upiId = p.getString('upi_id') ?? upiId;
          shop = p.getString('shop') ?? shop;
        }));
  }

  double get total => evaluate(expr);
  int get items =>
      expr.split(RegExp(r'[+−×÷]')).where((s) => s.trim().isNotEmpty).length;
  bool get endsWithOp => RegExp(r'[+−×÷]\s*$').hasMatch(expr);

  void digit(String d) => setState(() {
        showError = false;
        if (expr == '0' && d != '.') {
          expr = d;
          return;
        }
        if (d == '.') {
          final last = expr.split(RegExp(r'[+−×÷]')).last;
          if (last.contains('.')) return;
          if (last.trim().isEmpty) expr += '0';
        }
        expr += d;
      });

  void op(String o) => setState(() {
        final t = expr.trimRight();
        expr = endsWithOp ? '${t.substring(0, t.length - 1)}$o ' : '$t $o ';
      });

  void clear() => setState(() {
        expr = '0';
        showError = false;
      });

  void back() => setState(() {
        final t = expr.trimRight();
        expr = t.length <= 1 ? '0' : t.substring(0, t.length - 1).trimRight();
        if (expr.isEmpty) expr = '0';
      });

  void equals() => setState(() {
        final t = total;
        expr = (t - t.roundToDouble()).abs() < 0.001
            ? t.round().toString()
            : t.toStringAsFixed(2);
      });

  Future<void> showQr() async {
    if (total <= 0) {
      setState(() => showError = true);
      return;
    }
    final paid = await showDialog<bool>(
      context: context,
      builder: (_) => QrDialog(upiId: upiId, shop: shop, expr: expr, amount: total),
    );
    if (paid == true) {
      final list = await Store.loadTx();
      list.insert(0,
          Tx('tx_${DateTime.now().millisecondsSinceEpoch}', total, expr, upiId, timeNow()));
      await Store.saveTx(list);
      clear();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Payment recorded in History')));
      }
    }
  }

  Future<void> editUpi() async {
    final idCtl = TextEditingController(text: upiId);
    final shopCtl = TextEditingController(text: shop);
    String? err;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Merchant details'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: shopCtl,
                decoration: const InputDecoration(labelText: 'Shop name')),
            const SizedBox(height: 8),
            TextField(
              controller: idCtl,
              decoration: InputDecoration(
                  labelText: 'UPI ID', hintText: 'shop@okaxis', errorText: err),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final id = idCtl.text.trim();
                final at = id.indexOf('@');
                if (at < 1 || at == id.length - 1 || id.contains(' ')) {
                  setD(() => err = 'Enter a valid UPI ID containing @');
                  return;
                }
                final p = await SharedPreferences.getInstance();
                await p.setString('upi_id', id);
                await p.setString('shop', shopCtl.text.trim().isEmpty ? shop : shopCtl.text.trim());
                setState(() {
                  upiId = id;
                  shop = shopCtl.text.trim().isEmpty ? shop : shopCtl.text.trim();
                });
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Widget key(String label,
      {VoidCallback? onTap, Color bg = Colors.white, Color fg = kInk, IconData? icon, int flex = 1}) {
    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Material(
          color: bg,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: kOutline)),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              HapticFeedback.selectionClick();
              onTap?.call();
            },
            child: SizedBox(
              height: 60,
              child: Center(
                child: icon != null
                    ? Icon(icon, color: fg)
                    : Text(label,
                        style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w600,
                            fontFamily: 'monospace',
                            color: fg)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final display = expr.length > 1 || expr != '0' ? expr : '0';
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            // Header
            Row(children: [
              Container(
                width: 38,
                height: 38,
                decoration:
                    BoxDecoration(color: kRed, borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.storefront, color: Colors.white),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(shop,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  const Text('Counter UPI Calculator',
                      style: TextStyle(fontSize: 11, color: kMuted)),
                ]),
              ),
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'edit') editUpi();
                  if (v == 'history') {
                    Navigator.push(context,
                        MaterialPageRoute(builder: (_) => const HistoryScreen()));
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit UPI ID')),
                  PopupMenuItem(value: 'history', child: Text('Transaction History')),
                ],
              ),
            ]),
            const SizedBox(height: 8),
            // UPI ID card
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                  color: kLow,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: kOutline)),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Receiving UPI ID',
                        style: TextStyle(fontSize: 11, color: kMuted)),
                    Text(upiId,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 14)),
                  ]),
                ),
                const Icon(Icons.verified, size: 18, color: kRed),
              ]),
            ),
            const SizedBox(height: 8),
            // Display
            Expanded(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: kOutline)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      const Text('Total Amount',
                          style: TextStyle(fontSize: 13, color: kMuted)),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                            color: kHigh, borderRadius: BorderRadius.circular(6)),
                        child: Text(items == 1 ? '1 item' : '$items items',
                            style: const TextStyle(
                                fontFamily: 'monospace', fontSize: 12, color: kRed)),
                      ),
                    ]),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(display,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontFamily: 'monospace', fontSize: 14, color: kMuted)),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(rupees(total),
                            style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 40,
                                fontWeight: FontWeight.w700)),
                      ),
                      if (showError)
                        const Text('Enter an amount greater than ₹0 to show QR',
                            style: TextStyle(fontSize: 11, color: Color(0xFFB91C1C))),
                    ]),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            // Keypad
            Row(children: [
              key('C', onTap: clear, bg: kErrBg, fg: const Color(0xFF7F1D1D)),
              key('', onTap: back, bg: kHigh, icon: Icons.backspace_outlined),
              key('÷', onTap: () => op('÷'), bg: kInk, fg: Colors.white),
              key('×', onTap: () => op('×'), bg: kInk, fg: Colors.white),
            ]),
            Row(children: [
              key('7', onTap: () => digit('7')),
              key('8', onTap: () => digit('8')),
              key('9', onTap: () => digit('9')),
              key('−', onTap: () => op('−'), bg: kInk, fg: Colors.white),
            ]),
            Row(children: [
              key('4', onTap: () => digit('4')),
              key('5', onTap: () => digit('5')),
              key('6', onTap: () => digit('6')),
              key('+', onTap: () => op('+'), bg: kInk, fg: Colors.white),
            ]),
            Row(children: [
              key('1', onTap: () => digit('1')),
              key('2', onTap: () => digit('2')),
              key('3', onTap: () => digit('3')),
              key('=', onTap: equals, bg: kHigh),
            ]),
            Row(children: [
              key('0', onTap: () => digit('0')),
              key('.', onTap: () => digit('.')),
              Expanded(
                flex: 2,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: SizedBox(
                    height: 60,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: kRed,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12))),
                      onPressed: showQr,
                      icon: const Icon(Icons.qr_code_2),
                      label: const Text('Show QR',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

// ---------- QR dialog ----------
class QrDialog extends StatelessWidget {
  final String upiId, shop, expr;
  final double amount;
  const QrDialog(
      {super.key,
      required this.upiId,
      required this.shop,
      required this.expr,
      required this.amount});

  String get uri =>
      'upi://pay?pa=$upiId&pn=${Uri.encodeComponent(shop)}&am=${amount.toStringAsFixed(2)}&cu=INR';

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Scan to Pay',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
                Text(upiId,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontFamily: 'monospace', fontSize: 12, color: kMuted)),
              ]),
            ),
            IconButton(
                onPressed: () => Navigator.pop(context, false),
                icon: const Icon(Icons.close)),
          ]),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: kLow,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kOutline)),
            child: Column(children: [
              Text('$expr =',
                  style: const TextStyle(
                      fontFamily: 'monospace', fontSize: 12, color: kMuted)),
              Text(rupees(amount),
                  style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 32,
                      fontWeight: FontWeight.w700,
                      color: kRed)),
            ]),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: kOutline)),
            child: QrImageView(
              data: uri,
              size: 200,
              backgroundColor: Colors.white,
              errorCorrectionLevel: QrErrorCorrectLevel.M,
            ),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: upiId));
              ScaffoldMessenger.of(context)
                  .showSnackBar(const SnackBar(content: Text('UPI ID copied')));
            },
            icon: const Icon(Icons.content_copy, size: 16),
            label: const Text('Copy UPI ID'),
          ),
          const Text('Pay with GPay, PhonePe, Paytm, or any UPI app',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: kMuted)),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context, false),
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                child: const Text('Back'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                onPressed: () => Navigator.pop(context, true),
                style: FilledButton.styleFrom(
                    backgroundColor: kRed,
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                icon: const Icon(Icons.check_circle),
                label: const Text('Paid'),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}

// ---------- History ----------
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<Tx> list = [];
  @override
  void initState() {
    super.initState();
    Store.loadTx().then((l) => setState(() => list = l));
  }

  Future<void> clearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear history?'),
        content: const Text('All recorded payments will be deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Clear')),
        ],
      ),
    );
    if (ok == true) {
      await Store.saveTx([]);
      setState(() => list = []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sum = list.fold<double>(0, (a, t) => a + t.amount);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: kBg,
        title: const Text('Transaction History'),
        actions: [
          if (list.isNotEmpty)
            TextButton.icon(
                onPressed: clearAll,
                icon: const Icon(Icons.delete_sweep),
                label: const Text('Clear')),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: kOutline)),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Total Collected',
                    style: TextStyle(fontSize: 13, color: kMuted)),
                Text(rupees(sum),
                    style: const TextStyle(
                        fontFamily: 'monospace', fontSize: 32, fontWeight: FontWeight.w700)),
              ]),
              Text('${list.length} paid',
                  style: const TextStyle(fontFamily: 'monospace', color: kRed)),
            ]),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: list.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                          'No paid bills yet.\nTap Paid in the QR screen to record a payment.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: kMuted)),
                    ),
                  )
                : ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final t = list[i];
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: kOutline)),
                        child: Row(children: [
                          const Icon(Icons.check_circle, color: kRed),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              Text(t.expression,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontFamily: 'monospace')),
                              Text('${t.time} • ${t.upiId}',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11, color: kMuted)),
                            ]),
                          ),
                          Text(rupees(t.amount),
                              style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600)),
                        ]),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}
