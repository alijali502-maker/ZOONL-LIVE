import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svga/flutter_svga.dart';

class ZoonlSvgaTestLabScreen extends StatefulWidget {
  const ZoonlSvgaTestLabScreen({super.key});

  @override
  State<ZoonlSvgaTestLabScreen> createState() => _ZoonlSvgaTestLabScreenState();
}

class _ZoonlSvgaTestLabScreenState extends State<ZoonlSvgaTestLabScreen>
    with SingleTickerProviderStateMixin {
  static const Color purple = Color(0xFF8B5CF6);
  late final SVGAAnimationController controller;
  final TextEditingController nameController =
      TextEditingController(text: 'ZOONL TEST USER');
  final Map<String, Uint8List> animations = <String, Uint8List>{};

  String selected = 'gift';
  String status = 'Select the ZIP supplied for this test.';
  double volume = 0.85;
  bool muted = false;
  bool loading = false;

  @override
  void initState() {
    super.initState();
    controller = SVGAAnimationController(vsync: this, volume: volume);
  }

  @override
  void dispose() {
    controller.dispose();
    nameController.dispose();
    super.dispose();
  }

  Future<void> pickZip() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const <String>['zip'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final picked = result.files.single;
      final zipBytes = picked.bytes ??
          (picked.path == null ? null : await File(picked.path!).readAsBytes());
      if (zipBytes == null || zipBytes.isEmpty) {
        throw StateError('The selected ZIP could not be read.');
      }

      final archive = ZipDecoder().decodeBytes(zipBytes);
      final loaded = <String, Uint8List>{};
      for (final file in archive.files) {
        if (!file.isFile || !file.name.toLowerCase().endsWith('.svga')) continue;
        final fileName = file.name.toLowerCase();
        final key = fileName.contains('angel wings')
            ? 'entry'
            : fileName.contains('celestial rose')
                ? 'frame'
                : fileName.contains('heart arrow love')
                    ? 'gift'
                    : '';
        if (key.isEmpty) continue;
        final data = file.content;
        if (data is List<int>) loaded[key] = Uint8List.fromList(data);
      }
      if (loaded.length != 3) {
        throw StateError('Expected all 3 supplied SVGA files. Found ' +
            loaded.keys.join(', '));
      }
      if (!mounted) return;
      setState(() {
        animations
          ..clear()
          ..addAll(loaded);
        status = 'All three SVGA files loaded.';
      });
      await playSelected();
    } catch (error) {
      if (mounted) setState(() => status = 'ZIP import failed: $error');
    }
  }

  Future<void> playSelected() async {
    final bytes = animations[selected];
    if (bytes == null) {
      setState(() => status = 'Select the supplied ZIP first.');
      return;
    }
    setState(() => loading = true);
    try {
      controller.stop();
      final movie = await SVGAParser.shared.decodeFromBuffer(bytes);
      if (!mounted) {
        movie.dispose();
        return;
      }
      controller
        ..volume = volume
        ..muted = muted
        ..videoItem = movie;
      if (selected == 'frame') {
        controller.repeat();
      } else {
        controller.forward();
      }
      setState(() {
        loading = false;
        status = selected == 'gift'
            ? 'Gift animation playing. Embedded sound is enabled.'
            : selected == 'entry'
                ? 'Entry animation playing with the test name overlay.'
                : 'Frame animation looping at three profile sizes.';
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          loading = false;
          status = 'SVGA playback failed: $error';
        });
      }
    }
  }

  Widget tab(String key, String title, IconData icon) {
    final active = selected == key;
    return Expanded(
      child: InkWell(
        onTap: () {
          setState(() => selected = key);
          playSelected();
        },
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          decoration: BoxDecoration(
            color: active ? purple : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: active ? purple : const Color(0xFFE3D9F2)),
          ),
          child: Column(children: [
            Icon(icon, color: active ? Colors.white : purple, size: 20),
            const SizedBox(height: 5),
            Text(title, style: TextStyle(
              color: active ? Colors.white : const Color(0xFF55436F),
              fontSize: 10, fontWeight: FontWeight.w900)),
          ]),
        ),
      ),
    );
  }

  Widget framePreview(String label, double diameter) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        width: diameter + 18,
        height: diameter + 18,
        child: Stack(alignment: Alignment.center, children: [
          CircleAvatar(
            radius: diameter * .37,
            backgroundColor: const Color(0xFFEDE7FA),
            child: Icon(Icons.person_rounded, color: purple, size: diameter * .48),
          ),
          if (controller.videoItem != null)
            SizedBox(
              width: diameter + 18,
              height: diameter + 18,
              child: SVGAImage(controller, fit: BoxFit.contain, clearsAfterStop: false),
            ),
        ]),
      ),
      const SizedBox(height: 5),
      Text(label, style: const TextStyle(
        color: Color(0xFF675A78), fontSize: 10, fontWeight: FontWeight.w800)),
    ]);
  }

  Widget preview() {
    if (selected == 'frame') {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFF8F5FF),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFE8DDF8)),
        ),
        child: Column(children: [
          const Text('PROFILE FRAME SIZE CHECK', style: TextStyle(
            color: Color(0xFF60417F), fontSize: 11, fontWeight: FontWeight.w900)),
          const SizedBox(height: 18),
          Wrap(
            alignment: WrapAlignment.spaceEvenly,
            spacing: 8,
            runSpacing: 16,
            children: [
              framePreview('LIVE MINI DP', 56),
              framePreview('AUDIO ROOM DP', 76),
              framePreview('PROFILE DP', 108),
            ],
          ),
        ]),
      );
    }

    return Container(
      width: double.infinity,
      height: 380,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF17152B),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFDCCAF8)),
      ),
      child: Stack(alignment: Alignment.center, children: [
        if (controller.videoItem != null)
          Positioned.fill(child: SVGAImage(
            controller,
            fit: BoxFit.contain,
            clearsAfterStop: false,
            preferredSize: const Size(350, 350),
          ))
        else
          const Icon(Icons.auto_awesome_rounded, color: Color(0xFFB99BEF), size: 70),
        if (selected == 'entry')
          Positioned(
            left: 8, right: 8, bottom: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xCC25163D),
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: const Color(0xFFFFD98B)),
              ),
              child: Text(
                nameController.text.trim().isEmpty
                    ? 'ZOONL MEMBER'
                    : nameController.text.trim().toUpperCase(),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white, fontSize: 16,
                  fontWeight: FontWeight.w900, letterSpacing: 1),
              ),
            ),
          ),
        if (selected == 'gift')
          const Positioned(
            left: 10, top: 10,
            child: Text('TEST GIFT • SOUND ON', style: TextStyle(
              color: Color(0xFFFFE4A3), fontSize: 10, fontWeight: FontWeight.w900)),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F3FF),
      appBar: AppBar(
        title: const Text('ANIMATION TEST LAB',
          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
        foregroundColor: const Color(0xFF49345F),
        backgroundColor: Colors.white,
        elevation: 0,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 26),
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [
                  Colors.white, Color(0xFFEFFBFF), Color(0xFFF4ECFF)]),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFDCD0F1)),
              ),
              child: Row(children: [
                const Icon(Icons.auto_awesome_rounded, color: purple, size: 29),
                const SizedBox(width: 10),
                Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('3 supplied SVGA test files', style: TextStyle(
                      color: Color(0xFF49345F), fontSize: 14, fontWeight: FontWeight.w900)),
                    Text(
                      animations.length.toString() + ' / 3 loaded • device preview',
                      style: const TextStyle(color: Color(0xFF766A83), fontSize: 11)),
                  ],
                )),
                Icon(animations.length == 3 ? Icons.check_circle : Icons.folder_open,
                  color: animations.length == 3 ? const Color(0xFF22B8C5) : purple),
              ]),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                onPressed: loading ? null : pickZip,
                icon: const Icon(Icons.folder_zip_rounded),
                label: const Text('SELECT THE SUPPLIED ZIP',
                  style: TextStyle(fontWeight: FontWeight.w900)),
                style: FilledButton.styleFrom(
                  backgroundColor: purple,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(children: [
              tab('gift', 'GIFT + SOUND', Icons.card_giftcard_rounded),
              const SizedBox(width: 7),
              tab('entry', 'ENTRY', Icons.flight_takeoff_rounded),
              const SizedBox(width: 7),
              tab('frame', 'FRAME', Icons.crop_free_rounded),
            ]),
            const SizedBox(height: 14),
            preview(),
            const SizedBox(height: 12),
            if (selected == 'entry') ...[
              TextField(
                controller: nameController,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Test display name',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (selected == 'gift') ...[
              Row(children: [
                const Icon(Icons.volume_up_rounded, color: purple, size: 18),
                const SizedBox(width: 6),
                const Text('Audio', style: TextStyle(
                  color: Color(0xFF59456F), fontSize: 12, fontWeight: FontWeight.w800)),
                Expanded(child: Slider(
                  value: volume,
                  onChanged: (value) {
                    setState(() => volume = value);
                    controller.volume = value;
                  },
                )),
                Text((volume * 100).round().toString() + '%',
                  style: const TextStyle(color: Color(0xFF59456F), fontSize: 11)),
              ]),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Mute test audio', style: TextStyle(
                  color: Color(0xFF59456F), fontSize: 12, fontWeight: FontWeight.w800)),
                value: muted,
                onChanged: (value) {
                  setState(() => muted = value);
                  controller.muted = value;
                },
              ),
            ],
            SizedBox(
              height: 46,
              child: OutlinedButton.icon(
                onPressed: loading || animations[selected] == null ? null : playSelected,
                icon: const Icon(Icons.replay_rounded),
                label: const Text('REPLAY SELECTED EFFECT',
                  style: TextStyle(fontWeight: FontWeight.w900)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: purple,
                  side: const BorderSide(color: purple),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE8DFF2)),
              ),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.info_outline_rounded, color: Color(0xFF22B8C5), size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(
                  loading ? 'Loading and decoding SVGA…' : status,
                  style: const TextStyle(
                    color: Color(0xFF655A72), fontSize: 11, height: 1.4))),
              ]),
            ),
            const SizedBox(height: 8),
            const Text(
              'This first test checks rendering, frame scaling and embedded gift audio on this device. It does not charge coins or broadcast to other viewers.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF8A8094), fontSize: 10, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}
