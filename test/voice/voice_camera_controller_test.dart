// VoiceController のローカルカメラ制御（開始・停止・中断・再接続・設定連動）のテスト。

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:matrix/matrix.dart';
import 'package:matrix_voice/features/voice/audio_settings.dart';
import 'package:matrix_voice/features/voice/voice_controller.dart';
import 'package:matrix_voice/features/voice/voice_error_format.dart';
import 'package:matrix_voice/features/voice/voice_models.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _MockLkRoom extends Mock implements lk.Room {}

class _MockLocalParticipant extends Mock implements lk.LocalParticipant {}

class _MockCameraTrack extends Mock implements lk.LocalVideoTrack {}

class _MockCameraPublication extends Mock
    implements lk.LocalTrackPublication<lk.LocalVideoTrack> {}

void main() {
  late Client client;
  late _MockLkRoom room;
  late _MockLocalParticipant participant;
  late _MockCameraPublication publication;

  setUpAll(() {
    sqfliteFfiInit();
    registerFallbackValue(_MockCameraTrack());
    registerFallbackValue(_MockCameraPublication());
    registerFallbackValue(const lk.CameraCaptureOptions());
    registerFallbackValue(const lk.VideoPublishOptions());
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    client = Client(
      'camera-test',
      database: await MatrixSdkDatabase.init(
        'camera_test_${DateTime.now().microsecondsSinceEpoch}',
        database: await databaseFactoryFfi.openDatabase(
          ':memory:',
          options: OpenDatabaseOptions(singleInstance: false),
        ),
        sqfliteFactory: databaseFactoryFfi,
      ),
    );
    await client.init(
      newUserID: const UserId('@me:example.org'),
      newDeviceID: const DeviceId('DEV0'),
      waitForFirstSync: false,
    );

    room = _MockLkRoom();
    participant = _MockLocalParticipant();
    publication = _MockCameraPublication();
    when(() => room.localParticipant).thenReturn(participant);
    when(() => publication.sid).thenReturn('TR_CAM');
    when(() => participant.removePublishedTrack(any())).thenAnswer(
      (_) async {},
    );
    when(() => room.disconnect()).thenAnswer((_) async {});
    when(() => room.dispose()).thenAnswer((_) async => true);
  });

  tearDown(() async {
    await client.dispose(closeDatabase: true);
  });

  _MockCameraTrack cameraTrack() {
    final track = _MockCameraTrack();
    when(() => track.stop()).thenAnswer((_) async => true);
    when(() => track.dispose()).thenAnswer((_) async => true);
    return track;
  }

  VoiceController createController({
    AudioSettings settings = const AudioSettings(),
    Future<lk.LocalVideoTrack> Function(lk.CameraCaptureOptions?)? factory,
  }) {
    return VoiceController(
      client,
      settings: settings,
      cameraTrackFactory: factory,
    );
  }

  Future<lk.LocalVideoTrack> defaultFactory(
    lk.CameraCaptureOptions? options, {
    required _MockCameraTrack track,
  }) async => track;

  group('VoiceController カメラ開始・停止', () {
    test('初期向きの CameraCaptureOptions で生成し、simulcast 付きで publish する', () async {
      final track = cameraTrack();
      lk.CameraCaptureOptions? capturedOptions;
      final vc = VoiceController(
        client,
        settings: const AudioSettings(
          defaultCameraFacing: VoiceCameraFacing.front,
        ),
        cameraTrackFactory: (options) async {
          capturedOptions = options;
          return track;
        },
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room);
      when(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      ).thenAnswer((_) async => publication);

      await vc.setCameraEnabled(true);

      expect(capturedOptions, isNotNull);
      expect(capturedOptions!.cameraPosition, lk.CameraPosition.front);
      expect(capturedOptions!.params, lk.VideoParametersPresets.h720_169);

      final capturedTrack = verify(
        () => participant.publishVideoTrack(
          captureAny(),
          publishOptions: captureAny(named: 'publishOptions'),
        ),
      ).captured;
      expect(capturedTrack[0], same(track));
      expect(
        (capturedTrack[1] as lk.VideoPublishOptions).simulcast,
        isTrue,
      );
      expect(vc.state.cameraEnabled, isTrue);
      expect(vc.state.cameraBusy, isFalse);
    });

    test('停止で removePublishedTrack と stop/dispose を行い、cameraEnabled が false になる',
        () async {
      final track = cameraTrack();
      final vc = createController(
        factory: (options) => defaultFactory(options, track: track),
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room);
      when(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      ).thenAnswer((_) async => publication);

      await vc.setCameraEnabled(true);
      expect(vc.state.cameraEnabled, isTrue);

      await vc.setCameraEnabled(false);

      verify(() => participant.removePublishedTrack('TR_CAM')).called(1);
      verify(() => track.stop()).called(1);
      verify(() => track.dispose()).called(1);
      expect(vc.state.cameraEnabled, isFalse);
      expect(vc.state.cameraBusy, isFalse);
    });

    test('publish 失敗は publishFailed になり、トラックを解放して配信状態を戻さない', () async {
      final track = cameraTrack();
      final vc = createController(
        factory: (options) => defaultFactory(options, track: track),
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room);
      when(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      ).thenThrow(StateError('publish failed'));

      await expectLater(
        vc.setCameraEnabled(true),
        throwsA(
          isA<VoiceCameraException>().having(
            (e) => e.code,
            'code',
            VoiceCameraErrorCode.publishFailed,
          ),
        ),
      );

      verify(() => track.stop()).called(1);
      verify(() => track.dispose()).called(1);
      expect(vc.state.cameraEnabled, isFalse);
      expect(vc.state.cameraBusy, isFalse);
    });

    test('生成待ちの間に停止されたら publish せず、生成したトラックを破棄する', () async {
      final track = cameraTrack();
      final gate = Completer<void>();
      final factoryCalled = Completer<void>();
      final vc = createController(
        factory: (options) async {
          if (!factoryCalled.isCompleted) factoryCalled.complete();
          await gate.future;
          return track;
        },
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room);
      when(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      ).thenAnswer((_) async => publication);

      final start = vc.setCameraEnabled(true);
      await factoryCalled.future;
      final stop = vc.setCameraEnabled(false);
      gate.complete();
      await start;
      await stop;

      verifyNever(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      );
      verify(() => track.stop()).called(1);
      verify(() => track.dispose()).called(1);
      expect(vc.state.cameraEnabled, isFalse);
    });

    test('両方のカメラが無効なら開始せず disabled を返す', () async {
      var factoryCalls = 0;
      final vc = VoiceController(
        client,
        settings: const AudioSettings(
          backCameraEnabled: false,
          frontCameraEnabled: false,
        ),
        cameraTrackFactory: (options) async {
          factoryCalls++;
          return cameraTrack();
        },
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room);

      await expectLater(
        vc.setCameraEnabled(true),
        throwsA(
          isA<VoiceCameraException>().having(
            (e) => e.code,
            'code',
            VoiceCameraErrorCode.disabled,
          ),
        ),
      );
      expect(factoryCalls, 0);
      expect(vc.state.cameraEnabled, isFalse);
    });

    test('再接続中は開始しない', () async {
      var factoryCalls = 0;
      final vc = VoiceController(
        client,
        cameraTrackFactory: (options) async {
          factoryCalls++;
          return cameraTrack();
        },
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(
        room,
        status: VoiceConnectionStatus.reconnecting,
      );

      await vc.setCameraEnabled(true);

      expect(factoryCalls, 0);
      verifyNever(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      );
    });
  });

  group('再接続・設定変更・切替', () {
    test('reconnecting でも停止要求は実行され、端末のカメラを解放する', () async {
      final track = cameraTrack();
      final vc = createController(
        factory: (options) => defaultFactory(options, track: track),
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room);
      when(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      ).thenAnswer((_) async => publication);

      await vc.setCameraEnabled(true);
      vc.debugSetConnectionStatusForCameraTest(
        VoiceConnectionStatus.reconnecting,
      );

      await vc.setCameraEnabled(false);

      verify(() => participant.removePublishedTrack('TR_CAM')).called(1);
      verify(() => track.stop()).called(1);
      verify(() => track.dispose()).called(1);
      expect(vc.state.cameraEnabled, isFalse);
    });

    test('updateSettings で使用中の向きを無効化すると停止する（Matrix ルーム未接続でも安全）',
        () async {
      final track = cameraTrack();
      final vc = createController(
        factory: (options) => defaultFactory(options, track: track),
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room);
      when(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      ).thenAnswer((_) async => publication);

      await vc.setCameraEnabled(true);

      await vc.updateSettings(
        const AudioSettings(
          backCameraEnabled: false,
          frontCameraEnabled: true,
          defaultCameraFacing: VoiceCameraFacing.front,
        ),
      );

      verify(() => participant.removePublishedTrack('TR_CAM')).called(1);
      verify(() => track.stop()).called(1);
      verify(() => track.dispose()).called(1);
      expect(vc.state.cameraEnabled, isFalse);
      expect(vc.settings.backCameraEnabled, isFalse);
    });

    test('片方のカメラが無効なら switchCamera は切替を行わない', () async {
      final track = cameraTrack();
      final vc = createController(
        factory: (options) => defaultFactory(options, track: track),
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room);
      when(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      ).thenAnswer((_) async => publication);

      await vc.setCameraEnabled(true);
      await vc.updateSettings(
        const AudioSettings(
          backCameraEnabled: true,
          frontCameraEnabled: false,
        ),
      );

      await vc.switchCamera();

      verifyNever(() => track.restartTrack(any()));
      expect(vc.state.cameraFacing, VoiceCameraFacing.back);
    });

    test('dispose で配信中のカメラトラックを stop/dispose する', () async {
      final track = cameraTrack();
      final vc = createController(
        factory: (options) => defaultFactory(options, track: track),
      );
      vc.debugAttachLkRoomForCameraTest(room);
      when(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      ).thenAnswer((_) async => publication);

      await vc.setCameraEnabled(true);
      await vc.dispose();

      verify(() => track.stop()).called(1);
      verify(() => track.dispose()).called(1);
    });
  });
}