import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/service/ai/tools/models/bookshelf_organize_plan.dart';
import 'package:modu_reader/service/ai/write_confirmation.dart';
import 'package:modu_reader/service/bookshelf/bookshelf_organize_service.dart';
import 'package:modu_reader/widgets/ai/write_confirmation_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeOrganizeService extends BookshelfOrganizeService {
  _FakeOrganizeService(super.ref);

  Completer<void>? gate;
  final List<BookshelfOrganizePlan> applied = [];

  @override
  Future<void> applyPlan(BookshelfOrganizePlan plan) async {
    await gate?.future;
    applied.add(plan);
  }
}

WriteConfirmationProposal _organizeProposal() => WriteConfirmationProposal(
      toolName: 'bookshelf_organize',
      plan: {
        'summary': 'Move books to new shelves',
        'groups': [
          {
            'groupId': 2,
            'createNew': false,
            'currentName': 'SciFi',
            'proposedName': 'SciFi',
            'books': [
              {'bookId': 1, 'title': 'Dune', 'author': 'Frank Herbert'},
            ],
          },
        ],
        'ungroupedBooks': [],
        'cleanupGroupIds': [],
      },
    );

WriteConfirmationProposal _tagsProposal() => WriteConfirmationProposal(
      toolName: 'apply_book_tags',
      plan: {
        'books': [
          {
            'bookId': 1,
            'bookTitle': 'Dune',
            'finalTags': [
              {'name': 'sci-fi', 'rgb': '0x33aa77'},
            ],
          },
        ],
      },
    );

