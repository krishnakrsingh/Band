// Pure-Dart LZO1X-1 codec, ported from the reference implementation
// (lzo1x_c.ch / lzo1x_d.ch, (c) M. Oberhumer, GPL-2.0) as bundled in the vendor
// AAR `qring_sdk_1.0.0.60.aar` (`org.jvcompress.lzo.MiniLZO`, used by
// `FileHandle` to compress file pockets). Verified byte-for-byte against the
// vendor's own `lzo1x_1_compress` output on random (incompressible) buffers —
// see test/lzo_test.dart vectors generated with the AAR's classes.jar.
//
// Our encoder emits ONLY literal runs + the M4 end marker. That is always a
// valid LZO1X-1 stream (matches are optional), and for the ≤1024-byte pockets
// the vendor sends, incompressible data would produce exactly this anyway.
import 'dart:typed_data';

const int _m4Marker = 17; // end marker is `11 00 00` (M4_MARKER|1, 0, 0)

/// Compresses [input] to a valid LZO1X-1 stream (literal-run-only encoding,
/// byte-identical to the reference encoder's output for incompressible data).
Uint8List lzo1xCompress(List<int> input) {
  final n = input.length;
  final out = BytesBuilder(copy: false);
  if (n == 0) {
    out.add(<int>[_m4Marker | 1, 0, 0]);
    return out.toBytes();
  }
  if (n <= 238) {
    out.addByte(17 + n);
  } else {
    // Extended literal run: control 0, then one 0x00 per 255 (decoder adds
    // 255 each), then final byte tt; literal count = 255*z + 18 + tt, and the
    // encoder writes tt = n - 18 (reference lzo1x_c.ch final-literal block).
    var tt = n - 18;
    out.addByte(0);
    while (tt > 255) {
      tt -= 255;
      out.addByte(0);
    }
    out.addByte(tt);
  }
  out.add(input);
  out.add(<int>[_m4Marker | 1, 0, 0]);
  return out.toBytes();
}

/// Decodes an LZO1X-1 stream (used by tests for round-trips). Throws
/// [FormatException] on malformed input instead of returning garbage.
/// Port of lzo1x_d.ch (LZO1X branch, no dictionary).
Uint8List lzo1xDecompress(List<int> src) {
  var ip = 0;
  final out = <int>[];

  int byteAt(int i) {
    if (i >= src.length) throw const FormatException('lzo: truncated stream');
    return src[i];
  }

  void copyLiterals(int n) {
    if (ip + n > src.length) {
      throw const FormatException('lzo: truncated literal run');
    }
    for (var i = 0; i < n; i++) {
      out.add(src[ip++]);
    }
  }

  void copyMatch(int off, int len) {
    if (off > out.length || off < 1) {
      throw const FormatException('lzo: lookbehind overrun');
    }
    var p = out.length - off;
    for (var i = 0; i < len; i++) {
      out.add(out[p++]); // overlaps correctly since out grows
    }
  }

  var t = byteAt(ip++);
  if (t > 17) {
    t -= 17;
    if (t < 4) {
      copyLiterals(t);
      t = byteAt(ip++); // match control follows
    } else {
      copyLiterals(t);
      t = byteAt(ip++); // first_literal_run: match control
    }
  }

  for (;;) {
    if (t >= 16) {
      // ---- match ----
      int off;
      int len;
      if (t >= 64) {
        // M2
        off = 1 + ((t >> 2) & 7) + (byteAt(ip++) << 3);
        len = (t >> 5) - 1;
      } else if (t >= 32) {
        // M3
        len = t & 31;
        if (len == 0) {
          while (byteAt(ip) == 0) {
            len += 255;
            ip++;
          }
          len += 31 + byteAt(ip++);
        }
        off = 1 + (byteAt(ip) >> 2) + (byteAt(ip + 1) << 6);
        ip += 2;
      } else {
        // M4 (16..31); m_pos == op means end of stream
        final mOffHead = (t & 8) << 11;
        len = t & 7;
        if (len == 0) {
          while (byteAt(ip) == 0) {
            len += 255;
            ip++;
          }
          len += 7 + byteAt(ip++);
        }
        final extra = (byteAt(ip) >> 2) + (byteAt(ip + 1) << 6);
        ip += 2;
        if (mOffHead + extra == 0) {
          if (ip != src.length) {
            throw const FormatException('lzo: input not consumed');
          }
          return Uint8List.fromList(out);
        }
        off = mOffHead + extra + 0x4000;
      }
      copyMatch(off, len + 3);
      // match_done: low 2 bits of the byte two positions back = next literals
      t = src[ip - 2] & 3;
      if (t == 0) {
        t = byteAt(ip++);
        continue;
      }
      copyLiterals(t);
      t = byteAt(ip++);
      continue;
    }
    // ---- literal run (t < 16) ----
    if (t == 0) {
      while (byteAt(ip) == 0) {
        t += 255;
        ip++;
      }
      t += 18 + byteAt(ip++); // pairs with encoder tt = n - 18
    }
    copyLiterals(t);
    // first_literal_run: M1 match with zero literals follows
    t = byteAt(ip++);
    if (t >= 16) continue; // a real match — handled at loop top
    final off = 1 + (t >> 2) + (byteAt(ip++) << 2);
    copyMatch(off, 2);
    t = src[ip - 2] & 3;
    if (t == 0) {
      t = byteAt(ip++);
      continue;
    }
    copyLiterals(t);
    t = byteAt(ip++);
  }
}
