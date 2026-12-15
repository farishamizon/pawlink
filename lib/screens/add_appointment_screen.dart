import '../theme/pawlink_style.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';


class AddAppointmentScreen extends StatefulWidget {
  final String petId;
  final String? appointmentId;

  const AddAppointmentScreen({
    super.key,
    required this.petId,
    this.appointmentId,
  });


  @override
  State<AddAppointmentScreen> createState() =>
      _AddAppointmentScreenState();
}

class _AddAppointmentScreenState extends State<AddAppointmentScreen> {
  static const green = PawLinkStyle.midnight;
  static const lightGreen = PawLinkStyle.apricot;

  final _formKey = GlobalKey<FormState>();

  final clinicController = TextEditingController();
  final notesController = TextEditingController();

  String appointmentType = 'Check-up';
  DateTime? appointmentDate;
  TimeOfDay? appointmentTime;
  bool isSaving = false;

  final List<String> appointmentTypes = [
    'Check-up',
    'Vaccination',
    'Grooming',
    'Surgery',
    'Dental Care',
    'Other',
  ];


bool isLoading = false;

bool get isEditing => widget.appointmentId != null;

@override
void initState() {
  super.initState();
  if (isEditing) {
    loadAppointment();
  }
}

Future<void> loadAppointment() async {
  setState(() => isLoading = true);

  try {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('Please log in again.');
    }

    final db = FirebaseFirestore.instance;
    final pet = await db.collection('pets')
        .doc(widget.petId)
        .get(const GetOptions(source: Source.server));

    if (!pet.exists || pet.data()?['ownerId'] != user.uid) {
      throw StateError('Pet not found or access denied.');
    }

    final snapshot = await db
        .collection('pets')
        .doc(widget.petId)
        .collection('appointments')
        .doc(widget.appointmentId!)
        .get(const GetOptions(source: Source.server));

    if (!snapshot.exists) {
      throw StateError('Appointment not found.');
    }

    final data = snapshot.data()!;
    if ((data['status'] ?? 'Scheduled') != 'Scheduled') {
      throw StateError('Only scheduled appointments can be edited.');
    }

    final date = (data['appointmentDate'] as Timestamp).toDate();

    if (!mounted) return;

    setState(() {
      appointmentType =
          (data['appointmentType'] ?? 'Check-up').toString();
      clinicController.text = (data['clinic'] ?? '').toString();
      notesController.text = (data['notes'] ?? '').toString();
      appointmentDate = DateTime(date.year, date.month, date.day);
      appointmentTime = TimeOfDay.fromDateTime(date);
    });
  } catch (e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Unable to load appointment: $e'),
        backgroundColor: Colors.red,
      ),
    );
    Navigator.pop(context);
  } finally {
    if (mounted) setState(() => isLoading = false);
  }
}


  @override
  void dispose() {
    clinicController.dispose();
    notesController.dispose();
    super.dispose();
  }

  Future<void> selectDate() async {
    final now = DateTime.now();

    final picked = await showDatePicker(
      context: context,
      initialDate: appointmentDate ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(2100),
    );

    if (picked != null && mounted) {
      setState(() {
        appointmentDate = picked;
      });
    }
  }

  Future<void> selectTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: appointmentTime ?? TimeOfDay.now(),
    );

    if (picked != null && mounted) {
      setState(() {
        appointmentTime = picked;
      });
    }
  }

  Widget buildSectionLabel(String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.bold,
          color: PawLinkStyle.primaryText,
        ),
      ),
    );
  }

  Widget buildTextField({
    required String label,
    required TextEditingController controller,
    String? hint,
    bool optional = false,
    int maxLines = 1,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        buildSectionLabel(label),
        TextFormField(
          controller: controller,
          maxLines: maxLines,
          decoration: InputDecoration(
            hintText: hint,
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.all(15),
            border: OutlineInputBorder(
              borderRadius: PawLinkStyle.cardRadius,
              borderSide: BorderSide(
                color: Colors.grey.shade300,
              ),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: PawLinkStyle.cardRadius,
              borderSide: BorderSide(
                color: Colors.grey.shade300,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: PawLinkStyle.cardRadius,
              borderSide: const BorderSide(
                color: green,
                width: 1.5,
              ),
            ),
          ),
          validator: optional
              ? null
              : (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'This field is required.';
                  }
                  return null;
                },
        ),
      ],
    );
  }

  Widget buildPickerField({
    required String label,
    required String value,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        buildSectionLabel(label),
        InkWell(
          onTap: onTap,
          borderRadius: PawLinkStyle.cardRadius,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: 15,
              vertical: 17,
            ),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: PawLinkStyle.cardRadius,
              border: Border.all(
                color: Colors.grey.shade300,
              ),
            ),
            child: Row(
              children: [
                Icon(icon, color: green, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    value,
                    style: TextStyle(
                      fontSize: 13,
                      color: value.startsWith('Select')
                          ? Colors.grey
                          : PawLinkStyle.primaryText,
                    ),
                  ),
                ),
                const Icon(
                  Icons.keyboard_arrow_down,
                  color: PawLinkStyle.secondaryText,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  String formatDate(DateTime date) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];

    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  // ==========================================
  // SAVE APPOINTMENT + AUTOMATIC REMINDER
  // ==========================================

  Future<void> saveAppointment() async {
    if (isSaving) return;

    if (!_formKey.currentState!.validate()) return;

    if (appointmentDate == null || appointmentTime == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please select an appointment date and time.',
          ),
        ),
      );
      return;
    }

    final selectedDateTime = DateTime(
      appointmentDate!.year,
      appointmentDate!.month,
      appointmentDate!.day,
      appointmentTime!.hour,
      appointmentTime!.minute,
    );

    if (!selectedDateTime.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Appointment date and time must be in the future.',
          ),
        ),
      );
      return;
    }

    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please log in again.'),
        ),
      );
      return;
    }

    setState(() {
      isSaving = true;
    });

    try {
      final firestore = FirebaseFirestore.instance;

      // Retrieve the pet and verify ownership.
      final petSnapshot = await firestore
          .collection('pets')
          .doc(widget.petId)
          .get();

      if (!petSnapshot.exists ||
          petSnapshot.data()?['ownerId'] != user.uid) {
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'Pet not found or access denied.',
        );
      }

      final petName =
          (petSnapshot.data()?['name'] ?? 'Unknown Pet').toString();


