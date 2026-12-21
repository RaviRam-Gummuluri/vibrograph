import 'dart:io';

Future<void> atomicWrite(File file, List<int> bytes) async {
  final staging = await file.parent.createTemp('.write-');
  try {
    final temporary = File('${staging.path}/content');
    await temporary.writeAsBytes(bytes, flush: true);
    await temporary.rename(file.path);
  } finally {
    await staging.delete(recursive: true);
  }
}
