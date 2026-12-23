import 'dart:io';

import 'package:flutter/services.dart';

Future<Directory> openStudentStorageDirectory() async {
  const channel = MethodChannel('vibrograph/library');
  final path = await channel.invokeMethod<String>('directory');
  if (path == null) throw const FileSystemException('Storage unavailable');
  return Directory('$path/student').create(recursive: true);
}
