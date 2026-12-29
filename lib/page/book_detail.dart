import 'package:anx_reader/service/book_lock.dart';
import 'package:anx_reader/service/ai/ai_privacy.dart';
import 'package:anx_reader/widgets/bookshelf/book_bottom_sheet.dart';
import 'package:anx_reader/service/my_lists.dart';
import 'package:anx_reader/utils/toast/common.dart';
import 'dart:io';
import 'dart:ui';

import 'package:anx_reader/dao/book.dart';
import 'package:anx_reader/dao/reading_time.dart';
import 'package:anx_reader/enums/hint_key.dart';
import 'package:anx_reader/enums/sync_direction.dart';
import 'package:anx_reader/enums/sync_trigger.dart';
import 'package:anx_reader/l10n/generated/L10n.dart';
import 'package:anx_reader/models/book.dart';
import 'package:anx_reader/models/reading_time.dart';
import 'package:anx_reader/models/tag.dart';
import 'package:anx_reader/providers/sync.dart';
import 'package:anx_reader/providers/book_list.dart';
import 'package:anx_reader/providers/tags.dart';
import 'package:anx_reader/service/book.dart';
import 'package:anx_reader/service/open_library.dart';
import 'package:anx_reader/service/reading_estimate.dart';
import 'package:anx_reader/widgets/book_detail/discover_sheets.dart';
import 'package:anx_reader/utils/date/convert_seconds.dart';
import 'package:anx_reader/utils/get_path/get_base_path.dart';
import 'package:anx_reader/utils/log/common.dart';
import 'package:anx_reader/utils/color/hash_color.dart';
import 'package:anx_reader/widgets/bookshelf/book_cover.dart';
import 'package:anx_reader/widgets/common/async_skeleton_wrapper.dart';
import 'package:anx_reader/widgets/common/container/filled_container.dart';
import 'package:anx_reader/widgets/common/color_picker_sheet.dart';
import 'package:anx_reader/widgets/common/tag_chip.dart';
import 'package:anx_reader/widgets/highlight_digit.dart';
import 'package:anx_reader/widgets/hint/hint_banner.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_rating_bar/flutter_rating_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;

class BookDetail extends ConsumerStatefulWidget {
  const BookDetail({super.key, required this.book, this.onClose});

  final Book book;

  /// Set when shown inside the library panel.
  final VoidCallback? onClose;

  @override
  ConsumerState<BookDetail> createState() => _BookDetailState();
}

class _BookDetailState extends ConsumerState<BookDetail> {
  late double rating;
  bool isEditing = false;
  late Book _book;
  bool _isCollapsed = false;
  final TextEditingController _newTagController = TextEditingController();
  Color? _pendingTagColor;

  String get _bookFileFormat {
    final extension = path.extension(_book.filePath).replaceFirst('.', '');
    if (extension.isEmpty) {
      return '-';
    }
    return extension.toUpperCase();
  }

  @override
  void initState() {
    super.initState();
    rating = widget.book.rating;
    _book = widget.book;
  }

  @override
  void dispose() {
    _newTagController.dispose();
    super.dispose();
  }

  Future<void> _replaceCover(List<int> bytes) async {
    // Delete the existing cover image file
    final File oldCoverImageFile =
        File(widget.book.coverFullPath);
    if (await oldCoverImageFile.exists()) {
      await oldCoverImageFile.delete();
    }

    String oldName = widget.book.coverPath
        .split('-')
        .sublist(0, widget.book.coverPath.split('-').length - 1)
        .join('');
    if (!oldName.startsWith('cover/')) {
      oldName = 'cover/$oldName';
    }

    String newPath =
        '$oldName-${DateTime.now().millisecondsSinceEpoch.toString()}.png'
            .trim();

    AnxLog.info('BookDetail: New path: $newPath');
    String newFullPath = getBasePath(newPath);

    final File newCoverImageFile = File(newFullPath);
    await newCoverImageFile
        .writeAsBytes(bytes);
    widget.book.coverPath = newPath;

    setState(() {
      widget.book.coverPath = newPath;
      bookDao.updateBook(widget.book);
      Sync().syncData(SyncDirection.both, ref,
          trigger: SyncTrigger.auto);
      ref.read(bookListProvider.notifier).refresh();
    });
  }

  Future<void> _findCoverOnline() async {
    final choice = await showCoverSearch(context, widget.book);
    if (choice == null) return;
    try {
      final bytes = await downloadCover(choice);
      if (mounted) await _replaceCover(bytes);
    } catch (e) {
      AnxLog.warning('BookDetail: cover download failed: $e');
      AnxToast.show('Could not download that cover.');
    }
  }

