import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../strings.dart';

/// Launches a URI; injectable so tests do not touch the platform.
typedef UriLauncher = Future<bool> Function(Uri uri);

final uriLauncherProvider = Provider<UriLauncher>((_) => launchUrl);

/// Opens the dialer on `tel:<phone>`. Renders nothing when there is no phone.
class CallButton extends ConsumerWidget {
  const CallButton({super.key, required this.phone});

  final String phone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (phone.trim().isEmpty) return const SizedBox.shrink();
    return IconButton(
      icon: const Icon(Icons.call),
      tooltip: S.call,
      onPressed: () =>
          ref.read(uriLauncherProvider)(Uri(scheme: 'tel', path: phone.trim())),
    );
  }
}
