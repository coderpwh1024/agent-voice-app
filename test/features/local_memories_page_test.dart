import 'dart:io';
import 'dart:ui' as ui;

import 'package:agent_voice_app/core/config/app_config.dart';
import 'package:agent_voice_app/core/api/voice_protocol.dart';
import 'package:agent_voice_app/core/memory/local_memory.dart';
import 'package:agent_voice_app/core/memory/local_memory_store.dart';
import 'package:agent_voice_app/core/theme/app_theme.dart';
import 'package:agent_voice_app/features/memories/local_memories_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = await rootBundle.load('assets/fonts/StudioSerif-Regular.ttf');
    await (FontLoader('StudioSerif')..addFont(Future.value(font))).load();
    final systemFont = File('/System/Library/Fonts/Hiragino Sans GB.ttc');
    final bodyFont = await systemFont.exists()
        ? ByteData.sublistView(await systemFont.readAsBytes())
        : font;
    for (final family in ['Roboto', 'Ahem']) {
      await (FontLoader(family)..addFont(Future.value(bodyFont))).load();
    }
    final icons = await rootBundle.load('fonts/MaterialIcons-Regular.otf');
    await (FontLoader('MaterialIcons')..addFont(Future.value(icons))).load();
  });
  for (final dark in [false, true]) {
    testWidgets(
      'local memory editing, confirmation and 320px layout dark=$dark',
      (tester) async {
        final folder = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('local-memory-ui-'),
        ))!;
        final store = LocalMemoryStore(directory: () async => folder);
        await tester.runAsync(() async {
          await store.save('请叫我小林，回答尽量简短。', 'profile');
          await store.save(imageReviewFirstText, 'procedure');
          await store.recordImageSelection(sourceId: newEventId(), imageId: 12);
        });
        addTearDown(() async {
          store.dispose();
          await folder.delete(recursive: true);
        });
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final capture = GlobalKey();
        Future<void> screenshot(String state) => tester.runAsync(() async {
          final image =
              await (capture.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage();
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory('build/local-memory-qa').create(recursive: true);
          await File(
            'build/local-memory-qa/${dark ? 'dark' : 'light'}-$state.png',
          ).writeAsBytes(png!.buffer.asUint8List());
          image.dispose();
        });
        final theme = AppTheme.build(dark ? Brightness.dark : Brightness.light);
        Widget page(LocalMemoryStore target) => RepaintBoundary(
          key: capture,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme.copyWith(
              appBarTheme: theme.appBarTheme.copyWith(
                titleTextStyle: theme.appBarTheme.titleTextStyle!.copyWith(
                  fontFamily: 'Roboto',
                ),
              ),
              filledButtonTheme: FilledButtonThemeData(
                style: theme.filledButtonTheme.style!.copyWith(
                  textStyle: WidgetStatePropertyAll(
                    theme.filledButtonTheme.style!.textStyle!
                        .resolve({})!
                        .copyWith(fontFamily: 'Roboto'),
                  ),
                ),
              ),
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(2)),
              child: child!,
            ),
            home: LocalMemoriesPage(
              key: ObjectKey(target),
              config: const AppConfig(
                baseUrl: 'http://localhost',
                accessToken: 'test',
                userId: '42',
              ),
              store: target,
            ),
          ),
        );
        await tester.pumpWidget(page(store));
        await tester.pumpAndSettle();
        expect(find.text('长期记忆'), findsOneWidget);
        expect(find.text('3 条已保存记忆'), findsOneWidget);
        expect(
          find.textContaining(RegExp('mem0', caseSensitive: false)),
          findsNothing,
        );
        for (final label in ['添加记忆', '记忆管理']) {
          final size = tester.getSize(find.byTooltip(label));
          expect(size.width, greaterThanOrEqualTo(48));
          expect(size.height, greaterThanOrEqualTo(48));
        }
        expect(tester.takeException(), isNull);
        await screenshot('overview');
        final scroller = find
            .descendant(
              of: find.byType(LocalMemoriesPage),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          find.text('语义记忆'),
          200,
          scrollable: scroller,
        );
        await tester.scrollUntilVisible(
          find.text('请叫我小林，回答尽量简短。'),
          400,
          scrollable: scroller,
        );
        expect(find.text('请叫我小林，回答尽量简短。'), findsOneWidget);
        final profileId = store.entries
            .singleWhere((entry) => entry.category == 'profile')
            .id;
        Finder profileAction(String label) => find.descendant(
          of: find.byKey(ValueKey(profileId)),
          matching: find.text(label),
        );
        await tester.dragUntilVisible(
          profileAction('编辑').hitTestable(),
          scroller,
          const Offset(0, -200),
        );
        await tester.pumpAndSettle();
        await screenshot('entry');
        await tester.tap(profileAction('编辑'));
        await tester.pumpAndSettle();
        await screenshot('editor');
        await tester.enterText(find.byType(TextField).last, '回答时先给结论。');
        tester.view.viewInsets = const FakeViewPadding(bottom: 280);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        expect(find.text('保存到手机').hitTestable(), findsOneWidget);
        await tester.tap(find.text('保存到手机'));
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        final file = File('${folder.path}/MEMORY.md');
        for (var attempt = 0; attempt < 50; attempt++) {
          final written = await tester.runAsync(() async {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            return (await file.readAsString()).contains('回答时先给结论。');
          });
          await tester.pump();
          if (written == true) break;
        }
        await tester.pumpAndSettle();
        expect(
          store.entries
              .singleWhere((entry) => entry.category == 'profile')
              .text,
          '回答时先给结论。',
        );
        tester.state<ScrollableState>(scroller).position.jumpTo(0);
        await tester.pump();
        await tester.scrollUntilVisible(
          profileAction('忘记'),
          200,
          scrollable: scroller,
        );
        await Scrollable.ensureVisible(
          tester.element(profileAction('忘记')),
          alignment: .5,
        );
        await tester.pumpAndSettle();
        final forget = find.ancestor(
          of: profileAction('忘记'),
          matching: find.byWidgetPredicate((widget) => widget is TextButton),
        );
        expect(
          tester.widget<TextButton>(forget).onPressed,
          isNotNull,
          reason: '落盘后应恢复操作',
        );
        await tester.tap(forget);
        await tester.pumpAndSettle();
        expect(find.text('忘记这条信息'), findsOneWidget);
        await screenshot('confirmation');
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(store.entries, hasLength(3));
        await tester.scrollUntilVisible(
          find.text('过去发生的事'),
          200,
          scrollable: scroller,
        );
        await tester.scrollUntilVisible(
          find.textContaining('发生于 '),
          200,
          scrollable: scroller,
        );
        expect(find.text('已采用 12 号图片并结束该次编辑。'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('查看来源'),
          200,
          scrollable: scroller,
        );
        await tester.ensureVisible(find.text('查看来源'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('查看来源'));
        await tester.pumpAndSettle();
        expect(find.text('记录来源'), findsOneWidget);
        expect(find.text('由互动记录自动生成'), findsOneWidget);
        expect(find.textContaining('来源时间：'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await screenshot('episode-source');
        await tester.scrollUntilVisible(
          find.text(imageReviewFirstText),
          200,
          scrollable: scroller,
        );
        expect(find.text('可反复使用的流程'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.runAsync(store.clear);
        await tester.pumpAndSettle();
        tester.state<ScrollableState>(scroller).position.jumpTo(0);
        await tester.pump();
        await tester.scrollUntilVisible(
          find.text('还没有记忆'),
          200,
          scrollable: scroller,
        );
        await screenshot('empty');
        final unreadable = LocalMemoryStore(
          directory: () async => throw const FileSystemException('unavailable'),
        );
        addTearDown(unreadable.dispose);
        await tester.pumpWidget(page(unreadable));
        await tester.pumpAndSettle();
        await tester.dragUntilVisible(
          find.text('重新读取文件').hitTestable(),
          scroller,
          const Offset(0, -200),
        );
        expect(
          tester
              .widget<IconButton>(
                find.byWidgetPredicate(
                  (widget) => widget is IconButton && widget.tooltip == '添加记忆',
                ),
              )
              .onPressed,
          isNull,
        );
        expect(tester.takeException(), isNull);
        await screenshot('read-error');
      },
    );
  }

  testWidgets('supports multiple procedures and adding a custom procedure', (
    tester,
  ) async {
    final folder = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('local-memory-proc-ui-'),
    ))!;
    final store = LocalMemoryStore(directory: () async => folder);
    await tester.runAsync(() async {
      await store.save(
        imageReviewFirstText,
        'procedure',
        procedureKey: imageReviewFirst,
        procedureDomain: 'image',
      );
      await store.save(
        '发邮件前先展示草稿。',
        'procedure',
        procedureKey: 'email_draft_first',
        procedureDomain: 'email',
      );
    });
    addTearDown(() async {
      store.dispose();
      await folder.delete(recursive: true);
    });
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(Brightness.light),
        home: LocalMemoriesPage(
          config: const AppConfig(
            baseUrl: 'http://localhost',
            accessToken: 'test',
            userId: '42',
          ),
          store: store,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2 条已保存记忆'), findsOneWidget);
    final scroller = find
        .descendant(
          of: find.byType(LocalMemoriesPage),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('发邮件前先展示草稿。'),
      200,
      scrollable: scroller,
    );
    expect(find.text('发邮件前先展示草稿。'), findsOneWidget);
    expect(find.text('· 邮件'), findsOneWidget);

    await tester.tap(find.byTooltip('添加记忆'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('常用流程').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '生成视频前先确认画幅。');
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存到手机'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(
      store.entries.where((entry) => entry.category == 'procedure'),
      hasLength(3),
    );
    expect(store.entries.any((entry) => entry.text == '生成视频前先确认画幅。'), isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets(
      'source disclosure expands without PageStorage crash and filters work dark=$dark',
      (tester) async {
        final folder = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('local-memory-source-ui-'),
        ))!;
        final now = DateTime.now().toUtc().toIso8601String();
        final entryId = newEventId();
        final episodeId = newEventId();
        final proposalId = newEventId();
        final doc = DeviceMemoryDocument(
          revision: 4,
          entries: [
            DeviceMemoryEntry(
              id: entryId,
              text: '平时喝美式不加糖，喜欢清晨散步。',
              category: 'profile',
              updatedAt: now,
              sourceId: newEventId(),
              sourceText: '记住一下，我平时喝美式都不加糖，而且周末习惯早起去公园散步。',
              threadId: 'thread-2026-1130-editorial-001',
              sourceTime: now,
              subject: '饮品习惯',
              version: 2,
            ),
            DeviceMemoryEntry(
              id: episodeId,
              text: '已采用 18 号图片并结束该次编辑。',
              category: 'episode',
              updatedAt: now,
              eventAt: now,
              sourceId: newEventId(),
              threadId: 'thread-2026-1130-image-018',
              sourceTime: now,
            ),
          ],
          pending: [
            {
              'id': proposalId,
              'action': 'update',
              'category': 'profile',
              'target_id': entryId,
              'text': '平时喝冰美式不加糖，周末习惯早起散步。',
              'source_text': '其实夏天我都喝冰美式，一样不加糖。',
              'thread_id': 'thread-2026-1130-editorial-002',
              'source_time': now,
            },
          ],
        );
        await tester.runAsync(() async {
          await File('${folder.path}/MEMORY.md').writeAsString(doc.encode());
        });
        final store = LocalMemoryStore(directory: () async => folder);
        await tester.runAsync(store.load);
        addTearDown(() async {
          store.dispose();
          await folder.delete(recursive: true);
        });
        tester.view.physicalSize = const Size(780, 1688);
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final capture = GlobalKey();
        Future<void> screenshot(String state) => tester.runAsync(() async {
          final image =
              await (capture.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory('build/local-memory-qa').create(recursive: true);
          await File(
            'build/local-memory-qa/phone-${dark ? 'dark' : 'light'}-$state.png',
          ).writeAsBytes(png!.buffer.asUint8List());
          image.dispose();
        });

        final theme = AppTheme.build(dark ? Brightness.dark : Brightness.light);
        await tester.pumpWidget(
          RepaintBoundary(
            key: capture,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme.copyWith(
                appBarTheme: theme.appBarTheme.copyWith(
                  titleTextStyle: theme.appBarTheme.titleTextStyle!.copyWith(
                    fontFamily: 'Roboto',
                  ),
                ),
                filledButtonTheme: FilledButtonThemeData(
                  style: theme.filledButtonTheme.style!.copyWith(
                    textStyle: WidgetStatePropertyAll(
                      theme.filledButtonTheme.style!.textStyle!
                          .resolve({})!
                          .copyWith(fontFamily: 'Roboto'),
                    ),
                  ),
                ),
              ),
              home: LocalMemoriesPage(
                config: const AppConfig(
                  baseUrl: 'http://localhost',
                  accessToken: 'test',
                  userId: '42',
                ),
                store: store,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await screenshot('top');

        final scroller = find
            .descendant(
              of: find.byType(LocalMemoriesPage),
              matching: find.byType(Scrollable),
            )
            .first;

        // Open settings panel and verify cleanly expandable
        await tester.tap(find.text('记忆设置'));
        await tester.pumpAndSettle();
        expect(find.text('自动整理新记忆'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await screenshot('settings-open');
        await tester.tap(find.text('记忆设置'));
        await tester.pumpAndSettle();

        // Scroll to the semantic entry with full verbatim source & expand it
        final semanticCard = find.byKey(ValueKey(entryId));
        final semanticSourceBtn = find.descendant(
          of: semanticCard,
          matching: find.text('查看来源'),
        );
        await tester.scrollUntilVisible(
          semanticSourceBtn,
          200,
          scrollable: scroller,
        );
        await tester.ensureVisible(semanticSourceBtn);
        await tester.pumpAndSettle();
        await tester.tap(semanticSourceBtn);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('原话摘录'), findsWidgets);
        expect(find.text('记住一下，我平时喝美式都不加糖，而且周末习惯早起去公园散步。'), findsOneWidget);
        expect(
          find.textContaining('thread-2026-1130-editorial-001'),
          findsOneWidget,
        );
        for (final tooltip in ['复制来源原话', '复制对话编号']) {
          final size = tester.getSize(find.byTooltip(tooltip));
          expect(size.width, greaterThanOrEqualTo(48));
          expect(size.height, greaterThanOrEqualTo(48));
        }
        await screenshot('source-expanded');

        // Scroll to the episodic entry without verbatim quote & expand it
        final episodeCard = find.byKey(ValueKey(episodeId));
        final episodeSourceBtn = find.descendant(
          of: episodeCard,
          matching: find.text('查看来源'),
        );
        await tester.scrollUntilVisible(
          episodeSourceBtn,
          200,
          scrollable: scroller,
        );
        await tester.ensureVisible(episodeSourceBtn);
        await tester.pumpAndSettle();
        await tester.tap(episodeSourceBtn);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('记录来源'), findsOneWidget);
        expect(find.text('由互动记录自动生成'), findsOneWidget);
        await screenshot('episode-source-expanded');

        // Test review confirmation dialog with structured source panel
        tester.state<ScrollableState>(scroller).position.jumpTo(0);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('查看并确认'),
          150,
          scrollable: scroller,
        );
        await tester.ensureVisible(find.text('查看并确认'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('查看并确认'));
        await tester.pumpAndSettle();
        expect(find.text('当前记忆'), findsOneWidget);
        expect(find.text('更新为'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await screenshot('review-dialog');
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        // Test layer and sub-category filter chips
        await tester.scrollUntilVisible(
          find.text('全部记忆'),
          150,
          scrollable: scroller,
        );
        await tester.tap(find.text('语义记忆').first);
        await tester.pumpAndSettle();
        expect(find.text('全部语义'), findsOneWidget);
        expect(find.text('关于你'), findsWidgets);
        expect(find.text('已采用 18 号图片并结束该次编辑。'), findsNothing);
        await tester.tap(find.text('全部记忆'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
