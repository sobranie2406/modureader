import 'package:modu_reader/service/installed_fonts.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/dao/reading_time.dart';
import 'package:modu_reader/enums/chart_mode.dart';
import 'package:modu_reader/enums/hint_key.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/widgets/home_navigation_metrics.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/reading_time_deletion.dart';
import 'package:modu_reader/widgets/statistic/reading_history_book_link.dart';
import 'package:modu_reader/providers/statistic_data.dart';
import 'package:modu_reader/utils/date/convert_seconds.dart';
import 'package:modu_reader/utils/date/week_of_year.dart';
import 'package:modu_reader/widgets/bookshelf/book_cover.dart';
import 'package:modu_reader/widgets/page_router/reader_cover_hero.dart';
import 'package:modu_reader/widgets/common/container/filled_container.dart';
import 'package:modu_reader/widgets/common/container/outlined_container.dart';
import 'package:modu_reader/widgets/hint/hint_banner.dart';
import 'package:modu_reader/widgets/statistic/statistic_card.dart';
import 'package:modu_reader/widgets/statistic/statistics_dashboard_title.dart';
import 'package:modu_reader/widgets/statistic/statistics_dashboard.dart';
import 'package:modu_reader/widgets/tips/statistic_tips.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_slidable/flutter_slidable.dart';

class StatisticPage extends StatefulWidget {
  const StatisticPage({super.key, this.controller});

  final ScrollController? controller;

  @override
  State<StatisticPage> createState() => _StatisticPageState();
}

class _StatisticPageState extends State<StatisticPage> {
  late final ScrollController _scrollController =
      widget.controller ?? ScrollController();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // appBar: AppBar(
      //   title: Text(context.navBarStatistics),
      // ),
      body: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Column(
            children: [
              StatisticsDashboardTitle(),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    if (Prefs()
                        .appLayoutMode
                        .usesWideLayout(constraints.maxWidth)) {
                      return Row(
                        key: const ValueKey('history-wide-layout'),
                        // The right-hand date group is shorter than the
                        // dashboard. A Row centers its children vertically by
                        // default, which made the whole date panel float in
                        // the middle instead of starting at the top like the
                        // AnxReader layout.
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: SingleChildScrollView(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  StatisticsDashboard(),
                                  const StatisticCard(),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 20),
                          Expanded(
                            child: SingleChildScrollView(
                              controller: _scrollController,
                              child: const DateBooks(),
                            ),
                          ),
                        ],
                      );
                    } else {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            // Keep section extents stable during bottom overscroll.
                            child: SingleChildScrollView(
                                padding: EdgeInsets.only(
                                    bottom: 12 +
                                        MediaQuery.paddingOf(context).bottom +
                                        HomeNavigationClearance.of(context)),
                                controller: _scrollController,
                                child: const Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      StatisticsDashboard(),
                                      StatisticCard(),
                                      SizedBox(height: 20),
                                      DateBooks(),
                                    ])),
                          ),
                        ],
                      );
                    }
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DateBooks extends ConsumerStatefulWidget {
  const DateBooks({super.key});

  @override
  ConsumerState<DateBooks> createState() => _DateBooksState();
}

class _DateBooksState extends ConsumerState<DateBooks> {
  TextStyle get titleStyle => TextStyle(
        fontSize: 30,
        fontFamily: interfaceFontFamily ?? 'SourceHanSerif',
        fontWeight: FontWeight.bold,
        overflow: TextOverflow.ellipsis,
      );

  final pendingDeletions = <ReadingTimeDeletion>{};

  @override
  void dispose() {
    super.dispose();
    if (pendingDeletions.isNotEmpty) {
      readingTimeDao.deleteReadingTimeInScopes(pendingDeletions);
    }
  }

  @override
  Widget build(BuildContext context) {
    final statisticData = ref.watch(statisticDataProvider);

    Widget dragToDelete(Widget child, ReadingTimeDeletion deletion) {
      return StatefulBuilder(builder: (context, localSetState) {
        if (pendingDeletions.contains(deletion)) {
          return OutlinedContainer(
            margin: const EdgeInsets.only(bottom: 10),
            height: 146,
            padding: const EdgeInsets.all(8.0),
            child: Column(
              children: [
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.delete,
                          size: 30,
                        ),
                        Text(
                          L10n.of(context).statisticDeletedRecords,
                          style: TextStyle(
                              fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    FilledButton(
                        onPressed: () {
                          localSetState(() {
                            pendingDeletions.remove(deletion);
                          });
                        },
                        child: Text(L10n.of(context).commonUndo)),
                  ],
                ),
                const Spacer(),
                const Divider(),
                Row(
                  children: [
                    Icon(Icons.info_outline, size: 18),
                    Text(L10n.of(context).statisticDeletedRecordsTips),
                  ],
                ),
              ],
            ),
          );
        }
        ActionPane actionPane = ActionPane(
          motion: const StretchMotion(),
          children: [
            SlidableAction(
              onPressed: (context) {
                localSetState(() {
                  pendingDeletions.add(deletion);
                });
              },
              icon: Icons.delete,
              label: L10n.of(context).commonDelete,
              backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            ),
          ],
        );
        return Slidable(
          key: ValueKey(deletion),
          startActionPane: actionPane,
          endActionPane: actionPane,
          child: child,
        );
      });
    }

