import '../theme/pawlink_style.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'login_screen.dart';
import '../services/notification_service.dart';

class UserProfileScreen extends StatefulWidget {
  const UserProfileScreen({super.key});

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  static const Color green = PawLinkStyle.midnight;
  static const Color lightGreen = PawLinkStyle.mist;

  User? get currentUser => FirebaseAuth.instance.currentUser;

  DocumentReference<Map<String, dynamic>> get profileRef =>
      FirebaseFirestore.instance.collection('users').doc(currentUser!.uid);

  Future<void> _editProfile(Map<String, dynamic> profile) async {
    final user = currentUser;
    if (user == null) return;

    final nameController = TextEditingController(
      text: (profile['fullName'] ?? user.displayName ?? '').toString(),
    );

    final phoneController = TextEditingController(
      text: (profile['phoneNumber'] ?? '').toString(),
    );

    final formKey = GlobalKey<FormState>();
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('Edit Profile'),
            content: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: nameController,
                      decoration: const InputDecoration(
                        labelText: 'Full Name',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Please enter your name.';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: phoneController,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Phone Number',
                        prefixIcon: Icon(Icons.phone_outlined),
                        hintText: 'e.g. 0123456789',
                      ),
                      validator: (value) {
                        final phone = value?.trim() ?? '';

                        if (phone.isNotEmpty &&
                            !RegExp(r'^\+?[0-9]{9,15}$').hasMatch(phone)) {
                          return 'Enter a valid phone number.';
                        }

                        return null;
                      },
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;

                        setDialogState(() => saving = true);

                        try {
                          final name = nameController.text.trim();
                          final phone = phoneController.text.trim();

                          await profileRef.set({
                            'fullName': name,
                            'phoneNumber': phone,
                            'updatedAt': FieldValue.serverTimestamp(),
                          }, SetOptions(merge: true));

                          await user.updateDisplayName(name);

                          if (!dialogContext.mounted) return;

                          Navigator.pop(dialogContext);

                          if (!mounted) return;

                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Profile updated successfully.'),
                            ),
                          );
                        } catch (e) {
                          if (!dialogContext.mounted) return;

                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(
                              content: Text('Unable to update profile: $e'),
                            ),
                          );

                          setDialogState(() => saving = false);
                        }
                      },
                child: saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _emergencyContact(Map<String, dynamic> profile) async {
    final user = currentUser;
    if (user == null) return;

    bool allowPhone = profile['allowPhoneDisclosure'] == true;
    bool allowEmail = profile['allowEmailDisclosure'] == true;

    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('Emergency Contact'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Choose which contact details can be shared '
                    'when Lost Pet Mode is active.',
                  ),
                  const SizedBox(height: 16),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Share Phone Number'),
                    subtitle: Text(
                      (profile['phoneNumber'] ?? '').toString().isEmpty
                          ? 'Add a phone number in Edit Profile first.'
                          : profile['phoneNumber'].toString(),
                    ),
                    value: allowPhone,
                    activeThumbColor: green,
                    onChanged: (profile['phoneNumber'] ?? '').toString().isEmpty
                        ? null
                        : (value) {
                            setDialogState(() => allowPhone = value);
                          },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Share Email Address'),
                    subtitle: Text(user.email ?? 'No email available'),
                    value: allowEmail,
                    activeThumbColor: green,
                    onChanged: user.email == null
                        ? null
                        : (value) {
                            setDialogState(() => allowEmail = value);
                          },
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Your contact details will only be eligible '
                    'for disclosure while Lost Pet Mode is active. '
                    'Anyone who sees disclosed details may save them.',
                    style: TextStyle(fontSize: 12, color: PawLinkStyle.secondaryText),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: saving
                    ? null
                    : () async {
                        setDialogState(() => saving = true);

                        try {
                          await profileRef.set({
                            'allowPhoneDisclosure': allowPhone,
                            'allowEmailDisclosure': allowEmail,
                            'updatedAt': FieldValue.serverTimestamp(),
                          }, SetOptions(merge: true));

                          if (!dialogContext.mounted) return;

                          Navigator.pop(dialogContext);

                          if (!mounted) return;

                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Emergency contact preferences saved.',
                              ),
                            ),
                          );
                        } catch (e) {
                          if (!dialogContext.mounted) return;

                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(
                              content: Text('Unable to save settings: $e'),
                            ),
                          );

                          setDialogState(() => saving = false);
                        }
                      },
                child: saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _privacySecurity() async {
    final user = currentUser;
    if (user == null) return;

    await user.reload();

    final refreshedUser = FirebaseAuth.instance.currentUser;
    if (!mounted) return;

    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Privacy & Security'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Email: ${refreshedUser?.email ?? '-'}'),
            const SizedBox(height: 12),
            Text(
              'Email Verification: '
              '${refreshedUser?.emailVerified == true ? 'Verified' : 'Not Verified'}',
            ),
            const SizedBox(height: 12),
            const Text(
              'Your profile information is stored privately '
              'in Firebase Firestore.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _logoutUser() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await NotificationService.unregisterDevice();
      await FirebaseAuth.instance.signOut();
      await prefs.setBool('remember_me', false);

      if (!mounted) return;

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (context) => const LoginScreen()),
        (route) => false,
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Logout failed: $e')));
    }
  }

  Widget _menuItem({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      leading: CircleAvatar(
        backgroundColor: lightGreen,
        child: Icon(icon, color: green),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 12),
      child: Text(
        title,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _menuCard(List<Widget> children) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: PawLinkStyle.cardRadius,
        border: Border.all(color: const Color(0xFFEAEAEA)),
      ),
      child: Column(children: children),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = currentUser;

    if (user == null) {
      return const Scaffold(body: Center(child: Text('Please log in first.')));
    }

    return Scaffold(
      backgroundColor: PawLinkStyle.ivory,
      appBar: AppBar(
        backgroundColor: PawLinkStyle.mist,
        centerTitle: true,
        title: const Text(
          'My Profile',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: profileRef.snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text('Unable to load profile.'));
          }

          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final profile = snapshot.data!.data() ?? {};

          final name = (profile['fullName'] ?? user.displayName ?? 'Pet Owner')
              .toString();

          final email = user.email ?? 'No email available';

          return SafeArea(
            child: PawLinkScrollBody(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: lightGreen,
                      borderRadius: PawLinkStyle.cardRadius,
                    ),
                    child: Column(
                      children: [
                        const CircleAvatar(
                          radius: 43,
                          backgroundColor: Colors.white,
                          child: Icon(
                            Icons.person_rounded,
                            size: 48,
                            color: green,
                          ),
                        ),
                        const SizedBox(height: 13),
                        Text(
                          name,
                          style: PawLinkStyle.appHeadline,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          email,
                          style: const TextStyle(
                            fontSize: 13,
                            color: PawLinkStyle.secondaryText,
                          ),
                        ),
                        const SizedBox(height: 13),
                        const Chip(
                          label: Text('Pet Owner'),
                          backgroundColor: Colors.white,
                        ),
                      ],
                    ),
                  ),

                  _sectionTitle('Account Information'),

                  _menuCard([
                    _menuItem(
                      icon: Icons.person_outline,
                      title: 'Edit Profile',
                      subtitle: 'Update your personal information',
                      onTap: () => _editProfile(profile),
                    ),
                    const Divider(height: 1, indent: 65),
                    _menuItem(
                      icon: Icons.phone_outlined,
                      title: 'Emergency Contact',
                      subtitle: 'Manage your approved contact details',
                      onTap: () => _emergencyContact(profile),
                    ),
                  ]),

                  _sectionTitle('Settings & Security'),

                  _menuCard([
                    _menuItem(
                      icon: Icons.lock_outline,
                      title: 'Privacy & Security',
                      subtitle: 'View your account security information',
                      onTap: _privacySecurity,
                    ),
                  ]),

                  const SizedBox(height: 28),

                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _logoutUser,
                      icon: const Icon(
                        Icons.logout_rounded,
                        color: Color(0xFFE94B5B),
                      ),
                      label: const Text(
                        'Log Out',
                        style: TextStyle(
                          color: Color(0xFFE94B5B),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 25),

                  const Center(
                    child: Text(
                      'PawLink • Prototype Version',
                      style: TextStyle(color: PawLinkStyle.secondaryText, fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
