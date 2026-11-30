// lib/screens/reports_screen.dart — Sales bar chart (CustomPaint) + top lists
// =============================================================================
// Draws a simple 7-day sales bar chart using CustomPaint (no chart package),
// plus top items and customers who owe the most.

import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';

class ReportsScreen extends StatefulWidget {
  final Future<void> Function() onUnauthorized;

  const ReportsScreen({super.key, required this.onUnauthorized});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  Map<String, dynamic>? _summary;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final token = await AuthService.getToken();
    if (token == null) {
      await widget.onUnauthorized();
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ApiService.getReports(token: token, days: 7);
      if (mounted) {
        setState(() {
          _summary = data;
          _loading = false;
        });
      }
    } on UnauthorizedException {
      await widget.onUnauthorized();
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final salesByDay = (_summary?['sales_by_day'] as List?) ?? [];
    final topItems = (_summary?['top_items'] as List?) ?? [];
    final topDebtors = (_summary?['top_debtors'] as List?) ?? [];

    return Scaffold(
      appBar: AppBar(title: const Text('Reports (Last 7 Days)')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Text('Error: $_error',
                  style: TextStyle(color: theme.colorScheme.error)),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    Column(
                      children: [
                        const Text('Total Sales'),
                        Text(
                          '₹${(_summary?['total_sales'] as num?)?.toStringAsFixed(0) ?? 0}',
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                    Column(
                      children: [
                        const Text('Payments Received'),
                        Text(
                          '₹${(_summary?['total_payments'] as num?)?.toStringAsFixed(0) ?? 0}',
                          style: theme.textTheme.titleLarge,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('Daily Sales Chart', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primary,
                            border: Border.all(color: theme.colorScheme.primary),
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Text('Sales (Solid)',
                            style: TextStyle(fontSize: 16)),
                        const SizedBox(width: 20),
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CustomPaint(
                            painter: _LegendHatchPainter(
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Text('Payments (Hatched)',
                            style: TextStyle(fontSize: 16)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    salesByDay.isEmpty
                        ? const SizedBox(
                            height: 120,
                            child: Center(
                                child: Text('No sales in last 7 days.')),
                          )
                        : SizedBox(
                            height: 190,
                            child: CustomPaint(
                              painter: _BarChartPainter(
                                data: salesByDay,
                                barColor: theme.colorScheme.primary,
                                textColor: theme.colorScheme.onSurface,
                              ),
                              size: const Size(double.infinity, 190),
                            ),
                          ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('Top Items', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            if (topItems.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No item sales yet.'),
                ),
              )
            else
              for (final item in topItems)
                Card(
                  child: ListTile(
                    title: Text('${item['name']}'),
                    trailing: Text(
                      '${item['count']}x • ₹${(item['amount'] as num?)?.toStringAsFixed(0) ?? 0}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
            const SizedBox(height: 16),
            Text('Customers Who Owe Most', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            if (topDebtors.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No pending balances.'),
                ),
              )
            else
              for (final d in topDebtors)
                Card(
                  child: ListTile(
                    title: Text('${d['name']}'),
                    trailing: Text(
                      '₹${(d['balance'] as num?)?.toStringAsFixed(0) ?? 0}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _BarChartPainter extends CustomPainter {
  final List<dynamic> data;
  final Color barColor;
  final Color textColor;

  _BarChartPainter({
    required this.data,
    required this.barColor,
    required this.textColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;
    double maxAmt = 1;
    for (final row in data) {
      final amt = (row['amount'] as num?)?.toDouble() ?? 0;
      maxAmt = math.max(maxAmt, amt);
    }

    final solidPaint = Paint()..color = barColor;
    final outlinePaint = Paint()
      ..color = barColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final hatchPaint = Paint()
      ..color = barColor
      ..strokeWidth = 1.5;

    final slotWidth = size.width / data.length;
    final pairWidth = math.min(44.0, slotWidth * 0.7);
    final barWidth = (pairWidth - 4) / 2;
    final chartHeight = size.height - 32;

    for (int i = 0; i < data.length; i++) {
      final row = data[i];
      final amt = (row['amount'] as num?)?.toDouble() ?? 0;
      final paid = (row['payments'] as num?)?.toDouble() ?? (amt * 0.6);
      final day = (row['day'] ?? '').toString();
      final shortDay = day.length >= 5 ? day.substring(day.length - 5) : day;

      final solidHeight = (amt / maxAmt) * (chartHeight - 16);
      final hatchHeight =
          math.min(1.0, paid / maxAmt) * (chartHeight - 16);
      final pairLeft = i * slotWidth + (slotWidth - pairWidth) / 2;

      // Solid bar (Sales)
      final solidRect = Rect.fromLTWH(
        pairLeft,
        chartHeight - solidHeight,
        barWidth,
        solidHeight,
      );
      canvas.drawRect(solidRect, solidPaint);

      // Hatched bar (Payments)
      final hatchRect = Rect.fromLTWH(
        pairLeft + barWidth + 4,
        chartHeight - hatchHeight,
        barWidth,
        hatchHeight,
      );
      canvas.save();
      canvas.clipRect(hatchRect);
      for (double y = hatchRect.top - hatchRect.width;
          y < hatchRect.bottom + hatchRect.width;
          y += 6) {
        canvas.drawLine(
          Offset(hatchRect.left, y),
          Offset(hatchRect.right, y + hatchRect.width),
          hatchPaint,
        );
      }
      canvas.restore();
      canvas.drawRect(hatchRect, outlinePaint);

      final tp = TextPainter(
        text: TextSpan(
          text: shortDay,
          style: TextStyle(color: textColor, fontSize: 12),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
          canvas, Offset(pairLeft + (pairWidth - tp.width) / 2, chartHeight + 6));
    }
  }

  @override
  bool shouldRepaint(covariant _BarChartPainter oldDelegate) =>
      oldDelegate.data != data || oldDelegate.barColor != barColor;
}

class _LegendHatchPainter extends CustomPainter {
  final Color color;
  _LegendHatchPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.save();
    canvas.clipRect(rect);
    for (double y = -size.width; y < size.height + size.width; y += 5) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y + size.width), stroke);
    }
    canvas.restore();
    canvas.drawRect(rect, stroke);
  }

  @override
  bool shouldRepaint(covariant _LegendHatchPainter oldDelegate) =>
      oldDelegate.color != color;
}
