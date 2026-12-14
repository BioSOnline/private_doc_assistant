import 'dart:convert';

import 'package:file_picker/file_picker.dart'
    show FilePicker, FileType, PlatformFile;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:private_doc_assistant/src/app/app_controller.dart';
import 'package:private_doc_assistant/src/core/eval/eval_runner.dart';
import 'package:private_doc_assistant/src/core/eval/eval_set.dart';
import 'package:private_doc_assistant/src/core/rag/routing.dart';
import 'package:private_doc_assistant/src/ui/format.dart';

class EvalScreen extends StatefulWidget {
  const EvalScreen({super.key, required this.app});

  final AppController app;

  @override
  State<EvalScreen> createState() => _EvalScreenState();
}

class _EvalScreenState extends State<EvalScreen> {
  List<EvalQuestion>? _questions;
  List<String> _unanswerable = const [];
  String _setName = '';
  EvalProgress? _progress;
  EvalReport? _report;
  String? _error;
  bool _running = false;

  Future<void> _loadBundled() async {
    try {
      final questions = await widget.app.bundledEvalSet();
      final unanswerable = await widget.app.bundledUnanswerable();
      if (!mounted) {
        return;
      }
      setState(() {
        _questions = questions;
        _unanswerable = unanswerable;
        _setName = 'Bundled sample set';
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Could not load bundled set: $e');
      }
    }
  }

  Future<void> _pickFile() async {
    try {
      List<PlatformFile> files;
      try {
        files = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['json', 'jsonl'],
        );
      } catch (_) {
        // Some Android versions have no MIME type for ".jsonl"; fall back to
        // any file and let parseEvalSet validate the contents.
        files = await FilePicker.pickFiles();
      }
      if (files.isEmpty) {
        return;
      }
      final text = utf8.decode(await files.first.readAsBytes());
      final questions = parseEvalSet(text);
      if (!mounted) {
        return;
      }
      setState(() {
        _questions = questions;
        _unanswerable = const [];
        _setName = files.first.name;
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Could not load eval set: $e');
      }
    }
  }

  Future<void> _run() async {
    final questions = _questions;
    if (questions == null || _running) {
      return;
    }
    setState(() {
      _running = true;
      _report = null;
      _error = null;
    });
    try {
      await for (final event in widget.app
          .runEval(questions, unanswerable: _unanswerable)) {
        if (!mounted) {
          return;
        }
        switch (event) {
          case final EvalProgress progress:
            setState(() => _progress = progress);
          case EvalFinished(:final report):
            setState(() => _report = report);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Eval failed: $e');
      }
    } finally {
      if (mounted) {
        setState(() {
          _running = false;
          _progress = null;
        });
      }
    }
  }

  Future<void> _copy(String text, String what) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$what copied')));
  }

  /// Expected documents that are not in the library (eval would score 0).
  List<String> _missingDocs(List<EvalQuestion> questions) {
    final have = {
      for (final d in widget.app.documents) d.fileName.toLowerCase(),
    };
    final expected = {for (final q in questions) q.docFileName.toLowerCase()};
    return expected.where((name) => !have.contains(name)).toList()..sort();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.app,
        builder: (context, _) => _buildBody(context),
      );

  Widget _buildBody(BuildContext context) {
    final theme = Theme.of(context);
    final questions = _questions;
    final report = _report;
    final progress = _progress;
    final error = _error;
    final missing =
        questions == null ? const <String>[] : _missingDocs(questions);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Measures retrieval only (no LLM): for each question, is a chunk '
          'from the expected document and page in the top results? Compares '
          'dense-only, keyword-only (FTS5 BM25) and hybrid (RRF).',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _running ? null : _loadBundled,
              icon: const Icon(Icons.inventory_2_outlined),
              label: const Text('Bundled set (50 q)'),
            ),
            OutlinedButton.icon(
              onPressed: _running ? null : _pickFile,
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('Load JSON...'),
            ),
            FilledButton.icon(
              onPressed: questions == null ||
                      _running ||
                      !widget.app.embedderReady
                  ? null
                  : _run,
              icon: const Icon(Icons.play_arrow),
              label: const Text('Run'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (questions != null)
          Text('$_setName: ${questions.length} questions'
              '${_unanswerable.isEmpty ? '' : ' + ${_unanswerable.length} unanswerable'}'),
        if (missing.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Not in your library: ${missing.join(', ')}. '
              'Import them first (Library > Load sample corpus for the '
              'bundled set).',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        if (!widget.app.embedderReady)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Download the embedding model to run the eval.'),
          ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(error, style: TextStyle(color: theme.colorScheme.error)),
          ),
        if (progress != null) ...[
          const SizedBox(height: 12),
          LinearProgressIndicator(
              value:
                  progress.total > 0 ? progress.done / progress.total : null),
          const SizedBox(height: 4),
          Text('${progress.label}: ${progress.done}/${progress.total}',
              style: theme.textTheme.bodySmall),
        ],
        if (report != null) ...[
          const SizedBox(height: 16),
          _ResultsTable(report: report),
          if (report.calibration != null) ...[
            const SizedBox(height: 16),
            _CalibrationTable(report: report.calibration!),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: () => _copy(report.toMarkdown(), 'Markdown table'),
                icon: const Icon(Icons.copy),
                label: const Text('Copy Markdown'),
              ),
              TextButton.icon(
                onPressed: () => _copy(report.toCsv(), 'Per-question CSV'),
                icon: const Icon(Icons.table_rows_outlined),
                label: const Text('Copy CSV'),
              ),
            ],
          ),
          _MissesList(report: report),
        ],
      ],
    );
  }
}

