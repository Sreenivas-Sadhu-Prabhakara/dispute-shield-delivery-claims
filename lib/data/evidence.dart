import 'dart:io';

import 'package:image_picker/image_picker.dart';

import '../domain/claim.dart';
import '../domain/record.dart' show sha256OfBytes;

/// Why a photo could not be had. Shown to the user as it is.
class EvidenceUnavailable implements Exception {
  const EvidenceUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Where photos come from and how they are checked later. The phone in real
/// use; a fake in tests.
abstract class EvidenceSource {
  /// Opens the camera (never the gallery, whose photos could be from any
  /// day). Null if the user backed out.
  Future<PhotoRef?> takePhoto(DateTime Function() clock);

  /// Whether the file kept for [sha256] is still there and unchanged: true,
  /// false, or null when this device keeps no photos.
  Future<bool?> photoIntact(String sha256);

  /// The kept file for [sha256], for sharing, or null.
  String? pathOf(String sha256);
}

/// For a device without a camera or a folder (the web build), and for tests.
class NoEvidence implements EvidenceSource {
  const NoEvidence();
  @override
  Future<PhotoRef?> takePhoto(DateTime Function() clock) async =>
      throw const EvidenceUnavailable('This device has no camera the app can use. The claim will say "no photo".');
  @override
  Future<bool?> photoIntact(String sha256) async => null;
  @override
  String? pathOf(String sha256) => null;
}

/// The phone camera, with each photo kept in the app's own folder under the
/// SHA-256 of its bytes.
class DeviceEvidence implements EvidenceSource {
  DeviceEvidence(this.dir);

  final Directory dir;
  final ImagePicker _picker = ImagePicker();

  File _file(String sha) => File('${dir.path}/$sha.jpg');

  @override
  String? pathOf(String sha256) => _file(sha256).existsSync() ? _file(sha256).path : null;

  @override
  Future<PhotoRef?> takePhoto(DateTime Function() clock) async {
    final XFile? shot;
    try {
      shot = await _picker.pickImage(source: ImageSource.camera, maxWidth: 1600, imageQuality: 80);
    } on Exception catch (e) {
      throw EvidenceUnavailable('The camera could not be opened ($e).');
    }
    if (shot == null) return null;
    final takenAt = clock();
    try {
      final bytes = await shot.readAsBytes();
      final sha = sha256OfBytes(bytes);
      await dir.create(recursive: true);
      final f = _file(sha);
      if (!f.existsSync()) await f.writeAsBytes(bytes, flush: true);
      return PhotoRef(sha256: sha, takenAt: takenAt, path: f.path);
    } on FileSystemException catch (e) {
      throw EvidenceUnavailable('The photo could not be kept: ${e.message}.');
    }
  }

  @override
  Future<bool?> photoIntact(String sha) async {
    final f = _file(sha);
    if (!f.existsSync()) return false;
    final bytes = await f.readAsBytes();
    return sha256OfBytes(bytes) == sha;
  }
}
