import '../theme/pawlink_style.dart';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/care_history_store.dart';
import '../services/diary_photo_store.dart';
import 'diary_photo_view.dart';

class MedicalNoteDetailsScreen extends StatefulWidget {
  const MedicalNoteDetailsScreen({
    super.key,
    required this.petId,
    required this.noteId,
    this.isMedical = false,
  });

  final String petId;
  final String noteId;
  final bool isMedical;

  @override
  State<MedicalNoteDetailsScreen> createState() =>
      _MedicalNoteDetailsScreenState();
}

class _MedicalNoteDetailsScreenState extends State<MedicalNoteDetailsScreen> {
  static const green = PawLinkStyle.midnight;
  late final _entry = FirebaseFirestore.instance
      .collection('pets')
      .doc(widget.petId)
      .collection('medicalNotes')
      .doc(widget.noteId)
      .snapshots();
  late final _store = DiaryPhotoStore();
  bool _busy = false;
  String? _error;

  Future<void> _confirmAndRun({
    required String title,
    required String message,
    required String action,
    required Future<void> Function() operation,
    bool close = false,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      await operation();
      if (mounted && close) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Cleanup did not finish. Please retry.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _deleteEntry() => _confirmAndRun(
    title: 'Delete diary entry?',
    message: 'This removes the entry and its private photos.',
    action: 'Delete entry',
    operation: () => _store.deleteEntry(widget.petId, widget.noteId),
    close: true,
  );

  void _removePhoto(String path) => _confirmAndRun(
    title: 'Remove photo?',
    message: 'This permanently removes the photo from this diary entry.',
    action: 'Remove photo',
    operation: () => _store.removePhoto(widget.petId, widget.noteId, path),
  );

  List<String> _paths(Map<String, dynamic> entry, String field) =>
      DiaryPhotoStore.paths(entry, field, widget.petId, widget.noteId);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PawLinkStyle.ivory,
      appBar: AppBar(
        backgroundColor: widget.isMedical
            ? PawLinkStyle.blue
            : PawLinkStyle.lavender,
        centerTitle: true,
        title: Text(widget.isMedical ? 'Medical Note' : 'Diary Details'),
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _entry,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text('Unable to load entry.'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator(color: green));
          }
          final data = snapshot.data!.data();
          if (data == null) {
            return const Center(child: Text('Entry not found.'));
          }
          final diary = !isMedicalNote(data);
          final deleting = data['photoDeleting'] == true;
          final published = diary && !deleting
              ? _paths(data, 'photoPaths')
              : <String>[];
          final pendingRemoval = diary && !deleting
              ? _paths(data, 'pendingPhotoDeletes')
              : <String>[];
          final date = (data['entryDate'] as Timestamp?)?.toDate();
          final locale = MaterialLocalizations.of(context);
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Card(
                margin: EdgeInsets.zero,
                color: diary ? PawLinkStyle.lavender : PawLinkStyle.blue,
                child: Padding(
                  padding: const EdgeInsets.all(PawLinkStyle.inset),
                  child: Text(
                    (data['title'] ?? '').toString(),
                    style: PawLinkStyle.appHeadline,
                  ),
                ),
              ),
              if (date != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 16),
                  child: Text(
                    '${locale.formatFullDate(date)} • ${TimeOfDay.fromDateTime(date).format(context)}',
                  ),
                ),
              if (diary) DiaryObservationTags(entry: data),
              const SizedBox(height: 16),
              Text(
                diary ? 'Observation Notes' : 'Medical Notes',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Card(
                color: Colors.white,
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Text((data['notes'] ?? '').toString()),
                ),
              ),
              if (diary) ...[
                const SizedBox(height: 16),
                if (_busy) const LinearProgressIndicator(),
                if (_error case final error?) Text(error),
                if (deleting)
                  const Text(
                    'Entry deletion is unfinished. Retry to complete cleanup.',
                  )
                else if (_paths(data, 'pendingPhotoPaths').isNotEmpty)
                  const Text(
                    'Photo upload is unfinished. Delete this draft if you cannot retry from the original form.',
                  ),
                if (published.isNotEmpty) ...[
                  Text(
                    'Private Photos',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      for (final path in published)
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            DiaryPhotoView(
                              key: ValueKey(path),
                              path: path,
                              size: 128,
                            ),
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _removePhoto(path),
                              child: const Text('Remove photo'),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
                if (pendingRemoval.isNotEmpty)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _confirmAndRun(
                            title: 'Retry photo cleanup?',
                            message: 'Finish removing the selected photos.',
                            action: 'Retry cleanup',
                            operation: () async {
                              for (final path in pendingRemoval) {
                                await _store.removePhoto(
                                  widget.petId,
                                  widget.noteId,
                                  path,
                                );
                              }
                            },
                          ),
                    child: const Text('Retry photo cleanup'),
                  ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _deleteEntry,
                  icon: const Icon(Icons.delete_outline),
                  label: Text(
                    deleting ? 'Retry entry deletion' : 'Delete diary entry',
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
