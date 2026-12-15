import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../services/found_pet_video_cache.dart';

Future<void> clearPreviousFoundPetVideos() async {
  if (!Platform.isAndroid) return;
  try {
    await (await FoundPetVideoCache.open()).clearPreviousSession();
  } catch (_) {
    // Cache availability must not prevent app startup.
  }
}

class FoundPetVideoPlayer extends StatefulWidget {
  const FoundPetVideoPlayer({
    super.key,
    required this.bytes,
    required this.mime,
  });

  final Uint8List bytes;
  final String mime;

  @override
  State<FoundPetVideoPlayer> createState() => _FoundPetVideoPlayerState();
}

class _FoundPetVideoPlayerState extends State<FoundPetVideoPlayer>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  File? _file;
  bool _failed = false;
  double? _seekPosition;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (Platform.isAndroid) unawaited(_initialize());
  }

  Future<void> _initialize() async {
    try {
      final file = await (await FoundPetVideoCache.open()).write(widget.bytes);
      if (!mounted) {
        await FoundPetVideoCache.remove(file.parent);
        return;
      }
      _file = file;
      final controller = VideoPlayerController.file(
        file,
        viewType: VideoViewType.platformView,
        videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: true),
      );
      _controller = controller;
      controller.addListener(_onPlayerState);
      await controller.initialize().timeout(const Duration(seconds: 15));
      if (mounted && !_failed) setState(() {});
    } catch (_) {
      _fail();
    }
  }

  void _onPlayerState() {
    if (_controller?.value.hasError ?? false) _fail();
  }

  void _fail() {
    if (!mounted || _failed) return;
    setState(() => _failed = true);
    unawaited(_release());
  }

  Future<void> _release() async {
    final controller = _controller;
    final file = _file;
    _controller = null;
    _file = null;
    controller?.removeListener(_onPlayerState);
    try {
      await controller?.dispose().timeout(const Duration(seconds: 5));
    } catch (_) {
      // Still remove the local file if the platform player cannot respond.
    } finally {
      if (file != null) await FoundPetVideoCache.remove(file.parent);
    }
  }

  Future<void> _control(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      _fail();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (state != AppLifecycleState.resumed &&
        controller != null &&
        controller.value.isPlaying) {
      unawaited(_control(controller.pause));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_release());
    super.dispose();
  }

  String _time(Duration value) =>
      '${value.inMinutes}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    if (!Platform.isAndroid) {
      return const Text('Open PawLink in a web browser to play this video.');
    }
    if (_failed) {
      return const Text('This video could not be played. Close and try again.');
    }
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const LinearProgressIndicator(semanticsLabel: 'Preparing video');
    }
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final end = value.duration.inMilliseconds.toDouble();
        final position = (_seekPosition ?? value.position.inMilliseconds)
            .clamp(0, end)
            .toDouble();
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .44,
              ),
              child: AspectRatio(
                aspectRatio: value.aspectRatio,
                child: VideoPlayer(controller),
              ),
            ),
            if (value.isBuffering)
              const LinearProgressIndicator(semanticsLabel: 'Buffering video'),
            Row(
              children: [
                IconButton(
                  tooltip: value.isPlaying ? 'Pause' : 'Play',
                  icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
                  onPressed: () => unawaited(
                    _control(() async {
                      if (value.isPlaying) {
                        await controller.pause();
                      } else {
                        if (value.isCompleted) {
                          await controller.seekTo(Duration.zero);
                        }
                        if (mounted && identical(_controller, controller)) {
                          await controller.play();
                          if (WidgetsBinding.instance.lifecycleState !=
                                  AppLifecycleState.resumed &&
                              identical(_controller, controller)) {
                            await controller.pause();
                          }
                        }
                      }
                    }),
                  ),
                ),
                Expanded(
                  child: Slider(
                    value: position,
                    max: end > 0 ? end : 1,
                    semanticFormatterCallback: (ms) =>
                        _time(Duration(milliseconds: ms.round())),
                    onChanged: end <= 0
                        ? null
                        : (ms) => setState(() => _seekPosition = ms),
                    onChangeEnd: (ms) => unawaited(
                      _control(() async {
                        await controller.seekTo(
                          Duration(milliseconds: ms.round()),
                        );
                        if (mounted) setState(() => _seekPosition = null);
                      }),
                    ),
                  ),
                ),
              ],
            ),
            Text(
              '${_time(Duration(milliseconds: position.round()))} / ${_time(value.duration)}',
            ),
          ],
        );
      },
    );
  }
}
