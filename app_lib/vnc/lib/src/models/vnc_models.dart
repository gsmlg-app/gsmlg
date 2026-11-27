import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:meta/meta.dart';

enum VncAuthPreference {
  auto(0),
  none(1),
  vncPassword(2),
  appleArd(30);

  const VncAuthPreference(this.code);
  final int code;

  static VncAuthPreference fromCode(int code) => VncAuthPreference.values
      .firstWhere((v) => v.code == code, orElse: () => VncAuthPreference.auto);
}

class VncSshTunnelConfig extends Equatable {
  const VncSshTunnelConfig({
    required this.host,
    this.port = 22,
    required this.username,
    this.password,
    this.privateKeyPem,
    this.privateKeyPassphrase,
  });

  final String host;
  final int port;
  final String username;
  final String? password;
  final String? privateKeyPem;
  final String? privateKeyPassphrase;

  @override
  List<Object?> get props => [
    host,
    port,
    username,
    password,
    privateKeyPem,
    privateKeyPassphrase,
  ];
}

class VncCredentials extends Equatable {
  const VncCredentials({this.username, this.password});

  final String? username;
  final String? password;

  @override
  List<Object?> get props => [username, password];
}

/// Client-side presentation frame rate target for worker-to-UI snapshots.
///
/// Expresses a client scheduling budget using microsecond intervals rather
/// than resolution-based throttling.
enum VncFrameRateTarget {
  fps60(fps: 60, frameInterval: Duration(microseconds: 16667)),
  fps30(fps: 30, frameInterval: Duration(microseconds: 33333));

  const VncFrameRateTarget({required this.fps, required this.frameInterval});

  final int fps;
  final Duration frameInterval;

  int get frameIntervalUs => frameInterval.inMicroseconds;

  static VncFrameRateTarget fromFps(int fps) =>
      fps <= 30 ? VncFrameRateTarget.fps30 : VncFrameRateTarget.fps60;
}

/// Terminal disposition of a delivered frame on the primary canvas renderer.
enum VncFrameConsumptionOutcome { accepted, discarded, failed }

/// Globally unambiguous identifier for an in-flight frame snapshot.
///
/// Combines session generation, surface/layout epoch, monotonic frame id, and
/// target consumer id so duplicate, stale-epoch, or prior-session ACKs can
/// never be confused with a current in-flight token.
@immutable
class VncFrameToken extends Equatable {
  const VncFrameToken({
    required this.sessionGeneration,
    required this.surfaceEpoch,
    required this.frameId,
    required this.consumerId,
  });

  final int sessionGeneration;
  final int surfaceEpoch;
  final int frameId;
  final int consumerId;

  @override
  List<Object?> get props => [
    sessionGeneration,
    surfaceEpoch,
    frameId,
    consumerId,
  ];
}

class VncConnectionConfig extends Equatable {
  const VncConnectionConfig({
    required this.host,
    this.port = 5900,
    this.authPreference = VncAuthPreference.auto,
    this.credentials = const VncCredentials(),
    this.sshTunnel,
    this.viewOnly = false,
    this.sharedDesktop = true,
    this.connectTimeout = const Duration(seconds: 15),
    this.enableAppleExtensions = true,
    this.targetFrameRate = VncFrameRateTarget.fps60,
  });

  final String host;
  final int port;
  final VncAuthPreference authPreference;
  final VncCredentials credentials;
  final VncSshTunnelConfig? sshTunnel;
  final bool viewOnly;
  final bool sharedDesktop;
  final Duration connectTimeout;

  /// Whether to negotiate native macOS `RFB 003.889` protocol extensions
  /// (encrypted record layer, `AppleDisplayLayout`, server-side `SetDisplay`,
  /// `AppleCursorCache`, and macOS button-mask mapping) when connecting to a
  /// server advertising `RFB 003.889`.
  final bool enableAppleExtensions;

