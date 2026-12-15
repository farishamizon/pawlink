import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlink/screens/dashboard_header.dart';
import 'package:pawlink/screens/dashboard_screen.dart';
import 'package:pawlink/theme/pawlink_style.dart';
import 'package:pawlink/theme/pawlink_brand.dart';

const _sizes = [
  Size(320, 568),
  Size(360, 640),
  Size(360, 800),
  Size(393, 873),
  Size(412, 915),
  Size(430, 932),
  Size(800, 1280),
];

const _actions = {
  'Add Pet': DashboardDestination.addPet,
  'QR Code': DashboardDestination.qrCode,
  'Lost Pet Mode': DashboardDestination.lostPetMode,
  'Found Pet Reports': DashboardDestination.foundPetReports,
};

Future<void> _dashboard(
  WidgetTester tester, {
  required Size size,
  double textScale = 1,
  List<DashboardDestination>? opened,
  ValueChanged<String>? onOpenPet,
  int petCount = 12,
  List<DashboardPet>? records,
  int reminderCount = 10,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
  tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
  addTearDown(tester.view.reset);

  final tomorrow = DateTime.now().add(const Duration(days: 1));
  await tester.pumpWidget(
    MaterialApp(
      theme: PawLinkStyle.theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: OwnerDashboard(
        ownerName: Stream.value('A long Demo Owner account name'),
        unreadAlerts: Stream.value(true),
        pets: Stream.value(
          records ?? [for (var i = 1; i <= petCount; i++) _pet(i)],
        ),
        reminders: Stream.value([
          for (var i = 1; i <= reminderCount; i++)
            {
              'title': i == 1
                  ? 'Upcoming reminder 1 with a very long title'
                  : 'Upcoming reminder $i',
              'petName': 'Pet $i with a very long registered name',
              'eventDateTime': Timestamp.fromDate(
                DateTime(
                  tomorrow.year,
                  tomorrow.month,
                  tomorrow.day + i,
                  14,
                  15,
                ),
              ),
              'reminderDateTime': Timestamp.fromDate(
                DateTime(
                  tomorrow.year,
                  tomorrow.month,
                  tomorrow.day + i,
                  8,
                  11,
                ),
              ),
              'type': 'Vaccination',
            },
          {
            'title': 'Cancelled reminder',
            'status': 'cancelled',
            'reminderDateTime': Timestamp.fromDate(tomorrow),
          },
        ]),
        onOpen: (destination) => opened?.add(destination),
        onOpenPet: onOpenPet ?? (_) {},
      ),
    ),
  );
  await tester.pumpAndSettle();
}

DashboardPet _pet(int number, {String photoUrl = ''}) => (
  id: 'pet-$number',
  name: 'Pet $number with a very long registered name',
  species: number.isEven ? 'Cat' : 'Dog',
  photoUrl: photoUrl,
);

final _carousel = find.byKey(const PageStorageKey('dashboard-pet-carousel'));
Finder _card(int number) => find.byKey(ValueKey('dashboard-pet-pet-$number'));

Finder _scrollable(Axis axis) => find.byWidgetPredicate(
  (widget) =>
      widget is Scrollable && axisDirectionToAxis(widget.axisDirection) == axis,
);

double _scrollExtent(WidgetTester tester) => tester
    .state<ScrollableState>(_scrollable(Axis.vertical))
    .position
    .maxScrollExtent;

class _PhotoClient extends Fake implements HttpClient {
  final requests = <String>[];

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requests.add(url.path);
    return _PhotoRequest(url.path == '/missing.png');
  }
}

class _PhotoRequest extends Fake implements HttpClientRequest {
  _PhotoRequest(this.missing);
  final bool missing;

  @override
  Future<HttpClientResponse> close() async => _PhotoResponse(missing);
}

