import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/accounts.dart';
import '../../domain/models.dart';
import '../../export/share_file.dart';
import '../../strings.dart';
import '../widgets/date_field.dart';
import 'export_actions.dart';
import 'print_actions.dart';

/// Owner only: export the season as Excel (the usual workbook) or as a
/// summary report PDF, for the whole season or between two dates, then keep
/// it in Download or send it.
class ExportScreen extends ConsumerStatefulWidget {
  const ExportScreen({super.key});

  @override
  ConsumerState<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends ConsumerState<ExportScreen> {
  bool _pdf = false;
  bool _between = false;
  DateTime? _from;
  DateTime _to = DateTime.now();
  bool _busy = false;

  DateRange _seasonRange() {
    final active = ref.read(activeSeasonProvider).value;
    return DateRange.season(
      active ?? Season(id: '', name: '', startDate: DateTime(2000)),
      ref.read(nextSeasonProvider),
    );
  }

  DateRange _range() {
    final season = _seasonRange();
    if (!_between) return season;
    final from = _from ?? season.from;
    final a = DateTime(from.year, from.month, from.day);
    final b = DateTime(_to.year, _to.month, _to.day, 23, 59, 59, 999);
    return b.isBefore(a)
        ? DateRange(from: b, to: a)
        : DateRange(from: a, to: b);
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _go({required bool download}) async {
    setState(() => _busy = true);
    try {
      final (bytes, name) = await buildFullExport(
        ref,
        pdf: _pdf,
        range: _range(),
      );
      final mime = _pdf ? pdfMime : xlsxMime;
      if (download) {
        final path = await ref
            .read(voucherPrinterProvider)
            .saveToDownloads(bytes, name, mime: mime);
        if (mounted) _say(S.savedTo(path));
      } else {
        await ref.read(shareFileProvider)(
          bytes: bytes,
          fileName: name,
          mimeType: mime,
        );
      }
    } on StorageDenied {
      if (mounted) _say(S.storageDenied);
    } catch (e) {
      if (mounted) _say(S.exportFailed(describeWriteError(e)));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = ref.watch(isOwnerProvider);
    final ready = exportReady(ref, seasonExportSources);
    if (!isOwner) {
      return Scaffold(
        appBar: AppBar(title: const Text(S.fullExport)),
        body: const Center(child: Text(S.movementNotAllowed)),
      );
    }
    final seasonStart = _seasonRange().from;
    return Scaffold(
      appBar: AppBar(title: const Text(S.fullExport)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(S.exportFormat),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            key: const Key('exportFormat'),
            segments: const [
              ButtonSegment(
                value: false,
                icon: Icon(Icons.table_chart),
                label: Text('Excel'),
              ),
              ButtonSegment(
                value: true,
                icon: Icon(Icons.picture_as_pdf),
                label: Text(S.exportPdfReport),
              ),
            ],
            selected: {_pdf},
            onSelectionChanged: (v) => setState(() => _pdf = v.first),
          ),
          const SizedBox(height: 20),
          const Text(S.exportPeriod),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            key: const Key('exportPeriod'),
            segments: const [
              ButtonSegment(value: false, label: Text(S.wholeSeason)),
              ButtonSegment(value: true, label: Text(S.fromToDates)),
            ],
            selected: {_between},
            onSelectionChanged: (v) => setState(() => _between = v.first),
          ),
          if (_between) ...[
            const SizedBox(height: 12),
            DateField(
              key: const Key('exportFrom'),
              label: S.fromDate,
              value: _from ?? seasonStart,
              onChanged: (d) => setState(() => _from = d),
            ),
            const SizedBox(height: 12),
            DateField(
              key: const Key('exportTo'),
              label: S.toDate,
              value: _to,
              onChanged: (d) => setState(() => _to = d),
            ),
          ],
          const SizedBox(height: 28),
          FilledButton.icon(
            key: const Key('exportDownload'),
            icon: const Icon(Icons.download),
            label: Text(_pdf ? S.saveToDownload : S.saveExcelToDownload),
            onPressed: ready && !_busy ? () => _go(download: true) : null,
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('exportShare'),
            icon: const Icon(Icons.share),
            label: const Text(S.shareFile),
            onPressed: ready && !_busy ? () => _go(download: false) : null,
          ),
          if (_busy || !ready)
            const Padding(
              padding: EdgeInsets.only(top: 20),
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }
}
