import 'dart:io';

/// Deletes the app's temporary copy of a photo. A photo chosen from the gallery stays in the gallery.
Future<void> deleteCopy(String path) async {
  try {
    await File(path).delete();
  } on FileSystemException {
    // already gone
  }
}
