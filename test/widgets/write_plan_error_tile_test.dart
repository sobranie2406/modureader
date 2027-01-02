import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/utils/ai_reasoning_parser.dart';
import 'package:modu_reader/widgets/ai/tool_tiles/apply_book_tags_step_tile.dart';
import 'package:modu_reader/widgets/ai/tool_tiles/organize_bookshelf_step_tile.dart';

Widget _host(Widget child) => ProviderScope(
      child: MaterialApp(
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Scaffold(body: SingleChildScrollView(child: child))),
    );

void main() {
  group('write plan tiles show the tool failure reason', () {
    testWidgets('organize tile renders the error envelope message',
        (tester) async {
      final output = jsonEncode({
        'status': 'error',
        'name': 'bookshelf_organize',
        'message':
            'Invalid argument(s): Each book ID must appear in only one target group or ungrouped list.',
      });
      await tester.pumpWidget(_host(OrganizeBookshelfStepTile(
        step: ParsedToolStep(
          name: 'bookshelf_organize',
          status: 'failed',
          output: output,
        ),
      )));
      await tester.pumpAndSettle();

      expect(find.textContaining('Each book ID must appear in only one'),
          findsOneWidget);
      expect(find.textContaining('无法解析计划'), findsNothing);
    });

    testWidgets('tag tile renders the error envelope message', (tester) async {
      final output = jsonEncode({
        'status': 'error',
        'name': 'apply_book_tags',
        'message': 'Invalid argument(s): Unknown book IDs: 99',
      });
      await tester.pumpWidget(_host(ApplyBookTagsStepTile(
        step: ParsedToolStep(
          name: 'apply_book_tags',
          status: 'failed',
          output: output,
        ),
      )));
      await tester.pumpAndSettle();

      expect(find.textContaining('Unknown book IDs: 99'), findsOneWidget);
      expect(find.textContaining('无法解析计划'), findsNothing);
    });

    testWidgets('a plain text tool failure keeps the reason visible',
        (tester) async {
      await tester.pumpWidget(_host(ApplyBookTagsStepTile(
        step: ParsedToolStep(
          name: 'apply_book_tags',
          status: 'failed',
          output: 'Error: Invalid argument(s): missing bookId',
        ),
      )));
      await tester.pumpAndSettle();

      expect(find.textContaining('missing bookId'), findsOneWidget);
      expect(find.textContaining('无法解析计划'), findsNothing);
    });

    testWidgets('a successful plan still renders the plan', (tester) async {
      final output = jsonEncode({
        'status': 'ok',
        'name': 'bookshelf_organize',
        'data': {
          'requiresConfirmation': true,
          'plan': {
            'summary': 'Group the shelf.',
            'groups': <Map<String, dynamic>>[],
            'ungroupedBooks': <Map<String, dynamic>>[],
            'cleanupGroupIds': <int>[],
          },
        },
      });
      await tester.pumpWidget(_host(OrganizeBookshelfStepTile(
        step: ParsedToolStep(
          name: 'bookshelf_organize',
          status: 'success',
          output: output,
        ),
      )));
      await tester.pumpAndSettle();

      expect(find.textContaining('无法解析计划'), findsNothing);
      expect(find.textContaining('Group the shelf.'), findsOneWidget);
    });
  });
}
