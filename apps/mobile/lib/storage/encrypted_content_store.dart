import 'dart:io';

import 'package:flutter/services.dart';

import 'atomic_file.dart';

/// Stores authenticated ciphertext in app-private storage.
class EncryptedContentStore {
  EncryptedContentStore(this._directory);
  final Directory _directory;
  static const _channel = MethodChannel('vibrograph/secure_content');

  File _file(String name) => File('${_directory.path}/$name.vgc');

  Future<bool> exists(String name) => _file(name).exists();

  Future<Uint8List> _crypt(String method, String name, Uint8List bytes) async {
    final result = await _channel.invokeMethod<Uint8List>(method, {
      'name': name,
      'bytes': bytes,
    });
    if (result == null) throw StateError('Secure storage unavailable');
    return result;
  }

  Future<Uint8List> read(String name) async =>
      _crypt('open', name, await _file(name).readAsBytes());

  Future<void> write(String name, List<int> bytes) async {
    final sealed = await _crypt('seal', name, Uint8List.fromList(bytes));
    await atomicWrite(_file(name), sealed);
  }

  Future<void> migrate() async {
    await for (final entry in _directory.list(followLinks: false)) {
      if (entry is! File) continue;
      final name = entry.uri.pathSegments.last;
      if (RegExp(
        r'^(catalog|(?:demo|published)-[a-z0-9][a-z0-9.-]*)\.json\.part$',
      ).hasMatch(name)) {
        await entry.delete();
        continue;
      }
      if (!RegExp(
        r'^(catalog|(?:demo|published)-[a-z0-9][a-z0-9.-]*)\.json$',
      ).hasMatch(name))
        continue;
      // An interrupted migration may already have committed the ciphertext.
      // Preserve that copy if it can be authenticated.
      var committed = false;
      if (await exists(name)) {
        try {
          await read(name);
          committed = true;
        } on PlatformException {
          // Recover from the remaining original.
        }
      }
      if (!committed) await write(name, await entry.readAsBytes());
      await entry.delete();
    }
  }
}
