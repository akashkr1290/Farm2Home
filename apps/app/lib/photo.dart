import 'dart:typed_data';

import 'package:edids_core/edids_core.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the camera, or the pictures on the phone. The photo is made small first, so it also goes through on a slow
/// network.
Future<Uint8List?> takePhoto(BuildContext context, {ImageSource source = ImageSource.camera, double maxSide = 1280}) =>
    guard<Uint8List?>(context, () async {
      final f = await ImagePicker().pickImage(
        source: source,
        maxWidth: maxSide,
        maxHeight: maxSide,
        imageQuality: 70,
        requestFullMetadata: false,
      );
      return f == null ? null : await f.readAsBytes();
    });

/// Golden box that shows a photo, or a camera with [label] when there is none yet.
class PhotoBox extends StatelessWidget {
  const PhotoBox({super.key, this.bytes, required this.label, this.height = 150, this.busy = false, this.onTap});
  final Uint8List? bytes;
  final String label;
  final double height;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    label: label,
    child: Material(
      color: SoftColors.goldTint,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: busy ? null : onTap,
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: busy
              ? const Center(child: CircularProgressIndicator())
              : bytes != null
              ? Image.memory(bytes!, fit: BoxFit.cover, gaplessPlayback: true)
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.photo_camera_outlined, size: 40, color: SoftColors.goldDark),
                    const SizedBox(height: 6),
                    ExcludeSemantics(
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: SoftColors.muted),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    ),
  );
}

/// Photo stored on the server with its [label] below; a tap shows it large. Photos are deleted after a month.
class ServerPhoto extends StatefulWidget {
  const ServerPhoto(this.id, {super.key, required this.label, this.height = 150});
  final int id;
  final String label;
  final double height;

  @override
  State<ServerPhoto> createState() => _ServerPhotoState();
}

class _ServerPhotoState extends State<ServerPhoto> {
  late Future<Uint8List> _photo = context.api.getBytes('/photos/${widget.id}');

  @override
  void didUpdateWidget(ServerPhoto old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) _photo = context.api.getBytes('/photos/${widget.id}');
  }

  void _large(Uint8List bytes) => showDialog<void>(
    context: context,
    builder: (c) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: GestureDetector(
        onTap: () => Navigator.pop(c),
        child: InteractiveViewer(child: Image.memory(bytes)),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _photo,
    builder: (context, s) => Column(
      children: [
        PhotoBox(
          bytes: s.data,
          label: context.tr(s.hasError ? 'photo.gone' : 'loading'),
          height: widget.height,
          busy: s.connectionState != ConnectionState.done,
          onTap: s.data == null ? null : () => _large(s.data!),
        ),
        const SizedBox(height: 4),
        Text(widget.label, style: TextStyle(fontSize: 13, color: SoftColors.muted)),
      ],
    ),
  );
}
