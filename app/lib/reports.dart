import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'cycle_engine.dart';
import 'domain.dart';
import 'health.dart';
import 'ui/tokens.dart';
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
    if (fields.contains('Cycles')) ...['period_start', 'period_end', 'period_end_estimated', 'excluded_cycle'],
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
        if (fields.contains('Cycles')) ...[l.periodStart, l.periodEnd, isEndEstimated(l), l.excluded],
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
              if (!['medications', 'supplements', lhTestKey, legacyOvulationTestKey, periodEndEstimatedKey]
                      .contains(e.key) &&
                  !e.key.startsWith('pain:'))
                e.key: e.value,
            if (lhResult(l) != null) lhTestKey: lhResult(l),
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

List<String> reportText(
  List<DailyLog> logs,
  Set<String> fields,
  String range, {
  Map<String, dynamic> settings = const {},
  DateTime? today,
}) {
  final asOf = day(today ?? DateTime.now());
  final periods = periodsFrom(logs, asOf);
  final allCycles = cyclesOf(
    periods,
    logs,
    contextSince: settings['contextSince'] as String?,
  );
  final used = allCycles.where((c) => c.used).toList();
  final lengths = used.map((c) => c.length).toList()..sort();
  final excludedCount = allCycles.length - used.length;
  return [
    'Date range: $range\n${logs.length} days recorded. Missing dates do not imply symptom-free days.',
    if (fields.contains('Cycles'))
      lengths.isEmpty
          ? (allCycles.isEmpty
              ? 'No completed cycles within this range.'
              : '${allCycles.length} recorded cycle(s), none usable for estimates (out of 15–60 day range, excluded, or before context change).')
          : '${lengths.length} usable cycle${lengths.length == 1 ? '' : 's'} (of ${allCycles.length} recorded${excludedCount > 0 ? ', $excludedCount not used in estimates' : ''}). Length range ${lengths.first}–${lengths.last} days; mean ${(lengths.reduce((a, b) => a + b) / lengths.length).toStringAsFixed(1)} days. Exclusions remain marked in the daily records.',
    'Self-recorded observations for discussion with a clinician. No diagnosis is inferred.',
    for (final l in logs)
      [
        l.date,
        if (fields.contains('Cycles') && l.periodStart)
          'Period start${l.excluded ? ' (excluded from predictions)' : ''}',
        if (fields.contains('Cycles') && l.periodEnd)
          isEndEstimated(l) ? 'Period end (estimated from usual length, not recorded)' : 'Period end',
        if (fields.contains('Bleeding')) 'Flow: ${l.flow}; clots: ${l.clots}',
        if (fields.contains('Pain')) 'Pain: ${l.pain}/10',
        if (fields.contains('Pain'))
          ...l.measures.entries
              .where((e) => e.key.startsWith('pain:') && e.value != null)
              .map((e) => '${e.key}: ${e.value}/10'),
        if (fields.contains('Symptoms'))
          'Symptoms: ${l.tags.map(canonicalTag).toSet().join(', ')}',
        if (fields.contains('Measurements')) ...[
          if (lhResult(l) != null) 'Ovulation test (LH): ${lhResult(l)}',
          ...l.measures.entries
              .where(
                (e) =>
                    !['medications', 'supplements', lhTestKey, legacyOvulationTestKey, periodEndEstimatedKey]
                        .contains(e.key) &&
                    !e.key.startsWith('pain:') &&
                    e.value != null,
              )
              .map((e) => '${e.key}: ${e.value}'),
        ],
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
    setState(() => done = null);
    try {
      final result = await files.invokeMethod<Object?>(method, args);
      // The system picker returns false when it is closed without saving.
      if (mounted && method == 'saveFile' && result != false) setState(() => done = 'Saved ${args['name']}.');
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

  /// Months back from today, or null for dates picked by hand.
  int? months = 3;
  late DateTimeRange range = lastMonths(3);
  static DateTimeRange lastMonths(int n) {
    final now = DateTime.now();
    // Clamp to the target month's last day (31 May minus 3 months is 28 Feb).
    final last = DateTime(now.year, now.month - n + 1, 0).day;
    return DateTimeRange(start: DateTime(now.year, now.month - n, now.day > last ? last : now.day), end: now);
  }

  final note = TextEditingController();
  bool busy = false;
  bool ready = false;
  String accessiblePreview = '';
  String? error, done;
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
    error = null;
    done = null;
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
      final text = widget.snapshot
          ? [
              if (selected.contains('Current phase'))
                phaseLabel(logs, settings, DateTime.now()),
              if (selected.contains('My note')) note.text.trim(),
              'Shared once, by choice. No continuing access.',
            ]
          : reportText(
              filtered,
              selected,
              '${dateKey(range.start)} to ${dateKey(range.end)}',
              settings: settings,
            );
      final result = await makePdf(
        widget.snapshot ? 'A note for you' : 'SheCare · doctor summary',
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

  Future<void> pickRange() async {
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1970),
      lastDate: DateTime.now(),
      initialDateRange: range,
    );
    if (r == null || !mounted) return;
    setState(() {
      range = r;
      months = null;
      invalidate();
    });
  }

  @override
  Widget build(BuildContext context) {
    final f = DateFormat('MMM d, yyyy');
    final soft = context.type.bodyMedium?.copyWith(color: context.tone.inkSoft);
    const gap = SizedBox(height: Space.md);
    return PageFrame(
      title: widget.snapshot ? 'Share a snapshot' : 'Doctor reports & export',
      intro: widget.snapshot
          ? 'Only the items you choose appear. Nothing is shared automatically.'
          : 'Choose dates and what to include, then check every page before saving.',
      children: [
        if (!widget.snapshot)
          PageSection(
            title: 'Dates',
            children: [
              Wrap(
                spacing: Space.sm,
                children: [
                  for (final (n, label) in const [(1, '1 month'), (3, '3 months'), (6, '6 months'), (12, '1 year')])
                    ChoiceChip(
                      label: Text(label),
                      selected: months == n,
                      onSelected: (_) => setState(() {
                        months = n;
                        range = lastMonths(n);
                        invalidate();
                      }),
                    ),
                  ChoiceChip(label: const Text('Custom'), selected: months == null, onSelected: (_) => pickRange()),
                ],
              ),
              const SizedBox(height: Space.sm),
              Text('${f.format(range.start)} to ${f.format(range.end)}', style: context.type.titleMedium),
              if (ready) Text(filtered.length == 1 ? '1 day logged' : '${filtered.length} days logged', style: soft),
            ],
          ),
        PageSection(
          title: 'Include',
          children: [
            Wrap(
              spacing: Space.sm,
              children: [
                for (final field in widget.snapshot ? ['Current phase', 'My note'] : reportFields)
                  FilterChip(
                    label: Text(field),
                    selected: selected.contains(field),
                    onSelected: (v) => setState(() {
                      v ? selected.add(field) : selected.remove(field);
                      invalidate();
                    }),
                  ),
              ],
            ),
            if (widget.snapshot && selected.contains('My note')) ...[
              gap,
              TextField(
                controller: note,
                maxLength: 500,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Your note'),
                onChanged: (_) => setState(invalidate),
              ),
            ],
          ],
        ),
        if (error != null) ...[Notice(error!, kind: NoticeKind.problem), gap],
        if (pdf == null)
          FilledButton(onPressed: busy || !ready ? null : preview, child: Text(busy ? 'Preparing…' : 'Preview exact PDF')),
        if (pdf != null)
          PageSection(
            title: 'Preview',
            children: [
              for (var i = 0; i < pages.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.md),
                  child: Semantics(
                    label: 'Report page ${i + 1}. The selected text is also available below.',
                    child: ClipRRect(borderRadius: BorderRadius.circular(Radii.sm), child: Image.memory(pages[i])),
                  ),
                ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Read as text'),
                children: [SelectableText(accessiblePreview)],
              ),
              gap,
              const Notice(
                'This export is readable outside SheCare. Recipients can save or forward it; you cannot revoke their copy. Check the preview for unsupported characters.',
              ),
              gap,
              if (done != null) ...[Notice(done!, kind: NoticeKind.success), gap],
              FilledButton.icon(
                icon: const Icon(Icons.save_alt),
                label: const Text('Save PDF'),
                onPressed: () => export('saveFile', {
                  'bytes': pdf,
                  'mime': 'application/pdf',
                  'name': widget.snapshot ? 'snapshot.pdf' : 'avela-report.pdf',
                }),
              ),
              const SizedBox(height: Space.sm),
              if (widget.snapshot)
                OutlinedButton.icon(
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('Share this snapshot'),
                  onPressed: () => export('shareFile', {'bytes': pdf, 'mime': 'application/pdf', 'name': 'snapshot.pdf'}),
                )
              else
                OutlinedButton(
                  onPressed: () => export('saveFile', {
                    'bytes': Uint8List.fromList(utf8.encode(csvReport(filtered, selected))),
                    'mime': 'text/csv',
                    'name': 'avela-records.csv',
                  }),
                  child: const Text('Save as CSV instead'),
                ),
            ],
          ),
      ],
    );
  }
}