final appointmentRef = firestore
    .collection('pets')
    .doc(widget.petId)
    .collection('appointments')
    .doc(widget.appointmentId);

final batch = firestore.batch();

if (isEditing) {
  final existing = await appointmentRef.get(
    const GetOptions(source: Source.server),
  );

  if (!existing.exists ||
      existing.data()?['status'] != 'Scheduled') {
    throw StateError('Appointment is no longer editable.');
  }

  // Locate existing linked reminders without directly reading
  // a potentially nonexistent deterministic document.
  final reminders = await firestore
      .collection('reminders')
      .where('ownerId', isEqualTo: user.uid)
      .get(const GetOptions(source: Source.server));

  final linked = reminders.docs.where((doc) {
    final data = doc.data();
    return data['petId'] == widget.petId &&
        ((data['sourceType'] == 'appointment' &&
          data['sourceId'] == appointmentRef.id) ||
         doc.id == 'appointment_${appointmentRef.id}');
  }).toList();

  batch.update(appointmentRef, {
    'appointmentType': appointmentType,
    'appointmentDate': Timestamp.fromDate(selectedDateTime),
    'clinic': clinicController.text.trim(),
    'notes': notesController.text.trim(),
  });

  for (final reminder in linked) {
    if (reminder.data().containsKey('eventDateTime')) continue;
    batch.update(reminder.reference, {
      'title': 'Vet Appointment - $appointmentType',
      'reminderDateTime': Timestamp.fromDate(selectedDateTime),
      'notes': notesController.text.trim(),
    });
  }
} else {
  final reminderRef = firestore
      .collection('reminders')
      .doc('appointment_${appointmentRef.id}');

  batch.set(appointmentRef, {
    'appointmentType': appointmentType,
    'appointmentDate': Timestamp.fromDate(selectedDateTime),
    'clinic': clinicController.text.trim(),
    'notes': notesController.text.trim(),
    'status': 'Scheduled',
    'createdAt': FieldValue.serverTimestamp(),
  });

  batch.set(reminderRef, {
    'ownerId': user.uid,
    'petId': widget.petId,
    'petName': petName,
    'title': 'Vet Appointment - $appointmentType',
    'type': 'Vet Appointment',
    'reminderDateTime': Timestamp.fromDate(selectedDateTime),
    'notes': notesController.text.trim(),
    'status': 'upcoming',
    'createdAt': FieldValue.serverTimestamp(),
    'sourceType': 'appointment',
    'sourceId': appointmentRef.id,
    'sourceSlot': 'appointment',
  });
}

