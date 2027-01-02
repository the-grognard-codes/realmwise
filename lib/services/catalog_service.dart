import 'dart:io';

import 'package:path/path.dart' as p;

import '../data/database_service.dart';
import '../models/catalog_models.dart';
import 'image_storage_service.dart';
import 'diagnostic_logging.dart';

/// Coordinates database records with their local image files.
class CatalogService {
  CatalogService({required this.database, required this.images});
  final DatabaseService database;
  final ImageStorageService images;

  Future<List<CatalogRecord>> listRecords() => database.listRecords();
  Future<CatalogRecord?> findByIsbn(String isbn) => database.findByIsbn(isbn);
  Future<List<String>> allTags() => database.allTags();
  Future<List<String>> suggestions(String field, String text) =>
      database.suggestions(field, text);

  final Set<CatalogEditSession> _edits = {};
  bool _editsFrozen = false;

  bool _isCurrentGeneration(int generation) =>
      database.isOpen && database.catalogGeneration == generation;

  bool _rehydrationMayContinue(int generation) =>
      !_editsFrozen && _isCurrentGeneration(generation);

  CatalogEditSession beginEditing(CatalogRecord record) {
    final edit = CatalogEditSession._(this, record);
    _edits.add(edit);
    if (_editsFrozen) edit._freeze();
    return edit;
  }

  /// Prevents new saves and waits for every already queued edit to finish.
  Future<void> freezeEdits() async {
    _editsFrozen = true;
    await Future.wait(_edits.toList().map((edit) => edit.freeze()));
  }

  void unfreezeEdits() {
    _editsFrozen = false;
    for (final edit in _edits.toList()) {
      edit.unfreeze();
    }
  }

  Future<void> discardEdits() async {
    await Future.wait(_edits.toList().map((edit) => edit.discard()));
  }

  Future<void> cleanupAbandonedEdits() => images.cleanupAbandonedEdits();

  Future<CatalogRecord> save(CatalogRecord draft) async {
    final edit = beginEditing(draft);
    try {
      return await edit.save();
    } finally {
      await edit.discard();
    }
  }

  /// Restores local files omitted from portable bundles while retaining image
  /// metadata and any user-owned local-only images.
  Future<bool> rehydrateMissingImages() async {
    final generation = database.catalogGeneration;
    var changed = false;
    if (!_rehydrationMayContinue(generation)) return changed;
    for (final record in await database.listRecords()) {
      if (!_rehydrationMayContinue(generation)) return changed;
      final edit = beginEditing(record);
      var recordChanged = false;
      final restored = <BookImage>[];
      try {
        for (final image in record.images) {
          if (!_rehydrationMayContinue(generation)) return changed;
          final localPath = image.localPath.trim();
          final remoteUrl = image.remoteUrl.trim().isNotEmpty
              ? image.remoteUrl.trim()
              : (image.isCover ? record.work.remoteCoverUrl.trim() : '');
          if ((localPath.isNotEmpty && await File(localPath).exists()) ||
              image.sourceType != ImageSourceType.remoteCache ||
              remoteUrl.isEmpty) {
            restored.add(image);
            continue;
          }
          try {
            final directory = await edit._directory();
            // File checks and staging can yield to a freeze or catalog switch.
            if (!_rehydrationMayContinue(generation)) return changed;
            final downloaded = await images.stageRemoteCover(
              directory: directory,
              work: record.work,
              remoteUrl: remoteUrl,
            );
            restored.add(
              downloaded.copyWith(
                remoteUrl: image.remoteUrl.trim().isNotEmpty
                    ? image.remoteUrl
                    : downloaded.remoteUrl,
                caption: image.caption,
                isCover: image.isCover,
                sortOrder: image.sortOrder,
              ),
            );
            recordChanged = true;
          } on CatalogEditPausedException {
            return changed;
          } on Exception {
            // A network outage must not make restoring the catalog fail.
            restored.add(image);
          }
        }
        if (recordChanged) {
          if (!_rehydrationMayContinue(generation)) return changed;
          edit.update(record.copyWith(images: restored));
          try {
            await edit.save();
            changed = true;
          } on CatalogEditPausedException {
            return changed;
          } on Exception {
            // A cover is optional; its failed save must not undo a replacement.
            // Unlike optional downloads in save(), save-time Errors propagate.
            // save() already logs the failure. Only continue in this catalog.
            if (!_rehydrationMayContinue(generation)) return changed;
          }
        }
      } on CatalogChangedError {
        // Rehydration ending must not roll back an installed replacement.
        return changed;
      } finally {
        await edit.discard();
      }
    }
    return changed;
  }
}

