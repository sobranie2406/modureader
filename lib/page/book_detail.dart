import 'package:modu_reader/service/book_player/epub_toc_settings.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/book_source_format.dart';
import 'package:modu_reader/page/settings_page/private_library_page.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/custom_css_profile.dart';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:modu_reader/dao/book.dart';
import 'package:modu_reader/dao/reading_time.dart';
import 'package:modu_reader/enums/book_detail_reading_data_alignment.dart';
import 'package:modu_reader/enums/hint_key.dart';
import 'package:modu_reader/enums/sync_direction.dart';
import 'package:modu_reader/enums/sync_trigger.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/tag.dart';
import 'package:modu_reader/providers/sync.dart';
import 'package:modu_reader/providers/book_list.dart';
import 'package:modu_reader/providers/tags.dart';
import 'package:modu_reader/service/book.dart';
import 'package:modu_reader/utils/date/convert_seconds.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:modu_reader/utils/color/hash_color.dart';
import 'package:modu_reader/widgets/bookshelf/book_cover.dart';
import 'package:modu_reader/widgets/common/async_skeleton_wrapper.dart';
import 'package:modu_reader/widgets/common/container/filled_container.dart';
import 'package:modu_reader/widgets/common/color_picker_sheet.dart';
import 'package:modu_reader/widgets/common/tag_chip.dart';
import 'package:modu_reader/widgets/highlight_digit.dart';
import 'package:modu_reader/widgets/hint/hint_banner.dart';
import 'package:modu_reader/widgets/book_review/book_review_card.dart';
import 'package:modu_reader/widgets/weread/weread_book_card.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_book_card.dart';
import 'package:modu_reader/widgets/book_detail_typography.dart';
import 'package:modu_reader/widgets/reading_round/reading_rounds_card.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter_rating_bar/flutter_rating_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class BookDetail extends ConsumerStatefulWidget {
  const BookDetail({super.key, required this.book});

  final Book book;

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

  /// 轮次完成/撤销后：更新书籍本地状态并刷新书架
  void _handleRoundFinished(Book updated) {
    _book.currentRound = updated.currentRound;
    _book.readingPercentage = updated.readingPercentage;
    _book.lastReadPosition = updated.lastReadPosition;
    setState(() {});
    ref.read(bookListProvider.notifier).refresh();
  }

  /// Explicit adoption of external metadata only replaces the cover and/or
  /// description; ratings, reviews, rounds and progress are never rewritten.
  Future<void> _adoptExternalMetadata(
      {required String source,
      String? description,
      Uint8List? cover}) async {
    String? coverPath;
    File? created;
    if (cover != null) {
      // Persist a real PNG rather than relying on a remote filename or format.
      final codec = await instantiateImageCodec(cover);
      try {
        final frame = await codec.getNextFrame();
        try {
          final png = await frame.image.toByteData(format: ImageByteFormat.png);
          if (png == null) throw StateError('Invalid cover');
          coverPath =
              'cover/$source-${_book.id}-${DateTime.now().microsecondsSinceEpoch}.png';
          created = File(getBasePath(coverPath));
          await created.parent.create(recursive: true);
          await created.writeAsBytes(png.buffer.asUint8List(), flush: true);
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    }
    try {
      await bookDao.updateExternalMetadata(_book.id,
          coverPath: coverPath, description: description);
    } catch (_) {
      if (created != null && await created.exists()) await created.delete();
      rethrow;
    }
    if (!mounted) return;
    setState(() {
      if (coverPath != null) {
        _book.coverPath = coverPath;
        widget.book.coverPath = coverPath;
      }
      if (description != null) {
        _book.description = description;
        widget.book.description = description;
      }
    });
    ref.read(bookListProvider.notifier).refresh();
    Sync().syncData(SyncDirection.upload, ref, trigger: SyncTrigger.auto);
  }

  Future<void> _adoptWereadMetadata(
          {String? description, Uint8List? cover}) =>
      _adoptExternalMetadata(
          source: 'weread', description: description, cover: cover);

  Future<void> _adoptBangumiMetadata(
          {String? description, Uint8List? cover}) =>
      _adoptExternalMetadata(
          source: 'bangumi', description: description, cover: cover);

  @override
  Widget build(BuildContext context) =>
      PrivateBookGate(book: widget.book, builder: _buildDetails);

  Widget _buildDetails(BuildContext context) {
    Widget buildBackground() {
      var bg = ShaderMask(
        shaderCallback: (rect) {
          return LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Theme.of(context).colorScheme.surface.withAlpha(200),
              Theme.of(context).colorScheme.surface.withAlpha(150),
              Theme.of(context).colorScheme.surface.withAlpha(10),
              // Colors.transparent,
            ],
          ).createShader(
            Rect.fromLTRB(0, 0, rect.width, rect.height),
          );
        },
        blendMode: BlendMode.dstATop,
        child: BookCover(
          book: _book,
          height: MediaQuery.of(context).size.height * 0.8,
          width: MediaQuery.of(context).size.width,
        ),
      );
      return Transform.scale(
        scale: 1.1,
        child: ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: 10.0, sigmaY: 10.0),
          child: bg,
        ),
      );
    }

    Widget buildBookBaseDetail(double width) {
      final bookTitleStyle = BookDetailTypography.title(context);
      final bookAuthorStyle = BookDetailTypography.author(context);
      double top = 60;

      return SizedBox(
        height: 280 + top,
        child: Stack(
          children: [
            // background card
            Positioned(
              left: 0,
              top: 150 + top,
              child: SizedBox(
                  height: 120,
                  width: width,
                  child: FilledContainer(
                    margin: const EdgeInsets.only(bottom: 3),
                    child: Row(
                      children: [
                        const Spacer(),
                        // progress ring
                        Stack(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(20),
                              width: 100,
                              height: 100,
                              child: EinkStaticIndicator(
                                  child: CircularProgressIndicator(
                                value: widget.book.readingPercentage,
                                strokeWidth: 6,
                                backgroundColor: Colors.grey[400],
                                valueColor: AlwaysStoppedAnimation<Color>(
                                    Theme.of(context).colorScheme.primary),
                              )),
                            ),
                            Positioned.fill(
                              child: Center(
                                child: Text(
                                  "${(widget.book.readingPercentage * 100).toStringAsFixed(0)}%",
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  )),
            ),
            // book cover
            Positioned(
              left: 20,
              top: 0 + top,
              child: GestureDetector(
                onTap: () async {
                  if (!isEditing) {
                    return;
                  }

                  FilePickerResult? result =
                      await FilePicker.platform.pickFiles(
                    type: FileType.image,
                    allowMultiple: false,
                  );

                  if (result == null) {
                    return;
                  }

                  File image = File(result.files.single.path!);

                  AnxLog.info('BookDetail: Image path: ${image.path}');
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
                      .writeAsBytes(await image.readAsBytes());
                  widget.book.coverPath = newPath;

                  setState(() {
                    widget.book.coverPath = newPath;
                    bookDao.updateBook(widget.book);
                    Sync().syncData(SyncDirection.upload, ref,
                        trigger: SyncTrigger.auto);
                    ref.read(bookListProvider.notifier).refresh();
                  });
                },
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: [
                      // Set the shadow
                      BoxShadow(
                        color: Colors.grey.withAlpha(128),
                        spreadRadius: 6,
                        blurRadius: 30,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Hero(
                    tag: widget.book.coverFullPath,
                    child:
                        BookCover(book: widget.book, height: 230, width: 160),
                  ),
                ),
              ),
            ),
            // rating bar
            Positioned(
              left: 30,
              top: 240 + top,
              child: RatingBar.builder(
                initialRating: rating,
                minRating: 0,
                direction: Axis.horizontal,
                allowHalfRating: true,
                itemCount: 5,
                itemSize: 20,
                itemPadding: const EdgeInsets.symmetric(horizontal: 4.0),
                itemBuilder: (context, _) => const Icon(
                  Icons.star,
                  color: Colors.amber,
                ),
                onRatingUpdate: (rating) {
                  setState(() {
                    this.rating = rating;
                    updateBookRating(widget.book, rating);
                  });
                },
              ),
            ),
            // book title and author
            Positioned(
              left: 190,
              top: 5 + top,
              child: SizedBox(
                width: width - 190,
                height: 140,
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextFormField(
                        autofocus: true,
                        initialValue: widget.book.title,
                        enabled: isEditing,
                        style: bookTitleStyle,
                        maxLines: null,
                        minLines: 1,
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          isCollapsed: true,
                        ),
                        onChanged: (value) {
                          widget.book.title = value.replaceAll('\n', ' ');
                        },
                      ),
                      const SizedBox(height: 5),
                      TextFormField(
                        initialValue: widget.book.author,
                        enabled: isEditing,
                        style: bookAuthorStyle,
                        maxLines: null,
                        minLines: 1,
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          isCollapsed: true,
                        ),
                        onChanged: (value) {
                          widget.book.author = value;
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    Widget buildEditButton() {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: HintBanner(
              hintKey: HintKey.editBookDetails,
              margin: EdgeInsets.only(right: 10),
              child: Text(L10n.of(context).bookDetailEditHint),
            ),
          ),
          // const Spacer(),
          isEditing
              ? OutlinedButton(
                  child: Row(
                    children: [
                      const Icon(Icons.save),
                      const SizedBox(width: 5),
                      Text(L10n.of(context).bookDetailSave),
                    ],
                  ),
                  onPressed: () {
                    setState(() {
                      isEditing = false;
                      bookDao.updateBook(widget.book);
                      Sync().syncData(SyncDirection.upload, ref,
                          trigger: SyncTrigger.manual);
                      ref.read(bookListProvider.notifier).refresh();
                    });
                  },
                )
              : OutlinedButton(
                  child: Row(
                    children: [
                      const Icon(Icons.edit),
                      const SizedBox(width: 5),
                      Text(L10n.of(context).bookDetailEdit),
                    ],
                  ),
                  onPressed: () {
                    setState(() {
                      isEditing = true;
                    });
                  }),
        ],
      );
    }

    Widget buildBookStatistics() {
      Widget buildNthBooksItem() {
        TextStyle textStyle = const TextStyle(
          fontSize: 15,
          color: Colors.grey,
        );
        TextStyle digitStyle = const TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.bold,
        );

        return Padding(
          padding: const EdgeInsets.only(left: 20, right: 20),
          child: highlightDigit(
              context,
              L10n.of(context).bookDetailNthBook(widget.book.id),
              textStyle,
              digitStyle),
        );
      }

      Widget buildRankItem() {
        return Padding(
          padding: const EdgeInsets.only(left: 20, right: 20),
          child: RichText(
            text: TextSpan(
              children: [
                TextSpan(
                  text: rating.toString(),
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).textTheme.bodyLarge!.color,
                  ),
                ),
                const TextSpan(
                  text: ' / 5',
                  style: TextStyle(
                    fontSize: 15,
                    color: Colors.grey,
                  ),
                ),
              ],
            ),
          ),
        );
      }

      Widget buildReadingTimeItem() {
        TextStyle digitStyle = TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.bold,
          color: Theme.of(context).textTheme.bodyLarge!.color,
        );
        TextStyle textStyle = const TextStyle(
          fontSize: 15,
          color: Colors.grey,
        );
        return FutureBuilder<int>(
          future: readingTimeDao.selectTotalReadingTimeByBookId(widget.book.id),
          builder: (BuildContext context, AsyncSnapshot<int> snapshot) {
            if (snapshot.hasData) {
              int totalReadingTime = snapshot.data!;
              int hours = totalReadingTime ~/ 3600;
              int minutes = totalReadingTime % 3600 ~/ 60;
              return Padding(
                padding: const EdgeInsets.only(left: 20, right: 20),
                child: Row(
                  children: [
                    highlightDigit(
                      context,
                      L10n.of(context).commonHours(hours),
                      textStyle,
                      digitStyle,
                    ),
                    highlightDigit(
                      context,
                      L10n.of(context).commonMinutes(minutes),
                      textStyle,
                      digitStyle,
                    ),
                  ],
                ),
              );
            } else {
              return const Padding(
                padding: EdgeInsets.only(left: 20, right: 20),
                child: EinkStaticIndicator(child: CircularProgressIndicator()),
              );
            }
          },
        );
      }

      VerticalDivider verticalDivider = const VerticalDivider(
        color: Colors.black12,
        thickness: 1,
        indent: 15,
        endIndent: 15,
      );

      return SizedBox(
        height: 130,
        width: MediaQuery.of(context).size.width,
        child: FilledContainer(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            scrollDirection: Axis.horizontal,
            children: [
              Row(
                children: [
                  buildNthBooksItem(),
                  verticalDivider,
                  buildRankItem(),
                  verticalDivider,
                  buildReadingTimeItem(),
                ],
              ),
            ],
          ),
        ),
      );
    }

    Widget buildTagEditor() {
      return FilledContainer(
        width: MediaQuery.of(context).size.width,
        margin: const EdgeInsets.symmetric(vertical: 10),
        padding: const EdgeInsets.all(12),
        child: AsyncSkeletonWrapper(
          asyncValue: ref.watch(bookTagEditorProvider(widget.book.id)),
          // The loading frame has no real tag data yet; an explicit empty
          // mock avoids the noisy "no default mock" fallback in
          // AsyncSkeletonWrapper and lets the section skeleton render.
          mock: const BookTagState(tags: <Tag>[], attachedIds: <int>{}),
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

    Widget buildMoreDetail() {
      Widget buildReadingDetail() {
        final readingDays =
            readingTimeDao.selectReadingTimeByBookId(widget.book.id);
        return ListenableBuilder(
          listenable: Prefs(),
          builder: (context, _) {
            final showLastReadingTime =
                Prefs.forReading(customCssBookKey(widget.book))
                    .showLastReadingTime;
            return FutureBuilder<List<BookReadingDay>>(
              future: readingDays,
              builder: (BuildContext context,
                  AsyncSnapshot<List<BookReadingDay>> snapshot) {
                if (snapshot.hasData) {
                  final days = snapshot.data!;
                  return Column(
                    children: days.map((day) {
                      final lastReadingTime = day.lastReadingTime;
                      return Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(day.date,
                                    style: const TextStyle(fontSize: 15)),
                                if (showLastReadingTime &&
                                    lastReadingTime != null)
                                  Text(lastReadingTime,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            convertSeconds(day.seconds),
                            style: const TextStyle(
                              fontSize: 15,
                            ),
                          ),
                        ],
                      );
                    }).toList(),
                  );
                } else {
                  return const EinkStaticIndicator(
                      child: CircularProgressIndicator());
                }
              },
            );
          },
        );
      }

      final timestamp = DateFormat('yyyy-MM-dd HH:mm');
      TextStyle textStyle = const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.bold,
      );
      return SingleChildScrollView(
        child: SizedBox(
            // height: 500,
            width: MediaQuery.of(context).size.width,
            child: FilledContainer(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${L10n.of(context).bookDetailImportDate}${timestamp.format(widget.book.createTime.toLocal())}',
                    style: textStyle,
                  ),
                  Text(
                    '${L10n.of(context).bookDetailLastReadDate}${timestamp.format(widget.book.lastReadTime.toLocal())}',
                    style: textStyle,
                  ),
                  const Divider(),
                  SizedBox(
                    // height: 200,
                    child: buildReadingDetail(),
                  ),
                ],
              ),
            )),
      );
    }

    return Scaffold(
      // backgroundColor: Colors.transparent,
      body: NotificationListener<ScrollNotification>(
        onNotification: (ScrollNotification notification) {
          if (notification is ScrollUpdateNotification) {
            setState(() {
              _isCollapsed = notification.metrics.pixels > 0;
            });
          }
          return false;
        },
        child: Stack(
          children: [
            buildBackground(),
            CustomScrollView(
              slivers: [
                SliverAppBar(
                  expandedHeight: 0,
                  pinned: true,
                  stretch: true,
                  backgroundColor: _isCollapsed
                      ? Theme.of(context).colorScheme.surface.withAlpha(80)
                      : Colors.transparent,
                  title: AnimatedOpacity(
                    opacity: _isCollapsed ? 1.0 : 0.0,
                    duration:
                        AppMotion.duration(const Duration(milliseconds: 300)),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        widget.book.title,
                        style: const TextStyle(fontSize: 16),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  centerTitle: true,
                  actions: [
                    if (BookSourceFormat(Prefs().prefs).format(_book) == 'EPUB')
                      EpubTocMenu(book: _book),
                  ],
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                    child: ListenableBuilder(
                      listenable: Prefs(),
                      builder: (context, _) => LayoutBuilder(
                        builder: (context, constraints) {
                          final prefs = Prefs();
                          // On wide screens the detailed reading panel is
                          // hidden independently; when it is off, fall back to
                          // the single-column layout so no half-width gap is
                          // left behind.
                          if (prefs.bookDetailShowReadingData &&
                              prefs.appLayoutMode
                                  .usesWideLayout(constraints.maxWidth)) {
                            final readingDataAlignment =
                                switch (prefs.bookDetailReadingDataAlignment) {
                              BookDetailReadingDataAlignment.top =>
                                CrossAxisAlignment.start,
                              BookDetailReadingDataAlignment.center =>
                                CrossAxisAlignment.center,
                              BookDetailReadingDataAlignment.bottom =>
                                CrossAxisAlignment.end,
                            };
                            return Row(
                              crossAxisAlignment: readingDataAlignment,
                              children: [
                                Expanded(
                                  flex: 1,
                                  child: Column(
                                    children: [
                                      if (prefs.bookDetailShowBasicInfo)
                                        buildBookBaseDetail(
                                            constraints.maxWidth / 2 - 20),
                                      if (prefs.bookDetailShowTags)
                                        buildTagEditor(),
                                      buildEditButton(),
                                      const SizedBox(height: 5),
                                      if (prefs.bookDetailShowStatistics)
                                        buildBookStatistics(),
                                      if (prefs.bookDetailShowReadingRounds)
                                        ReadingRoundsCard(
                                          book: _book,
                                          onRoundFinished:
                                              _handleRoundFinished,
                                        ),
                                      if (prefs.bookDetailShowBookReview)
                                        BookReviewCard(
                                          bookId: _book.id,
                                          bookTitle: _book.title,
                                        ),
                                      if (prefs.bookDetailShowWeread)
                                        WereadBookCard(
                                            book: _book,
                                            onAdopt: _adoptWereadMetadata),
                                      if (prefs.bookDetailShowBangumi)
                                        BangumiBookCard(
                                            book: _book,
                                            onAdopt: _adoptBangumiMetadata),
                                    ],
                                  ),
                                ),
                              const SizedBox(width: 20),
                              Expanded(
                                flex: 1,
                                child: Padding(
                                  padding: const EdgeInsets.only(
                                      top: 20, bottom: 20),
                                  child: buildMoreDetail(),
                                ),
                              ),
                            ],
                          );
                        } else {
                          return Column(
                            children: [
                              if (prefs.bookDetailShowBasicInfo)
                                buildBookBaseDetail(constraints.maxWidth),
                              if (prefs.bookDetailShowTags) buildTagEditor(),
                              buildEditButton(),
                              const SizedBox(height: 5),
                              if (prefs.bookDetailShowStatistics)
                                buildBookStatistics(),
                              if (prefs.bookDetailShowReadingRounds)
                                ReadingRoundsCard(
                                  book: _book,
                                  onRoundFinished: _handleRoundFinished,
                                ),
                              if (prefs.bookDetailShowBookReview)
                                BookReviewCard(
                                  bookId: _book.id,
                                  bookTitle: _book.title,
                                ),
                              if (prefs.bookDetailShowWeread)
                                WereadBookCard(
                                    book: _book,
                                    onAdopt: _adoptWereadMetadata),
                              if (prefs.bookDetailShowBangumi)
                                BangumiBookCard(
                                    book: _book,
                                    onAdopt: _adoptBangumiMetadata),
                              if (prefs.bookDetailShowReadingData) ...[
                                const SizedBox(height: 15),
                                buildMoreDetail(),
                              ],
                            ],
                          );
                        }
                      },
                    ),
                  ),
                ),
              ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class EpubTocMenu extends StatelessWidget {
  const EpubTocMenu({super.key, required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) {
    final settings = EpubTocSettings(Prefs().prefs, customCssBookKey(book));
    String label(String zh, String en) => ModuStrings.text(context, zh, en);
    final title = label('目录识别', 'Table of contents');
    return PopupMenuButton<String>(
      tooltip: title,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Center(child: Text(title, style: Theme.of(context).textTheme.labelLarge)),
      ),
      itemBuilder: (context) {
        final automatic = switch (settings.detected) {
          'en' => label('自动识别（英文）', 'Automatic (English)'),
          'zh' => label('自动识别（中文）', 'Automatic (Chinese)'),
          _ => label('自动识别', 'Automatic'),
        };
        final labels = {
          'auto': automatic,
          'original': label('仅用书内目录', 'Embedded contents only'),
          'zh': label('按中文章节重建', 'Rebuild from Chinese headings'),
          'en': label('按英文章节重建', 'Rebuild from English headings'),
        };
        return [
          PopupMenuItem<String>(enabled: false, child: Text(title)),
          for (final option in labels.entries)
            CheckedPopupMenuItem<String>(
              value: option.key,
              checked: option.key == settings.mode,
              child: Text(option.value),
            ),
        ];
      },
      onSelected: (value) async {
        final saved = await settings.select(value);
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(saved
              ? label(
                  '目录设置将在下次打开本书时生效', 'Reopen this book to apply the change.')
              : label('目录设置保存失败', 'Could not save the setting.')),
        ));
      },
    );
  }
}
