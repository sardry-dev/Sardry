// 通話メディア設定（音声・カメラ）のモデルと永続化。

import 'dart:convert';

import 'package:meta/meta.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/logging.dart';
import 'voice_models.dart';

@immutable
class VoiceMediaSettings {
  const VoiceMediaSettings({
    this.inputDeviceId,
    this.outputDeviceId,
    this.inputMode = VoiceInputMode.vad,
    this.vadThresholdDb = -42,
    this.pttKey = 'altRight',
    this.noiseSuppressionMode = NoiseSuppressionMode.rnnoise,
    this.defaultRemoteNoiseSuppression = false,
    this.inputGainDb = kDefaultMicInputGainDb,
    this.echoCancellation = true,
    this.autoGainControl = true,
    this.joinMuteMode = VoiceJoinMuteMode.speakerMuted,
    this.backCameraEnabled = true,
    this.frontCameraEnabled = true,
    this.defaultCameraFacing = VoiceCameraFacing.back,
  });

  /// null はシステムの既定デバイス。
  final String? inputDeviceId;
  final String? outputDeviceId;
  final VoiceInputMode inputMode;

  /// VAD ゲートのしきい値（dBFS）。これを下回る入力は送信しない。
  final double vadThresholdDb;

  /// PTT に割り当てたキー（hotkey_manager の PhysicalKeyboardKey の debugName を
  /// lowerCamelCase にしたもの。例: altRight, keyV）。
  final String pttKey;

  final NoiseSuppressionMode noiseSuppressionMode;

  /// 通話中の他ユーザー（リモート音声）に対するノイズ除去（RNNoise）の既定値。
  final bool defaultRemoteNoiseSuppression;

  /// マイク入力ゲイン（-24.0〜+24.0 dB、0.0 dB = 等倍）。Linux カスタムキャプチャで適用。
  final double inputGainDb;

  final bool echoCancellation;
  final bool autoGainControl;

  /// 部屋に入るときの初期ミュート状態。
  final VoiceJoinMuteMode joinMuteMode;

  /// リアカメラ（背面カメラ）での配信を許可するか。
  final bool backCameraEnabled;

  /// フロントカメラ（前面カメラ）での配信を許可するか。
  final bool frontCameraEnabled;

  /// カメラ配信開始時の初期カメラ向き。
  final VoiceCameraFacing defaultCameraFacing;

  /// [facing] のカメラが設定で有効になっているか。
  bool isCameraFacingEnabled(VoiceCameraFacing facing) => switch (facing) {
    VoiceCameraFacing.back => backCameraEnabled,
    VoiceCameraFacing.front => frontCameraEnabled,
  };

  /// 有効なカメラが 1 つでもあるか。
  bool get anyCameraEnabled => backCameraEnabled || frontCameraEnabled;

  /// 通話中にカメラを切り替えられるか（両方のカメラが有効か）。
  bool get canSwitchCamera => backCameraEnabled && frontCameraEnabled;

  /// 有効なカメラを考慮した実効の初期カメラ向き。両方無効なら null。
  VoiceCameraFacing? get effectiveDefaultCameraFacing {
    if (isCameraFacingEnabled(defaultCameraFacing)) return defaultCameraFacing;
    if (backCameraEnabled) return VoiceCameraFacing.back;
    if (frontCameraEnabled) return VoiceCameraFacing.front;
    return null;
  }

  /// 部屋に入るときにマイクをミュートにするか。
  bool get joinWithMicMuted => joinMuteMode != VoiceJoinMuteMode.none;

  /// 部屋に入るときにスピーカーをミュートにするか。
  bool get joinWithSpeakerMuted =>
      joinMuteMode == VoiceJoinMuteMode.speakerMuted;

  /// 後方互換用: ノイズ抑制（RNNoise）が有効かどうか。
  bool get noiseSuppression =>
      noiseSuppressionMode == NoiseSuppressionMode.rnnoise;

  VoiceMediaSettings copyWith({
    String? inputDeviceId,
    bool clearInputDevice = false,
    String? outputDeviceId,
    bool clearOutputDevice = false,
    VoiceInputMode? inputMode,
    double? vadThresholdDb,
    String? pttKey,
    NoiseSuppressionMode? noiseSuppressionMode,
    bool? defaultRemoteNoiseSuppression,
    double? inputGainDb,
    bool? echoCancellation,
    bool? autoGainControl,
    VoiceJoinMuteMode? joinMuteMode,
    bool? backCameraEnabled,
    bool? frontCameraEnabled,
    VoiceCameraFacing? defaultCameraFacing,
  }) {
    final back = backCameraEnabled ?? this.backCameraEnabled;
    final front = frontCameraEnabled ?? this.frontCameraEnabled;
    final facing = _normalizeCameraFacing(
      defaultCameraFacing ?? this.defaultCameraFacing,
      backEnabled: back,
      frontEnabled: front,
    );
    return VoiceMediaSettings(
      inputDeviceId:
          clearInputDevice ? null : (inputDeviceId ?? this.inputDeviceId),
      outputDeviceId:
          clearOutputDevice ? null : (outputDeviceId ?? this.outputDeviceId),
      inputMode: inputMode ?? this.inputMode,
      vadThresholdDb: vadThresholdDb ?? this.vadThresholdDb,
      pttKey: pttKey ?? this.pttKey,
      noiseSuppressionMode: noiseSuppressionMode ?? this.noiseSuppressionMode,
      defaultRemoteNoiseSuppression:
          defaultRemoteNoiseSuppression ?? this.defaultRemoteNoiseSuppression,
      inputGainDb: inputGainDb != null
          ? clampMicInputGainDb(inputGainDb)
          : this.inputGainDb,
      echoCancellation: echoCancellation ?? this.echoCancellation,
      autoGainControl: autoGainControl ?? this.autoGainControl,
      joinMuteMode: joinMuteMode ?? this.joinMuteMode,
      backCameraEnabled: back,
      frontCameraEnabled: front,
      defaultCameraFacing: facing,
    );
  }