  /// Target client-side presentation frame rate (default 60 FPS).
  final VncFrameRateTarget targetFrameRate;

  @override
  List<Object?> get props => [
    host,
    port,
    authPreference,
    credentials,
    sshTunnel,
    viewOnly,
    sharedDesktop,
    connectTimeout,
    enableAppleExtensions,
    targetFrameRate,
  ];
}

class VncPixelFormat extends Equatable {
  const VncPixelFormat({
    required this.bitsPerPixel,
    required this.depth,
    required this.bigEndian,
    required this.trueColor,
    required this.redMax,
    required this.greenMax,
    required this.blueMax,
    required this.redShift,
    required this.greenShift,
    required this.blueShift,
  });

  static const rgba8888 = VncPixelFormat(
    bitsPerPixel: 32,
    depth: 24,
    bigEndian: false,
    trueColor: true,
    redMax: 255,
    greenMax: 255,
    blueMax: 255,
    redShift: 0,
    greenShift: 8,
    blueShift: 16,
  );

  final int bitsPerPixel;
  final int depth;
  final bool bigEndian;
  final bool trueColor;
  final int redMax;
  final int greenMax;
  final int blueMax;
  final int redShift;
  final int greenShift;
  final int blueShift;

  int get bytesPerPixel => bitsPerPixel ~/ 8;

  Uint8List toBytes() {
    final bd = ByteData(16)
      ..setUint8(0, bitsPerPixel)
      ..setUint8(1, depth)
      ..setUint8(2, bigEndian ? 1 : 0)
      ..setUint8(3, trueColor ? 1 : 0)
      ..setUint16(4, redMax, Endian.big)
      ..setUint16(6, greenMax, Endian.big)
      ..setUint16(8, blueMax, Endian.big)
      ..setUint8(10, redShift)
      ..setUint8(11, greenShift)
      ..setUint8(12, blueShift);
    return bd.buffer.asUint8List();
  }

  factory VncPixelFormat.fromBytes(Uint8List bytes, [int offset = 0]) {
    final bd = ByteData.sublistView(bytes, offset, offset + 16);
    return VncPixelFormat(
      bitsPerPixel: bd.getUint8(0),
      depth: bd.getUint8(1),
      bigEndian: bd.getUint8(2) != 0,
      trueColor: bd.getUint8(3) != 0,
      redMax: bd.getUint16(4, Endian.big),
      greenMax: bd.getUint16(6, Endian.big),
      blueMax: bd.getUint16(8, Endian.big),
      redShift: bd.getUint8(10),
      greenShift: bd.getUint8(11),
      blueShift: bd.getUint8(12),
    );
  }

  @override
  List<Object?> get props => [
    bitsPerPixel,
    depth,
    bigEndian,
    trueColor,
    redMax,
    greenMax,
    blueMax,
    redShift,
    greenShift,
    blueShift,
  ];
}

class VncDesktopInfo extends Equatable {
  const VncDesktopInfo({
    required this.name,
    required this.width,
    required this.height,
    required this.protocolVersion,
    required this.securityType,
    this.isApple889 = false,
  });

  final String name;
  final int width;
  final int height;
  final String protocolVersion;
  final int securityType;

  /// Whether this session negotiated native macOS `RFB 003.889` mode with
  /// Apple's encrypted record layer and server-side display switching.
  final bool isApple889;

  @override
  List<Object?> get props => [
    name,
    width,
    height,
    protocolVersion,
    securityType,
    isApple889,
  ];
}

class VncScreenInfo extends Equatable {
  const VncScreenInfo({
    required this.id,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.flags = 0,
  });

  final int id;
  final int x;
  final int y;
  final int width;
  final int height;
  final int flags;

  @override
  List<Object?> get props => [id, x, y, width, height, flags];
}

class VncCursorData extends Equatable {
  const VncCursorData({
    required this.width,
    required this.height,
    required this.hotspotX,
    required this.hotspotY,
    required this.rgbaPixels,
  });

