import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'domain.dart';
import 'vault.dart';
import 'modes.dart';

const files = MethodChannel('app.avela/privacy');
const reportFields = [
  'Cycles',
  'Bleeding',
  'Pain',
  'Symptoms',
  'Measurements',
  'Medications',
  'Notes',
];
String csvCell(dynamic value) {
  var s = value?.toString() ?? '';
  if (RegExp(r'^[\s]*[=+@\-]').hasMatch(s) ||
      s.startsWith('\t') ||
      s.startsWith('\r')) {
    s = "'$s";
  }
  return '"${s.replaceAll('"', '""')}"';
}

String csvReport(List<DailyLog> logs, Set<String> fields) {
  final headers = [
    'date',
    if (fields.contains('Cycles')) ...['period_start', 'excluded_cycle'],
    if (fields.contains('Bleeding')) ...['flow', 'clots'],
    if (fields.contains('Pain')) ...['pain_0_10', 'pain_regions'],
    if (fields.contains('Symptoms')) 'tags',
    if (fields.contains('Measurements')) 'measurements',
    if (fields.contains('Medications')) ...['medications', 'supplements'],
    if (fields.contains('Notes')) 'notes',
  ];
  return [
    headers.map(csvCell).join(','),
    ...logs.map(
      (l) => [
        l.date,
        if (fields.contains('Cycles')) ...[l.periodStart, l.excluded],
        if (fields.contains('Bleeding')) ...[l.flow, l.clots],
        if (fields.contains('Pain')) ...[
          l.pain,
          jsonEncode({
            for (final e in l.measures.entries)
              if (e.key.startsWith('pain:')) e.key: e.value,
          }),
        ],
        if (fields.contains('Symptoms')) l.tags.join('; '),
        if (fields.contains('Measurements'))
          jsonEncode({
            for (final e in l.measures.entries)
              if (!['medications', 'supplements'].contains(e.key) &&
                  !e.key.startsWith('pain:'))
                e.key: e.value,
          }),
        if (fields.contains('Medications')) ...[
          l.measures['medications'],
          l.measures['supplements'],
        ],
        if (fields.contains('Notes')) l.notes,
      ].map(csvCell).join(','),
    ),
  ].join('\r\n');
}

Future<Uint8List> makePdf(String title, List<String> paragraphs) async {
  final font = pw.Font.ttf(
    await rootBundle.load('assets/fonts/NotoSans-Regular.ttf'),
  );
  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      maxPages: 100,
      theme: pw.ThemeData.withFont(base: font, bold: font),
      header: (_) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 18),
        child: pw.Text(
          title,
          style: pw.TextStyle(fontSize: 23, color: PdfColor.fromHex('#442C42')),
        ),
      ),
      footer: (c) => pw.Text(
        'Private export · ${c.pageNumber}/${c.pagesCount} · Not diagnosis or contraception',
        style: const pw.TextStyle(fontSize: 8),
      ),
      build: (_) => [
        for (final paragraph in paragraphs)
          for (var offset = 0; offset < paragraph.length; offset += 1000)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 12),
              child: pw.Text(
                paragraph.substring(
                  offset,
                  (offset + 1000).clamp(0, paragraph.length),
                ),
                style: const pw.TextStyle(fontSize: 10),
              ),
            ),
      ],
    ),
  );
  return doc.save();
}

List<String> reportText(List<DailyLog> logs, Set<String> fields, String range) {
  final cycles = cyclesFrom(logs);
  final lengths = cycles.map((c) => c.length).toList()..sort();
  return [
    'Date range: $range\n${logs.length} days recorded. Missing dates do not imply symptom-free days.',
    if (fields.contains('Cycles'))
      lengths.isEmpty
          ? 'No completed cycles within this range.'
          : '${cycles.length} completed cycles. Length range ${lengths.first}–${lengths.last} days; mean ${(lengths.reduce((a, b) => a + b) / lengths.length).toStringAsFixed(1)} days. Exclusions remain marked in the daily records.',
    'Self-recorded observations for discussion with a clinician. No diagnosis is inferred.',
    for (final l in logs)
      [
        l.date,
        if (fields.contains('Cycles') && l.periodStart)
          'Period start${l.excluded ? ' (excluded from predictions)' : ''}',
        if (fields.contains('Bleeding')) 'Flow: ${l.flow}; clots: ${l.clots}',
        if (fields.contains('Pain')) 'Pain: ${l.pain}/10',
        if (fields.contains('Pain'))
          ...l.measures.entries
              .where((e) => e.key.startsWith('pain:') && e.value != null)
              .map((e) => '${e.key}: ${e.value}/10'),
        if (fields.contains('Symptoms')) 'Symptoms: ${l.tags.join(', ')}',
        if (fields.contains('Measurements'))
          ...l.measures.entries
              .where(
                (e) =>
                    !['medications', 'supplements'].contains(e.key) &&
                    !e.key.startsWith('pain:') &&
                    e.value != null,
              )
              .map((e) => '${e.key}: ${e.value}'),
        if (fields.contains('Medications'))
          'Medications: ${l.measures['medications'] ?? 'not recorded'}\nSupplements: ${l.measures['supplements'] ?? 'not recorded'}',
        if (fields.contains('Notes') && l.notes.isNotEmpty) 'Notes: ${l.notes}',
      ].join('\n'),
  ];
}

