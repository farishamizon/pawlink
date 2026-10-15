
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class AddMedicalNoteScreen extends StatefulWidget {
  final String petId;

  const AddMedicalNoteScreen({
    super.key,
    required this.petId,
  });

  @override
  State<AddMedicalNoteScreen> createState() =>
      _AddMedicalNoteScreenState();
}

class _AddMedicalNoteScreenState
    extends State<AddMedicalNoteScreen> {
  static const green = Color(0xFF0F9D58);
  static const lightGreen = Color(0xFFF0FAF4);

  final _formKey = GlobalKey<FormState>();
  final ImagePicker _picker = ImagePicker();

  final titleController = TextEditingController();
  final notesController = TextEditingController();

  DateTime selectedDate = DateTime.now();
  late TimeOfDay selectedTime;

  final List<XFile> selectedPhotos = [];
  bool isPickingPhoto = false;
  bool isSaving = false;

  @override
void initState() {
  super.initState();
  selectedTime = TimeOfDay.now();
}

  @override
  void dispose() {
    titleController.dispose();
    notesController.dispose();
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
    if (isPickingPhoto || selectedPhotos.length >= 3) {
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
    if (isPickingPhoto || selectedPhotos.length >= 3) {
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
    if (isPickingPhoto) return;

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
  if (isSaving) return;
  if (!_formKey.currentState!.validate()) return;
  final entryDateTime = DateTime(
  selectedDate.year,
  selectedDate.month,
  selectedDate.day,
  selectedTime.hour,
  selectedTime.minute,
);

if (entryDateTime.isAfter(DateTime.now())) {
  showMessage('Diary date and time cannot be in the future.');
  return;
}

  final user = FirebaseAuth.instance.currentUser;

  if (user == null) {
    showMessage('Please log in again.');
    return;
  }

  setState(() => isSaving = true);

  try {
    await FirebaseFirestore.instance
        .collection('pets')
        .doc(widget.petId)
        .collection('medicalNotes')
        .add({
      'title': titleController.text.trim(),
      'entryDate': Timestamp.fromDate(
  DateTime(
    selectedDate.year,
    selectedDate.month,
    selectedDate.day,
    selectedTime.hour,
    selectedTime.minute,
  ),
),
      'notes': notesController.text.trim(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'ownerId': user.uid,
      'photoPaths': <String>[],
    });

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Diary entry saved successfully!'),
      ),
    );

    Navigator.pop(context);
  } on FirebaseException catch (e) {
    showMessage(
      'Failed to save diary: ${e.message ?? e.code}',
    );
  } catch (e) {
    showMessage('Something went wrong: $e');
  } finally {
    if (mounted) {
      setState(() => isSaving = false);
    }
  }
}


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAFAFA),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            color: green,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Add Diary Entry',
          style: TextStyle(
            color: Color(0xFF222222),
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: SingleChildScrollView(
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
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.auto_stories_outlined,
                      color: green,
                      size: 28,
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Capture little moments and keep track of your pet\'s health journey.',
                        style: TextStyle(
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
                    borderRadius: BorderRadius.circular(14),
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
                borderRadius: BorderRadius.circular(14),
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
                borderRadius: BorderRadius.circular(14),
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
                    borderRadius: BorderRadius.circular(14),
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
                      color: Colors.grey,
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
                                BorderRadius.circular(12),
                            child: Image.file(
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
                              onTap: () {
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
                onPressed: isPickingPhoto ||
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
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),

              const SizedBox(height: 30),

              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: isSaving ? null : saveDiaryEntry,
                  icon: const Icon(Icons.save_outlined),
                  label: const Text(
                    'Save Diary Entry',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: green,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}
