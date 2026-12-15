import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlink/screens/login_screen.dart';
import 'package:pawlink/screens/public_pet_web_screen.dart';
import 'package:pawlink/screens/qr_code_screen.dart';
import 'package:pawlink/theme/pawlink_style.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:pawlink/screens/register_screen.dart';

Future<void> _show(WidgetTester tester, Widget screen) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 568);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: PawLinkStyle.theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(2)),
        child: child!,
      ),
      home: screen,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final (name, screen, footer) in [
    ('Login', const LoginScreen(), 'Register'),
    ('Register', const RegisterScreen(), 'Log In'),
  ]) {
    testWidgets('$name fits a normal phone viewport', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 873);
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
      tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(theme: PawLinkStyle.theme, home: screen),
      );

      await tester.pumpAndSettle();

      final scroll = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(SingleChildScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );

      expect(scroll.position.maxScrollExtent, closeTo(0, 0.1));
      expect(find.text(footer).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'sign-in and recovery controls work in a narrow keyboard viewport',
    (tester) async {
      await _show(tester, const LoginScreen());
      final password = find.byType(TextField).last;
      await tester.ensureVisible(password);
      await tester.showKeyboard(password);
      tester.view.viewInsets = const FakeViewPadding(bottom: 235);
      await tester.pumpAndSettle();
      await tester.ensureVisible(password);
      expect(password.hitTestable(), findsOneWidget);
      final remember = find.byType(Checkbox);
      final login = find.text('Log In');
      final forgot = find.text('Forgot Password?');
      for (final control in [remember, login, forgot]) {
        await tester.ensureVisible(control);
        expect(control.hitTestable(), findsOneWidget);
      }
      await tester.tap(forgot);
      await tester.pumpAndSettle();
      expect(find.text('Reset Password'), findsOneWidget);
      expect(find.text('Cancel').hitTestable(), findsOneWidget);
      expect(find.text('Send Link').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('QR actions stay reachable at large text on a narrow phone', (
    tester,
  ) async {
    await _show(
      tester,
      QRCodeScreen(
        petId: 'demoPetQr',
        watchPet: (_) => Stream.value({
          'name': 'Pet with a long registered name',
          'publicId': 'demoPetQrPublic123456789',
          'lostMode': false,
        }),
        requestQrIdentity: (_) async => false,
      ),
    );
    final qr = tester.getSize(find.byType(QrImageView));
    expect(qr.width, qr.height);
    expect(qr.width, lessThan(230));
    for (final label in [
      'Share QR',
      'Download QR Code',
      'Preview Public Pet Page',
    ]) {
      final control = find.text(label);
      await tester.ensureVisible(control);
      expect(control.hitTestable(), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('public Lost Mode and finder action fit narrow enlarged text', (
    tester,
  ) async {
    const lost = (
      fromCache: false,
      pet: <String, dynamic>{
        'name': 'A pet with a long registered name',
        'breed': 'An unusually long registered breed description',
        'lostPetMode': true,
      },
    );
    late final StreamController<PublicPetSnapshot> status;
    status = StreamController.broadcast(onListen: () => status.add(lost));
    try {
      await _show(
        tester,
        PublicPetWebScreen(
          publicId: 'demoPetQrPublic123456789',
          watchStatus: () => status.stream,
          fetchStatus: () async => lost,
          fetchContact: () async => {'available': false},
          networkChanges: const Stream.empty(),
        ),
      );
      for (final label in ['Status: MISSING', 'I Found This Pet']) {
        final control = find.text(label);
        expect(control, findsOneWidget);
        await tester.ensureVisible(control);
        expect(control.hitTestable(), findsOneWidget);
      }
      expect(find.text('Call Owner'), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await status.close();
    }
  });
}