    return statisticData.when(
      data: (data) {
        final title = data.isSelectingDay
            ? data.date.toString().substring(0, 10)
            : data.mode == ChartMode.week
                ? weekOfYear(data.date)
                : data.mode == ChartMode.month
                    ? '${data.date.year}.${data.date.month}'
                    : data.mode == ChartMode.year
                        ? data.date.year.toString()
                        : L10n.of(context).statisticAllTime;

        final books = data.bookReadingTime;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 10, top: 10, right: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: titleStyle),
                ],
              ),
            ),
            if (books.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 50),
                child: StatisticsTips(),
              )
            else
              Column(
                children: [
                  HintBanner(
                    icon: const Icon(Icons.swipe_left),
                    hintKey: HintKey.statisticsSwipeToDelete,
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Text(L10n.of(context).statisticsSwipeToDeleteHint),
                  ),
                  ...books.map((bookMap) {
                    final book = bookMap.keys.first;
                    final readingTime = bookMap.values.first;
                    return dragToDelete(
                      BookStatisticItem(
                        book: book,
                        readingTime: readingTime,
                      ),
                      readingTimeDeletion(
                        bookId: book.id,
                        date: data.date,
                        mode: data.mode,
                        isSelectingDay: data.isSelectingDay,
                      ),
                    );
                  })
                ],
              ),
          ],
        );
      },
      loading: () => const Center(
        child: EinkStaticIndicator(child: CircularProgressIndicator()),
      ),
      error: (error, stack) => Center(
        child: Text('Error: $error'),
      ),
    );
  }
}

class BookStatisticItem extends StatelessWidget {
  const BookStatisticItem(
      {super.key, required this.book, required this.readingTime});

  final Book book;
  final int readingTime;
  TextStyle get bookTitleStyle => TextStyle(
        fontSize: 20,
        fontFamily: interfaceFontFamily ?? 'SourceHanSerif',
        fontWeight: FontWeight.bold,
        overflow: TextOverflow.ellipsis,
      );
  final TextStyle bookAuthorStyle = const TextStyle(
    fontSize: 12,
    color: Colors.grey,
    overflow: TextOverflow.ellipsis,
  );
  final TextStyle bookReadingTimeStyle = const TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.bold,
  );

  @override
  Widget build(BuildContext context) {
    final heroTag = 'history_list_${book.id}';
    return ReadingHistoryBookLink(
      book: book,
      heroTag: heroTag,
      child: FilledContainer(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(8.0),
        child: Row(
          children: [
            Hero(
              tag: heroTag,
              transitionOnUserGestures: true,
              createRectTween: readerCoverRectTween,
              child: BookCover(
                book: book,
                height: 130,
                width: 90,
                radius: 20,
              ),
            ),
            const SizedBox(width: 15),
            Flexible(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(book.title, style: bookTitleStyle),
                    if (book.isDeleted)
                      Text(L10n.of(context).bookDeleted,
                          style: Theme.of(context).textTheme.labelSmall),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: Text(book.author, style: bookAuthorStyle),
                        ),
                        Text(
                            // getReadingTime(context),
                            convertSeconds(readingTime),
                            textAlign: TextAlign.end,
                            style: bookReadingTimeStyle),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: EinkStaticIndicator(
                              child: LinearProgressIndicator(
                            value: book.readingPercentage.clamp(0, 1),
                            backgroundColor: Colors.grey[300],
                            valueColor: AlwaysStoppedAnimation<Color>(
                                Theme.of(context).colorScheme.primary),
                          )),
                        ),
                        const SizedBox(width: 10),
                        Text('${(book.readingPercentage * 100).toInt()} %'),
                      ],
                    ),
                  ]),
            ),
          ],
        ),
      ),
    );
  }
}
