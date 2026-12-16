// サイドバーのボイスチャンネル参加者にローカルミュートを表示するウィジェットテスト（#119）。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix_voice/app/theme.dart';
import 'package:matrix_voice/app/widgets/mv_avatar.dart';
import 'package:matrix_voice/features/shell/channel_sidebar.dart';
import 'package:matrix_voice/features/spaces/space_tree.dart';
import 'package:matrix_voice/features/voice/voice_models.dart';
import 'package:matrix_voice/features/voice/voice_providers.dart';
import 'package:matrix_voice/l10n/generated/app_localizations.dart';

const _roomId = '!voice:example.org';
const _localMute = 'ローカルミュート（自分だけ消音）';

Color? _iconColor(WidgetTester tester, IconData icon) =>
    tester.widget<Icon>(find.byIcon(icon)).color;

bool _hasSpeakingRing(WidgetTester tester) => find
    .byWidgetPredicate((widget) {
      if (widget is! DecoratedBox) return false;
      final decoration = widget.decoration;
      if (decoration is! ShapeDecoration) return false;
      final shape = decoration.shape;
      final side = switch (shape) {
        CircleBorder(:final side) => side,
        RoundedRectangleBorder(:final side) => side,
        _ => null,
      };
      return side?.color == MvColors.accentBright && side?.width == 2;
    })
    .evaluate()
    .isNotEmpty;

Future<void> _pump(
  WidgetTester tester,
  List<VoiceParticipant> participants,
) async {
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        voiceCallStateProvider.overrideWith(
          (ref) => Stream.value(const VoiceCallState()),
        ),
        roomVoiceParticipantsProvider(_roomId)
            .overrideWith((ref) => Stream.value(participants)),
      ],
      child: const MaterialApp(
        locale: Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 240,
            child: VoiceChannelTile(
              entry: ChannelEntry(
                roomId: _roomId,
                name: '雑談ボイス',
                kind: ChannelKind.voice,
                joined: true,
              ),
              selected: false,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

VoiceParticipant _p(
  String name, {
  double volume = kDefaultParticipantVolume,
  bool isLocal = false,
  bool isSpeaking = false,
  bool isMuted = false,
  bool isDeafened = false,
}) => VoiceParticipant(
  userId: '@$name:example.org',
  deviceId: 'DEV',
  displayName: name,
  volume: volume,
  isLocal: isLocal,
  isSpeaking: isSpeaking,
  isMuted: isMuted,
  isDeafened: isDeafened,
);

void main() {
  testWidgets('ローカルミュートした相手にだけアイコンを出す', (tester) async {
    await _pump(tester, [_p('alice', volume: 0), _p('bob')]);

    expect(find.byTooltip(_localMute), findsOneWidget);
    expect(find.byIcon(Icons.volume_off), findsOneWidget);
    expect(_iconColor(tester, Icons.volume_off), MvColors.danger);
  });

  testWidgets('ローカルミュートした相手が発話中でもアイコンを出し、発話中タグは出さない', (tester) async {
    await _pump(tester, [_p('alice', volume: 0, isSpeaking: true)]);

    expect(find.byIcon(Icons.volume_off), findsOneWidget);
    expect(find.text('発話中'), findsNothing);
  });

  testWidgets('ローカルミュートしていない相手が発話中でも発話中タグは出さない', (tester) async {
    await _pump(tester, [_p('bob', isSpeaking: true)]);

    expect(find.text('発話中'), findsNothing);
    expect(find.byIcon(Icons.volume_off), findsNothing);
    // 発話中の表示は名前の太字とアバターの縁取りで行う。
    final name = tester.widget<Text>(find.text('bob'));
    expect(name.style?.fontWeight, FontWeight.w600);
    expect(_hasSpeakingRing(tester), isTrue);
  });

  testWidgets('発話中の相手でもミュート・スピーカーミュートのアイコンは出す', (tester) async {
    await _pump(tester, [
      _p('alice', isSpeaking: true, isMuted: true),
      _p('carol', isSpeaking: true, isDeafened: true),
    ]);

    expect(find.text('発話中'), findsNothing);
    expect(find.byIcon(Icons.mic_off), findsOneWidget);
    expect(find.byIcon(Icons.headset_off), findsOneWidget);
    expect(_iconColor(tester, Icons.mic_off), MvColors.textSoft);
    expect(_iconColor(tester, Icons.headset_off), MvColors.textSoft);
  });

  testWidgets('ローカルミュートかつ発話中でもマイクミュートアイコンを並べて出す', (tester) async {
    await _pump(tester, [
      _p('alice', volume: 0, isSpeaking: true, isMuted: true),
    ]);

    expect(find.byIcon(Icons.volume_off), findsOneWidget);
    expect(find.byIcon(Icons.mic_off), findsOneWidget);
    expect(_iconColor(tester, Icons.volume_off), MvColors.danger);
    expect(_iconColor(tester, Icons.mic_off), MvColors.textSoft);
    expect(find.text('発話中'), findsNothing);
  });

  testWidgets('相手のマイクミュート・スピーカーミュートと並べて出す', (tester) async {
    await _pump(tester, [
      _p('alice', volume: 0, isMuted: true),
      _p('carol', volume: 0, isDeafened: true),
    ]);

    expect(find.byIcon(Icons.volume_off), findsNWidgets(2));
    expect(find.byIcon(Icons.mic_off), findsOneWidget);
    expect(find.byIcon(Icons.headset_off), findsOneWidget);
  });

  testWidgets('自分自身には出さない', (tester) async {
    await _pump(tester, [_p('me', volume: 0, isLocal: true)]);

    expect(find.byIcon(Icons.volume_off), findsNothing);
  });

  testWidgets('自分自身のミュート・スピーカーミュートは灰色で出す', (tester) async {
    await _pump(tester, [
      _p('me', volume: 0, isLocal: true, isMuted: true),
      _p('me2', volume: 0, isLocal: true, isDeafened: true),
    ]);

    expect(find.byIcon(Icons.volume_off), findsNothing);
    expect(find.byIcon(Icons.mic_off), findsOneWidget);
    expect(find.byIcon(Icons.headset_off), findsOneWidget);
    expect(_iconColor(tester, Icons.mic_off), MvColors.textSoft);
    expect(_iconColor(tester, Icons.headset_off), MvColors.textSoft);
  });

  testWidgets('発話中でもアバターのサイズと参加者行の高さは変わらない', (tester) async {
    await _pump(tester, [_p('bob')]);
    expect(_hasSpeakingRing(tester), isFalse);
    final idleAvatarSize = tester.getSize(find.byType(MvAvatar));
    final idleTileSize = tester.getSize(find.byType(VoiceChannelTile));
    final idleNameTop = tester.getTopLeft(find.text('bob')).dy;

    await _pump(tester, [_p('bob', isSpeaking: true)]);
    expect(_hasSpeakingRing(tester), isTrue);
    final speakingAvatarSize = tester.getSize(find.byType(MvAvatar));
    final speakingTileSize = tester.getSize(find.byType(VoiceChannelTile));
    final speakingNameTop = tester.getTopLeft(find.text('bob')).dy;

    expect(idleAvatarSize, const Size(22, 22));
    expect(speakingAvatarSize, idleAvatarSize);
    expect(speakingTileSize, idleTileSize);
    expect(speakingNameTop, idleNameTop);
  });
}
