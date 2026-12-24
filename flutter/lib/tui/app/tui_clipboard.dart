import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

typedef TuiProcessRunner =
    Future<ProcessResult> Function(String executable, List<String> arguments);

class TuiClipboardPaste {
  const TuiClipboardPaste({
    this.text,
    this.imageBytes,
    this.imageMimeType,
    this.files = const [],
  });

  final String? text;
  final Uint8List? imageBytes;
  final String? imageMimeType;
  final List<String> files;

  bool get isEmpty =>
      (text == null || text!.isEmpty) && imageBytes == null && files.isEmpty;
}

class TuiClipboard {
  TuiClipboard({String? operatingSystem, TuiProcessRunner? runner})
    : operatingSystem = operatingSystem ?? Platform.operatingSystem,
      runner =
          runner ??
          ((executable, arguments) =>
              Process.run(executable, arguments, stdoutEncoding: null));

  final String operatingSystem;
  final TuiProcessRunner runner;

  Future<TuiClipboardPaste> read() async {
    try {
      return switch (operatingSystem) {
        'linux' => await _readLinux(),
        'macos' => await _readMacos(),
        'windows' => await _readWindows(),
        _ => const TuiClipboardPaste(),
      };
    } catch (_) {
      return const TuiClipboardPaste();
    }
  }

  Future<TuiClipboardPaste> _readLinux() async {
    final wayland = await _readLinuxTool('wl-paste', waylandTool: true);
    if (!wayland.isEmpty) return wayland;
    return _readLinuxTool('xclip', waylandTool: false);
  }

  Future<TuiClipboardPaste> _readLinuxTool(
    String tool, {
    required bool waylandTool,
  }) async {
    final typesResult = await _run(
      tool,
      waylandTool
          ? const ['--list-types']
          : const ['-selection', 'clipboard', '-t', 'TARGETS', '-o'],
    );
    if (typesResult == null || typesResult.exitCode != 0) {
      return const TuiClipboardPaste();
    }
    final types = _stdoutText(typesResult);
    final imageTypes = const {
      'image/png',
      'image/jpeg',
      'image/webp',
      'image/gif',
      'image/bmp',
    };
    final imageType = types
        .split('\n')
        .map((line) => line.trim())
        .firstWhere(imageTypes.contains, orElse: () => '');
    if (imageType.isNotEmpty) {
      final image = await _run(
        tool,
        waylandTool
            ? ['--type', imageType]
            : ['-selection', 'clipboard', '-t', imageType, '-o'],
      );
      final bytes = image == null ? null : _stdoutBytes(image);
      if (bytes != null && bytes.isNotEmpty) {
        return TuiClipboardPaste(imageBytes: bytes, imageMimeType: imageType);
      }
    }

    if (types.contains('text/uri-list')) {
      final result = await _run(
        tool,
        waylandTool
            ? const ['--type', 'text/uri-list']
            : const ['-selection', 'clipboard', '-t', 'text/uri-list', '-o'],
      );
      final files = result == null
          ? const <String>[]
          : extractTuiFilePaths(_stdoutText(result));
      if (files.isNotEmpty) return TuiClipboardPaste(files: files);
    }

    final textResult = await _run(
      tool,
      waylandTool
          ? const ['--no-newline']
          : const ['-selection', 'clipboard', '-o'],
    );
    final text = textResult == null ? '' : _stdoutText(textResult);
    return TuiClipboardPaste(text: text.isEmpty ? null : text);
  }

  Future<TuiClipboardPaste> _readMacos() async {
    final image = await _readMacosImage();
    if (image != null) {
      return TuiClipboardPaste(imageBytes: image, imageMimeType: 'image/png');
    }
    final result = await _run('pbpaste', const []);
    final text = result == null ? '' : _stdoutText(result);
    return TuiClipboardPaste(text: text.isEmpty ? null : text);
  }

  Future<Uint8List?> _readMacosImage() async {
    final file = File(
      '${Directory.systemTemp.path}/devinorium-paste-${DateTime.now().microsecondsSinceEpoch}.png',
    );
    final result = await _run('pngpaste', [file.path]);
    if (result == null || result.exitCode != 0 || !await file.exists()) {
      return null;
    }
    try {
      final bytes = await file.readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } finally {
      if (await file.exists()) await file.delete();
    }
  }

  Future<TuiClipboardPaste> _readWindows() async {
    const script =
        r'Add-Type -AssemblyName System.Windows.Forms; Add-Type -AssemblyName System.Drawing; $image=[System.Windows.Forms.Clipboard]::GetImage(); if ($image -ne $null) { $stream=New-Object System.IO.MemoryStream; $image.Save($stream,[System.Drawing.Imaging.ImageFormat]::Png); [Convert]::ToBase64String($stream.ToArray()) }';
    final imageResult = await _run('powershell', [
      '-NoProfile',
      '-Command',
      script,
    ]);
    final encoded = imageResult == null ? '' : _stdoutText(imageResult).trim();
    if (encoded.isNotEmpty) {
      try {
        return TuiClipboardPaste(
          imageBytes: base64Decode(encoded),
          imageMimeType: 'image/png',
        );
      } catch (_) {}
    }
    final textResult = await _run('powershell', const [
      '-NoProfile',
      '-Command',
      'Get-Clipboard',
    ]);
    final text = textResult == null ? '' : _stdoutText(textResult).trimRight();
    return TuiClipboardPaste(text: text.isEmpty ? null : text);
  }

  Future<ProcessResult?> _run(String executable, List<String> arguments) async {
    try {
      return await runner(
        executable,
        arguments,
      ).timeout(const Duration(milliseconds: 1200));
    } catch (_) {
      return null;
    }
  }

  static String _stdoutText(ProcessResult result) {
    final stdout = result.stdout;
    if (stdout is String) return stdout;
    if (stdout is List<int>) return utf8.decode(stdout, allowMalformed: true);
    return '';
  }

  static Uint8List? _stdoutBytes(ProcessResult result) {
    final stdout = result.stdout;
    if (stdout is List<int>) return Uint8List.fromList(stdout);
    if (stdout is String) return Uint8List.fromList(utf8.encode(stdout));
    return null;
  }
}

List<String> extractTuiFilePaths(String pasted) {
  final files = <String>[];
  for (final rawLine in const LineSplitter().convert(pasted)) {
    var line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if ((line.startsWith('"') && line.endsWith('"')) ||
        (line.startsWith("'") && line.endsWith("'"))) {
      line = line.substring(1, line.length - 1);
    }
    if (line.startsWith('file://')) {
      final uri = Uri.tryParse(line);
      if (uri == null) continue;
      line = uri.toFilePath();
    }
    line = line.replaceAll(r'\ ', ' ');
    if (line.isNotEmpty) files.add(line);
  }
  return files;
}

Future<String> writeTuiPastedImage(
  Uint8List bytes, {
  String mimeType = 'image/png',
}) async {
  final extension = switch (mimeType) {
    'image/jpeg' => 'jpg',
    'image/webp' => 'webp',
    'image/gif' => 'gif',
    'image/bmp' => 'bmp',
    _ => 'png',
  };
  final directory = await Directory.systemTemp.createTemp('devinorium-paste-');
  final file = File('${directory.path}/pasted-image.$extension');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}
