import 'dart:io';

import 'package:flutter/services.dart';

import '../atomic_file.dart';

/// Stores authenticated ciphertext in app-private storage.
class ContentStore {
  ContentStore(this.directory);
  final Directory directory;
  static const _channel = MethodChannel('vibrograph/secure_content');

  File file(String name) => File('${directory.path}/$name.vgc');

  Future<Uint8List> _crypt(String method, String name, Uint8List bytes) async {
    final result = await _channel.invokeMethod<Uint8List>(method, {
      'name': name,
      'bytes': bytes,
    });
    if (result == null) throw StateError('Secure storage unavailable');
    return result;
  }

  Future<Uint8List> read(String name) async =>
      _crypt('open', name, await file(name).readAsBytes());

  Future<void> write(String name, List<int> bytes) async {
    final sealed = await _crypt('seal', name, Uint8List.fromList(bytes));
    await atomicWrite(file(name), sealed);
  }

}