class CatalogEditEndedError extends StateError {
  CatalogEditEndedError([super.message = 'This edit session has ended.']);
}

/// An edit's original catalog was closed or replaced.
class CatalogChangedError extends CatalogEditEndedError {
  CatalogChangedError()
    : super('The catalog changed; reopen the record before saving.');
}

/// Retryable refusal while catalog replacement temporarily pauses edits.
class CatalogEditPausedException implements Exception {
  const CatalogEditPausedException();

  String get message => 'Catalog replacement is in progress. Try saving again.';

  @override
  String toString() => message;
}

/// Visit-scoped draft. Save publishes the draft. Delete removes the stored work.
class CatalogEditSession {
  CatalogEditSession._(this.catalog, CatalogRecord record)
    : _record = record.copyWith(
        copies: List.unmodifiable(record.copies),
        images: List.unmodifiable(record.images),
      ),
      _generation = catalog.database.catalogGeneration;
  final CatalogService catalog;
  final int _generation;
  CatalogRecord _record;
  CatalogRecord get record => _record;
  Future<Directory>? _staging;
  Future<void> _tail = Future.value();
  bool _closed = false;
  bool _discardRequested = false;
  bool _frozen = false;
  Future<void>? _discardFuture;

  /// Navigation must validate even an untouched draft before leaving it.
  void checkCurrent() {
    if (_discardRequested) throw CatalogEditEndedError();
    _check();
  }

  void _check() {
    if (_closed) throw CatalogEditEndedError();
    if (!catalog._isCurrentGeneration(_generation)) throw CatalogChangedError();
  }

  void update(CatalogRecord value) {
    _check();
    if (value.work.id != _record.work.id)
      throw ArgumentError('An edit session belongs to one work.');
    _record = value.copyWith(
      copies: List.unmodifiable(value.copies),
      images: List.unmodifiable(value.images),
    );
  }

