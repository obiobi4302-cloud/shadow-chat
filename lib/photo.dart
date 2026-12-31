import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';

class PhotoBubble extends StatelessWidget {
  const PhotoBubble(this.bytes, {super.key, this.width, this.gaplessPlayback = false});
  final Uint8List bytes;
  final double? width;
  final bool gaplessPlayback;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => PhotoScreen(bytes))),
        child: Image.memory(bytes, width: width, gaplessPlayback: gaplessPlayback),
      );
}

class PhotoScreen extends StatelessWidget {
  const PhotoScreen(this.bytes, {super.key});
  final Uint8List bytes;

  Future<void> save(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await Gal.putImageBytes(bytes);
      messenger.showSnackBar(const SnackBar(content: Text('Saved to gallery')));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Could not save')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(actions: [
          IconButton(icon: const Icon(Icons.download), onPressed: () => save(context)),
        ]),
        body: SizedBox.expand(
          child: InteractiveViewer(maxScale: 5, child: Image.memory(bytes)),
        ),
      );
}