class ReportsPage extends StatefulWidget {
  final Vault vault;
  final bool snapshot;
  const ReportsPage({super.key, required this.vault, this.snapshot = false});
  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  Future<void> export(String method, Map<String, dynamic> args) async {
    try {
      await files.invokeMethod(method, args);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'The export could not be saved or shared. Your records are unchanged.',
        );
      }
    }
  }

  List<DailyLog> logs = [];
  Map<String, dynamic> settings = {};
  late Set<String> selected = widget.snapshot ? {} : reportFields.toSet();
  DateTimeRange range = DateTimeRange(
    start: DateTime.now().subtract(const Duration(days: 30)),
    end: DateTime.now(),
  );
  final note = TextEditingController();
  bool busy = false;
  bool ready = false;
  String accessiblePreview = '';
  String? error;
  Uint8List? pdf;
  List<Uint8List> pages = [];
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final l = await widget.vault.logs();
    final s = await widget.vault.settings();
    if (mounted) {
      setState(() {
        logs = l;
        settings = s;
        ready = true;
      });
    }
  }

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  List<DailyLog> get filtered =>
      logs
          .where(
            (l) =>
                l.date.compareTo(dateKey(range.start)) >= 0 &&
                l.date.compareTo(dateKey(range.end)) <= 0,
          )
          .toList()
        ..sort((a, b) => a.date.compareTo(b.date));
  void invalidate() {
    pdf = null;
    pages = [];
  }

  Future<void> preview() async {
    if (selected.isEmpty) {
      setState(() => error = 'Select at least one item.');
      return;
    }
    if (!widget.snapshot && filtered.length > 366) {
      setState(() => error = 'Choose a range of up to 366 logged days.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final cycles = cyclesFrom(
        logs,
        contextSince: settings['contextSince'] as String?,
      );
      final starts = logs.where((l) => l.periodStart).toList()
        ..sort((a, b) => b.date.compareTo(a.date));
      final forecast = starts.isEmpty
          ? null
          : predict(cycles, civilDate(starts.first.date));
      final text = widget.snapshot
          ? [
              if (selected.contains('Current phase'))
                phaseLabel(logs, settings, forecast, DateTime.now()),
              if (selected.contains('My note')) note.text.trim(),
              'Shared once, by choice. No continuing access.',
            ]
          : reportText(
              filtered,
              selected,
              '${dateKey(range.start)} to ${dateKey(range.end)}',
            );
      final result = await makePdf(
        widget.snapshot ? 'A note for you' : 'Avela · doctor summary',
        text,
      );
      accessiblePreview = text.join('\n\n');
      final rendered = await files.invokeMethod<List<dynamic>>('renderPdf', {
        'bytes': result,
      });
      if (mounted) {
        setState(() {
          pdf = result;
          pages = rendered!.cast<Uint8List>();
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Could not prepare this PDF. Try a shorter date range. CSV preserves all Unicode text.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.snapshot ? 'Share a snapshot' : 'Doctor reports & export',
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          widget.snapshot
              ? 'Only the items you choose appear. Nothing is shared automatically.'
              : 'Select a date range and fields, then inspect every page before saving.',
        ),
        if (!widget.snapshot)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${dateKey(range.start)} — ${dateKey(range.end)}'),
            trailing: const Icon(Icons.date_range),
            onTap: () async {
              final r = await showDateRangePicker(
                context: context,
                firstDate: DateTime(1970),
                lastDate: DateTime.now(),
                initialDateRange: range,
              );
              if (r != null) {
                setState(() {
                  range = r;
                  invalidate();
                });
              }
            },
          ),
        for (final field
            in widget.snapshot ? ['Current phase', 'My note'] : reportFields)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(field),
            value: selected.contains(field),
            onChanged: (v) => setState(() {
              v == true ? selected.add(field) : selected.remove(field);
              invalidate();
            }),
          ),
        if (widget.snapshot && selected.contains('My note'))
          TextField(
            controller: note,
            maxLength: 500,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Your note'),
            onChanged: (_) => setState(invalidate),
          ),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        FilledButton(
          onPressed: busy || !ready ? null : preview,
          child: Text(busy ? 'Preparing…' : 'Preview exact PDF'),
        ),
        for (var i = 0; i < pages.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Semantics(
              label:
                  'Report page ${i + 1}. The selected text is also available below.',
              child: Image.memory(pages[i]),
            ),
          ),
        if (pdf != null) ...[
          const Text(
            'This export is readable outside Avela. Recipients can save or forward it; you cannot revoke their copy. Check the preview for unsupported characters.',
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            icon: const Icon(Icons.save_alt),
            label: const Text('Save PDF'),
            onPressed: () async {
              await export('saveFile', {
                'bytes': pdf,
                'mime': 'application/pdf',
                'name': widget.snapshot ? 'snapshot.pdf' : 'avela-report.pdf',
              });
            },
          ),
          if (widget.snapshot)
            OutlinedButton.icon(
              icon: const Icon(Icons.share_outlined),
              label: const Text('Share this snapshot'),
              onPressed: () async {
                await export('shareFile', {
                  'bytes': pdf,
                  'mime': 'application/pdf',
                  'name': 'snapshot.pdf',
                });
              },
            ),
          if (!widget.snapshot)
            OutlinedButton(
              onPressed: () async {
                await export('saveFile', {
                  'bytes': Uint8List.fromList(
                    utf8.encode(csvReport(filtered, selected)),
                  ),
                  'mime': 'text/csv',
                  'name': 'avela-records.csv',
                });
              },
              child: const Text('Save selected fields as CSV'),
            ),
          ExpansionTile(
            title: const Text('Accessible text preview'),
            children: [SelectableText(accessiblePreview)],
          ),
        ],
      ],
    ),
  );
}
