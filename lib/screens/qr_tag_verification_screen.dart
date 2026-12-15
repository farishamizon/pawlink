import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/pawlink_style.dart';

enum QrTagAction {
  replace('Replace QR Tag'),
  recover('Recover QR Tag'),
  revoke('Revoke QR Tag'),
  issue('Generate New QR Tag');

  const QrTagAction(this.label);
  final String label;
}

class QrTagVerificationScreen extends StatefulWidget {
  const QrTagVerificationScreen({
    super.key,
    required this.action,
    required this.verify,
  });

  final QrTagAction action;
  final Future<int> Function(String code) verify;

  @override
  State<QrTagVerificationScreen> createState() =>
      _QrTagVerificationScreenState();
}

class _QrTagVerificationScreenState extends State<QrTagVerificationScreen> {
  final _code = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _working = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_working || !_form.currentState!.validate()) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final version = await widget.verify(_code.text);
      if (mounted) Navigator.pop(context, version);
    } on FirebaseFunctionsException catch (error) {
      if (mounted) {
        setState(() => _error = error.message ?? 'Unable to verify this code.');
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Unable to complete the QR tag change. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_working,
    child: Scaffold(
      appBar: AppBar(title: Text(widget.action.label)),
      body: SafeArea(
        child: PawLinkScrollBody(
          maxWidth: 480,
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Verify your email', style: PawLinkStyle.appHeadline),
                const SizedBox(height: 10),
                const Text(
                  'Enter the six-digit code sent to your verified account email. '
                  'It is valid for five minutes and only for this action.',
                ),
                const SizedBox(height: 18),
                TextFormField(
                  controller: _code,
                  enabled: !_working,
                  decoration: const InputDecoration(
                    labelText: 'Verification code',
                  ),
                  keyboardType: TextInputType.number,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => _submit(),
                  validator: (value) =>
                      value?.length == 6 ? null : 'Enter the six-digit code.',
                ),
                if (_error case final error?) ...[
                  const SizedBox(height: 10),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                if (_working)
                  const LinearProgressIndicator(
                    semanticsLabel: 'Verifying code',
                  ),
                FilledButton(
                  onPressed: _working ? null : _submit,
                  child: Text(_working ? 'Verifying…' : 'Verify and continue'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
