import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlink/screens/pet_portrait.dart';
import 'package:pawlink/screens/public_pet_web_screen.dart';
import 'package:pawlink/theme/pawlink_style.dart';

const normal = (
  fromCache: false,
  pet: <String, dynamic>{'name': 'Test pet', 'lostPetMode': false},
);
const lost = (
  fromCache: false,
  pet: <String, dynamic>{'name': 'Test pet', 'lostPetMode': true},
);
const authorized = <String, dynamic>{
  'available': true,
  'phoneNumber': '+60123456789',
};
const unknown =
    "Status unknown \u2014 unable to verify the pet's current status.";

void main() {
  late StreamController<PublicPetSnapshot> status;
  late StreamController<bool> network;
  late Future<PublicPetSnapshot> Function() server;
  late Future<Map<String, dynamic>> Function() contact;
  late List<Uri> launches;
  late int contactCalls;

  setUp(() {
    status = StreamController.broadcast();
    network = StreamController.broadcast(sync: true);
    server = () async => normal;
    contact = () async => authorized;
    launches = [];
    contactCalls = 0;
  });
  tearDown(() async {
    await status.close();
    await network.close();
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PublicPetWebScreen(
          publicId: 'SyntheticPublicId123456789',
          watchStatus: () => status.stream,
          fetchStatus: () => server(),
          fetchContact: () {
            contactCalls++;
            return contact();
          },
          networkChanges: network.stream,
          launchContact: (uri) async {
            launches.add(uri);
            return true;
          },
        ),
      ),
    );
  }

  Future<void> emit(WidgetTester tester, PublicPetSnapshot value) async {
    status.add(value);
    await tester.pump();
    await tester.pump();
  }

  Future<void> tapContact(WidgetTester tester, String label) async {
    final button = find.text(label);
    await tester.scrollUntilVisible(button, 160);
    await tester.tap(button);
    await tester.pump();
  }

  testWidgets('finder report action is gated by the current public mode', (
    tester,
  ) async {
    await open(tester);
    await emit(tester, normal);
    final action = find.text('I Found This Pet', skipOffstage: false);
    expect(action, findsNothing);
    expect(
      tester.widget<Text>(find.text('Status: NORMAL')).style?.color,
      PawLinkStyle.success,
    );
    await emit(tester, lost);
    expect(
      tester.widget<Text>(find.text('Status: MISSING')).style?.color,
      PawLinkStyle.warning,
    );
    await tester.scrollUntilVisible(action, 160);
    expect(action, findsOneWidget);
    await emit(tester, normal);
    expect(action, findsNothing);
  });

  testWidgets('portrait survives Lost Mode and follows photo replacements', (
    tester,
  ) async {
    await open(tester);
    const initial = 'https://example.invalid/profile.jpg?v=1';
    const replacement = 'https://example.invalid/profile.jpg?v=2';
    await emit(tester, (
      fromCache: false,
      pet: {...normal.pet, 'photoUrl': initial},
    ));
    expect(
      tester.widget<PetPortrait>(find.byType(PetPortrait)).photoUrl,
      initial,
    );
    await emit(tester, (
      fromCache: false,
      pet: {...lost.pet, 'photoUrl': replacement},
    ));
    expect(
      tester.widget<PetPortrait>(find.byType(PetPortrait)).photoUrl,
      replacement,
    );
    expect(find.text('Test pet has been reported missing!'), findsOneWidget);
    await emit(tester, (
      fromCache: true,
      pet: {...lost.pet, 'photoUrl': replacement},
    ));
    expect(find.byType(PetPortrait), findsNothing);
  });

  testWidgets('loaded shell times out without a server snapshot', (
    tester,
  ) async {
    // A fresh browser without cached app resources cannot reach this widget.
    await open(tester);
    await tester.pump(const Duration(seconds: 8));
    expect(find.text(unknown), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(contactCalls, 0);
  });

  for (final value in [normal, lost]) {
    testWidgets(
      'cached status is unverified for lost=${value.pet['lostPetMode']}',
      (tester) async {
        await open(tester);
        await emit(tester, (fromCache: true, pet: value.pet));
        expect(find.text(unknown), findsOneWidget);
        expect(contactCalls, 0);
        expect(find.text('Call Owner'), findsNothing);
      },
    );
  }

  testWidgets(
    'offline clears visible contact and reconnection fetches Normal',
    (tester) async {
      await open(tester);
      await emit(tester, lost);
      expect(find.text('+60123456789'), findsOneWidget);
      expect(find.text('Email Owner'), findsNothing);
      network.add(false);
      await tester.pump();
      expect(find.text(unknown), findsOneWidget);
      expect(find.text('+60123456789'), findsNothing);
      network.add(true);
      await tester.pump();
      await tester.pump();
      expect(find.text('Status: NORMAL'), findsOneWidget);
      expect(contactCalls, 1);
    },
  );

  testWidgets('contact expires and failed re-verification leaves it hidden', (
    tester,
  ) async {
    await open(tester);
    await emit(tester, lost);
    await tester.pump(const Duration(seconds: 30));
    expect(find.text('+60123456789'), findsNothing);
    expect(find.text('Call Owner'), findsNothing);
    contact = () async => throw StateError('network unavailable');
    await tapContact(tester, 'Verify owner contact');
    expect(find.text(unknown), findsOneWidget);
    expect(find.text('+60123456789'), findsNothing);
  });

  testWidgets('late contact response cannot restore invalidated contact', (
    tester,
  ) async {
    final pending = Completer<Map<String, dynamic>>();
    contact = () => pending.future;
    await open(tester);
    await emit(tester, lost);
    await emit(tester, (fromCache: true, pet: lost.pet));
    pending.complete(authorized);
    await tester.pump();
    expect(find.text(unknown), findsOneWidget);
    expect(find.text('+60123456789'), findsNothing);
  });

  testWidgets(
    'revocation hides the finder action even when contact was in flight',
    (tester) async {
      final pending = Completer<Map<String, dynamic>>();
      contact = () => pending.future;
      await open(tester);
      await emit(tester, lost);
      expect(find.text('I Found This Pet'), findsOneWidget);
      await emit(tester, (fromCache: false, pet: null));
      pending.complete(authorized);
      await tester.pumpAndSettle();
      expect(find.text('QR tag unavailable'), findsOneWidget);
      expect(find.text('I Found This Pet'), findsNothing);
      expect(find.text('+60123456789'), findsNothing);
    },
  );

  testWidgets(
    'retry obtains server state, invalid data and cache misses are unknown',
    (tester) async {
      await open(tester);
      await emit(tester, (fromCache: false, pet: {'lostPetMode': 'false'}));
      expect(find.text(unknown), findsOneWidget);
      await emit(tester, (fromCache: true, pet: null));
      expect(find.text('Pet profile not found.'), findsNothing);
      server = () async => (fromCache: false, pet: null);
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(find.text('Pet profile not found.'), findsOneWidget);
    },
  );

  testWidgets(
    'contact actions use the fresh callable response or do not launch',
    (tester) async {
      await open(tester);
      await emit(tester, lost);
      final pending = Completer<Map<String, dynamic>>();
      contact = () => pending.future;
      await tapContact(tester, 'Call Owner');
      expect(contactCalls, 2);
      expect(launches, isEmpty);
      expect(find.text('+60123456789'), findsNothing);
      pending.complete({'available': true, 'phoneNumber': '+60111111111'});
      await tester.pump();
      expect(launches.single, Uri(scheme: 'tel', path: '+60111111111'));
      contact = () async => {'available': false};
      await tapContact(tester, 'Call Owner');
      expect(launches, hasLength(1));
      expect(find.text('+60111111111'), findsNothing);
    },
  );
}