Future<Future<WriteConfirmationOutcome>> _openDialog(
  WidgetTester tester, {
  required WriteConfirmationProposal proposal,
  Duration timeout = const Duration(seconds: 60),
  Future<void>? cancelled,
  List<Override> overrides = const [],
  Size size = const Size(800, 600),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  late Future<WriteConfirmationOutcome> outcome;
  await tester.pumpWidget(ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: const [
        L10n.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => ElevatedButton(
              key: const ValueKey('open-confirmation'),
              onPressed: () {
                outcome = showWriteConfirmationDialog(
                  context,
                  proposal,
                  timeout: timeout,
                  cancelled: cancelled,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('open-confirmation')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  return outcome;
}

Future<void> _settleDialog(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
  });

  testWidgets('shows the plan, countdown, deny and allow actions',
      (tester) async {
    final future = await _openDialog(
      tester,
      proposal: _organizeProposal(),
      overrides: [
        bookshelfOrganizeServiceProvider
            .overrideWith((ref) => _FakeOrganizeService(ref)),
      ],
    );
    expect(find.text('允许 Agent 整理书架？'), findsOneWidget);
    expect(find.text('Move books to new shelves'), findsOneWidget);
    expect(find.textContaining('Dune'), findsOneWidget);
    expect(find.textContaining('秒后自动忽略'), findsOneWidget);
    expect(
        find.byKey(const ValueKey('write-confirmation-deny')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('write-confirmation-allow')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('write-confirmation-deny')));
    await _settleDialog(tester);
    final outcome = await future;
    expect(outcome.decision, WriteConfirmationDecision.rejected);
    expect(outcome.applied, isFalse);
  });

  testWidgets('shows tag changes in the confirmation window', (tester) async {
    final future = await _openDialog(tester, proposal: _tagsProposal());
    expect(find.text('允许 Agent 修改标签？'), findsOneWidget);
    expect(find.textContaining('Dune'), findsOneWidget);
    expect(find.textContaining('sci-fi'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('write-confirmation-deny')));
    await _settleDialog(tester);
    final outcome = await future;
    expect(outcome.decision, WriteConfirmationDecision.rejected);
  });

  testWidgets('standalone tag changes show the global actions and names',
      (tester) async {
    final result = await _openDialog(tester,
        proposal:
            const WriteConfirmationProposal(toolName: 'apply_book_tags', plan: {
          'books': [],
          'updateTags': [
            {
              'id': 1,
              'oldName': 'Literature',
              'name': 'Fiction',
              'rgb': '0x123456'
            }
          ],
          'mergeTags': [
            {'sourceName': 'Old', 'targetName': 'New'}
          ],
          'createTags': [
            {'name': 'Travel'}
          ],
        }));
    expect(find.textContaining('Literature → Fiction'), findsOneWidget);
    expect(find.textContaining('0x123456'), findsOneWidget);
    expect(find.textContaining('Old → New'), findsOneWidget);
    expect(find.textContaining('Travel'), findsOneWidget);
    expect(find.textContaining('没有书籍标签变更'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('write-confirmation-deny')));
    await _settleDialog(tester);
    expect((await result).applied, isFalse);
  });

  testWidgets('dismissing during a delayed write cannot change its outcome',
      (tester) async {
    final gate = Completer<void>();
    late _FakeOrganizeService service;
    final future =
        await _openDialog(tester, proposal: _organizeProposal(), overrides: [
      bookshelfOrganizeServiceProvider.overrideWith(
          (ref) => service = _FakeOrganizeService(ref)..gate = gate),
    ]);
    await tester.tap(find.byKey(const ValueKey('write-confirmation-allow')));
    await tester.pump();
    await tester.tapAt(const Offset(5, 5));
    await _settleDialog(tester);
    expect(service.applied, isEmpty);
    gate.complete();
    await _settleDialog(tester);
    final result = await future;
    expect(service.applied, hasLength(1));
    expect(result.decision, WriteConfirmationDecision.allowed);
    expect(result.applied, isTrue);
  });

  testWidgets('allow applies the plan and reports success', (tester) async {
    final fake = _FakeOrganizeServiceForOverride();
    final future = await _openDialog(
      tester,
      proposal: _organizeProposal(),
      overrides: [
        bookshelfOrganizeServiceProvider.overrideWith((ref) => fake.build(ref)),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('write-confirmation-allow')));
    await _settleDialog(tester);
    final outcome = await future;
    expect(outcome.decision, WriteConfirmationDecision.allowed);
    expect(outcome.applied, isTrue);
    expect(fake.service!.applied, hasLength(1));
  });

  testWidgets('times out after the deadline without applying', (tester) async {
    final fake = _FakeOrganizeServiceForOverride();
    final future = await _openDialog(
      tester,
      proposal: _organizeProposal(),
      timeout: const Duration(seconds: 3),
      overrides: [
        bookshelfOrganizeServiceProvider.overrideWith((ref) => fake.build(ref)),
      ],
    );
    await tester.pump(const Duration(seconds: 3));
    await _settleDialog(tester);
    final outcome = await future;
    expect(outcome.decision, WriteConfirmationDecision.timeout);
    expect(outcome.applied, isFalse);
    expect(fake.service?.applied ?? const [], isEmpty);
  });

  testWidgets('cancelling closes the window and ignores the write',
      (tester) async {
    final cancelled = Completer<void>();
    final future = await _openDialog(
      tester,
      proposal: _organizeProposal(),
      cancelled: cancelled.future,
    );
    cancelled.complete();
    await _settleDialog(tester);
    final outcome = await future;
    expect(outcome.decision, WriteConfirmationDecision.ignored);
    expect(outcome.applied, isFalse);
    expect(find.text('允许 Agent 整理书架？'), findsNothing);
  });

  testWidgets('swiping down the bottom sheet ignores the write',
      (tester) async {
    final fake = _FakeOrganizeServiceForOverride();
    final future = await _openDialog(
      tester,
      proposal: _organizeProposal(),
      size: const Size(400, 800),
      overrides: [
        bookshelfOrganizeServiceProvider.overrideWith((ref) => fake.build(ref)),
      ],
    );
    expect(
        find.byKey(const ValueKey('write-confirmation-allow')), findsOneWidget);

    await tester.drag(find.text('允许 Agent 整理书架？'), const Offset(0, 400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final outcome = await future;
    expect(outcome.decision, WriteConfirmationDecision.ignored);
    expect(outcome.applied, isFalse);
    expect(fake.service?.applied ?? const [], isEmpty);
    expect(find.text('允许 Agent 整理书架？'), findsNothing);
  });
}

class _FakeOrganizeServiceForOverride {
  _FakeOrganizeServiceForOverride();

  _FakeOrganizeService? service;

  _FakeOrganizeService build(Ref ref) {
    final instance = _FakeOrganizeService(ref);
    service = instance;
    return instance;
  }
}
