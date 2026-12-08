// Sharing a generated file through the OS share sheet (WhatsApp appears
// there). Behind a provider so tests can capture the file instead.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

typedef ShareFile = Future<void> Function({
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
});

const pdfMime = 'application/pdf';
const xlsxMime =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

Future<void> shareViaOs({
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
}) async {
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/$fileName');
  await file.writeAsBytes(bytes, flush: true);
  await SharePlus.instance.share(
    ShareParams(files: [XFile(file.path, mimeType: mimeType)]),
  );
}

final shareFileProvider = Provider<ShareFile>((_) => shareViaOs);
