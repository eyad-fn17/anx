import 'package:anx_reader/l10n/generated/L10n.dart';
import 'package:flutter/material.dart';

/// A one-field dialog. Returns null when cancelled.
Future<String?> askText(
  BuildContext context,
  String title, [
  String initial = '',
]) {
  var text = initial;
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextFormField(
        initialValue: initial,
        autofocus: true,
        minLines: 1,
        maxLines: 4,
        onChanged: (value) => text = value,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(L10n.of(context).commonCancel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, text.trim()),
          child: Text(L10n.of(context).commonConfirm),
        ),
      ],
    ),
  );
}
