import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlink/firebase_environment.dart';
import 'package:pawlink/screens/qr_code_screen.dart';
import 'package:pawlink/screens/qr_tag_verification_screen.dart';
import 'package:qr_flutter/qr_flutter.dart';

const _petId = 'syntheticPetForQr';
const _publicId = 'syntheticPublicId123456789';
const _pet = <String, dynamic>{'name': 'Synthetic cat', 'lostMode': false};
const _actions = ['Share QR', 'Download QR Code', 'Preview Public Pet Page'];

Finder _button(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
);

void _expectQrActions(WidgetTester tester, {required bool enabled}) {
  for (final label in _actions) {
    expect(
      tester.widget<ButtonStyleButton>(_button(label)).enabled,
      enabled,
      reason: label,
    );
  }
}

Future<void> _showQrScreen(
  WidgetTester tester,
  StreamController<Map<String, dynamic>?> pets,
  Future<bool> Function(String) request,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(800, 1200);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    MaterialApp(
      home: QRCodeScreen(
        petId: _petId,
        watchPet: (petId) {
          expect(petId, _petId);
          return pets.stream;
        },
        requestQrIdentity: request,
      ),
    ),
  );
  pets.add(_pet);
  await tester.pump();
}

void main() {
  testWidgets(
    'QR-SYNC-UI-01 reconciles active tags once and skips revoked tags',
    (tester) async {
      final pets = StreamController<Map<String, dynamic>?>.broadcast();

      final requests = <String>[];
      var generationCalls = 0;

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 1200);

      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      try {
        await tester.pumpWidget(
          MaterialApp(
            home: QRCodeScreen(
              petId: _petId,
              watchPet: (_) => pets.stream,
              requestQrIdentity: (_) async {
                generationCalls++;
                return false;
              },
              reconcilePublicProfile: (petId, publicId) async {
                expect(petId, _petId);
                requests.add(publicId);
              },
            ),
          ),
        );

        // No QR identity: do not synchronize or generate.
        pets.add(_pet);
        await tester.pumpAndSettle();

        expect(requests, isEmpty);
        expect(generationCalls, 0);

        // Active legacy QR: synchronize once.
        pets.add({..._pet, 'publicId': _publicId});
        await tester.pumpAndSettle();

        expect(requests, [_publicId]);
        expect(find.byType(QrImageView), findsOneWidget);

        // Repeated snapshot: no duplicate synchronization.
        pets.add({..._pet, 'publicId': _publicId});
        await tester.pumpAndSettle();

        expect(requests, [_publicId]);

        // Revoked QR: do not synchronize or generate.
        pets.add({..._pet, 'qrTagVersion': 2});
        await tester.pumpAndSettle();

        expect(requests, [_publicId]);
        expect(generationCalls, 0);
        expect(find.byType(QrImageView), findsNothing);
        expect(find.text('Tag status: Revoked'), findsOneWidget);

        // Newly issued QR: synchronize the new identity.
        const newId = 'replacementPublicId123456789';

        pets.add({..._pet, 'publicId': newId, 'qrTagVersion': 3});

        await tester.pumpAndSettle();

        expect(requests, [_publicId, newId]);
        expect(generationCalls, 0);
        expect(find.byType(QrImageView), findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await pets.close();
      }
    },
  );
  testWidgets(
    'an invalid legacy tag offers recovery without exposing QR actions',
    (tester) async {
      final pets = StreamController<Map<String, dynamic>?>.broadcast();
      try {
        await _showQrScreen(tester, pets, (_) async => false);
        pets.add({..._pet, 'publicId': 'postscreeninglost', 'lostMode': true});
        await tester.pumpAndSettle();
        expect(find.text('Tag status: Invalid'), findsOneWidget);
        expect(find.text('Recover QR Tag'), findsOneWidget);
        expect(find.byType(QrImageView), findsNothing);
        _expectQrActions(tester, enabled: false);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await pets.close();
      }
    },
  );
  testWidgets(
    'owner sees active and revoked states and a warning for a missing pet',
    (tester) async {
      final pets = StreamController<Map<String, dynamic>?>.broadcast();
      try {
        await _showQrScreen(tester, pets, (_) async => false);
        pets.add({..._pet, 'publicId': _publicId, 'lostMode': true});
        await tester.pumpAndSettle();
        expect(find.text('Tag status: Active'), findsOneWidget);
        final replace = find.text('Replace QR Tag');
        await tester.ensureVisible(replace);
        await tester.tap(replace);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.textContaining('Your pet is missing'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        pets.add({..._pet, 'qrTagVersion': 2, 'lostMode': true});
        await tester.pumpAndSettle();
        expect(find.text('Tag status: Revoked'), findsOneWidget);
        expect(find.text('Generate New QR Tag'), findsOneWidget);
        expect(find.byType(QrImageView), findsNothing);
        _expectQrActions(tester, enabled: false);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await pets.close();
      }
    },
  );

  testWidgets(
    'QR verification validates code format and displays a rejection',
    (tester) async {
      final codes = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: QrTagVerificationScreen(
            action: QrTagAction.revoke,
            verify: (code) async {
              codes.add(code);
              throw FirebaseFunctionsException(
                code: 'permission-denied',
                message: 'Incorrect verification code.',
              );
            },
          ),
        ),
      );
      final submit = find.text('Verify and continue');
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('Enter the six-digit code.'), findsOneWidget);
      expect(codes, isEmpty);
      await tester.enterText(find.byType(TextFormField), '123456');
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(codes, ['123456']);
      expect(find.text('Incorrect verification code.'), findsOneWidget);
    },
  );
  testWidgets('QR-REG-03 waits for one request and a saved public ID', (
    tester,
  ) async {
    final pets = StreamController<Map<String, dynamic>?>.broadcast();
    final generation = Completer<bool>();
    final requests = <String>[];
    final generate = _button('Generate QR code');
    try {
      await _showQrScreen(tester, pets, (petId) {
        requests.add(petId);
        return generation.future;
      });
      expect(tester.widget<ButtonStyleButton>(generate).enabled, isTrue);
      _expectQrActions(tester, enabled: false);

      // Keep the original button mounted so the second interaction also
      // exercises the request guard before the disabled UI is rebuilt.
      await tester.tap(generate);
      await tester.tap(generate);
      expect(requests, [_petId]);
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Generating QR code...'), findsOneWidget);
      expect(generate, findsNothing);
      expect(find.byType(QrImageView), findsNothing);
      _expectQrActions(tester, enabled: false);

      generation.complete(true);
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(generate, findsNothing);
      expect(find.byType(QrImageView), findsNothing);
      _expectQrActions(tester, enabled: false);

      pets.add({..._pet, 'publicId': _publicId});
      await tester.pump();

      final qr = tester.widget<QrImageView>(find.byType(QrImageView));
      expect(qr.key, ValueKey(publicPetLink(_publicId)));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(generate, findsNothing);
      _expectQrActions(tester, enabled: true);
      expect(requests, [_petId]);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      if (!generation.isCompleted) generation.complete(false);
      final closed = pets.close();
      await tester.pump();
      await closed;
    }
  });

  testWidgets(
    'a rejected QR generation keeps actions disabled and allows retry',
    (tester) async {
      final pets = StreamController<Map<String, dynamic>?>.broadcast();
      final attempts = <Completer<bool>>[];
      final generate = _button('Generate QR code');
      const errorMessage = 'Please complete the pet profile first.';
      try {
        await _showQrScreen(tester, pets, (petId) {
          expect(petId, _petId);
          final attempt = Completer<bool>();
          attempts.add(attempt);
          return attempt.future;
        });
        await tester.tap(generate);
        await tester.pump();
        expect(attempts, hasLength(1));
        attempts.single.completeError(
          FirebaseFunctionsException(
            code: 'failed-precondition',
            message: errorMessage,
          ),
        );
        await tester.pump();

        expect(find.text(errorMessage), findsOneWidget);
        expect(find.byType(QrImageView), findsNothing);
        expect(tester.widget<ButtonStyleButton>(generate).enabled, isTrue);
        _expectQrActions(tester, enabled: false);

        await tester.tap(generate);
        await tester.pump();
        expect(attempts, hasLength(2));
        expect(find.text(errorMessage), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(generate, findsNothing);
        _expectQrActions(tester, enabled: false);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        for (final attempt in attempts) {
          if (!attempt.isCompleted) attempt.complete(false);
        }
        final closed = pets.close();
        await tester.pump();
        await closed;
      }
    },
  );
}