class _PhotoResponse extends Stream<List<int>> implements HttpClientResponse {
  _PhotoResponse(this.missing);
  final bool missing;
  static final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGMQj/cCAAFRAMFyTGx6AAAAAElFTkSuQmCC',
  );

  @override
  int get statusCode => missing ? 404 : 200;
  @override
  int get contentLength => missing ? 0 : _png.length;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => (missing ? const Stream<List<int>>.empty() : Stream.value(_png)).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('Midnight navigation preserves contrasting states and badge', (
    tester,
  ) async {
    final opened = <DashboardDestination>[];
    await _dashboard(tester, size: const Size(393, 873), opened: opened);
    final mark = find.byType(PawLinkMark);
    final wordmark = find.byType(PawLinkWordmark);
    final alerts = find.byTooltip('Unread alerts');
    final owner = find.text('A long Demo Owner account name');
    final mascot = find.byWidgetPredicate(
      (widget) =>
          widget is Image &&
          widget.image is AssetImage &&
          (widget.image as AssetImage).assetName ==
              'assets/branding/dashboard_mascot_compact.webp',
    );
    expect(find.text(pawLinkTagline), findsOneWidget);
    expect(tester.getRect(mark).right, lessThan(tester.getRect(wordmark).left));
    expect(tester.getRect(owner).right, lessThan(tester.getRect(mascot).left));
    expect(tester.getRect(wordmark).overlaps(tester.getRect(alerts)), isFalse);
    await tester.tap(alerts);
    expect(opened, [DashboardDestination.alerts]);

    final navigation = find.byType(NavigationBar);
    final theme = NavigationBarTheme.of(tester.element(navigation));
    const selected = {WidgetState.selected};
    expect(theme.backgroundColor, PawLinkStyle.midnight);
    expect(theme.indicatorColor, PawLinkStyle.butter);
    expect(theme.iconTheme!.resolve(selected)?.color, PawLinkStyle.midnight);
    expect(theme.iconTheme!.resolve({})?.color, PawLinkStyle.ivory);
    expect(theme.labelTextStyle!.resolve(selected)?.color, PawLinkStyle.butter);
    expect(theme.labelTextStyle!.resolve({})?.color, PawLinkStyle.ivory);
    final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find
          .ancestor(
            of: navigation,
            matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
          )
          .first,
    );
    expect(region.value.systemNavigationBarColor, PawLinkStyle.midnight);
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isTrue);
  });

  testWidgets('tablet portrait stacks full-width summaries and a 2×2 grid', (
    tester,
  ) async {
    await _dashboard(tester, size: const Size(800, 1280));
    final welcome = tester.getRect(find.text('Welcome,'));
    final pets = tester.getRect(find.text('Your Pets'));
    final reminders = tester.getRect(find.text('Upcoming Reminders'));
    final actions = tester.getRect(find.text('Quick Actions'));
    final buttons = _actions.keys
        .map(
          (label) => tester.getRect(
            find
                .ancestor(of: find.text(label), matching: find.byType(InkWell))
                .first,
          ),
        )
        .toList();
    final header = tester.getRect(find.byType(DashboardHeader));
    final petCard = tester.getRect(
      find
          .ancestor(of: find.text('Your Pets'), matching: find.byType(Material))
          .first,
    );
    final reminderSection = tester.getRect(
      find
          .ancestor(
            of: find.text('Upcoming Reminders'),
            matching: find.byType(Column),
          )
          .first,
    );
    final headerGap = petCard.top - header.bottom;
    final reminderGap = reminderSection.top - petCard.bottom;
    final actionsGap = actions.top - reminderSection.bottom;
    expect(headerGap, inInclusiveRange(12, 55));
    expect(reminderGap, closeTo(headerGap, 1));
    expect(actionsGap, closeTo(reminderGap, 1));
    expect(welcome.bottom, lessThan(pets.top));
    expect(pets.bottom, lessThan(reminders.top));
    expect(reminders.bottom, lessThan(actions.top));
    expect(tester.getSize(_carousel).width, greaterThan(650));
    expect(buttons[0].top, buttons[1].top);
    expect(buttons[2].top, buttons[3].top);
    expect(buttons[2].top, greaterThan(buttons[0].bottom));
    expect(buttons[0].left, buttons[2].left);
    expect(buttons[1].left, buttons[3].left);
    expect(
      tester.getRect(find.byType(NavigationBar)).top - buttons.last.bottom,
      inInclusiveRange(0, 55),
    );
    expect(_scrollExtent(tester), closeTo(0, .1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('tablet landscape keeps side-by-side summaries without scroll', (
    tester,
  ) async {
    await _dashboard(tester, size: const Size(1280, 800));
    final pets = tester.getRect(find.text('Your Pets'));
    final reminders = tester.getRect(find.text('Upcoming Reminders'));
    expect(pets.left, lessThan(reminders.left));
    expect(pets.top, closeTo(reminders.top, 1));
    for (final label in _actions.keys) {
      expect(find.text(label).hitTestable(), findsOneWidget);
    }
    expect(_scrollExtent(tester), closeTo(0, .1));
    expect(tester.takeException(), isNull);
  });

  for (final size in _sizes) {
    testWidgets(
      '${size.width.toInt()}×${size.height.toInt()} portrait fits with many pets',
      (tester) async {
        final opened = <DashboardDestination>[];
        await _dashboard(tester, size: size, opened: opened);

        expect(tester.takeException(), isNull);
        expect(_scrollExtent(tester), closeTo(0, .1));
        expect(find.text('12 Registered Pets'), findsOneWidget);
        expect(
          find.descendant(
            of: _card(1),
            matching: find.text('Pet 1 with a very long registered name'),
          ),
          findsOneWidget,
        );
        expect(_card(3), findsOneWidget);
        expect(
          tester.getRect(_card(3)).left,
          lessThan(tester.getRect(_carousel).right),
        );
        expect(
          tester.getRect(_card(3)).right,
          greaterThan(tester.getRect(_carousel).right),
        );
        expect(_card(12), findsNothing);
        expect(
          find.text('Upcoming reminder 1 with a very long title'),
          findsOneWidget,
        );
        expect(find.textContaining('2:15 PM'), findsWidgets);
        expect(find.textContaining('8:11 AM'), findsNothing);
        expect(find.text('Upcoming reminder 3'), findsNothing);
        expect(find.text('Cancelled reminder'), findsNothing);

        for (final action in _actions.entries) {
          final label = find.text(action.key).hitTestable();
          expect(label, findsOneWidget);
          final card = find
              .ancestor(of: label, matching: find.byType(InkWell))
              .first;
          expect(tester.getSize(card).height, greaterThanOrEqualTo(48));
          await tester.tap(label);
          expect(opened.last, action.value);
        }
        expect(find.byType(NavigationDestination), findsNWidgets(5));
        expect(find.byTooltip('Unread alerts'), findsOneWidget);
        if (size.width == 393 || size.width == 412) {
          final lastAction = find
              .ancestor(
                of: find.text('Found Pet Reports'),
                matching: find.byType(InkWell),
              )
              .first;
          final footerSpace =
              tester.getTopLeft(find.byType(NavigationBar)).dy -
              tester.getBottomLeft(lastAction).dy;
          expect(footerSpace, inInclusiveRange(0, 62));
        }
      },
    );
  }

  testWidgets(
    'all five bottom destinations and summary shortcuts are accessible',
    (tester) async {
      final opened = <DashboardDestination>[];
      await _dashboard(tester, size: const Size(360, 800), opened: opened);
      final navigation = find.byType(NavigationBar);
      await tester.tap(
        find
            .descendant(
              of: navigation,
              matching: find.byType(NavigationDestination),
            )
            .first,
      );
      expect(opened, isEmpty);
      for (final (index, destination) in const [
        DashboardDestination.pets,
        DashboardDestination.reminders,
        DashboardDestination.alerts,
        DashboardDestination.profile,
      ].indexed) {
        await tester.tap(
          find
              .descendant(
                of: navigation,
                matching: find.byType(NavigationDestination),
              )
              .at(index + 1),
        );
        expect(opened.last, destination);
      }
      await tester.tap(find.byKey(const ValueKey('View all pets')));
      expect(opened.last, DashboardDestination.pets);
      await tester.tap(find.byKey(const ValueKey('View all reminders')));
      expect(opened.last, DashboardDestination.reminders);
      await tester.tap(find.byTooltip('Unread alerts'));
      expect(opened.last, DashboardDestination.alerts);
    },
  );

  for (final (size, scale) in const [
    (Size(280, 440), 1.0),
    (Size(640, 360), 1.0),
    (Size(873, 393), 1.5),
    (Size(320, 568), 2.0),
    (Size(393, 873), 1.5),
    (Size(800, 1280), 2.0),
  ]) {
    testWidgets(
      '${size.width.toInt()}×${size.height.toInt()} at $scale text scale keeps actions reachable',
      (tester) async {
        final opened = <DashboardDestination>[];
        await _dashboard(tester, size: size, textScale: scale, opened: opened);
        expect(tester.takeException(), isNull);
        if (size.height < 500 || size == const Size(320, 568)) {
          expect(_scrollExtent(tester), greaterThan(0));
        }
        expect(find.byType(NavigationDestination), findsNWidgets(5));
        for (final action in _actions.entries) {
          final label = find.text(action.key);
          await tester.ensureVisible(label);
          await tester.pumpAndSettle();
          expect(label.hitTestable(), findsOneWidget);
          await tester.tap(label);
          expect(opened.last, action.value);
        }
        final navigation = find.byType(NavigationBar);
        await tester.tap(
          find
              .descendant(
                of: navigation,
                matching: find.byType(NavigationDestination),
              )
              .last,
        );
        expect(opened.last, DashboardDestination.profile);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('an owner with no pets sees the empty state', (tester) async {
    await _dashboard(
      tester,
      size: const Size(360, 640),
      petCount: 0,
      reminderCount: 0,
    );
    expect(find.text('No registered pets yet.'), findsOneWidget);
    expect(find.text('No upcoming reminders.'), findsOneWidget);
    expect(_carousel, findsNothing);
    expect(_scrollExtent(tester), 0);
  });

  for (final count in [1, 2, 4, 14]) {
    testWidgets(
      '$count pets keep a bounded swipeable preview and open the matching profile',
      (tester) async {
        final visits = <String>[];
        await _dashboard(
          tester,
          size: const Size(393, 873),
          petCount: count,
          onOpenPet: visits.add,
        );
        expect(
          find.text('$count Registered ${count == 1 ? 'Pet' : 'Pets'}'),
          findsOneWidget,
        );
        expect(tester.getSize(_carousel).height, inInclusiveRange(48, 80));
        expect(tester.getSize(_card(1)).height, greaterThanOrEqualTo(48));
        expect(find.text('Dog'), findsWidgets);
        final position = tester
            .state<ScrollableState>(_scrollable(Axis.horizontal))
            .position;
        if (count > 2) {
          expect(position.maxScrollExtent, greaterThan(0));
          await tester.scrollUntilVisible(
            _card(count),
            140,
            scrollable: _scrollable(Axis.horizontal),
          );
          await tester.pumpAndSettle();
          expect(position.pixels, greaterThan(0));
        } else {
          expect(position.maxScrollExtent, closeTo(0, .1));
        }
        await tester.tap(_card(count));
        expect(visits, ['pet-$count']);
        expect(_scrollExtent(tester), 0);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'carousel loads visible images once and falls back for missing photos',
    (tester) async {
      final client = _PhotoClient();
      debugNetworkImageHttpClientProvider = () => client;
      try {
        const host = 'https://dashboard-photos.example.test';
        await tester.runAsync(() async {
          await _dashboard(
            tester,
            size: const Size(393, 873),
            records: [
              _pet(1, photoUrl: '$host/shared.png'),
              _pet(2, photoUrl: '$host/shared.png'),
              _pet(3, photoUrl: '$host/missing.png'),
              _pet(4),
              for (var index = 5; index <= 12; index++)
                _pet(index, photoUrl: '$host/offscreen-$index.png'),
            ],
          );
          final firstImage = tester.widget<Image>(
            find.descendant(of: _card(1), matching: find.byType(Image)),
          );
          final frame = Completer<void>();
          final imageStream = firstImage.image.resolve(
            ImageConfiguration.empty,
          );
          final listener = ImageStreamListener((image, _) {
            image.dispose();
            if (!frame.isCompleted) frame.complete();
          }, onError: (error, stack) => frame.completeError(error, stack));
          imageStream.addListener(listener);
          try {
            await frame.future.timeout(const Duration(seconds: 5));
          } finally {
            imageStream.removeListener(listener);
          }
        });
        await tester.pumpAndSettle();
        expect(
          client.requests.where((path) => path == '/shared.png'),
          hasLength(1),
        );
        expect(
          client.requests.where((path) => path.startsWith('/offscreen')),
          isEmpty,
        );
        expect(
          find.descendant(of: _card(1), matching: find.byType(RawImage)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: _card(3), matching: find.byIcon(Icons.pets)),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          _card(4),
          100,
          scrollable: _scrollable(Axis.horizontal),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: _card(4), matching: find.byIcon(Icons.pets)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      } finally {
        debugNetworkImageHttpClientProvider = null;
      }
    },
  );
}
