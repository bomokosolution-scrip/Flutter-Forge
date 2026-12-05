import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../shared/models/local_file.dart';

/// Génère les icônes Android (legacy + adaptive) depuis une image, rangées dans .forge/icon/res/
/// (copiées dans android/ par le workflow de build, donc compatible avec « flutter create »).
class IconService {
  static const _legacy = {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192};
  static const _adaptiveXml = '''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@android:color/white"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
''';

  Future<Uint8List> _render(ui.Image img, int size, {double scale = 1, bool round = false}) async {
    final rec = ui.PictureRecorder();
    final c = ui.Canvas(rec);
    final s = math.min(img.width, img.height).toDouble();
    final src = ui.Rect.fromLTWH((img.width - s) / 2, (img.height - s) / 2, s, s);
    final d = size * scale;
    final dst = ui.Rect.fromLTWH((size - d) / 2, (size - d) / 2, d, d);
    if (round) c.clipPath(ui.Path()..addOval(dst));
    c.drawImageRect(img, src, dst, ui.Paint()..filterQuality = ui.FilterQuality.high);
    final out = await rec.endRecording().toImage(size, size);
    return (await out.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  }

  Future<List<LocalFile>> build(String imagePath) async {
    final codec = await ui.instantiateImageCodec(await File(imagePath).readAsBytes());
    final img = (await codec.getNextFrame()).image;
    final tmp = await getTemporaryDirectory();
    final dir = Directory(p.join(tmp.path, 'ff_icon_${DateTime.now().millisecondsSinceEpoch}'))..createSync(recursive: true);
    final out = <LocalFile>[];
    Future<void> add(String rel, List<int> bytes) async {
      final f = File(p.join(dir.path, rel));
      await f.create(recursive: true);
      await f.writeAsBytes(bytes);
      out.add(LocalFile('.forge/icon/res/$rel', f, bytes.length));
    }

    for (final e in _legacy.entries) {
      await add('mipmap-${e.key}/ic_launcher.png', await _render(img, e.value));
      await add('mipmap-${e.key}/ic_launcher_round.png', await _render(img, e.value, round: true));
      await add('mipmap-${e.key}/ic_launcher_foreground.png', await _render(img, (e.value * 108 / 48).round(), scale: 0.7));
    }
    await add('mipmap-anydpi-v26/ic_launcher.xml', _adaptiveXml.codeUnits);
    await add('mipmap-anydpi-v26/ic_launcher_round.xml', _adaptiveXml.codeUnits);
    return out;
  }
}
