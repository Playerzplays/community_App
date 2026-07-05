import 'dart:convert';

// ─────────────────────────────────────────────────────────────────────────────
//  VapConfig  — mirrors the pc_dynamic_vap_config JSON structure
//
//  Sample JSON:
//  {
//    "info": {
//      "v": 2, "f": 121, "w": 750, "h": 1624, "fps": 24,
//      "videoW": 1136, "videoH": 1632,
//      "rgbFrame": [0, 0, 750, 1624],   ← [x, y, w, h] in video coords
//      "aFrame":   [754, 0, 375, 812],  ← [x, y, w, h] in video coords
//      "isVapx": 0, "orien": 0
//    }
//  }
//
//  rgbFrame = the color region inside the video (left side)
//  aFrame   = the black-and-white alpha mask region (right side)
//  Both are expressed in raw video pixels (videoW × videoH space).
// ─────────────────────────────────────────────────────────────────────────────

class VapFrameRect {
  final int x;
  final int y;
  final int w;
  final int h;

  const VapFrameRect({
    required this.x,
    required this.y,
    required this.w,
    required this.h,
  });

  factory VapFrameRect.fromList(List<dynamic> list) {
    if (list.length < 4) {
      return const VapFrameRect(x: 0, y: 0, w: 0, h: 0);
    }
    return VapFrameRect(
      x: (list[0] as num).toInt(),
      y: (list[1] as num).toInt(),
      w: (list[2] as num).toInt(),
      h: (list[3] as num).toInt(),
    );
  }

  bool get isValid => w > 0 && h > 0;

  /// Serialise back to the original [x, y, w, h] list format.
  List<int> toJson() => [x, y, w, h];

  @override
  String toString() => 'VapFrameRect($x, $y, $w × $h)';
}

class VapInfo {
  /// Config schema version
  final int v;

  /// Total frame count
  final int f;

  /// Display canvas width  (the output size shown on screen)
  final int w;

  /// Display canvas height
  final int h;

  /// Playback FPS
  final int fps;

  /// Actual video pixel width  (the full .mp4 frame size)
  final int videoW;

  /// Actual video pixel height
  final int videoH;

  /// Color region crop inside the video frame
  final VapFrameRect rgbFrame;

  /// Black-and-white alpha-mask region inside the video frame
  final VapFrameRect aFrame;

  /// 0 = standard VAP, 1 = vapx (has src/overlay data)
  final int isVapx;

  /// Orientation: 0 = portrait, 1 = landscape
  final int orien;

  const VapInfo({
    required this.v,
    required this.f,
    required this.w,
    required this.h,
    required this.fps,
    required this.videoW,
    required this.videoH,
    required this.rgbFrame,
    required this.aFrame,
    required this.isVapx,
    required this.orien,
  });

  factory VapInfo.fromMap(Map<String, dynamic> m) {
    return VapInfo(
      v:      (m['v']      as num?)?.toInt() ?? 2,
      f:      (m['f']      as num?)?.toInt() ?? 0,
      w:      (m['w']      as num?)?.toInt() ?? 0,
      h:      (m['h']      as num?)?.toInt() ?? 0,
      fps:    (m['fps']    as num?)?.toInt() ?? 24,
      videoW: (m['videoW'] as num?)?.toInt() ?? 0,
      videoH: (m['videoH'] as num?)?.toInt() ?? 0,
      rgbFrame: VapFrameRect.fromList(m['rgbFrame'] as List<dynamic>? ?? []),
      aFrame:   VapFrameRect.fromList(m['aFrame']   as List<dynamic>? ?? []),
      isVapx: (m['isVapx'] as num?)?.toInt() ?? 0,
      orien:  (m['orien']  as num?)?.toInt() ?? 0,
    );
  }

  /// Returns true when we have enough info to composite the two regions.
  bool get canComposite =>
      rgbFrame.isValid && aFrame.isValid && videoW > 0 && videoH > 0;

  /// Serialise back to a Map so [jsonEncode] can encode this object.
  Map<String, dynamic> toJson() => {
        'v':        v,
        'f':        f,
        'w':        w,
        'h':        h,
        'fps':      fps,
        'videoW':   videoW,
        'videoH':   videoH,
        'rgbFrame': rgbFrame.toJson(),
        'aFrame':   aFrame.toJson(),
        'isVapx':   isVapx,
        'orien':    orien,
      };
}

class VapConfig {
  final VapInfo info;

  /// Raw frame/src overlay data kept for future vapx support.
  final List<dynamic> frame;
  final List<dynamic> src;

  const VapConfig({
    required this.info,
    this.frame = const [],
    this.src   = const [],
  });

  // ── Parsing ──────────────────────────────────────────────────────────────

  /// Parse from the raw JSON string returned by the config URL
  /// (i.e. the contents of pcDynamicVapResourceConfig / pcMountVapConfig).
  factory VapConfig.fromJsonString(String jsonStr) {
    try {
      final Map<String, dynamic> map =
          jsonDecode(jsonStr) as Map<String, dynamic>;
      return VapConfig.fromMap(map);
    } catch (_) {
      return VapConfig._empty();
    }
  }

  factory VapConfig.fromMap(Map<String, dynamic> map) {
    final infoMap = map['info'] as Map<String, dynamic>? ?? {};
    return VapConfig(
      info:  VapInfo.fromMap(infoMap),
      frame: map['frame'] as List<dynamic>? ?? [],
      src:   map['src']   as List<dynamic>? ?? [],
    );
  }

  factory VapConfig._empty() => const VapConfig(
        info: VapInfo(
          v: 2, f: 0, w: 0, h: 0, fps: 24,
          videoW: 0, videoH: 0,
          rgbFrame: VapFrameRect(x: 0, y: 0, w: 0, h: 0),
          aFrame:   VapFrameRect(x: 0, y: 0, w: 0, h: 0),
          isVapx: 0, orien: 0,
        ),
      );

  bool get isValid => info.canComposite;

  /// Serialise back to a Map so [jsonEncode] can encode this object.
  Map<String, dynamic> toJson() => {
        'info':  info.toJson(),
        'frame': frame,
        'src':   src,
      };
}