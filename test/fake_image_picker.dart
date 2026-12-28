import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

class FakeImagePicker extends FilePickerPlatform {
  FakeImagePicker(this.dialogVisible);
  final bool Function() dialogVisible;
  String? selectedPath;
  int calls = 0;
  bool? dialogVisibleAtInvocation;
  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    return (await pickFiles()).firstOrNull;
  }

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    calls++;
    dialogVisibleAtInvocation = dialogVisible();
    return selectedPath == null ? [] : [_PickedImage(selectedPath!)];
  }
}

final class _PickedImage extends PlatformFile {
  _PickedImage(this.filePath);
  final String filePath;
  @override
  String get name => 'selected.png';
  @override
  Uri get uri => Uri.file(filePath);
  @override
  Never get xFile => throw UnimplementedError();
  @override
  int? lengthSync() => File(filePath).lengthSync();
  @override
  Future<int?> length() => File(filePath).length();
  @override
  Future<Uint8List> readAsBytes() => File(filePath).readAsBytes();
  @override
  Stream<Uint8List> readAsByteStream() =>
      File(filePath).openRead().map(Uint8List.fromList);
}
