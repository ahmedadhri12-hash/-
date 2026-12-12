// "Ma signature": the agency owner's signature, kept on this phone only (a
// PNG in the app's private folder). Vouchers the owner prints from this phone
// carry it under "إمضاء صاحب الوكالة"; workers' phones never have it.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'providers.dart';

abstract class SignatureStore {
  /// The saved PNG, or null when there is none.
  Future<Uint8List?> load();
  Future<void> save(Uint8List png);
  Future<void> delete();
}

class FileSignatureStore implements SignatureStore {
  Future<File> _file() async => File(
    '${(await getApplicationSupportDirectory()).path}/agency_signature.png',
  );

  @override
  Future<Uint8List?> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return null;
      final bytes = await f.readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(Uint8List png) async {
    final f = await _file();
    // Written beside, then renamed: a crash never leaves half a signature.
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsBytes(png, flush: true);
    await tmp.rename(f.path);
  }

  @override
  Future<void> delete() async {
    final f = await _file();
    if (await f.exists()) await f.delete();
  }
}

/// For tests.
class MemorySignatureStore implements SignatureStore {
  Uint8List? png;
  @override
  Future<Uint8List?> load() async => png;
  @override
  Future<void> save(Uint8List bytes) async => png = bytes;
  @override
  Future<void> delete() async => png = null;
}

final signatureStoreProvider = Provider<SignatureStore>(
  (_) => FileSignatureStore(),
);

/// The saved signature, for the settings preview. Invalidate after a change.
final savedSignatureProvider = FutureProvider<Uint8List?>(
  (ref) => ref.watch(signatureStoreProvider).load(),
);

/// The signature to print under "إمضاء صاحب الوكالة": the owner's saved one,
/// never on a worker's voucher.
Future<Uint8List?> agencySignatureFor(WidgetRef ref) async =>
    ref.read(isOwnerProvider) ? ref.read(signatureStoreProvider).load() : null;