class _ResultsTable extends StatelessWidget {
  const _ResultsTable({required this.report});

  final EvalReport report;

  @override
  Widget build(BuildContext context) {
    String f(double v) => v.toStringAsFixed(3);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columnSpacing: 20,
        columns: [
          const DataColumn(label: Text('Retrieval')),
          const DataColumn(label: Text('R@1'), numeric: true),
          DataColumn(label: Text('R@${report.k}'), numeric: true),
          DataColumn(label: Text('MRR@${report.mrrCutoff}'), numeric: true),
          const DataColumn(label: Text('Mean ms'), numeric: true),
        ],
        rows: [
          for (final m in report.modes)
            DataRow(cells: [
              DataCell(Text(m.mode.label)),
              DataCell(Text(f(m.recallAt1))),
              DataCell(Text(f(m.recallAtK))),
              DataCell(Text(f(m.mrr))),
              DataCell(Text(m.meanLatencyMs.toStringAsFixed(1))),
            ]),
        ],
      ),
    );
  }
}

class _CalibrationTable extends StatelessWidget {
  const _CalibrationTable({required this.report});

  final CalibrationReport report;

  @override
  Widget build(BuildContext context) {
    DataRow row(String label, Map<AnswerRoute, int> counts) => DataRow(cells: [
          DataCell(Text(label)),
          for (final r in AnswerRoute.values)
            DataCell(
                Text(formatPercent(CalibrationReport.share(counts, r)))),
        ]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Router calibration (as if cloud fallback were on)',
            style: Theme.of(context).textTheme.titleSmall),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columnSpacing: 20,
            columns: [
              const DataColumn(label: Text('Questions')),
              for (final r in AnswerRoute.values)
                DataColumn(label: Text(r.label), numeric: true),
            ],
            rows: [
              row('Answerable', report.answerable),
              row('Unanswerable', report.unanswerable),
            ],
          ),
        ),
        Text(
          'Ideal: answerable questions mostly on-device, unanswerable ones '
          'abstained. Tune the thresholds in Settings.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _MissesList extends StatelessWidget {
  const _MissesList({required this.report});

  final EvalReport report;

  @override
  Widget build(BuildContext context) {
    final hybridIndex =
        report.modes.indexWhere((m) => m.mode.name == 'hybrid');
    if (hybridIndex < 0) {
      return const SizedBox.shrink();
    }
    final ranks = report.modes[hybridIndex].ranks;
    final misses = [
      for (var i = 0; i < report.questions.length; i++)
        if (ranks[i] == null || ranks[i]! > report.k) report.questions[i],
    ];
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text('Hybrid misses at top-${report.k} (${misses.length})'),
      children: [
        for (final q in misses)
          ListTile(
            dense: true,
            title: Text(q.question),
            subtitle: Text('${q.docFileName}, p. ${q.page}'),
          ),
      ],
    );
  }
}
