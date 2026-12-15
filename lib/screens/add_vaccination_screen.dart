import '../theme/pawlink_style.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class AddVaccinationScreen extends StatefulWidget {
  final String petId;
  final String? vaccinationId;

  const AddVaccinationScreen({
    super.key,
    required this.petId,
    this.vaccinationId,
  });

  @override
  State<AddVaccinationScreen> createState() =>
      _AddVaccinationScreenState();
}

class _AddVaccinationScreenState extends State<AddVaccinationScreen> {
  static const green = PawLinkStyle.midnight;
  static const lightGreen = PawLinkStyle.blue;

  final _formKey = GlobalKey<FormState>();

  final vaccineController = TextEditingController();
  final clinicController = TextEditingController();

  DateTime? vaccinationDate;
  DateTime? nextDueDate;
  DateTime? actualVaccinationDate;

  String vaccinationStatus = 'Scheduled';

  bool isLoading = false;

  @override
  void initState() {
    super.initState();

    if (widget.vaccinationId != null) {
      loadVaccination();
    }
  }

  Future<void> loadVaccination() async {
    setState(() {
      isLoading = true;
    });

    try {
      final doc = await FirebaseFirestore.instance
          .collection('pets')
          .doc(widget.petId)
          .collection('vaccinations')
          .doc(widget.vaccinationId!)
          .get();

      if (!mounted) return;

      if (!doc.exists) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Vaccination record not found.'),
          ),
        );

        Navigator.pop(context);
        return;
      }

      final data = doc.data()!;

      setState(() {
        vaccineController.text =
            (data['vaccineName'] ?? '').toString();

        clinicController.text =
            (data['clinic'] ?? '').toString();

        vaccinationStatus =
            (data['status'] ?? 'Scheduled').toString();

        vaccinationDate = data['vaccinationDate'] is Timestamp
            ? (data['vaccinationDate'] as Timestamp).toDate()
            : null;

        nextDueDate = data['nextDueDate'] is Timestamp
            ? (data['nextDueDate'] as Timestamp).toDate()
            : null;

        actualVaccinationDate =
            data['actualVaccinationDate'] is Timestamp
                ? (data['actualVaccinationDate'] as Timestamp).toDate()
                : null;

        isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        isLoading = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to load vaccination: $e'),
        ),
      );
    }
  }

  @override
  void dispose() {
    vaccineController.dispose();
    clinicController.dispose();
    super.dispose();
  }

  String formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  Future<void> selectDate({
    required bool isNextDue,
  }) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isNextDue
          ? (nextDueDate ?? vaccinationDate ?? DateTime.now())
          : (vaccinationDate ?? DateTime.now()),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );

    if (picked == null || !mounted) return;

    setState(() {
      if (isNextDue) {
        nextDueDate = picked;
      } else {
        vaccinationDate = picked;
      }
    });
  }

  Future<void> selectActualVaccinationDate() async {
    final today = DateUtils.dateOnly(DateTime.now());

    final picked = await showDatePicker(
      context: context,
      initialDate: actualVaccinationDate ?? today,
      firstDate: DateTime(2000),
      lastDate: today,
      helpText: 'Select Actual Vaccination Date',
    );

    if (picked == null || !mounted) return;

    setState(() {
      actualVaccinationDate = picked;
    });
  }

  Widget buildTextField({
    required String label,
    required String hint,
    required TextEditingController controller,
    required IconData icon,
  }) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon, color: green),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: PawLinkStyle.cardRadius,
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
      validator: (value) {
        if (value == null || value.trim().isEmpty) {
          return 'This field is required';
        }

        return null;
      },
    );
  }

  Widget buildDateField({
    required String label,
    required DateTime? date,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: PawLinkStyle.cardRadius,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(
            Icons.calendar_month_outlined,
            color: green,
          ),
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: PawLinkStyle.cardRadius,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: PawLinkStyle.cardRadius,
            borderSide: BorderSide(
              color: Colors.grey.shade300,
            ),
          ),
        ),
        child: Text(
          date == null ? 'Select date' : formatDate(date),
          style: TextStyle(
            color: date == null ? Colors.grey : Colors.black87,
          ),
        ),
      ),
    );
  }

  // =========================================================
  // SAVE VACCINATION + AUTOMATIC REMINDERS
  // =========================================================

  Future<void> saveVaccination() async {
    if (isLoading) return;

    if (!_formKey.currentState!.validate()) return;

    if (vaccinationDate == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a vaccination date.'),
        ),
      );
      return;
    }

    final referenceDate =
        vaccinationStatus == 'Completed' &&
                widget.vaccinationId != null &&
                actualVaccinationDate != null
            ? actualVaccinationDate!
            : vaccinationDate!;

    if (nextDueDate != null &&
        DateUtils.dateOnly(nextDueDate!).isBefore(
          DateUtils.dateOnly(referenceDate),
        )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Next due date cannot be before the vaccination date.',
          ),
        ),
      );
      return;
    }

    if (widget.vaccinationId != null &&
        vaccinationStatus == 'Completed') {
      if (actualVaccinationDate == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Please select the actual vaccination date.',
            ),
          ),
        );
        return;
      }

      if (DateUtils.dateOnly(actualVaccinationDate!).isAfter(
        DateUtils.dateOnly(DateTime.now()),
      )) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Actual vaccination date cannot be in the future.',
            ),
          ),
        );
        return;
      }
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
      isLoading = true;
    });

    try {
      final db = FirebaseFirestore.instance;

      // Get pet information and verify ownership.
      final petDoc = await db
          .collection('pets')
          .doc(widget.petId)
          .get();

      final petData = petDoc.data();

      if (petData == null || petData['ownerId'] != user.uid) {
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'Pet not found or access denied.',
        );
      }

      final petName =
          (petData['name'] ?? 'Unknown Pet').toString();

      final vaccineName = vaccineController.text.trim();
      final clinic = clinicController.text.trim();

      final vaccinations = db
          .collection('pets')
          .doc(widget.petId)
          .collection('vaccinations');

      // Use the existing vaccination ID when editing.
      final recordRef = widget.vaccinationId == null
          ? vaccinations.doc()
          : vaccinations.doc(widget.vaccinationId!);

      // Stable IDs prevent duplicate linked reminders.
      final scheduledReminderRef = db
          .collection('reminders')
          .doc('vaccination_${recordRef.id}_scheduled');

      final nextDoseReminderRef = db
          .collection('reminders')
          .doc('vaccination_${recordRef.id}_nextDose');

      final now = DateTime.now();

      // Vaccination form stores dates without a time.
      // Automatic reminders use 9:00 AM local time.
      DateTime reminderTime(DateTime date) {
        return DateTime(
          date.year,
          date.month,
          date.day,
          9,
        );
      }

      final batch = db.batch();

      final vaccinationData = <String, dynamic>{
        'vaccineName': vaccineName,
        'vaccinationDate': Timestamp.fromDate(
          vaccinationDate!,
        ),
        'clinic': clinic,
        'nextDueDate': nextDueDate == null
            ? null
            : Timestamp.fromDate(nextDueDate!),
      };

      // ==========================================
      // 1. SAVE VACCINATION HEALTH RECORD
      // ==========================================

      if (widget.vaccinationId == null) {
        batch.set(recordRef, {
          ...vaccinationData,
          'status': 'Scheduled',
          'createdAt': FieldValue.serverTimestamp(),
        });
      } else {
        if (vaccinationStatus == 'Completed' &&
            actualVaccinationDate != null) {
          vaccinationData['actualVaccinationDate'] =
              Timestamp.fromDate(actualVaccinationDate!);
        }

        batch.update(
          recordRef,
          vaccinationData,
        );
      }

      // ==========================================
      // 2. CHECK EXISTING LINKED REMINDERS
      // ==========================================


