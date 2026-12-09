import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/models.dart';
import '../../domain/search.dart';
import '../../strings.dart';
import '../../theme.dart';
import '../widgets/box_color.dart';

/// Search box on home: a farmer's number, name or phone, or a buyer's name
/// or phone. Hits show as you type; Enter with a single hit opens it.
class HomeSearch extends ConsumerStatefulWidget {
  const HomeSearch({super.key});

  @override
  ConsumerState<HomeSearch> createState() => _HomeSearchState();
}

class _HomeSearchState extends ConsumerState<HomeSearch> {
  final _ctl = TextEditingController();

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _open(SearchHit h) {
    final path = h.farmer != null
        ? '/farmers/${h.farmer!.id}'
        : '/buyers/${h.buyer!.id}';
    _ctl.clear();
    FocusScope.of(context).unfocus();
    setState(() {});
    context.push(path);
  }

  @override
  Widget build(BuildContext context) {
    final farmers = ref.watch(farmersProvider).value ?? const <Farmer>[];
    final buyers = ref.watch(buyersProvider).value ?? const <Buyer>[];
    final hits = search(_ctl.text, farmers, buyers);
    final typed = _ctl.text.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('homeSearch'),
            controller: _ctl,
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) {
              if (hits.length == 1) _open(hits.single);
            },
            decoration: InputDecoration(
              hintText: S.homeSearchHint,
              prefixIcon: const Icon(Icons.search),
              suffixIcon: typed
                  ? IconButton(
                      key: const Key('clearSearch'),
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(_ctl.clear),
                    )
                  : null,
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
            ),
          ),
          if (typed)
            Card(
              key: const Key('searchResults'),
              margin: const EdgeInsets.only(top: 6),
              child: hits.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        S.searchNothing,
                        style: TextStyle(color: AppColors.muted),
                      ),
                    )
                  : Column(
                      children: [
                        for (final h in hits)
                          if (h.farmer != null)
                            ListTile(
                              key: ValueKey('hit:${h.farmer!.id}'),
                              leading: const Icon(Icons.agriculture),
                              title: Text(
                                S.farmerPick(h.farmer!.number, h.farmer!.name),
                              ),
                              subtitle: h.farmer!.phone.isEmpty
                                  ? null
                                  : Text(
                                      h.farmer!.phone,
                                      textDirection: TextDirection.ltr,
                                      textAlign: TextAlign.end,
                                    ),
                              onTap: () => _open(h),
                            )
                          else
                            ListTile(
                              key: ValueKey('hit:${h.buyer!.id}'),
                              leading: const Icon(Icons.factory),
                              title: Row(
                                children: [
                                  Flexible(child: Text(h.buyer!.name)),
                                  const SizedBox(width: 6),
                                  BoxColorDot(h.buyer!.boxColor, size: 12),
                                ],
                              ),
                              subtitle: h.buyer!.phone.isEmpty
                                  ? null
                                  : Text(
                                      h.buyer!.phone,
                                      textDirection: TextDirection.ltr,
                                      textAlign: TextAlign.end,
                                    ),
                              onTap: () => _open(h),
                            ),
                      ],
                    ),
            ),
        ],
      ),
    );
  }
}
