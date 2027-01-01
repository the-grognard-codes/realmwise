import 'dart:io';
import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realmwise/models/catalog_models.dart';
import 'package:realmwise/screens/book_editor_screen.dart';
import 'package:realmwise/services/app_controller.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fake_image_picker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => Directory.systemTemp.path,
      );

  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  for (final scenario in [
    'switched',
    'discarded',
    'during confirmation',
    'paused',
    'current',
  ]) {
    testWidgets('remove book with a $scenario editor', (tester) async {
      tester.view.physicalSize = const Size(1800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = AppController();
      final database = controller.database;
      final folder = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('editor_delete_'),
      ))!;
      final file = File('${folder.path}/cover.png');

      Future<CatalogRecord> openBook(String title) async {
        await database.open('${folder.path}/$title.db');
        await controller.imageStorage.initialize(folder.path);
        await file.writeAsBytes(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aSaoAAAAASUVORK5CYII=',
          ),
        );
        return database.saveRecord(
          CatalogRecord(
            work: BookWork(title: title),
            copies: const [UserCopy(), UserCopy()],
            images: [
              BookImage(localPath: file.path, isCover: true),
              BookImage(localPath: file.path, caption: 'Second'),
            ],
          ),
        );
      }

      Future<void> tap(Finder target) async {
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Future<void> expectEnded() async {
        expect(
          find.text(
            'This edit session has ended. Reopen the book to continue.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Bad state:'), findsNothing);
        expect(tester.takeException(), isNull);
        ScaffoldMessenger.of(tester.element(find.byType(BookEditorScreen)))
            .removeCurrentSnackBar();
        await tester.pumpAndSettle();
      }

      try {
        final original = (await tester.runAsync(() => openBook('Original')))!;
        await tester.pumpWidget(
          MaterialApp(
            // Allow the longest currency label to fit with the wide test font.
            theme: ThemeData(
              textTheme: const TextTheme(titleMedium: TextStyle(fontSize: 11)),
            ),
            home: const Scaffold(),
            initialRoute: '/editor',
            routes: {
              '/editor': (_) => BookEditorScreen(
                controller: controller,
                record: original,
                navigationRecords: [original, original, original],
                navigationIndex: 1,
              ),
            },
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.bySemanticsLabel('Product code'),
          'UNSAVED',
        );
        if (scenario == 'during confirmation') {
          await tap(find.byTooltip('Remove book'));
        }
        var active = original;
        if (scenario == 'switched' || scenario == 'during confirmation') {
          active = (await tester.runAsync(() => openBook('Replacement')))!;
          expect(active.work.id, original.work.id);
        } else if (scenario == 'discarded') {
          await controller.catalog.discardEdits();
        } else if (scenario == 'paused') {
          await controller.catalog.freezeEdits();
        }
        if (scenario == 'switched' || scenario == 'discarded') {
          for (final action in [
            'Save',
            'Next book',
            'Previous book',
            'Refresh work details',
          ]) {
            await tap(find.byTooltip(action));
            await expectEnded();
          }
          await tap(find.text('My copy'));
          for (final action in ['Add another owned copy', 'Remove this copy']) {
            await tap(find.byTooltip(action));
            await expectEnded();
          }
          await tap(find.text('Images'));
          for (final action in [
            find.text('Set cover').last,
            find.byTooltip('Remove local image').first,
            find.text('Add local images'),
          ]) {
            await tap(action);
            await expectEnded();
          }
          await tap(find.text('Work'));
        }
        if (scenario != 'during confirmation') {
          await tap(find.byTooltip('Remove book'));
        }
        await tester.tap(find.text('Remove'));
        await tester.pump();
        if (scenario == 'current') {
          for (
            var i = 0;
            i < 100 && find.byType(BookEditorScreen).evaluate().isNotEmpty;
            i++
          ) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(find.byType(BookEditorScreen), findsNothing);
          expect(await tester.runAsync(database.listRecords), isEmpty);
          expect(await tester.runAsync(file.exists), isFalse);
        } else {
          await tester.pumpAndSettle();
          if (scenario == 'paused') {
            expect(
              find.text('Catalog replacement is in progress. Try again later.'),
              findsOneWidget,
            );
          } else {
            await expectEnded();
          }
          expect(find.text('UNSAVED'), findsOneWidget);
          final stored = (await tester.runAsync(
            () => database.getRecord(active.work.id!),
          ))!;
          expect(stored.work.title, active.work.title);
          expect(stored.copies, hasLength(2));
          expect(stored.images, hasLength(2));
          expect(await tester.runAsync(file.exists), isTrue);
        }
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() async {
          await database.close();
          await folder.delete(recursive: true);
        });
        controller.dispose();
      }
    });
  }

  for (final choice in ['Choose images', 'Cancel']) {
    testWidgets('image label dialog finishes closing before $choice cleanup', (
      tester,
    ) async {
      final controller = AppController();
      final folder = (await tester.runAsync(() async {
        final folder = await Directory.systemTemp.createTemp('editor_dialog_');
        await controller.database.open('${folder.path}/catalog.db');
        return folder;
      }))!;
      final previousPicker = FilePickerPlatform.instance;
      final picker = FakeImagePicker(
        () => find.byType(AlertDialog).evaluate().isNotEmpty,
      );
      FilePickerPlatform.instance = picker;
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: BookEditorScreen(
              controller: controller,
              record: const CatalogRecord(
                work: BookWork(title: 'Image dialog fixture'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Images'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Add local images'));
        await tester.tap(find.text('Add local images'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tap(find.text(choice));
        await tester.pump();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(AlertDialog), findsNothing);
        expect(picker.calls, choice == 'Choose images' ? 1 : 0);
        if (choice == 'Choose images')
          expect(picker.dialogVisibleAtInvocation, isFalse);
      } finally {
        FilePickerPlatform.instance = previousPicker;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() async {
          await controller.database.close();
          await folder.delete(recursive: true);
        });
        controller.dispose();
        await tester.pump();
      }
    });
  }

  for (final operation in ['cover', 'remove', 'add']) {
    testWidgets('$operation then back leaves saved images unchanged', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = AppController();
      late Directory folder;
      late CatalogRecord original;
      final previousPicker = FilePickerPlatform.instance;
      final picker = FakeImagePicker(() => false);
      FilePickerPlatform.instance = picker;
      try {
        await tester.runAsync(() async {
          folder = await Directory.systemTemp.createTemp('editor_cancel_');
          await controller.database.open('${folder.path}/catalog.db');
          final a = File('${folder.path}/a_cover.png'),
              b = File('${folder.path}/b.png');
          final png = base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aSaoAAAAASUVORK5CYII=',
          );
          await a.writeAsBytes(png);
          await b.writeAsBytes(png);
          await controller.imageStorage.initialize(folder.path);
          picker.selectedPath = b.path;
          original = await controller.database.saveRecord(
            CatalogRecord(
              work: BookWork(title: 'Cancel test'),
              copies: [UserCopy()],
              images: [
                BookImage(localPath: a.path, isCover: true),
                BookImage(localPath: b.path, caption: 'Second'),
              ],
            ),
          );
        });
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => BookEditorScreen(
                        controller: controller,
                        record: original,
                      ),
                    ),
                  ),
                  child: const Text('Open editor'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open editor'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.bySemanticsLabel('Product code'),
          'UNSAVED',
        );
        await tester.tap(find.text('Images'));
        await tester.pumpAndSettle();
        if (operation == 'cover') {
          await tester.tap(find.text('Set cover').last);
        } else if (operation == 'remove') {
          await tester.tap(find.byTooltip('Remove local image').first);
        } else {
          await tester.tap(find.text('Add local images'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Choose images'));
          await tester.pumpAndSettle();
          for (
            var i = 0;
            i < 100 && find.text('Set cover').evaluate().length < 3;
            i++
          ) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump();
          }
          expect(picker.calls, 1);
          expect(find.text('Set cover'), findsNWidgets(3));
          await controller.catalog.freezeEdits();
          await tester.tap(find.text('Save'));
          await tester.pumpAndSettle();
          expect(find.byType(BookEditorScreen), findsOneWidget);
          final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
          expect(
            (snackBar.content as Text).data,
            'Catalog replacement is in progress. Try saving again.',
          );
          expect(find.text('Set cover'), findsNWidgets(3));
          await tester.tap(find.text('Work'));
          await tester.pumpAndSettle();
          expect(find.text('UNSAVED'), findsOneWidget);
          controller.catalog.unfreezeEdits();
        }
        await tester.pump();

        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        var discarded = false;
        final cleanup = controller.catalog.discardEdits().then(
          (_) => discarded = true,
        );
        for (var i = 0; i < 100 && !discarded; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 30));
        }
        expect(discarded, isTrue);
        await cleanup;
        await tester.runAsync(() async {
          final loaded = await controller.database.getRecord(original.work.id!);
          expect(
            loaded.images.map((image) => image.localPath),
            original.images.map((image) => image.localPath),
          );
          expect(loaded.cover!.localPath, original.cover!.localPath);
          for (final image in original.images) {
            expect(
              await File(image.localPath).readAsBytes(),
              base64Decode(
                'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aSaoAAAAASUVORK5CYII=',
              ),
            );
          }
          expect(
            Directory(folder.path)
                .listSync(recursive: true)
                .whereType<File>()
                .where((file) => file.path.contains('.staging')),
            isEmpty,
          );
        });
      } finally {
        FilePickerPlatform.instance = previousPicker;
        await tester.pumpWidget(const SizedBox.shrink());
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 30));
        }
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 30));
          await controller.catalog.discardEdits();
          await controller.database.close();
          controller.dispose();
          await folder.delete(recursive: true);
        });
      }
    });
  }

  testWidgets(
    'disposing the editor after Save preserves the in-flight commit',
    (tester) async {
      late AppController controller;
      late Directory folder;
      late CatalogRecord original;
      late Completer<void> entered, release;
      late Future<void> held;
      try {
        await tester.runAsync(() async {
          controller = AppController();
          entered = Completer<void>();
          release = Completer<void>();
          folder = await Directory.systemTemp.createTemp(
            'editor_save_dispose_',
          );
          await controller.database.open('${folder.path}/catalog.db');
          original = await controller.database.saveRecord(
            const CatalogRecord(
              work: BookWork(title: 'Saving', productCode: 'OLD'),
            ),
          );
          held = controller.database.withCatalogFiles(() async {
            entered.complete();
            await release.future;
          });
          await entered.future;
        });
        await tester.pumpWidget(
          MaterialApp(
            home: BookEditorScreen(controller: controller, record: original),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.bySemanticsLabel('Product code'),
          'COMMITTED',
        );
        await tester.tap(find.text('Save'));
        await tester.pump();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() async {
          release.complete();
          await held;
        });
        for (var i = 0; i < 100; i++) {
          await tester.pump();
          final loaded = await tester.runAsync(
            () => controller.database.getRecord(original.work.id!),
          );
          if (loaded!.work.productCode == 'COMMITTED') break;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        await tester.pump();
        await tester.runAsync(() async {
          expect(
            (await controller.database.getRecord(original.work.id!))
                .work
                .productCode,
            'COMMITTED',
          );
        });
        expect(tester.takeException(), isNull);
      } finally {
        if (!release.isCompleted) release.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 30));
        }
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 30));
          await controller.catalog.discardEdits();
          await controller.database.close();
          controller.dispose();
          await folder.delete(recursive: true);
        });
      }
    },
  );

  testWidgets('edits and saves Product code from the book editor', (
    tester,
  ) async {
    final controller = AppController();
    Directory? folder;

    try {
      final saved = (await tester.runAsync<CatalogRecord>(() async {
        folder = await Directory.systemTemp.createTemp('realmwise_editor_');
        final databasePath =
            '${folder!.path}${Platform.pathSeparator}catalog.db';
        await controller.database.open(databasePath);
        return controller.database.saveRecord(
          const CatalogRecord(
            work: BookWork(title: 'Product Code Test', productCode: 'OLD-1'),
          ),
        );
      }))!;

      await tester.pumpWidget(
        MaterialApp(
          home: BookEditorScreen(controller: controller, record: saved),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.bySemanticsLabel('Product code'), 'NEW-2');
      await tester.tap(find.text('Save'));
      await tester.pump();
      for (
        var attempt = 0;
        attempt < 100 &&
            find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
        attempt++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(find.byType(CircularProgressIndicator), findsNothing);

      final loaded = (await tester.runAsync(
        () => controller.database.getRecord(saved.work.id!),
      ))!;
      expect(loaded.work.productCode, 'NEW-2');
    } finally {
      await tester.runAsync(() => controller.database.close());
      controller.dispose();
      final fixtureFolder = folder;
      if (fixtureFolder != null) {
        await tester.runAsync(() => fixtureFolder.delete(recursive: true));
      }
    }
  });

  testWidgets('frozen save keeps the editor open for a later retry', (
    tester,
  ) async {
    final controller = AppController();
    Directory? folder;
    try {
      final saved = (await tester.runAsync<CatalogRecord>(() async {
        folder = await Directory.systemTemp.createTemp('editor_frozen_save_');
        await controller.database.open(
          '${folder!.path}${Platform.pathSeparator}catalog.db',
        );
        return controller.database.saveRecord(
          const CatalogRecord(
            work: BookWork(title: 'Frozen save', productCode: 'OLD'),
          ),
        );
      }))!;
      await tester.pumpWidget(
        MaterialApp(
          home: BookEditorScreen(controller: controller, record: saved),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(find.bySemanticsLabel('Product code'), 'NEW');
      await controller.catalog.freezeEdits();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.byType(BookEditorScreen), findsOneWidget);
      final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(
        (snackBar.content as Text).data,
        'Catalog replacement is in progress. Try saving again.',
      );
      expect(find.textContaining('Bad state:'), findsNothing);
      expect(find.text('NEW'), findsOneWidget);
      expect(
        (await tester.runAsync(
          () => controller.database.getRecord(saved.work.id!),
        ))!.work.productCode,
        'OLD',
      );

      controller.catalog.unfreezeEdits();
      await tester.tap(find.text('Save'));
      await tester.pump();
      for (
        var attempt = 0;
        attempt < 100 &&
            find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
        attempt++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(
        (await tester.runAsync(
          () => controller.database.getRecord(saved.work.id!),
        ))!.work.productCode,
        'NEW',
      );
    } finally {
      controller.catalog.unfreezeEdits();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => controller.database.close());
      controller.dispose();
      final fixtureFolder = folder;
      if (fixtureFolder != null) {
        await tester.runAsync(() => fixtureFolder.delete(recursive: true));
      }
    }
  });
  for (final action in ['save', 'next', 'untouched next', 'discarded next']) {
    testWidgets('stale editor refuses $action and keeps the current values', (
      tester,
    ) async {
      final controller = AppController();
      Directory? folder;
      try {
        final saved = (await tester.runAsync<CatalogRecord>(() async {
          folder = await Directory.systemTemp.createTemp(
            'editor_changed_save_',
          );
          await controller.database.open('${folder!.path}/catalog.db');
          return controller.database.saveRecord(
            const CatalogRecord(
              work: BookWork(title: 'Changed catalog', productCode: 'OLD'),
            ),
          );
        }))!;
        await tester.pumpWidget(
          MaterialApp(
            home: BookEditorScreen(
              controller: controller,
              record: saved,
              navigationRecords: [
                saved,
                saved.copyWith(work: saved.work.copyWith(title: 'Next work')),
              ],
              navigationIndex: 0,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        final edited = action == 'save' || action == 'next';
        if (edited) {
          await tester.enterText(
            find.bySemanticsLabel('Product code'),
            'UNSAVED',
          );
        }
        final discarded = action == 'discarded next';
        await tester.runAsync(() async {
          if (discarded) await controller.catalog.discardEdits();
          await controller.database.open('${folder!.path}/other.db');
          final replacement = await controller.database.saveRecord(
            const CatalogRecord(work: BookWork(title: 'Replacement')),
          );
          expect(replacement.work.id, saved.work.id);
        });
        await tester.tap(
          action == 'save' ? find.text('Save') : find.byTooltip('Next book'),
        );
        await tester.pumpAndSettle();

        expect(find.byType(BookEditorScreen), findsOneWidget);
        final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
        expect(
          (snackBar.content as Text).data,
          'This edit session has ended. Reopen the book to continue.',
        );
        expect(find.textContaining('Bad state:'), findsNothing);
        expect(find.text(edited ? 'UNSAVED' : 'OLD'), findsOneWidget);
        expect(find.text('Next work'), findsNothing);
        final records = await tester.runAsync(
          () => controller.database.listRecords(),
        );
        expect(records!.single.work.title, 'Replacement');
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() => controller.database.close());
        controller.dispose();
        final fixtureFolder = folder;
        if (fixtureFolder != null) {
          await tester.runAsync(() => fixtureFolder.delete(recursive: true));
        }
      }
    });
  }
}
