import 'package:flutter/material.dart';

/// Title, author and progress under a book cover.
class BookCaption extends StatelessWidget {
  const BookCaption({
    super.key,
    required this.title,
    required this.author,
    required this.progress,
    this.status,
  });

  final String title;
  final String author;

  /// From 0 to 1.
  final double progress;
  final Widget? status;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final small = TextStyle(fontSize: 11, color: colors.onSurfaceVariant);
    final read = progress.clamp(0.0, 1.0);
    return SizedBox(
      height: 62,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    height: 1.25,
                  ),
                ),
              ),
              if (status != null) SizedBox.square(dimension: 20, child: status),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Expanded(
                child: Text(
                  author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: small,
                ),
              ),
              const SizedBox(width: 4),
              Text('${(read * 100).toStringAsFixed(0)}%', style: small),
            ],
          ),
          // A line only for books in progress.
          if (read > 0 && read < 1)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: read,
                  minHeight: 3,
                  // ignore: deprecated_member_use
                  year2023: true,
                  backgroundColor: colors.outlineVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
