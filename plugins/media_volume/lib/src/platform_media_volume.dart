import 'package:flutter/services.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';

import 'media_volume.g.dart';

/// Adapter porta: prevodi Pigeon poruke i greske u tipove porta.
final class PlatformMediaVolume implements MediaVolumeControl {
  PlatformMediaVolume({MediaVolumeHostApi? api})
    : _api = api ?? MediaVolumeHostApi();

  final MediaVolumeHostApi _api;

  /// Pigeon ovim kodom javlja da na pozive nema ko da odgovori, tj. da
  /// platforma nema nativnu implementaciju.
  static const _noImplementation = 'channel-error';

  @override
  Future<MediaVolume> read() => _call(_api.getVolume);

  @override
  Future<MediaVolume> setLevel(int level) =>
      _call(() => _api.setVolume(level));

  Future<MediaVolume> _call(Future<VolumeMessage> Function() call) async {
    final VolumeMessage message;
    try {
      message = await call();
    } on PlatformException catch (error) {
      if (error.code == _noImplementation) throw const MediaVolumeUnavailable();
      rethrow;
    }
    if (message.isFixed) throw const MediaVolumeUnavailable();
    return MediaVolume(level: message.level, max: message.max);
  }
}
