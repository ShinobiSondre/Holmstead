import 'dart:collection';
import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Square animation frames ready to become a GIF: [size] x [size] RGBA
/// pixels per frame, and how long each frame shows.
class GifFrames {
  final int size;
  final List<Uint8List> rgba;
  final List<int> durationsMs;
  const GifFrames(this.size, this.rgba, this.durationsMs);
}

/// The largest, smoothest GIF that fits in [maxBytes]: first at full size
/// with every frame, then smaller, then with frames merged. Null if even
/// the smallest try is too big.
Uint8List? bestGif(GifFrames frames, {int maxBytes = 200 * 1024}) {
  const tries = [(96, 1), (80, 1), (72, 1), (64, 2), (56, 2), (48, 3)];
  for (final (size, step) in tries) {
    if (size > frames.size) continue;
    final gif = encodeGifFrames(_resample(frames, size, step));
    if (gif.length <= maxBytes) return gif;
  }
  return null;
}

/// Every [step]th frame (keeping the others' time), scaled to [size].
GifFrames _resample(GifFrames f, int size, int step) {
  final rgba = <Uint8List>[];
  final times = <int>[];
  for (var i = 0; i < f.rgba.length; i++) {
    if (i % step == 0) {
      rgba.add(size == f.size ? f.rgba[i] : _scale(f.rgba[i], f.size, size));
      times.add(f.durationsMs[i]);
    } else {
      times[times.length - 1] += f.durationsMs[i];
    }
  }
  return GifFrames(size, rgba, times);
}

Uint8List _scale(Uint8List rgba, int from, int to) {
  final image = img.Image.fromBytes(width: from, height: from, bytes: rgba.buffer, bytesOffset: rgba.offsetInBytes, numChannels: 4);
  return img.copyResize(image, width: to, height: to, interpolation: img.Interpolation.average).getBytes(order: img.ChannelOrder.rgba);
}

/// Index 255 is kept free: it marks pixels that didn't change.
const _clear = 255;