  final int width;
  final int height;
  final int hotspotX;
  final int hotspotY;
  final Uint8List rgbaPixels;

  @override
  List<Object?> get props => [width, height, hotspotX, hotspotY, rgbaPixels];
}

@immutable
class VncFrameData {
  const VncFrameData({
    required this.frameId,
    required this.width,
    required this.height,
    required this.rgbaPixels,
    this.sessionGeneration = 0,
    this.surfaceEpoch = 0,
    this.consumerId = 0,
    this.committedVersion = 0,
  });

  final int frameId;
  final int width;
  final int height;
  final Uint8List rgbaPixels;
  final int sessionGeneration;
  final int surfaceEpoch;
  final int consumerId;
  final int committedVersion;

  VncFrameToken get token => VncFrameToken(
    sessionGeneration: sessionGeneration,
    surfaceEpoch: surfaceEpoch,
    frameId: frameId,
    consumerId: consumerId,
  );
}

/// Periodic staged pipeline metrics aggregated inside the VNC worker isolate.
///
/// All durations are measured with the worker's own monotonic clock and cover
/// only CPU/copy work in each stage (never network read wait or cross-isolate
/// wall-clock subtraction).
@immutable
class VncWorkerMetrics extends Equatable {
  const VncWorkerMetrics({
    required this.windowDurationUs,
    required this.protocolVersion,
    required this.isApple889,
    required this.viaSshTunnel,
    required this.framebufferWidth,
    required this.framebufferHeight,
    required this.targetFrameIntervalUs,
    required this.transportBytesReceived,
    required this.protocolPayloadBytes,
    required this.decryptDurationUs,
    required this.updateMessages,
    required this.rectanglesDecoded,
    required this.pixelsProcessed,
    required this.encodingRectCounts,
    required this.zrleCompressedBytes,
    required this.zrleInflatedBytes,
    required this.zrleInflateDurationUs,
    required this.pixelCompositeDurationUs,
    required this.committedVersions,
    required this.snapshotsPublished,
    required this.coalescedDemands,
    required this.ttdConstructP50Us,
    required this.ttdConstructP95Us,
    required this.maxOutstanding,
    required this.currentOutstanding,
    required this.ignoredAcks,
  });

  final int windowDurationUs;
  final String protocolVersion;
  final bool isApple889;
  final bool viaSshTunnel;
  final int framebufferWidth;
  final int framebufferHeight;
  final int targetFrameIntervalUs;

  /// Raw bytes received from the active transport stream (`TCP` or `SSH`
  /// channel payload; for Apple 003.889 this is the encrypted record stream).
  final int transportBytesReceived;

  /// Decrypted RFB protocol payload bytes consumed by the RFB session reader.
  /// Equals [transportBytesReceived] when not using the Apple 003.889 record
  /// encryption layer.
  final int protocolPayloadBytes;

  /// Cumulative CPU time spent in Apple 003.889 record decryption/integrity
  /// checks during this window (microseconds).
  final int decryptDurationUs;

  final int updateMessages;
  final int rectanglesDecoded;
  final int pixelsProcessed;

  /// Actual received rectangle counts keyed by RFB encoding ID.
  final Map<int, int> encodingRectCounts;

  final int zrleCompressedBytes;
  final int zrleInflatedBytes;
  final int zrleInflateDurationUs;
  final int pixelCompositeDurationUs;

  final int committedVersions;
  final int snapshotsPublished;
  final int coalescedDemands;
  final int ttdConstructP50Us;
  final int ttdConstructP95Us;
  final int maxOutstanding;
  final int currentOutstanding;
  final int ignoredAcks;

  double get windowSeconds =>
      windowDurationUs > 0 ? windowDurationUs / 1000000.0 : 0.0;

  double get transportBytesPerSec =>
      windowSeconds > 0 ? transportBytesReceived / windowSeconds : 0.0;

  double get protocolBytesPerSec =>
      windowSeconds > 0 ? protocolPayloadBytes / windowSeconds : 0.0;

