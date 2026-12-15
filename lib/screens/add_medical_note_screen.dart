import '../theme/pawlink_style.dart';

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../services/diary_photo_store.dart';

class AddMedicalNoteScreen extends StatefulWidget {
  final String petId;
  final bool isMedical;

  const AddMedicalNoteScreen({
    super.key,
    required this.petId,
    this.isMedical = false,
  });

  @override
  State<AddMedicalNoteScreen> createState() =>
      _AddMedicalNoteScreenState();
}

class _AddMedicalNoteScreenState
    extends State<AddMedicalNoteScreen> {
  static const green = PawLinkStyle.midnight;
  static const lightGreen = PawLinkStyle.lavender;

  final _formKey = GlobalKey<FormState>();
  final ImagePicker _picker = ImagePicker();

  final titleController = TextEditingController();
  final notesController = TextEditingController();
  final moodController = TextEditingController();
  final appetiteController = TextEditingController();
  final activityController = TextEditingController();

  DateTime selectedDate = DateTime.now();
  late TimeOfDay selectedTime;

  final List<XFile> selectedPhotos = [];
  bool isPickingPhoto = false;
  bool isSaving = false;
  DocumentReference<Map<String, dynamic>>? _draft;
  List<DiaryPhotoUpload>? _uploads;
  bool get _selectionLocked => isSaving || _uploads != null;

  @override
void initState() {
  super.initState();
  selectedTime = TimeOfDay.now();
}

  @override
  void dispose() {
    titleController.dispose();
    notesController.dispose();
  moodController.dispose();
  appetiteController.dispose();
  activityController.dispose();
    super.dispose();
  }

  String formatDate(DateTime date) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];

    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  Future<void> selectDate() async {
    final now = DateTime.now();

    final picked = await showDatePicker(
      context: context,
      initialDate: selectedDate,
      firstDate: DateTime(2000),
      lastDate: now,
    );

    if (picked != null && mounted) {
      setState(() {
        selectedDate = picked;
      });
    }
  }

  Future<void> selectTime() async {
  final picked = await showTimePicker(
    context: context,
    initialTime: selectedTime,
  );

  if (picked != null && mounted) {
    setState(() {
      selectedTime = picked;
    });
  }
}

