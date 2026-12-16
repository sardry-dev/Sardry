// アプリ全体の定数。

abstract final class AppConfig {
  /// チャンネルごとの表示名（CI は --dart-define=MV_APP_NAME で上書きする）。
  static const appName = String.fromEnvironment(
    'MV_APP_NAME',
    defaultValue: 'Sardry',
  );
  static const clientName = appName;
  static const packageId = 'com.tomadoi.app.sardry';

  static const _buildChannel = String.fromEnvironment('MV_BUILD_CHANNEL');

  /// Windows の通知など、チャンネルごとに分けたい ID。
  static String get channelPackageId => switch (_buildChannel) {
    'nightly' => '$packageId.nightly',
    'debug' => '$packageId.debug',
    _ => packageId,
  };

  /// Windows の通知用 GUID。チャンネルごとに別の通知 ID にする。
  static String get windowsNotificationGuid => switch (_buildChannel) {
    'nightly' => 'b5d0a7e4-3c1f-4f7e-9a51-6d2a0c8e7f14',
    'debug' => 'b5d0a7e4-3c1f-4f7e-9a51-6d2a0c8e7f15',
    _ => 'b5d0a7e4-3c1f-4f7e-9a51-6d2a0c8e7f13',
  };

  static const defaultHomeserver = 'matrix.org';

  /// OAuth 2.0 の動的クライアント登録（MSC2966）で送る client_uri。
  /// https である必要がある（ログイン時の同意画面にアプリのページとして表示される）。
  static final oidcClientUri = Uri.parse(
    'https://github.com/shiroha-a/niboshi',
  );

  /// ボイスチャンネル（Element の「ビデオルーム」と同じルームタイプ）。
  static const voiceRoomType = 'org.matrix.msc3417.call';
}