  double get snapshotRate =>
      windowSeconds > 0 ? snapshotsPublished / windowSeconds : 0.0;

  @override
  List<Object?> get props => [
    windowDurationUs,
    protocolVersion,
    isApple889,
    viaSshTunnel,
    framebufferWidth,
    framebufferHeight,
    targetFrameIntervalUs,
    transportBytesReceived,
    protocolPayloadBytes,
    decryptDurationUs,
    updateMessages,
    rectanglesDecoded,
    pixelsProcessed,
    encodingRectCounts,
    zrleCompressedBytes,
    zrleInflatedBytes,
    zrleInflateDurationUs,
    pixelCompositeDurationUs,
    committedVersions,
    snapshotsPublished,
    coalescedDemands,
    ttdConstructP50Us,
    ttdConstructP95Us,
    maxOutstanding,
    currentOutstanding,
    ignoredAcks,
  ];
}

/// Single-frame UI conversion sample reported by the canvas renderer.
@immutable
class VncUiFrameMetric extends Equatable {
  const VncUiFrameMetric({
    required this.outcome,
    required this.decodeDurationUs,
    required this.activeConversions,
    required this.hasPendingFrame,
  });

  final VncFrameConsumptionOutcome outcome;
  final int decodeDurationUs;
  final int activeConversions;
  final bool hasPendingFrame;

  @override
  List<Object?> get props => [
    outcome,
    decodeDurationUs,
    activeConversions,
    hasPendingFrame,
  ];
}

/// Aggregated UI-isolate rendering and resource metrics for a reporting window.
@immutable
class VncUiMetrics extends Equatable {
  const VncUiMetrics({
    required this.windowDurationUs,
    required this.framesReceived,
    required this.framesAccepted,
    required this.framesDiscarded,
    required this.framesFailed,
    required this.imageDecodeP50Us,
    required this.imageDecodeP95Us,
    required this.flutterPaintCommits,
    required this.uniqueRemoteImagesPainted,
    required this.uiBuildP50Us,
    required this.uiBuildP95Us,
    required this.rasterP50Us,
    required this.rasterP95Us,
    required this.retainedRgbaSlots,
    required this.activeConversions,
    required this.maxActiveConversions,
    required this.pendingFrameSlots,
  });

  final int windowDurationUs;
  final int framesReceived;
  final int framesAccepted;
  final int framesDiscarded;
  final int framesFailed;
  final int imageDecodeP50Us;
  final int imageDecodeP95Us;
  final int flutterPaintCommits;
  final int uniqueRemoteImagesPainted;
  final int uiBuildP50Us;
  final int uiBuildP95Us;
  final int rasterP50Us;
  final int rasterP95Us;
  final int retainedRgbaSlots;
  final int activeConversions;
  final int maxActiveConversions;
  final int pendingFrameSlots;

  double get windowSeconds =>
      windowDurationUs > 0 ? windowDurationUs / 1000000.0 : 0.0;

  double get imageReadyRate =>
      windowSeconds > 0 ? framesAccepted / windowSeconds : 0.0;

  double get uniquePaintRate =>
      windowSeconds > 0 ? uniqueRemoteImagesPainted / windowSeconds : 0.0;

  @override
  List<Object?> get props => [
    windowDurationUs,
    framesReceived,
    framesAccepted,
    framesDiscarded,
    framesFailed,
    imageDecodeP50Us,
    imageDecodeP95Us,
    flutterPaintCommits,
    uniqueRemoteImagesPainted,
    uiBuildP50Us,
    uiBuildP95Us,
    rasterP50Us,
    rasterP95Us,
    retainedRgbaSlots,
    activeConversions,
    maxActiveConversions,
    pendingFrameSlots,
  ];
}

/// Combined worker + UI diagnostics snapshot for one aggregation period.
@immutable
class VncPipelineDiagnostics extends Equatable {
  const VncPipelineDiagnostics({required this.worker, required this.ui});