await batch.commit();


      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Appointment and reminder saved successfully!',
          ),
          backgroundColor: green,
        ),
      );

      Navigator.pop(context, true);
    } on FirebaseException catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Failed to save appointment: ${e.message ?? e.code}',
          ),
          backgroundColor: Colors.red,
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save appointment: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PawLinkStyle.ivory,
      appBar: AppBar(
        backgroundColor: PawLinkStyle.apricot,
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
  isEditing ? 'Edit Appointment' : 'Add Appointment',
          style: TextStyle(
            color: PawLinkStyle.primaryText,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: isLoading
    ? const Center(child: CircularProgressIndicator(color: green))
    : PawLinkScrollBody(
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
                child: const Row(
                  children: [
                    Icon(
                      Icons.calendar_month_outlined,
                      color: green,
                      size: 28,
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Schedule a veterinary appointment for your pet.',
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

              const SizedBox(height: 25),

              buildSectionLabel('Appointment Type'),

              DropdownButtonFormField<String>(
                initialValue: appointmentType,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.all(15),
                  border: OutlineInputBorder(
                    borderRadius: PawLinkStyle.cardRadius,
                  ),
                ),
                items: appointmentTypes.map((type) {
                  return DropdownMenuItem(
                    value: type,
                    child: Text(type),
                  );
                }).toList(),
                onChanged: (value) {
                  if (value != null) {
                    setState(() {
                      appointmentType = value;
                    });
                  }
                },
              ),

              const SizedBox(height: 20),

              buildPickerField(
                label: 'Appointment Date',
                value: appointmentDate == null
                    ? 'Select appointment date'
                    : formatDate(appointmentDate!),
                icon: Icons.calendar_today_outlined,
                onTap: selectDate,
              ),

              const SizedBox(height: 20),

              buildPickerField(
                label: 'Appointment Time',
                value: appointmentTime == null
                    ? 'Select appointment time'
                    : appointmentTime!.format(context),
                icon: Icons.access_time,
                onTap: selectTime,
              ),

              const SizedBox(height: 20),

              buildTextField(
                label: 'Veterinary Clinic',
                controller: clinicController,
                hint: 'Enter veterinary clinic name',
              ),

              const SizedBox(height: 20),

              buildTextField(
                label: 'Notes (Optional)',
                controller: notesController,
                hint: 'Additional appointment details',
                optional: true,
                maxLines: 4,
              ),

              const SizedBox(height: 30),

              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: isSaving ? null : saveAppointment,
                  icon: const Icon(Icons.check),
                  label: Text(
                    isSaving
    ? 'Saving...'
    : isEditing ? 'Update Appointment' : 'Save Appointment',
                    style: const TextStyle(
                      fontSize: 14,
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
    );
  }
}
