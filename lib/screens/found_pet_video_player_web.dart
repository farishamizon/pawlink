import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

Future<void> clearPreviousFoundPetVideos() async {}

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

class _FoundPetVideoPlayerState extends State<FoundPetVideoPlayer> {
  late final _url = web.URL.createObjectURL(
    web.Blob(
      <JSAny>[widget.bytes.toJS].toJS,
      web.BlobPropertyBag(type: widget.mime),
    ),
  );
  web.HTMLVideoElement? _element;
  bool _loaded = false;

  @override
  void dispose() {
    _element?.pause();
    _element?.removeAttribute('src');
    if (_loaded) web.URL.revokeObjectURL(_url);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 16 / 9,
    child: HtmlElementView.fromTagName(
      tagName: 'video',
      onElementCreated: (element) {
        if (!mounted) return;
        _loaded = true;
        _element = element as web.HTMLVideoElement
          ..controls = true
          ..playsInline = true
          ..preload = 'metadata'
          ..disablePictureInPicture = true
          ..style.width = '100%'
          ..style.height = '100%'
          ..style.backgroundColor = '#000000'
          ..src = _url;
        _element?.setAttribute('aria-label', 'Report video');
        _element?.setAttribute('disableremoteplayback', '');
      },
    ),
  );
}