  Future<void> _markFinished() async {
    widget.book.readingPercentage = 1;
    await bookDao.updateBook(widget.book);
    await logFinished(widget.book.title);
    if (!mounted) return;
    setState(() {});
    Sync().syncData(SyncDirection.both, ref, trigger: SyncTrigger.auto);
    ref.read(bookListProvider.notifier).refresh();
  }

  Future<String?>? _estimateFuture;
  double? _estimateFor;

  Widget _estimate() {
    // Worked out once per position, not on every rebuild.
    if (_estimateFor != widget.book.readingPercentage) {
      _estimateFor = widget.book.readingPercentage;
      _estimateFuture = readingTimeDao
          .selectTotalReadingTimeByBookId(widget.book.id)
          .then((spent) => readingEstimate(widget.book, spent));
    }
    return FutureBuilder<String?>(
      future: _estimateFuture,
      builder: (context, snapshot) {
        final text = snapshot.data;
        if (text == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.schedule, size: 18),
              const SizedBox(width: 6),
              Flexible(
                child: Text(text,
                    style: Theme.of(context).textTheme.titleSmall),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _pickCover() async {
    FilePickerResult? result;
    try {
      result = await FilePicker.platform
          .pickFiles(type: FileType.image, allowMultiple: false);
    } catch (e) {
      if (!mounted) return;
      AnxToast.show(L10n.of(context).filePickerFailed(e.toString()));
      return;
    }
    if (result == null) return;
    await _replaceCover(await File(result.files.single.path!).readAsBytes());
  }

  void _toggleEdit() {
    if (isEditing) {
      bookDao.updateBook(widget.book);
      Sync().syncData(SyncDirection.both, ref, trigger: SyncTrigger.manual);
      ref.read(bookListProvider.notifier).refresh();
    }
    setState(() => isEditing = !isEditing);
  }

  void _read() => pushToReadingPage(ref, context, widget.book);

  @override
  Widget build(BuildContext context) {
    Widget buildTagEditor() {
      return FilledContainer(
        width: MediaQuery.of(context).size.width,
        margin: const EdgeInsets.symmetric(vertical: 10),
        padding: const EdgeInsets.all(12),
        child: AsyncSkeletonWrapper(
          asyncValue: ref.watch(bookTagEditorProvider(widget.book.id)),
          builder: (state, _) {
            final notifier =
                ref.read(bookTagEditorProvider(widget.book.id).notifier);
            Future<void> showTagEditDialog(Tag tag) async {
              await TagChip.showEditDialog(
                context: context,
                initialName: tag.name,
                initialColor: tag.color ?? hashColor(tag.name),
                onRename: (newName) async {
                  await ref
                      .read(tagListProvider.notifier)
                      .updateTag(tag.id, newName: newName);
                  ref.read(bookListProvider.notifier).refresh();
                  ref.invalidate(bookTagEditorProvider(widget.book.id));
                },
                onColorChange: (color) async {
                  await ref
                      .read(tagListProvider.notifier)
                      .updateTag(tag.id, color: color);
                  ref.read(bookListProvider.notifier).refresh();
                  ref.invalidate(bookTagEditorProvider(widget.book.id));
                },
                onDelete: () async {
                  await ref.read(tagListProvider.notifier).deleteTag(tag.id);
                  await notifier.detach(tag);
                  ref.read(bookListProvider.notifier).refresh();
                  ref.invalidate(bookTagEditorProvider(widget.book.id));
                },
              );
            }

            Future<void> toggle(Tag tag) async {
              final currentlySelected = state.isAttached(tag.id);
              if (currentlySelected) {
                await notifier.detach(tag);
              } else {
                await notifier.attachExisting(tag);
              }
              ref.read(bookListProvider.notifier).refresh();
            }

            final attachedTags =
                state.tags.where((t) => state.isAttached(t.id)).toList();

            if (!isEditing) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    L10n.of(context).tagsSectionTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  attachedTags.isEmpty
                      ? Column(
                          children: [
                            HintBanner(
                              margin: const EdgeInsets.symmetric(vertical: 8),
                              hintKey: HintKey.addTags,
                              child: Text(L10n.of(context).tagsEditHint),
                            ),
                            Text(L10n.of(context).tagsEmptyHint),
                          ],
                        )
                      : Column(
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: attachedTags
                                  .map(
                                    (tag) => TagChip(
                                      label: tag.name,
                                      color: tag.color,
                                      selected: true,
                                      dense: true,
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                        ),
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      L10n.of(context).tagsSectionTitle,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Expanded(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Flexible(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 180),
                              child: TextField(
                                controller: _newTagController,
                                decoration: InputDecoration(
                                  hintText: L10n.of(context).tagNewPlaceholder,
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 8),
                                ),
                                onChanged: (_) {
                                  setState(() {
                                    final text = _newTagController.text.trim();
                                    _pendingTagColor =
                                        text.isEmpty ? null : hashColor(text);
                                  });
                                },
                                onSubmitted: (value) async {
                                  if (value.trim().isEmpty) return;
                                  final color = _pendingTagColor ??
                                      hashColor(value.trim());
                                  await notifier.createAndAttach(
                                    value.trim(),
                                    color: color,
                                  );
                                  ref.read(bookListProvider.notifier).refresh();
                                  _newTagController.clear();
                                  _pendingTagColor = null;
                                  setState(() {});
                                },
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Builder(builder: (context) {
                            final currentText = _newTagController.text.trim();
                            final defaultColor = _pendingTagColor ??
                                (currentText.isEmpty
                                    ? hashColor('tag')
                                    : hashColor(currentText));
                            return IconButton(
                              tooltip: L10n.of(context).tagColorTooltip,
                              icon: Icon(Icons.circle, color: defaultColor),
                              onPressed: currentText.isEmpty
                                  ? null
                                  : () async {
                                      final picked = await showRgbColorPicker(
                                        context: context,
                                        initialColor: defaultColor,
                                        allowAlpha: false,
                                      );
                                      if (picked != null) {
                                        setState(() {
                                          _pendingTagColor = picked;
                                        });
                                      }
                                    },
                            );
                          }),
                          const SizedBox(width: 4),
                          OutlinedButton(
                            onPressed: () async {
                              final value = _newTagController.text.trim();
                              if (value.isEmpty) return;
                              final color =
                                  _pendingTagColor ?? hashColor(value);
                              await notifier.createAndAttach(value,
                                  color: color);
                              ref.read(bookListProvider.notifier).refresh();
                              _newTagController.clear();
                              _pendingTagColor = null;
                              setState(() {});
                            },
                            child: Text(L10n.of(context).tagAddButton),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (state.tags.isNotEmpty)
                  HintBanner(
                    margin: const EdgeInsets.symmetric(vertical: 8),
                    hintKey: HintKey.editOrRemoveTags,
                    child: Text(L10n.of(context).tagsEditOrRemoveHint),
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: state.tags
                      .map((tag) => TagChip(
                            label: tag.name,
                            color: tag.color,
                            selected: state.isAttached(tag.id),
                            onTap: () => toggle(tag),
                            onLongPress: () => showTagEditDialog(tag),
                            dense: false,
                          ))
                      .toList(),
                ),
              ],
            );
          },
        ),
      );
    }

      Widget buildReadingDetail() {
        return FutureBuilder<List<ReadingTime>>(
          future: readingTimeDao.selectReadingTimeByBookId(widget.book.id),
          builder: (BuildContext context,
              AsyncSnapshot<List<ReadingTime>> snapshot) {
            if (snapshot.hasData) {
              List<ReadingTime> readingTimes = snapshot.data!;
              return Column(
                children: List.generate(readingTimes.length, (index) {
                  int totalReadingTime = readingTimes[index].readingTime;
                  return Row(
                    children: [
                      Text(
                        readingTimes[index].dateOnly ??
                            readingTimes[index].date ??
                            '',
                        style: const TextStyle(
                          fontSize: 15,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        convertSeconds(totalReadingTime),
                        style: const TextStyle(
                          fontSize: 15,
                        ),
                      ),
                    ],
                  );
                }),
              );
            } else {
              return const CircularProgressIndicator();
            }
          },
        );
      }

    final theme = Theme.of(context).textTheme;
    final book = widget.book;
    final progress = book.readingPercentage.clamp(0.0, 1.0);
    final description =
        (book.description ?? '').replaceAll(RegExp(r'<[^>]*>'), '').trim();

    Widget field(
      String value,
      TextStyle? style,
      ValueChanged<String> onChanged,
    ) =>
        TextFormField(
          initialValue: value,
          enabled: isEditing,
          style: style?.copyWith(color: theme.bodyLarge?.color),
          maxLines: null,
          decoration: const InputDecoration(
              border: InputBorder.none, isCollapsed: true),
          onChanged: onChanged,
        );

    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Tapping the cover opens the book, or replaces it while editing.
        GestureDetector(
          onTap: isEditing ? _pickCover : _read,
          child: SizedBox(
            width: 110,
            height: 165,
            child: BookCover(book: book),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              field(book.title, theme.titleLarge,
                  (v) => book.title = v.replaceAll('\n', ' ')),
              const SizedBox(height: 4),
              field(book.author, theme.bodyMedium, (v) => book.author = v),
              const SizedBox(height: 8),
              RatingBar.builder(
                initialRating: rating,
                minRating: 0,
                allowHalfRating: true,
                itemCount: 5,
                itemSize: 22,
                itemBuilder: (_, __) =>
                    const Icon(Icons.star, color: Colors.amber),
                onRatingUpdate: (value) {
                  setState(() => rating = value);
                  updateBookRating(book, value);
                },
              ),
              const SizedBox(height: 10),
              LinearProgressIndicator(value: progress),
              const SizedBox(height: 4),
              Text('${(progress * 100).round()}% read'),
            ],
          ),
        ),
      ],
    );

    final content = SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.onClose != null)
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                icon: const Icon(Icons.close),
                onPressed: widget.onClose,
              ),
            ),
          header,
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _read,
            icon: const Icon(Icons.menu_book),
            label: Text(progress > 0 ? 'Continue reading' : 'Read'),
          ),
          const SizedBox(height: 12),
          _estimate(),
          Wrap(
            spacing: 8,
            alignment: WrapAlignment.center,
            children: [
              TextButton.icon(
                onPressed: () => showRecommendations(context, book),
                icon: const Icon(Icons.auto_stories),
                label: const Text('Similar books'),
              ),
              TextButton.icon(
                onPressed: _toggleEdit,
                icon: Icon(isEditing ? Icons.save : Icons.edit),
                label: Text(isEditing
                    ? L10n.of(context).bookDetailSave
                    : L10n.of(context).bookDetailEdit),
              ),
              TextButton.icon(
                onPressed: () async {
                  final locked = BookLock.isLocked(book);
                  // Also proves the lock works before a book depends on it.
                  if (!await BookLock.unlock(book.title)) return;
                  await BookLock.setLocked(book, !locked);
                  if (mounted) setState(() {});
                },
                icon: Icon(BookLock.isLocked(book)
                    ? Icons.lock
                    : Icons.lock_open),
                label: Text(BookLock.isLocked(book)
                    ? 'Locked'
                    : 'Lock book'),
              ),
              TextButton.icon(
                onPressed: () async {
                  await AiPrivacy.setBlocked(
                      book.id, !AiPrivacy.isBlocked(book.id));
                  if (mounted) setState(() {});
                },
                icon: Icon(AiPrivacy.isBlocked(book.id)
                    ? Icons.block
                    : Icons.smart_toy_outlined),
                label: Text(AiPrivacy.isBlocked(book.id)
                    ? 'AI off for this book'
                    : 'AI on for this book'),
              ),
              TextButton.icon(
                onPressed: _findCoverOnline,
                icon: const Icon(Icons.image_search),
                label: const Text('Find cover'),
              ),
              if (progress < 0.98)
                TextButton.icon(
                  onPressed: _markFinished,
                  icon: const Icon(Icons.check),
                  label: const Text('Mark finished'),
                ),
              BookBottomSheet(
                book: book,
                onDeleted: widget.onClose ??
                    () {
                      if (mounted) Navigator.of(context).pop();
                    },
              ),
              TextButton.icon(
                onPressed: () =>
                    openGoodreads(book.title, knownAuthor(book.author)),
                icon: const Icon(Icons.open_in_new),
                label: const Text('Goodreads'),
              ),
            ],
          ),
          buildTagEditor(),
          if (description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(description),
            ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Reading history and file'),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${L10n.of(context).bookDetailFileFormat}$_bookFileFormat'),
              Text('${L10n.of(context).bookDetailImportDate}'
                  '${book.createTime.toString().substring(0, 10)}'),
              const Divider(),
              buildReadingDetail(),
            ],
          ),
        ],
      ),
    );

    // The blurred cover behind the details.
    Widget backdrop(Widget child) => Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned.fill(
              child: ClipRect(
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: Image.file(
                    File(book.coverFullPath),
                    fit: BoxFit.cover,
                    cacheWidth: 200,
                    errorBuilder: (_, __, ___) => const SizedBox(),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surface.withAlpha(195),
              ),
            ),
            child,
          ],
        );

    // Inside the library panel there is no page around the details.
    if (widget.onClose != null) return backdrop(content);
    return Scaffold(
      appBar: AppBar(),
      body: SizedBox.expand(
        child: backdrop(
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}
