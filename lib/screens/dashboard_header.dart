import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/pawlink_brand.dart';
import '../theme/pawlink_style.dart';

class DashboardHeader extends StatelessWidget {
  const DashboardHeader({
    super.key,
    required this.ownerName,
    required this.fallbackName,
    required this.unreadAlerts,
    required this.onOpenAlerts,
    required this.compact,
    required this.short,
    required this.tabletPortrait,
  });

  final Stream<String>? ownerName;
  final String fallbackName;
  final Stream<bool>? unreadAlerts;
  final VoidCallback onOpenAlerts;
  final bool compact;
  final bool short;
  final bool tabletPortrait;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final largeText = MediaQuery.textScalerOf(context).scale(14) > 17.5;
      final inset = (width * .075).clamp(16.0, 48.0);
      final artworkWidth = math.min(
        width * (short ? .36 : .43),
        tabletPortrait ? 300.0 : 250.0,
      );
      final footer = short
          ? 12.0
          : compact
          ? 19.0
          : (tabletPortrait ? 52.0 : 33.0);
      return ColoredBox(
        color: PawLinkStyle.midnight,
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(painter: _HeaderScenery(showPaws: !largeText)),
            ),
            if (!largeText)
              Positioned(
                bottom: 6,
                right: inset * .55,
                width: artworkWidth,
                height: compact ? 82 : (tabletPortrait ? 148 : 104),
                child: Image.asset(
                  'assets/branding/dashboard_mascot_compact.webp',
                  fit: BoxFit.contain,
                  alignment: Alignment.bottomRight,
                  excludeFromSemantics: true,
                ),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(inset, 2, inset, footer),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      PawLinkMark(
                        size: compact ? 32 : (tabletPortrait ? 50 : 40),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: PawLinkWordmark(
                          fontSize: compact ? 19 : (tabletPortrait ? 28 : 23),
                        ),
                      ),
                      StreamBuilder<bool>(
                        stream: unreadAlerts,
                        builder: (context, snapshot) {
                          final unread = snapshot.data ?? false;
                          return IconButton(
                            tooltip: unread ? 'Unread alerts' : 'Open alerts',
                            onPressed: onOpenAlerts,
                            style: IconButton.styleFrom(
                              backgroundColor: PawLinkStyle.ivory,
                              foregroundColor: PawLinkStyle.midnight,
                              minimumSize: const Size.square(32),
                              padding: const EdgeInsets.all(7),
                              tapTargetSize: MaterialTapTargetSize.padded,
                            ),
                            icon: Badge(
                              isLabelVisible: unread,
                              child: const Icon(
                                Icons.notifications_none_rounded,
                                size: 20,
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  Padding(
                    padding: EdgeInsets.only(
                      right: largeText
                          ? 0
                          : math.max(0, artworkWidth - inset * .4),
                    ),
                    child: StreamBuilder<String>(
                      stream: ownerName,
                      builder: (context, snapshot) {
                        final name = snapshot.data ?? fallbackName;
                        final detail = TextStyle(
                          color: PawLinkStyle.ivory,
                          height: 1.12,
                          fontSize: compact ? 11 : (tabletPortrait ? 16 : 13),
                        );
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Welcome,', style: detail),
                            Text(
                              name.trim().isEmpty ? 'Pet Owner' : name,
                              maxLines: largeText ? 2 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: detail.copyWith(
                                fontSize: compact
                                    ? 20
                                    : (tabletPortrait ? 34 : 25),
                                fontWeight: FontWeight.w900,
                                height: 1.13,
                              ),
                            ),
                            Text(
                              pawLinkTagline,
                              maxLines: short ? 1 : null,
                              overflow: short ? TextOverflow.ellipsis : null,
                              style: detail,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: short ? 12 : 23,
              child: const IgnorePointer(
                child: CustomPaint(painter: _HeaderWave()),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _HeaderScenery extends CustomPainter {
  const _HeaderScenery({required this.showPaws});

  final bool showPaws;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final width = size.width;
    final height = size.height;
    final clouds = Paint()..color = const Color(0xFF2B3D55);
    final radius = math.min(height * .27, 58.0);
    for (final (x, y, scale) in [
      (.51, .98, .72),
      (.57, .92, 1.0),
      (.65, .80, 1.14),
      (.74, .94, .92),
      (.86, .87, 1.12),
      (.97, .76, 1.35),
    ]) {
      canvas.drawCircle(Offset(width * x, height * y), radius * scale, clouds);
    }
    if (!showPaws) return;
    final pawSize = math.min(22.0, width * .048);
    final paw = Paint()..color = PawLinkStyle.ivory.withValues(alpha: .54);
    void printPaw(double x, double y, double scale, double angle) {
      canvas.save();
      canvas.translate(width * x, height * y);
      canvas.rotate(angle);
      canvas.scale(pawSize * scale);
      canvas.drawOval(const Rect.fromLTWH(-.32, -.03, .64, .45), paw);
      for (final (toeX, toeY) in [
        (-.37, -.14),
        (-.16, -.34),
        (.14, -.34),
        (.37, -.14),
      ]) {
        canvas.drawOval(
          Rect.fromCenter(center: Offset(toeX, toeY), width: .19, height: .26),
          paw,
        );
      }
      canvas.restore();
    }

    printPaw(.63, .29, 1.0, -.3);
    printPaw(.72, .22, .73, .3);
    final trail = Path()
      ..moveTo(width * .656, height * .35)
      ..quadraticBezierTo(
        width * .715,
        height * .57,
        width * .735,
        height * .30,
      );
    final trailPaint = Paint()
      ..color = paw.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final metric in trail.computeMetrics()) {
      for (double distance = 0; distance < metric.length; distance += 6) {
        canvas.drawPath(metric.extractPath(distance, distance + 3), trailPaint);
      }
    }
    final sparkle = Paint()..color = PawLinkStyle.butter;
    final x = width * .95;
    final y = height * .62;
    canvas.drawPath(
      Path()
        ..moveTo(x, y - 5)
        ..quadraticBezierTo(x + 1, y - 1, x + 5, y)
        ..quadraticBezierTo(x + 1, y + 1, x, y + 5)
        ..quadraticBezierTo(x - 1, y + 1, x - 5, y)
        ..quadraticBezierTo(x - 1, y - 1, x, y - 5)
        ..close(),
      sparkle,
    );
  }

  @override
  bool shouldRepaint(_HeaderScenery oldDelegate) =>
      showPaws != oldDelegate.showPaws;
}

class _HeaderWave extends CustomPainter {
  const _HeaderWave();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    Path wave(bool accent) => Path()
      ..moveTo(0, accent ? 0 : h * .43)
      ..cubicTo(w * .10, h * 1.37, w * .20, -h * .35, w * .37, h * .45)
      ..cubicTo(
        w * .52,
        h * 1.45,
        w * .57,
        accent ? -h * .16 : h * .37,
        w * .73,
        h * .57,
      )
      ..cubicTo(
        w * .86,
        h * 1.0,
        w * .94,
        h * 1.0,
        w,
        accent ? h * .27 : h * .58,
      )
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(wave(true), Paint()..color = PawLinkStyle.butter);
    canvas.drawPath(wave(false), Paint()..color = PawLinkStyle.ivory);
  }

  @override
  bool shouldRepaint(_HeaderWave oldDelegate) => false;
}