  Future<T> _run<T>(Future<T> Function() action) {
    if (_discardRequested || _closed)
      return Future.error(CatalogEditEndedError());
    if (_frozen) return Future.error(const CatalogEditPausedException());
    final result = _tail.then((_) {
      _check();
      return action();
    });
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<Directory> _directory() =>
      _staging ??= catalog.images.createEditStaging();

  Future<void> addFile(String sourcePath, {required String label}) =>
      _run(() async {
        final image = await catalog.images.stageFile(
          directory: await _directory(),
          work: record.work,
          sourcePath: sourcePath,
          label: label,
          cover: record.images.isEmpty,
        );
        _check();
        update(record.copyWith(images: [...record.images, image]));
      });

  Future<void> _downloadCover() async {
    if (record.images.isNotEmpty || record.work.remoteCoverUrl.trim().isEmpty)
      return;
    final image = await catalog.images.stageRemoteCover(
      directory: await _directory(),
      work: record.work,
      remoteUrl: record.work.remoteCoverUrl,
    );
    _check();
    if (record.images.isEmpty) update(record.copyWith(images: [image]));
  }

  Future<void> addRemoteCover() => _run(_downloadCover);

  void setCover(int index) {
    _check();
    if (index < 0 || index >= record.images.length)
      throw RangeError.index(index, record.images);
    update(
      record.copyWith(
        images: List.generate(
          record.images.length,
          (i) => record.images[i].copyWith(isCover: i == index),
        ),
      ),
    );
  }

  void removeImage(int index) {
    _check();
    final images = [...record.images]..removeAt(index);
    update(record.copyWith(images: normalizeBookImages(images)));
  }

  Future<void> delete() => _run(() async {
    final database = catalog.database;
    final images = catalog.images;
    try {
      await database.withCatalogFiles(() async {
        _check();
        if (record.work.id == null) return;
        final stored = await database.getRecord(record.work.id!);
        _check();
        await database.deleteRecord(record.work.id!);
        for (final image in stored.images) {
          if (images.isManagedImage(image.localPath) &&
              !await database.referencesImage(image.localPath)) {
            await images.deleteImage(image);
          }
        }
      });
    } on Object catch (error) {
      DiagnosticDiagnostics.emit(
        DiagnosticSeverity.error,
        'catalog.delete.error',
        {
          'operation': 'delete',
          'outcome': 'failed',
          'errorClass': error.runtimeType.toString(),
        },
      );
      rethrow;
    }
    _closed = true;
    await _cleanup();
    catalog._edits.remove(this);
  });

  Future<CatalogRecord> save() async {
    try {
      return await _run(() async {
        // Network work touches staging only; an offline cover must not block export.
        try {
          await _downloadCover();
        } on Object {
          _check(); // Cover downloads are optional while the session remains valid.
        }
        return catalog.database.withCatalogFiles(_publishAndCommit);
      });
    } on Object catch (error) {
      DiagnosticDiagnostics.emit(
        DiagnosticSeverity.error,
        'catalog.save.error',
        {
          'operation': 'save',
          'outcome': 'failed',
          'errorClass': error.runtimeType.toString(),
        },
      );
      rethrow;
    }
  }

  Future<CatalogRecord> _publishAndCommit() async {
    _check();
    final originals = record.work.id == null
        ? const <BookImage>[]
        : (await catalog.database.getRecord(record.work.id!)).images;
    final published = <String, String>{};
    late CatalogRecord saved;
    try {
      final images = await _publishImages(originals, published);
      _check();
      saved = await catalog.database.saveRecord(
        record.copyWith(images: images),
      );
    } on Object {
      await _rollbackPublication(published);
      rethrow;
    }
    _record = saved;
    _closed = true;
    final retained = saved.images.map((image) => image.localPath).toSet();
    for (final original in originals) {
      if (original.localPath.isEmpty || retained.contains(original.localPath))
        continue;
      try {
        if (catalog.images.isManagedImage(original.localPath) &&
            !await catalog.database.referencesImage(original.localPath)) {
          await catalog.images.deleteImage(original);
        }
      } on Object catch (error) {
        _cleanupFailure(error);
      }
    }
    await _cleanup();
    catalog._edits.remove(this);
    DiagnosticDiagnostics.emit(
      DiagnosticSeverity.debug,
      'catalog.save.success',
      const {'operation': 'save', 'outcome': 'success'},
    );
    return saved;
  }

  Future<List<BookImage>> _publishImages(
    List<BookImage> originals,
    Map<String, String> published,
  ) async {
    final images = <BookImage>[];
    for (var image in normalizeBookImages(record.images)) {
      final staging = _staging == null ? null : await _staging!;
      var staged = staging != null && p.isWithin(staging.path, image.localPath);
      final original = originals
          .where((old) => old.localPath == image.localPath)
          .firstOrNull;
      if (!staged &&
          original != null &&
          original.isCover != image.isCover &&
          await File(image.localPath).exists()) {
        final copy = await catalog.images.stageFile(
          directory: await _directory(),
          work: record.work,
          sourcePath: image.localPath,
          label: image.caption,
          cover: image.isCover,
        );
        image = image.copyWith(localPath: copy.localPath);
        staged = true;
      }
      if (staged) {
        final stagedPath = image.localPath;
        image = await catalog.images.publishStagedImage(image, record.work);
        published[image.localPath] = stagedPath;
      }
      images.add(image);
    }
    return images;
  }

  Future<void> _rollbackPublication(Map<String, String> published) async {
    for (final file in published.entries) {
      try {
        await catalog.images.rollbackPublishedImage(file.key, file.value);
      } on Object catch (error) {
        _cleanupFailure(
          error,
        ); // Continue restoring other files; retain the primary error.
      }
    }
  }

  Future<void> discard() => _discardFuture ??= _discard();

  void _freeze() => _frozen = true;

  Future<void> freeze() async {
    _freeze();
    await _tail;
  }

  void unfreeze() {
    if (!_discardRequested && !_closed) _frozen = false;
  }

  Future<void> _discard() async {
    _discardRequested = true;
    await _tail;
    _closed = true;
    await _cleanup();
    catalog._edits.remove(this);
  }

  Future<void> _cleanup() async {
    if (_staging == null) return;
    try {
      final folder = await _staging!;
      await catalog.images.discardEditStaging(folder);
    } on Object catch (error) {
      _cleanupFailure(error);
    }
  }

  void _cleanupFailure(Object error) => DiagnosticDiagnostics.emit(
    DiagnosticSeverity.warning,
    'catalog.edit.cleanup.error',
    {'operation': 'edit_cleanup', 'errorClass': error.runtimeType.toString()},
  );
}