String formatTime() {
  final hour = selectedTime.hourOfPeriod == 0
      ? 12
      : selectedTime.hourOfPeriod;

  final minute = selectedTime.minute.toString().padLeft(2, '0');
  final period = selectedTime.period == DayPeriod.am ? 'AM' : 'PM';

  return '$hour:$minute $period';
}

  void showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> takePhoto() async {
    if (_selectionLocked || isPickingPhoto || selectedPhotos.length >= 3) {
      showMessage('Maximum 3 photos per diary entry.');
      return;
    }

    setState(() => isPickingPhoto = true);

    try {
      final photo = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 75,
        maxWidth: 1600,
      );

      if (!mounted) return;

      if (photo != null) {
        setState(() {
          selectedPhotos.add(photo);
        });
      }
    } catch (e) {
      showMessage('Unable to open camera: $e');
    } finally {
      if (mounted) {
        setState(() => isPickingPhoto = false);
      }
    }
  }

  Future<void> chooseFromGallery() async {
    if (_selectionLocked || isPickingPhoto || selectedPhotos.length >= 3) {
      showMessage('Maximum 3 photos per diary entry.');
      return;
    }

    setState(() => isPickingPhoto = true);

    try {
      final photos = await _picker.pickMultiImage(
        imageQuality: 75,
        maxWidth: 1600,
      );

      if (!mounted) return;

      final remainingSlots = 3 - selectedPhotos.length;

      setState(() {
        selectedPhotos.addAll(
          photos.take(remainingSlots),
        );
      });

      if (photos.length > remainingSlots) {
        showMessage('Only 3 photos are allowed per entry.');
      }
    } catch (e) {
      showMessage('Unable to open gallery: $e');
    } finally {
      if (mounted) {
        setState(() => isPickingPhoto = false);
      }
    }
  }

  void showPhotoOptions() {
    if (_selectionLocked || isPickingPhoto) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(24),
        ),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Add Photos',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 20),
                ListTile(
                  leading: const Icon(
                    Icons.camera_alt_outlined,
                    color: green,
                  ),
                  title: const Text('Take Photo'),
                  subtitle: const Text('Use your phone camera'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    takePhoto();
                  },
                ),
                ListTile(
                  leading: const Icon(
                    Icons.photo_library_outlined,
                    color: green,
                  ),
                  title: const Text('Choose from Gallery'),
                  subtitle: const Text('Select existing photos'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    chooseFromGallery();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  
  Future<void> saveDiaryEntry() async {
    if (isSaving || isPickingPhoto || !_formKey.currentState!.validate()) return;
    final entryDateTime = DateTime(
      selectedDate.year, selectedDate.month, selectedDate.day,
      selectedTime.hour, selectedTime.minute,
    );
    if (entryDateTime.isAfter(DateTime.now())) {
      showMessage('The entry date and time cannot be in the future.');
      return;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      showMessage('Please log in again.');
      return;
    }

    setState(() => isSaving = true);
    final store = DiaryPhotoStore();
    try {
      final entry = _draft ??= store.newEntry(widget.petId);
      final photos = widget.isMedical ? <XFile>[] : selectedPhotos;
      final uploads = _uploads ?? await store.prepare(widget.petId, entry.id, photos);
      if (uploads.isNotEmpty) _uploads = uploads;
      await store.save(entry, {
        'title': titleController.text.trim(),
        'entryKind': widget.isMedical ? 'medical' : 'diary',
        if (!widget.isMedical && moodController.text.trim().isNotEmpty)
          'mood': moodController.text.trim(),
        if (!widget.isMedical && appetiteController.text.trim().isNotEmpty)
          'appetite': appetiteController.text.trim(),
        if (!widget.isMedical && activityController.text.trim().isNotEmpty)
          'activity': activityController.text.trim(),
        'entryDate': Timestamp.fromDate(entryDateTime),
        'notes': notesController.text.trim(),
        'ownerId': user.uid,
      }, uploads);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.isMedical ? 'Medical note saved.' : 'Diary entry saved.')),
      );
      Navigator.pop(context);
    } on StateError catch (error) {
      showMessage(error.message.toString());
    } catch (_) {
      showMessage(_uploads == null
          ? 'Unable to save the entry. Please try again.'
          : 'Upload did not finish. Your selections are still here. Tap Save to retry.');
    } finally {
      if (mounted) setState(() => isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(canPop: !isSaving, child: Scaffold(
      backgroundColor: PawLinkStyle.ivory,
      appBar: AppBar(
        backgroundColor: widget.isMedical ? PawLinkStyle.blue : PawLinkStyle.lavender,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            color: green,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          widget.isMedical ? 'Add Medical Note' : 'Add Diary Entry',
          style: TextStyle(
            color: PawLinkStyle.primaryText,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: PawLinkScrollBody(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: lightGreen,
                  borderRadius: PawLinkStyle.cardRadius,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.auto_stories_outlined,
                      color: green,
                      size: 28,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        widget.isMedical
                            ? 'Record treatment details and medical observations.'
                            : 'Capture daily observations and memories.',
                        style: const TextStyle(
                          color: green,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              const Text(
                'Title',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),

              TextFormField(
                controller: titleController,
                decoration: InputDecoration(
                  hintText: 'e.g. Mochi is feeling better!',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: PawLinkStyle.cardRadius,
                  ),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Please enter a title.';
                  }
                  return null;
                },
              ),

              const SizedBox(height: 20),

              Row(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    // DATE
    Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Date',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          InkWell(
            onTap: selectDate,
            child: Container(
              height: 55,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: PawLinkStyle.cardRadius,
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.calendar_today_outlined,
                    color: green,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      formatDate(selectedDate),
                      style: const TextStyle(fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),

    const SizedBox(width: 12),

    // TIME
    Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Time',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          InkWell(
            onTap: selectTime,
            child: Container(
              height: 55,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: PawLinkStyle.cardRadius,
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.access_time_outlined,
                    color: green,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      formatTime(),
                      style: const TextStyle(fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  ],
),

const SizedBox(height: 20),

              const Text(
                'Your Notes',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),

              TextFormField(
                controller: notesController,
                maxLines: 7,
                decoration: InputDecoration(
                  hintText:
                      'Write anything about your pet today...',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: PawLinkStyle.cardRadius,
                  ),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Please write a note.';
                  }
                  return null;
                },
              ),

              const SizedBox(height: 24),

              if (!widget.isMedical) ...[
                for (final (label, controller) in [
                  ('Mood', moodController),
                  ('Appetite', appetiteController),
                  ('Activity', activityController),
                ]) ...[
                  TextField(
                    controller: controller,
                    decoration: InputDecoration(labelText: '$label (optional)'),
                    maxLength: 80,
                  ),
                  const SizedBox(height: 8),
                ],
                Text(_uploads == null
                    ? 'Private to you. Up to 3 JPEG, PNG, or WebP photos, each under 5 MiB.'
                    : 'Retry Save to finish the upload. If you leave, delete the unfinished entry from your diary.'),
                const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Photos (Optional)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    '${selectedPhotos.length}/3',
                    style: const TextStyle(
                      color: PawLinkStyle.secondaryText,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 12),

              if (selectedPhotos.isNotEmpty)
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (int i = 0;
                        i < selectedPhotos.length;
                        i++)
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          ClipRRect(
                            borderRadius:
                                PawLinkStyle.cardRadius,
                            child: kIsWeb
                                ? Image.network(selectedPhotos[i].path, width: 90, height: 90, fit: BoxFit.cover)
                                : Image.file(
                              File(selectedPhotos[i].path),
                              width: 100,
                              height: 100,
                              fit: BoxFit.cover,
                            ),
                          ),
                          Positioned(
                            top: -7,
                            right: -7,
                            child: InkWell(
                              onTap: _selectionLocked ? null : () {
                                setState(() {
                                  selectedPhotos.removeAt(i);
                                });
                              },
                              child: const CircleAvatar(
                                radius: 13,
                                backgroundColor: Colors.red,
                                child: Icon(
                                  Icons.close,
                                  color: Colors.white,
                                  size: 15,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),

              const SizedBox(height: 14),

              OutlinedButton.icon(
                onPressed: _selectionLocked || isPickingPhoto ||
                        selectedPhotos.length >= 3
                    ? null
                    : showPhotoOptions,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('Add Photos'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: green,
                  minimumSize: const Size(
                    double.infinity,
                    48,
                  ),
                  side: const BorderSide(color: green),
                  shape: RoundedRectangleBorder(
                    borderRadius: PawLinkStyle.cardRadius,
                  ),
                ),
              ),

              const SizedBox(height: 30),

              ],

              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: isSaving || isPickingPhoto ? null : saveDiaryEntry,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(
                    isSaving ? 'Saving...' : (widget.isMedical ? 'Save Medical Note' : 'Save Diary Entry'),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: green,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: PawLinkStyle.cardRadius,
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    ));
  }
}
