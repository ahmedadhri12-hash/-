import 'package:material_ui/material_ui.dart';

import '../../strings.dart';
import '../../theme.dart';

/// Read-only field that opens a (searchable) list dialog. The caller owns the
/// selected [value] and validation ([errorText]).
class PickerField<T extends Object> extends StatelessWidget {
  const PickerField({
    super.key,
    required this.label,
    required this.items,
    required this.labelOf,
    required this.value,
    required this.onChanged,
    this.errorText,
    this.searchable = false,
  });

  final String label;
  final List<T> items;
  final String Function(T) labelOf;
  final T? value;
  final ValueChanged<T> onChanged;
  final String? errorText;
  final bool searchable;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () async {
      final r = await showDialog<T>(
        context: context,
        builder: (_) => _PickerDialog<T>(
          title: label,
          items: items,
          labelOf: labelOf,
          searchable: searchable,
        ),
      );
      if (r != null) onChanged(r);
    },
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        errorText: errorText,
        suffixIcon: const Icon(Icons.arrow_drop_down),
      ),
      child: Text(
        value == null ? '' : labelOf(value as T),
        style: inputTextStyle,
      ),
    ),
  );
}

class _PickerDialog<T extends Object> extends StatefulWidget {
  const _PickerDialog({
    required this.title,
    required this.items,
    required this.labelOf,
    required this.searchable,
  });

  final String title;
  final List<T> items;
  final String Function(T) labelOf;
  final bool searchable;

  @override
  State<_PickerDialog<T>> createState() => _PickerDialogState<T>();
}

class _PickerDialogState<T extends Object> extends State<_PickerDialog<T>> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final shown = widget.items
        .where((i) => widget.labelOf(i).contains(_q.trim()))
        .toList();
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.searchable)
              TextField(
                style: inputTextStyle,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: S.pickSearch,
                ),
                onChanged: (v) => setState(() => _q = v),
              ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final i in shown)
                    ListTile(
                      title: Text(widget.labelOf(i)),
                      onTap: () => Navigator.of(context).pop(i),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
