import '../theme/pawlink_style.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class EmailOTPScreen extends StatefulWidget {
  final String petId;
  final String petName;

  const EmailOTPScreen({
    super.key,
    required this.petId,
    required this.petName,
  });

  @override
  State<EmailOTPScreen> createState() => _EmailOTPScreenState();
}

class _EmailOTPScreenState extends State<EmailOTPScreen> {
  static const Color green = PawLinkStyle.midnight;
  static const Color lightGreen = PawLinkStyle.coral;

  final otpController = TextEditingController();
  final formKey = GlobalKey<FormState>();

  final FirebaseFunctions functions =
      FirebaseFunctions.instanceFor(region: 'asia-southeast1');

  bool isSubmitting = false;
  bool isResending = false;

  @override
  void dispose() {
    otpController.dispose();
    super.dispose();
  }

  void showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  String errorMessage(Object error) {
    if (error is FirebaseFunctionsException) {
      return error.message ?? 'Verification failed.';
    }

    return 'Something went wrong. Please try again.';
  }

  Future<void> verifyOTP() async {
    if (isSubmitting || isResending) return;

    if (!formKey.currentState!.validate()) return;

    setState(() => isSubmitting = true);

    try {
      final callable = functions.httpsCallable('verifyLostPetOTP');

      final result = await callable.call<Map<String, dynamic>>({
        'petId': widget.petId,
        'code': otpController.text.trim(),
      });

      if (result.data['success'] != true) {
        throw Exception('Verification was not successful.');
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Lost Pet Mode activated for ${widget.petName}!',
          ),
          backgroundColor: green,
        ),
      );

      Navigator.pop(context, true);
    } catch (error) {
      showMessage(errorMessage(error));
    } finally {
      if (mounted) {
        setState(() => isSubmitting = false);
      }
    }
  }

  Future<void> resendOTP() async {
    if (isSubmitting || isResending) return;

    setState(() => isResending = true);

    try {
      final callable = functions.httpsCallable('requestLostPetOTP');

      await callable.call<Map<String, dynamic>>({
        'petId': widget.petId,
      });

      otpController.clear();

      showMessage(
        'A new verification code has been sent.',
      );
    } catch (error) {
      showMessage(errorMessage(error));
    } finally {
      if (mounted) {
        setState(() => isResending = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PawLinkStyle.ivory,
      appBar: AppBar(
        backgroundColor: PawLinkStyle.coral,
        centerTitle: true,
        title: const Text(
          'Email Verification',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: SafeArea(
        child: PawLinkScrollBody(
          maxWidth: 480,
          padding: const EdgeInsets.all(24),
          child: Form(
            key: formKey,
            child: Column(
              children: [
                const SizedBox(height: 25),

                const CircleAvatar(
                  radius: 50,
                  backgroundColor: lightGreen,
                  child: Icon(
                    Icons.mark_email_read_outlined,
                    color: green,
                    size: 48,
                  ),
                ),

                const SizedBox(height: 25),

                const Text(
                  'Verify Your Identity',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 12),

                Text(
                  'Enter the 6-digit verification code sent to your registered email to activate Lost Pet Mode for ${widget.petName}.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 14,
                    color: PawLinkStyle.secondaryText,
                    height: 1.6,
                  ),
                ),

                const SizedBox(height: 22),

                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: lightGreen,
                    borderRadius: PawLinkStyle.cardRadius,
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.info_outline, color: green),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Your verification code expires after 5 minutes. Check your inbox and spam folder.',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 32),

                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Verification Code',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                TextFormField(
                  controller: otpController,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  maxLength: 6,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                  ],
                  style: const TextStyle(
                    fontSize: 25,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 12,
                  ),
                  decoration: InputDecoration(
                    hintText: '000000',
                    counterText: '',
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
                    if (value == null || value.length != 6) {
                      return 'Please enter a 6-digit code.';
                    }
                    return null;
                  },
                ),

                const SizedBox(height: 25),

                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: isSubmitting || isResending
                        ? null
                        : verifyOTP,
                    icon: const Icon(
                      Icons.verified_user_outlined,
                      color: Colors.white,
                    ),
                    label: Text(
                      isSubmitting
                          ? 'Verifying...'
                          : 'Verify & Activate',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: green,
                      padding: const EdgeInsets.symmetric(
                        vertical: 17,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: PawLinkStyle.cardRadius,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 22),

                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text(
                      "Didn't receive the code?",
                      style: TextStyle(
                        color: PawLinkStyle.secondaryText,
                        fontSize: 13,
                      ),
                    ),
                    TextButton(
                      onPressed: isSubmitting || isResending
                          ? null
                          : resendOTP,
                      child: Text(
                        isResending ? 'Sending...' : 'Resend Code',
                        style: const TextStyle(
                          color: green,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 25),

                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: lightGreen,
                    borderRadius: PawLinkStyle.cardRadius,
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.lock_outline, color: green),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Security Notice: Lost Pet Mode can only be activated after successful server-side verification. Never share your verification code.',
                          style: TextStyle(
                            fontSize: 12,
                            color: PawLinkStyle.secondaryText,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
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