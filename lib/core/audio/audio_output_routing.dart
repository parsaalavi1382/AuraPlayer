part of 'playback_controller.dart';

/// Cross-platform audio output device discovery and routing for [PlaybackController].
extension AudioOutputRouting on PlaybackController {
  /// Opens native OS audio output settings/picker on Android & iOS.
  Future<bool> openAndroidOutputSwitcher() async {
    if (!_enableNativeAudio || (!Platform.isAndroid && !Platform.isIOS)) {
      return false;
    }
    try {
      final ok = await PlaybackController._mobileAudioChannel.invokeMethod<bool>(
        'openSystemOutputSwitcher',
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Queries connected audio output devices on Android/iOS via MethodChannel.
  Future<void> refreshMobileAudioDevices() async {
    if (!_enableNativeAudio || (!Platform.isAndroid && !Platform.isIOS)) return;
    try {
      final raw = await PlaybackController._mobileAudioChannel
          .invokeListMethod<dynamic>('getOutputDevices');
      if (raw == null) return;
      final mapped = <AudioOutputDeviceInfo>[];
      for (final item in raw) {
        if (item is Map) {
          final name = item['name']?.toString() ?? '';
          final desc = item['description']?.toString() ?? '';
          if (name.isNotEmpty && desc.isNotEmpty) {
            mapped.add(AudioOutputDeviceInfo(name: name, description: desc));
          }
        }
      }
      _updateSnapshot(_snapshot.copyWith(availableAudioDevices: mapped));
    } on MissingPluginException {
      // Ignored in tests or unsupported environments.
    } catch (_) {}
  }

  /// Routes audio playback to [deviceName] (`'auto'` for System Default)
  /// and persists the selection.
  Future<void> setAudioDevice(String deviceName) async {
    _updateSnapshot(_snapshot.copyWith(audioOutputDevice: deviceName));
    final mkPlayer = _mkPlayer;
    if (mkPlayer != null) {
      if (deviceName == 'auto' || deviceName == 'default') {
        await mkPlayer.setAudioDevice(mk.AudioDevice.auto());
      } else {
        final match = mkPlayer.state.audioDevices
            .where((d) => d.name == deviceName)
            .firstOrNull;
        await mkPlayer.setAudioDevice(match ?? mk.AudioDevice.auto());
      }
    } else if (_enableNativeAudio && (Platform.isAndroid || Platform.isIOS)) {
      try {
        await PlaybackController._mobileAudioChannel.invokeMethod<bool>(
          'setOutputDevice',
          {'name': deviceName},
        );
      } catch (_) {}
    }
    unawaited(_persistSession());
  }
}
