import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';

const diaryPhotoLimit = 5 * 1024 * 1024;

class DiaryPhotoUpload {
  const DiaryPhotoUpload(this.path, this.bytes, this.contentType);

  final String path;
  final Uint8List bytes;
  final String contentType;
}

class DiaryPhotoStore {
  DiaryPhotoStore({FirebaseFirestore? firestore, FirebaseStorage? storage})
    : _db = firestore ?? FirebaseFirestore.instance,
      _storage = storage ?? FirebaseStorage.instance;

  final FirebaseFirestore _db;
  final FirebaseStorage _storage;

  DocumentReference<Map<String, dynamic>> newEntry(String petId) =>
      _entries(petId).doc();

  CollectionReference<Map<String, dynamic>> _entries(String petId) =>
      _db.collection('pets').doc(petId).collection('medicalNotes');

  static List<String> paths(
    Map<String, dynamic> entry,
    String field,
    String petId,
    String entryId,
  ) {
    final raw = entry[field];
    if (raw is! List) return [];
    final prefix = 'diary_photos/$petId/$entryId/';
    final leaf = RegExp(r'^[A-Za-z0-9]{20}[.](jpg|png|webp)$');
    return raw
        .whereType<String>()
        .where(
          (path) =>
              path.startsWith(prefix) &&
              leaf.hasMatch(path.substring(prefix.length)),
        )
        .toSet()
        .toList();
  }

  static String? imageExtension(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length >= diaryPhotoLimit) return null;
    if (bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff) {
      return 'jpg';
    }
    if (bytes.length >= 8 &&
        const [
          137,
          80,
          78,
          71,
          13,
          10,
          26,
          10,
        ].asMap().entries.every((entry) => bytes[entry.key] == entry.value)) {
      return 'png';
    }
    if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
      return 'webp';
    }
    return null;
  }

  Future<List<DiaryPhotoUpload>> prepare(
    String petId,
    String entryId,
    List<XFile> files,
  ) async {
    if (files.length > 3) throw StateError('Choose at most three photos.');
    final uploads = <DiaryPhotoUpload>[];
    for (final file in files) {
      if (await file.length() >= diaryPhotoLimit) {
        throw StateError('Each photo must be smaller than 5 MiB.');
      }
      final bytes = await file.readAsBytes();
      final extension = imageExtension(bytes);
      if (extension == null) {
        throw StateError('Use a JPEG, PNG, or WebP photo smaller than 5 MiB.');
      }
      final id = _entries(petId).doc().id;
      uploads.add(
        DiaryPhotoUpload(
          'diary_photos/$petId/$entryId/$id.$extension',
          bytes,
          extension == 'jpg' ? 'image/jpeg' : 'image/$extension',
        ),
      );
    }
    return uploads;
  }

  Future<void> save(
    DocumentReference<Map<String, dynamic>> entry,
    Map<String, dynamic> fields,
    List<DiaryPhotoUpload> uploads,
  ) async {
    final staged = uploads.map((photo) => photo.path).toList();
    final needsUpload = await _db.runTransaction((tx) async {
      final snapshot = await tx.get(entry);
      final previous = snapshot.data();
      if (previous?['photoDeleting'] == true) {
        throw StateError('This diary entry is being deleted.');
      }
      if (previous != null && previous['pendingPhotoPaths'] == null) {
        return false;
      }
      if (previous != null &&
          !_samePaths(previous['pendingPhotoPaths'], staged)) {
        throw StateError('This draft has a different photo selection.');
      }
      tx.set(entry, {
        ...fields,
        if (!snapshot.exists) 'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'photoPaths': <String>[],
        if (staged.isNotEmpty) 'pendingPhotoPaths': staged,
      }, SetOptions(merge: true));
      return staged.isNotEmpty;
    });
    if (!needsUpload) return;

    // A retry overwrites the same reservation, including an upload that may
    // have succeeded before the client lost its connection.
    for (final photo in uploads) {
      await _storage
          .ref(photo.path)
          .putData(
            photo.bytes,
            SettableMetadata(
              contentType: photo.contentType,
              cacheControl: 'private, no-store',
            ),
          );
    }

    await _db.runTransaction((tx) async {
      final current = (await tx.get(entry)).data();
      if (current == null ||
          current['photoDeleting'] == true ||
          !_samePaths(current['pendingPhotoPaths'], staged)) {
        throw StateError('The diary entry changed before the upload finished.');
      }
      tx.update(entry, {
        'photoPaths': staged,
        'pendingPhotoPaths': FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<Uint8List?> readPhoto(String path) =>
      _storage.ref(path).getData(diaryPhotoLimit);

  Future<void> _deleteObject(String path) async {
    try {
      await _storage.ref(path).delete();
    } on FirebaseException catch (error) {
      if (error.code != 'object-not-found') rethrow;
    }
  }

  Future<void> removePhoto(String petId, String entryId, String path) async {
    final entry = _entries(petId).doc(entryId);
    final shouldDelete = await _db.runTransaction((tx) async {
      final data = (await tx.get(entry)).data();
      if (data == null || data['photoDeleting'] == true) return false;
      if (paths(data, 'pendingPhotoDeletes', petId, entryId).contains(path)) {
        return true;
      }
      if (!paths(data, 'photoPaths', petId, entryId).contains(path)) {
        return false;
      }
      tx.update(entry, {
        'photoPaths': FieldValue.arrayRemove([path]),
        'pendingPhotoDeletes': FieldValue.arrayUnion([path]),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return true;
    });
    if (!shouldDelete) return;
    await _deleteObject(path);
    await _db.runTransaction((tx) async {
      final snapshot = await tx.get(entry);
      if (snapshot.exists && snapshot.data()?['photoDeleting'] != true) {
        tx.update(entry, {
          'pendingPhotoDeletes': FieldValue.arrayRemove([path]),
        });
      }
    });
  }

  Future<void> deleteEntry(String petId, String entryId) async {
    final entry = _entries(petId).doc(entryId);
    final toDelete = await _db.runTransaction((tx) async {
      final data = (await tx.get(entry)).data();
      if (data == null) return <String>{};
      if (data['entryKind'] == 'medical') {
        throw StateError('This is not a diary entry.');
      }
      tx.update(entry, {'photoDeleting': true});
      return {
        for (final field in [
          'photoPaths',
          'pendingPhotoPaths',
          'pendingPhotoDeletes',
        ])
          ...paths(data, field, petId, entryId),
      };
    });
    for (final photo in toDelete) {
      await _deleteObject(photo);
    }
    await entry.delete();
  }
}

bool _samePaths(Object? first, List<String> second) =>
    first is List &&
    first.length == second.length &&
    second.asMap().entries.every((entry) => first[entry.key] == entry.value);