  /// 無効な向きが初期カメラ向きに残らないよう、有効な側へ寄せる。
  ///
  /// 両方無効のときは選択状態を保持する（UI 側で「選択なし」として表示する）。
  static VoiceCameraFacing _normalizeCameraFacing(
    VoiceCameraFacing facing, {
    required bool backEnabled,
    required bool frontEnabled,
  }) {
    if (facing == VoiceCameraFacing.back && !backEnabled) {
      return frontEnabled ? VoiceCameraFacing.front : facing;
    }
    if (facing == VoiceCameraFacing.front && !frontEnabled) {
      return backEnabled ? VoiceCameraFacing.back : facing;
    }
    return facing;
  }

  Map<String, Object?> toJson() => {
        'inputDeviceId': inputDeviceId,
        'outputDeviceId': outputDeviceId,
        'inputMode': inputMode.name,
        'vadThresholdDb': vadThresholdDb,
        'pttKey': pttKey,
        'noiseSuppressionMode': noiseSuppressionMode.name,
        'noiseSuppression': noiseSuppressionMode != NoiseSuppressionMode.off,
        'defaultRemoteNoiseSuppression': defaultRemoteNoiseSuppression,
        'inputGainDb': inputGainDb,
        'echoCancellation': echoCancellation,
        'autoGainControl': autoGainControl,
        'joinMuteMode': joinMuteMode.name,
        'backCameraEnabled': backCameraEnabled,
        'frontCameraEnabled': frontCameraEnabled,
        'defaultCameraFacing': defaultCameraFacing.name,
      };

  /// 保存済み JSON から復元する。型が合わないフィールドは例外にせず既定値を使う。
  factory VoiceMediaSettings.fromJson(Map<String, Object?> json) {
    const d = VoiceMediaSettings();
    T? field<T>(String key) {
      final v = json[key];
      if (v == null || v is T) return v as T?;
      log('voice').fine('通話メディア設定の $key の型が不正なため既定値を使います: ${v.runtimeType}');
      return null;
    }

    final modeName = field<String>('noiseSuppressionMode');
    final NoiseSuppressionMode nsMode;
    if (modeName != null) {
      nsMode = modeName == NoiseSuppressionMode.off.name
          ? NoiseSuppressionMode.off
          : NoiseSuppressionMode.rnnoise;
    } else if (field<bool>('noiseSuppression') case final enabled?) {
      nsMode = enabled
          ? NoiseSuppressionMode.rnnoise
          : NoiseSuppressionMode.off;
    } else {
      nsMode = d.noiseSuppressionMode;
    }
    final backCameraEnabled =
        field<bool>('backCameraEnabled') ?? d.backCameraEnabled;
    final frontCameraEnabled =
        field<bool>('frontCameraEnabled') ?? d.frontCameraEnabled;
    final defaultCameraFacing = _normalizeCameraFacing(
      VoiceCameraFacing.values.firstWhere(
        (f) => f.name == json['defaultCameraFacing'],
        orElse: () => d.defaultCameraFacing,
      ),
      backEnabled: backCameraEnabled,
      frontEnabled: frontCameraEnabled,
    );
    return VoiceMediaSettings(
      inputDeviceId: field<String>('inputDeviceId'),
      outputDeviceId: field<String>('outputDeviceId'),
      inputMode: VoiceInputMode.values.firstWhere(
        (m) => m.name == json['inputMode'],
        orElse: () => d.inputMode,
      ),
      vadThresholdDb:
          field<num>('vadThresholdDb')?.toDouble() ?? d.vadThresholdDb,
      pttKey: field<String>('pttKey') ?? d.pttKey,
      noiseSuppressionMode: nsMode,
      defaultRemoteNoiseSuppression:
          field<bool>('defaultRemoteNoiseSuppression') ??
          d.defaultRemoteNoiseSuppression,
      inputGainDb: clampMicInputGainDb(
        field<num>('inputGainDb')?.toDouble() ?? d.inputGainDb,
      ),
      echoCancellation: field<bool>('echoCancellation') ?? d.echoCancellation,
      autoGainControl: field<bool>('autoGainControl') ?? d.autoGainControl,
      joinMuteMode: VoiceJoinMuteMode.values.firstWhere(
        (m) => m.name == json['joinMuteMode'],
        orElse: () => d.joinMuteMode,
      ),
      backCameraEnabled: backCameraEnabled,
      frontCameraEnabled: frontCameraEnabled,
      defaultCameraFacing: defaultCameraFacing,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is VoiceMediaSettings &&
      jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// [VoiceMediaSettings] を shared_preferences に保存する。
class VoiceMediaSettingsStore {
  static const _key = 'voice_media_settings.v1';

  Future<VoiceMediaSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return const VoiceMediaSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        log('voice').warning('保存された通話メディア設定が JSON オブジェクトではないため既定値を使います');
        return const VoiceMediaSettings();
      }
      return VoiceMediaSettings.fromJson(decoded.cast<String, Object?>());
    } on FormatException catch (e) {
      log('voice').warning('保存された通話メディア設定の JSON が壊れているため既定値を使います', e);
      return const VoiceMediaSettings();
    }
  }

  Future<void> save(VoiceMediaSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(settings.toJson()));
  }
}
