import '../theme/pawlink_style.dart';

import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/diary_photo_store.dart';

class DiaryPhotoView extends StatefulWidget {
  const DiaryPhotoView({super.key, required this.path, required this.size});

  final String path;
  final double size;

  @override
  State<DiaryPhotoView> createState() => _DiaryPhotoViewState();
}

class _DiaryPhotoViewState extends State<DiaryPhotoView> {
  late Future<Uint8List?> _image = DiaryPhotoStore().readPhoto(widget.path);

  @override
  void didUpdateWidget(covariant DiaryPhotoView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _image = DiaryPhotoStore().readPhoto(widget.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox.square(
        dimension: widget.size,
        child: ColoredBox(
          color: PawLinkStyle.mist,
          child: FutureBuilder<Uint8List?>(
            future: _image,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(
                  child: CircularProgressIndicator(strokeWidth: 2),
                );
              }
              final bytes = snapshot.data;
              if (snapshot.hasError || bytes == null) {
                return const Tooltip(
                  message: 'Photo unavailable',
                  child: Icon(Icons.broken_image_outlined),
                );
              }
              return Image.memory(
                bytes,
                fit: BoxFit.cover,
                cacheWidth: (widget.size * 2).round(),
                semanticLabel: 'Private diary photo',
                errorBuilder: (_, _, _) =>
                    const Icon(Icons.broken_image_outlined),
              );
            },
          ),
        ),
      ),
    );
  }
}

class DiaryObservationTags extends StatelessWidget {
  const DiaryObservationTags({super.key, required this.entry});

  final Map<String, dynamic> entry;

  @override
  Widget build(BuildContext context) {
    const labels = {
      'mood': 'Mood',
      'appetite': 'Appetite',
      'activity': 'Activity',
    };
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final field in labels.entries)
          if (entry[field.key] case final String value
              when value.trim().isNotEmpty)
            Chip(
              backgroundColor: PawLinkStyle.lavender,
              label: Text(
                '${field.value}: $value',
                overflow: TextOverflow.ellipsis,
              ),
              visualDensity: VisualDensity.compact,
              side: BorderSide.none,
            ),
      ],
    );
  }
}