  final VncWorkerMetrics worker;
  final VncUiMetrics ui;

  String toSummaryString() {
    final targetLabel = worker.targetFrameIntervalUs == 0
        ? 'uncapped'
        : '${(1000000 / worker.targetFrameIntervalUs).round()}fps'
              '(${worker.targetFrameIntervalUs}us)';
    final transportKind = worker.viaSshTunnel
        ? 'ssh-channel'
        : (worker.isApple889 ? 'apple-enc-tcp' : 'tcp');
    final transportKBps = (worker.transportBytesPerSec / 1024).toStringAsFixed(
      1,
    );
    final payloadKBps = (worker.protocolBytesPerSec / 1024).toStringAsFixed(1);
    final encodings = worker.encodingRectCounts.isEmpty
        ? 'none'
        : worker.encodingRectCounts.entries
              .map((e) => '${_encodingName(e.key)}:${e.value}')
              .join(',');
    return 'pipeline[${worker.protocolVersion} '
        '${worker.framebufferWidth}x${worker.framebufferHeight} '
        'target=$targetLabel] '
        'net($transportKind=${transportKBps}KB/s payload=${payloadKBps}KB/s) '
        'proto(msgs=${worker.updateMessages} rects=${worker.rectanglesDecoded} '
        'px=${worker.pixelsProcessed} enc=[$encodings] '
        'dec=${worker.decryptDurationUs}us '
        'inflate=${worker.zrleInflateDurationUs}us '
        'blit=${worker.pixelCompositeDurationUs}us) '
        'snap(ver=${worker.committedVersions} pub=${worker.snapshotsPublished} '
        'rate=${worker.snapshotRate.toStringAsFixed(1)}/s '
        'coal=${worker.coalescedDemands} '
        'ttd=${worker.ttdConstructP50Us}/${worker.ttdConstructP95Us}us '
        'out=${worker.currentOutstanding}/max=${worker.maxOutstanding}) '
        'ui(rx=${ui.framesReceived} ok=${ui.framesAccepted} '
        'drop=${ui.framesDiscarded} fail=${ui.framesFailed} '
        'imgReady=${ui.imageReadyRate.toStringAsFixed(1)}/s '
        'decode=${ui.imageDecodeP50Us}/${ui.imageDecodeP95Us}us '
        'paint=${ui.flutterPaintCommits} uniqueImg=${ui.uniqueRemoteImagesPainted} '
        'uniqueRate=${ui.uniquePaintRate.toStringAsFixed(1)}/s '
        'uiT=${ui.uiBuildP50Us}/${ui.uiBuildP95Us}us '
        'rasT=${ui.rasterP50Us}/${ui.rasterP95Us}us) '
        'res(rgbaSlots=${ui.retainedRgbaSlots} '
        'conv=${ui.activeConversions}/max=${ui.maxActiveConversions} '
        'pend=${ui.pendingFrameSlots})';
  }

  static String _encodingName(int encoding) => switch (encoding) {
    0 => 'Raw',
    1 => 'CopyRect',
    5 => 'Hextile',
    16 => 'ZRLE',
    -223 => 'DesktopSize',
    -224 => 'LastRect',
    -239 => 'Cursor',
    -308 => 'ExtDesktopSize',
    0x450 => 'AppleCursor',
    0x451 => 'AppleLayout',
    _ => 'enc($encoding)',
  };

  @override
  List<Object?> get props => [worker, ui];
}

class VncDiscoveredHost extends Equatable {
  const VncDiscoveredHost({
    required this.name,
    required this.host,
    required this.port,
    this.addresses = const [],
  });

  final String name;
  final String host;
  final int port;
  final List<String> addresses;

  String get preferredAddress => addresses.isNotEmpty ? addresses.first : host;
  String get id => '$preferredAddress:$port';

  @override
  List<Object?> get props => [name, host, port, addresses];
}