/// Writes an animated GIF. All frames share one palette (so colors don't
/// flicker from frame to frame), and each frame after the first only holds
/// the pixels that changed, which keeps the file small.
Uint8List encodeGifFrames(GifFrames f) {
  final s = f.size, px = s * s, n = f.rgba.length;

  // One palette for the whole animation, learned from frames across it.
  final every = max(1, n ~/ 12);
  final sample = [for (var i = 0; i < n && i ~/ every < 12; i += every) i];
  final montage = Uint8List(px * 3 * sample.length);
  var o = 0;
  for (final i in sample) {
    final p = f.rgba[i];
    for (var j = 0; j < px; j++) {
      montage[o++] = _onWhite(p[j * 4], p[j * 4 + 3]);
      montage[o++] = _onWhite(p[j * 4 + 1], p[j * 4 + 3]);
      montage[o++] = _onWhite(p[j * 4 + 2], p[j * 4 + 3]);
    }
  }
  final q = img.NeuralQuantizer(
    img.Image.fromBytes(width: s, height: s * sample.length, bytes: montage.buffer, numChannels: 3),
    numberOfColors: 255,
    samplingFactor: 2,
  );

  // Each frame as palette indexes; unchanged pixels become transparent.
  final frames = <_Frame>[];
  Uint8List? shown;
  for (var k = 0; k < n; k++) {
    final p = f.rgba[k];
    final idx = Uint8List(px);
    for (var j = 0; j < px; j++) {
      final a = p[j * 4 + 3];
      idx[j] = q.getColorIndexRgb(_onWhite(p[j * 4], a), _onWhite(p[j * 4 + 1], a), _onWhite(p[j * 4 + 2], a)).clamp(0, 254);
    }
    final delay = max(2, (f.durationsMs[k] / 10).round());
    final before = shown;
    if (before == null) {
      frames.add(_Frame(0, 0, s, s, idx, delay));
    } else {
      var x0 = s, y0 = s, x1 = -1, y1 = -1;
      for (var y = 0; y < s; y++) {
        for (var x = 0; x < s; x++) {
          if (idx[y * s + x] != before[y * s + x]) {
            if (x < x0) x0 = x;
            if (x > x1) x1 = x;
            if (y < y0) y0 = y;
            if (y > y1) y1 = y;
          }
        }
      }
      if (x1 < 0) {
        // Nothing changed: the last frame just shows a little longer.
        frames.last.delay += delay;
      } else {
        final w = x1 - x0 + 1, h = y1 - y0 + 1;
        final part = Uint8List(w * h);
        for (var y = 0; y < h; y++) {
          for (var x = 0; x < w; x++) {
            final j = (y0 + y) * s + x0 + x;
            part[y * w + x] = idx[j] == before[j] ? _clear : idx[j];
          }
        }
        frames.add(_Frame(x0, y0, w, h, part, delay));
      }
    }
    shown = idx;
  }

  final out = BytesBuilder(copy: false);
  void byte(int b) => out.addByte(b & 0xff);
  void u16(int v) {
    byte(v);
    byte(v >> 8);
  }

  out.add('GIF89a'.codeUnits);
  u16(s);
  u16(s);
  byte(0xF7); // A global palette of 256 colors.
  byte(0);
  byte(0);
  for (var i = 0; i < 256; i++) {
    final c = i < 255 ? i : 0;
    byte(q.palette.get(c, 0).toInt());
    byte(q.palette.get(c, 1).toInt());
    byte(q.palette.get(c, 2).toInt());
  }
  // Loop forever.
  out.add([0x21, 0xFF, 0x0B, ...'NETSCAPE2.0'.codeUnits, 0x03, 0x01, 0x00, 0x00, 0x00]);
  for (final fr in frames) {
    // Leave each frame in place (disposal 1); index 255 is see-through.
    out.add([0x21, 0xF9, 0x04, (1 << 2) | 1]);
    u16(fr.delay);
    byte(_clear);
    byte(0);
    byte(0x2C);
    u16(fr.x);
    u16(fr.y);
    u16(fr.w);
    u16(fr.h);
    byte(0);
    byte(8);
    final data = _lzw(fr.pixels, 8);
    for (var i = 0; i < data.length; i += 255) {
      final end = min(i + 255, data.length);
      byte(end - i);
      out.add(Uint8List.sublistView(data, i, end));
    }
    byte(0);
  }
  byte(0x3B);
  return out.takeBytes();
}

int _onWhite(int c, int a) => a == 255 ? c : (c * a + 255 * (255 - a)) ~/ 255;

class _Frame {
  final int x, y, w, h;
  final Uint8List pixels;
  int delay;
  _Frame(this.x, this.y, this.w, this.h, this.pixels, this.delay);
}

/// GIF's variable-length LZW compression.
Uint8List _lzw(Uint8List index, int minCodeSize) {
  final clearCode = 1 << minCodeSize, end = clearCode + 1;
  var next = end + 1, size = minCodeSize + 1;
  final out = BytesBuilder(copy: false);
  var bits = 0, count = 0;
  void emit(int code) {
    bits |= code << count;
    count += size;
    while (count >= 8) {
      out.addByte(bits & 0xff);
      bits >>= 8;
      count -= 8;
    }
  }

  final table = HashMap<int, int>();
  emit(clearCode);
  var prefix = index[0];
  for (var i = 1; i < index.length; i++) {
    final k = index[i];
    final key = (prefix << 8) | k;
    final code = table[key];
    if (code != null) {
      prefix = code;
      continue;
    }
    emit(prefix);
    if (next == 4096) {
      emit(clearCode);
      next = end + 1;
      size = minCodeSize + 1;
      table.clear();
    } else {
      if (next >= (1 << size)) size++;
      table[key] = next++;
    }
    prefix = k;
  }
  emit(prefix);
  emit(end);
  if (count > 0) out.addByte(bits & 0xff);
  return out.takeBytes();
}