final existingReminders = widget.vaccinationId == null
    ? null
    : await db
        .collection('reminders')
        .where('ownerId', isEqualTo: user.uid)
        .get(const GetOptions(source: Source.server));

DocumentSnapshot<Map<String, dynamic>>? findReminder(String id, String slot) {
  if (existingReminders == null) return null;

  DocumentSnapshot<Map<String, dynamic>>? legacy;
  for (final doc in existingReminders.docs) {
    final data = doc.data();
    if (data['petId'] != widget.petId) continue;
    if (doc.id == id) {
      return doc;
    }
    if (data['sourceType'] == 'vaccination' &&
        data['sourceId'] == recordRef.id &&
        data['sourceSlot'] == slot) {
      legacy ??= doc;
    }
  }

  return legacy;
}

final existingScheduled = findReminder(scheduledReminderRef.id, 'scheduled');
final existingNext = findReminder(nextDoseReminderRef.id, 'nextDose');


      // ==========================================
      // 3. CREATE / UPDATE / REMOVE REMINDERS
      // ==========================================

      void syncReminder({
        required DocumentReference<Map<String, dynamic>> ref,
        required DocumentSnapshot<Map<String, dynamic>>? existing,
        required String slot,
        required String title,
        required DateTime? date,
      }) {
        if (existing?.data()?.containsKey('eventDateTime') == true) return;
        final shouldExist =
            date != null &&
            reminderTime(date).isAfter(now) &&
            (slot != 'scheduled' ||
                vaccinationStatus != 'Completed');

        // Remove linked reminder if its date is no longer relevant.
        if (!shouldExist) {
          if (existing != null && existing.data()?['status'] == 'upcoming') {
            batch.delete(existing.reference);
          }
          return;
        }

        final details = <String, dynamic>{
          'petName': petName,
          'title': title,
          'type': 'Vaccination',
          'reminderDateTime': Timestamp.fromDate(
            reminderTime(date),
          ),
          'notes': 'Clinic: $clinic',
        };

        if (existing != null) {
          // Keep the existing status and source metadata.
          batch.update(existing.reference, details);
        } else {
          batch.set(ref, {
            ...details,
            'ownerId': user.uid,
            'petId': widget.petId,
            'status': 'upcoming',
            'createdAt': FieldValue.serverTimestamp(),
            'sourceType': 'vaccination',
            'sourceId': recordRef.id,
            'sourceSlot': slot,
          });
        }
      }

      // Scheduled vaccination reminder.
      syncReminder(
        ref: scheduledReminderRef,
        existing: existingScheduled,
        slot: 'scheduled',
        title: 'Vaccination - $vaccineName',
        date: vaccinationDate,
      );

      // Next dose reminder.
      syncReminder(
        ref: nextDoseReminderRef,
        existing: existingNext,
        slot: 'nextDose',
        title: 'Next Dose - $vaccineName',
        date: nextDueDate,
      );

      // ==========================================
      // 4. COMMIT ALL FIRESTORE WRITES
      // ==========================================

      await batch.commit();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.vaccinationId == null
                ? 'Vaccination and reminders saved successfully!'
                : 'Vaccination and reminders updated successfully!',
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
            'Failed to save vaccination: ${e.message ?? e.code}',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save vaccination: $e'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          isLoading = false;
        });
      }
    }
  }

  // =========================================================
  // UI
  // =========================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PawLinkStyle.ivory,
      appBar: AppBar(
        backgroundColor: PawLinkStyle.blue,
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
          widget.vaccinationId == null
              ? 'Add Vaccination'
              : 'Edit Vaccination',
          style: const TextStyle(
            color: PawLinkStyle.primaryText,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: isLoading
          ? const Center(
              child: CircularProgressIndicator(
                color: green,
              ),
            )
          : PawLinkScrollBody(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: lightGreen,
                        borderRadius: PawLinkStyle.cardRadius,
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.health_and_safety_outlined,
                            color: green,
                            size: 30,
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Keep your pet healthy by recording their vaccinations.',
                              style: TextStyle(
                                fontSize: 13,
                                color: PawLinkStyle.secondaryText,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 25),

                    buildTextField(
                      label: 'Vaccine Name',
                      hint: 'e.g. Rabies Vaccine',
                      controller: vaccineController,
                      icon: Icons.vaccines_outlined,
                    ),

                    const SizedBox(height: 18),

                    buildDateField(
                      label: 'Scheduled Date',
                      date: vaccinationDate,
                      onTap: () => selectDate(
                        isNextDue: false,
                      ),
                    ),

                    const SizedBox(height: 18),

                    if (widget.vaccinationId != null &&
                        vaccinationStatus == 'Completed') ...[
                      buildDateField(
                        label: 'Actual Vaccination Date',
                        date: actualVaccinationDate,
                        onTap: selectActualVaccinationDate,
                      ),
                      const SizedBox(height: 18),
                    ],

                    buildTextField(
                      label: 'Veterinary Clinic',
                      hint: 'e.g. PawCare Veterinary Clinic',
                      controller: clinicController,
                      icon: Icons.local_hospital_outlined,
                    ),

                    const SizedBox(height: 18),

                    buildDateField(
                      label: 'Next Vaccination Due (Optional)',
                      date: nextDueDate,
                      onTap: () => selectDate(
                        isNextDue: true,
                      ),
                    ),

                    const SizedBox(height: 6),

                    const Text(
                      'Enter the next dose date recommended by your veterinarian.',
                      style: TextStyle(
                        fontSize: 11,
                        color: PawLinkStyle.secondaryText,
                      ),
                    ),

                    const SizedBox(height: 30),

                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton.icon(
                        onPressed: isLoading
                            ? null
                            : saveVaccination,
                        icon: const Icon(
                          Icons.save_outlined,
                        ),
                        label: Text(
                          isLoading
                              ? 'Saving...'
                              : widget.vaccinationId == null
                                  ? 'Save Vaccination'
                                  : 'Save Changes',
                          style: const TextStyle(
                            fontSize: 15,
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
                  ],
                ),
              ),
            ),
    );
  }
}
