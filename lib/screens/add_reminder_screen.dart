
import 'package:flutter/material.dart';

class AddReminderScreen extends StatefulWidget {
  const AddReminderScreen({super.key});

  @override
  State<AddReminderScreen> createState() => _AddReminderScreenState();
}

class _AddReminderScreenState extends State<AddReminderScreen> {
  static const green = Color(0xFF0F9D58);
  static const lightGreen = Color(0xFFF0FAF4);

  final _formKey = GlobalKey<FormState>();

  final titleController = TextEditingController();
  final notesController = TextEditingController();

  String? selectedPet;
  String? selectedType;
  DateTime? selectedDate;
  TimeOfDay? selectedTime;

  final List<String> pets = ['Milo', 'Luna'];

  final List<String> reminderTypes = [
    'Vaccination',
    'Vet Appointment',
    'Medication',
    'Grooming',
    'Other',
  ];

  @override
  void dispose() {
    titleController.dispose();
    notesController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: selectedDate ?? DateTime.now(),
      firstDate: DateTime.now(),
      lastDate: DateTime(2100),
    );

    if (picked != null) {
      setState(() => selectedDate = picked);
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: selectedTime ?? TimeOfDay.now(),
    );

    if (picked != null) {
      setState(() => selectedTime = picked);
    }
  }

  String get formattedDate {
    if (selectedDate == null) return 'Select reminder date';

    final date = selectedDate!;
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  void _saveReminder() {
    if (!_formKey.currentState!.validate()) return;

    if (selectedDate == null || selectedTime == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a date and time.'),
        ),
      );
      return;
    }

    final reminderDateTime = DateTime(
      selectedDate!.year,
      selectedDate!.month,
      selectedDate!.day,
      selectedTime!.hour,
      selectedTime!.minute,
    );

    if (reminderDateTime.isBefore(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a future date and time.'),
        ),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Reminder validated! Database saving will be added later.',
        ),
        backgroundColor: green,
      ),
    );
  }

  InputDecoration _decoration(String hint, IconData icon) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(
        color: Colors.grey,
        fontSize: 13,
      ),
      prefixIcon: Icon(icon, color: green),
      filled: true,
      fillColor: const Color(0xFFFAFAFA),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Colors.grey.shade300),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Colors.grey.shade200),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: green, width: 1.5),
      ),
    );
  }

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            color: green,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Add Reminder',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: lightGreen,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.notifications_active_outlined,
                        color: green,
                        size: 35,
                      ),
                      SizedBox(width: 15),
                      Expanded(
                        child: Text(
                          'Schedule important care for your furry friend!',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 28),

                _label('Select Pet *'),
                DropdownButtonFormField<String>(
                  initialValue: selectedPet,
                  decoration: _decoration(
                    'Choose your pet',
                    Icons.pets,
                  ),
                  items: pets.map((pet) {
                    return DropdownMenuItem(
                      value: pet,
                      child: Text(pet),
                    );
                  }).toList(),
                  onChanged: (value) {
                    setState(() => selectedPet = value);
                  },
                  validator: (value) =>
                      value == null ? 'Please select a pet' : null,
                ),

                const SizedBox(height: 20),

                _label('Reminder Type *'),
                DropdownButtonFormField<String>(
                  initialValue: selectedType,
                  decoration: _decoration(
                    'Choose reminder type',
                    Icons.category_outlined,
                  ),
                  items: reminderTypes.map((type) {
                    return DropdownMenuItem(
                      value: type,
                      child: Text(type),
                    );
                  }).toList(),
                  onChanged: (value) {
                    setState(() => selectedType = value);
                  },
                  validator: (value) =>
                      value == null ? 'Please select reminder type' : null,
                ),

                const SizedBox(height: 20),

                _label('Reminder Title *'),
                TextFormField(
                  controller: titleController,
                  decoration: _decoration(
                    'e.g. Rabies Vaccination',
                    Icons.edit_note_outlined,
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter reminder title';
                    }
                    return null;
                  },
                ),

                const SizedBox(height: 20),

                _label('Reminder Date *'),
                InkWell(
                  onTap: _pickDate,
                  child: InputDecorator(
                    decoration: _decoration(
                      'Select reminder date',
                      Icons.calendar_month_outlined,
                    ),
                    child: Text(
                      formattedDate,
                      style: TextStyle(
                        fontSize: 14,
                        color: selectedDate == null
                            ? Colors.grey
                            : Colors.black87,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                _label('Reminder Time *'),
                InkWell(
                  onTap: _pickTime,
                  child: InputDecorator(
                    decoration: _decoration(
                      'Select reminder time',
                      Icons.access_time,
                    ),
                    child: Text(
                      selectedTime == null
                          ? 'Select reminder time'
                          : selectedTime!.format(context),
                      style: TextStyle(
                        fontSize: 14,
                        color: selectedTime == null
                            ? Colors.grey
                            : Colors.black87,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                _label('Additional Notes'),
                TextFormField(
                  controller: notesController,
                  maxLines: 4,
                  maxLength: 250,
                  decoration: _decoration(
                    'Add any important details (optional)',
                    Icons.description_outlined,
                  ),
                ),

                const SizedBox(height: 30),

                SizedBox(
                  width: double.infinity,
                  height: 55,
                  child: ElevatedButton.icon(
                    onPressed: _saveReminder,
                    icon: const Icon(
                      Icons.check,
                      color: Colors.white,
                    ),
                    label: const Text(
                      'Save Reminder',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: green,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(15),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
