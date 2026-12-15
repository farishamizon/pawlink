import '../theme/pawlink_style.dart';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/care_history_store.dart';
import '../services/reminder_timing.dart';

class CareHistoryForm extends StatefulWidget {
  const CareHistoryForm({
    super.key,
    required this.petId,
    required this.kind,
    this.reminderId,
    this.reminder,
  });

  final String petId;
  final CareHistoryKind kind;
  final String? reminderId;
  final Map<String, dynamic>? reminder;

  @override
  State<CareHistoryForm> createState() => _CareHistoryFormState();
}

class _CareHistoryFormState extends State<CareHistoryForm> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _clinic = TextEditingController();
  final _notes = TextEditingController();
  final _db = FirebaseFirestore.instance;
  late final _store = CareHistoryStore(_db);
  late final String _recordId;
  DateTime _eventDate = DateTime.now();
  DateTime? _nextDose;
  bool _loading = false;
  bool _saving = false;
  String? _error;

  bool get _vaccination => widget.kind == CareHistoryKind.vaccination;

  @override
  void initState() {
    super.initState();
    _recordId = _db
        .collection('pets')
        .doc(widget.petId)
        .collection(widget.kind.collection)
        .doc()
        .id;
    if (widget.reminderId != null && widget.reminder != null) {
      final title = (widget.reminder!['title'] ?? '').toString();
      _title.text = title.replaceFirst(
        RegExp(r'^(Vaccination|Next Dose|Vet Appointment) - '),
        '',
      );
      _notes.text = (widget.reminder!['notes'] ?? '').toString();
      final clinic = widget.reminder!['clinic'];
      if (clinic is String) _clinic.text = clinic;
      final details = widget.reminder!['details'];
      if (details is String && details.isNotEmpty) {
        _notes.text = [
          _notes.text,
          details,
        ].where((value) => value.isNotEmpty).join('\n');
      }
      final scheduled = reminderEventTimestamp(widget.reminder!)?.toDate();
      if (scheduled != null && !scheduled.isAfter(DateTime.now())) {
        _eventDate = scheduled;
      }
      _prefill();
    }
  }

  Future<void> _prefill() async {
    _loading = true;
    try {
      final source = await _store.readLinkedRecord(
        petId: widget.petId,
        kind: widget.kind,
        reminderId: widget.reminderId!,
        reminder: widget.reminder!,
      );
      if (!mounted || source == null) return;
      final name = source[_vaccination ? 'vaccineName' : 'appointmentType'];
      if (name is String && name.isNotEmpty) _title.text = name;
      if (!widget.reminder!.containsKey('eventDateTime')) {
        _clinic.text = (source['clinic'] ?? '').toString();
        _notes.text = (source['notes'] ?? '').toString();
      }
      final owner = FirebaseAuth.instance.currentUser;
      final recordId = _store.linkedRecordId(
        widget.kind,
        widget.reminderId!,
        widget.reminder!,
      );
      if (_vaccination && owner != null && recordId != null) {
        final date = await _store.readScheduledNextDose(
          owner.uid,
          widget.petId,
          recordId,
        );
        if (mounted && date != null && date.isAfter(DateTime.now())) {
          _nextDose = date;
        }
      }
    } catch (_) {
      if (mounted) {
        _error =
            'Unable to load the linked record. Reopen the form to try again.';
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _clinic.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDate({required bool nextDose}) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    final current = nextDose ? _nextDose : _eventDate;
    final initial =
        current != null && (!nextDose || !current.isBefore(tomorrow))
        ? current
        : tomorrow;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: nextDose ? tomorrow : DateTime(2000),
      lastDate: nextDose ? DateTime(2100) : today,
    );
    if (!mounted || picked == null) return;
    if (nextDose) {
      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(_nextDose ?? DateTime.now()),
        helpText: 'Next-dose notification time',
      );
      if (time == null || !mounted) return;
      setState(
        () => _nextDose = DateTime(
          picked.year,
          picked.month,
          picked.day,
          time.hour,
          time.minute,
        ),
      );
      return;
    }
    setState(() {
      _eventDate = picked;
    });
  }

  Future<void> _save() async {
    if (_saving || _loading || !_form.currentState!.validate()) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      setState(() => _error = 'Sign in again to save this record.');
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      await _store.save(
        ownerId: user.uid,
        petId: widget.petId,
        kind: widget.kind,
        manualRecordId: _recordId,
        title: _title.text,
        clinic: _clinic.text,
        notes: _notes.text,
        eventDate: _eventDate,
        nextDose: _nextDose,
        reminderId: widget.reminderId,
        reminder: widget.reminder,
      );
      if (mounted) Navigator.pop(context, true);
    } on StateError catch (error) {
      if (mounted) setState(() => _error = error.message.toString());
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Unable to save history. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dates = MaterialLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: PawLinkStyle.blue,
        title: Text(_vaccination ? 'Record Vaccination' : 'Record Vet Visit'),
      ),
      body: SafeArea(
        child: Form(
          key: _form,
          child: PawLinkScrollBody(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Card(
                  color: PawLinkStyle.blue,
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: EdgeInsets.all(PawLinkStyle.inset),
                    child: Text(
                      'Record care that has already taken place.',
                      style: PawLinkStyle.appDetail,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (_loading) const LinearProgressIndicator(),
                TextFormField(
                  controller: _title,
                  enabled: !_loading && !_saving,
                  decoration: InputDecoration(
                    labelText: _vaccination ? 'Vaccine name' : 'Visit type',
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter a name.'
                      : null,
                ),
                TextFormField(
                  controller: _clinic,
                  enabled: !_loading && !_saving,
                  decoration: const InputDecoration(
                    labelText: 'Clinic (optional)',
                  ),
                ),
                TextFormField(
                  controller: _notes,
                  enabled: !_loading && !_saving,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Medical notes (optional)',
                  ),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    _vaccination ? 'Date administered' : 'Date of visit',
                  ),
                  subtitle: Text(dates.formatMediumDate(_eventDate)),
                  trailing: const Icon(Icons.calendar_today_outlined),
                  onTap: _saving || _loading
                      ? null
                      : () => _pickDate(nextDose: false),
                ),
                if (_vaccination)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Next dose (optional)'),
                    subtitle: Text(
                      _nextDose == null
                          ? 'Choose a date to set a linked reminder.'
                          : '${dates.formatMediumDate(_nextDose!)} at ${dates.formatTimeOfDay(TimeOfDay.fromDateTime(_nextDose!))}',
                    ),
                    trailing: _nextDose == null
                        ? const Icon(Icons.calendar_today_outlined)
                        : IconButton(
                            tooltip: 'Remove next dose',
                            onPressed: _saving || _loading
                                ? null
                                : () => setState(() => _nextDose = null),
                            icon: const Icon(Icons.clear),
                          ),
                    onTap: _saving || _loading
                        ? null
                        : () => _pickDate(nextDose: true),
                  ),
                const SizedBox(height: 12),
                if (_error case final error?)
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                const SizedBox(height: 12),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: PawLinkStyle.midnight,
                  ),
                  onPressed: _loading || _saving ? null : _save,
                  child: Text(_saving ? 'Saving...' : 'Save Health Record'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
