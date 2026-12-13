// 新しいビルドの確認（GitHub Actions の main のビルド）。

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:matrix_voice/features/update/build_info.dart';
import 'package:matrix_voice/features/update/update_checker.dart';
import 'package:matrix_voice/features/update/update_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _repo = 'shiroha-a/niboshi';
const _current = BuildInfo(runNumber: 100, commitSha: 'aaaaaaa1111', repository: _repo);

Map<String, Object?> _run({
  int number = 120,
  String sha = 'bbbbbbb2222',
  String url = 'https://github.com/shiroha-a/niboshi/actions/runs/999',
  String title = '新機能\n\n本文',
}) => {
  'run_number': number,
  'head_sha': sha,
  'html_url': url,
  'display_title': title,
  'created_at': '2026-12-13T08:00:00Z',
};

http.Response _ok(List<Map<String, Object?>> runs) => http.Response.bytes(
  utf8.encode(jsonEncode({'total_count': runs.length, 'workflow_runs': runs})),
  200,
  headers: {'content-type': 'application/json'},
);

void main() {
  group('BuildInfo', () {
    test('実行番号とリポジトリがあれば CI のビルド', () {
      expect(_current.isCiBuild, isTrue);
      expect(_current.label, 'ビルド #100（aaaaaaa）');
      expect(const BuildInfo().isCiBuild, isFalse);
      expect(const BuildInfo().label, '開発ビルド');
      expect(const BuildInfo(runNumber: 1).isCiBuild, isFalse);
    });
  });

  group('RemoteBuild.fromRunJson', () {
    test('必要な値を取り出し、タイトルは 1 行目だけ', () {
      final b = RemoteBuild.fromRunJson(_run())!;
      expect(b.runNumber, 120);
      expect(b.shortSha, 'bbbbbbb');
      expect(b.title, '新機能');
      expect(b.pageUrl.toString(), 'https://github.com/shiroha-a/niboshi/actions/runs/999');
      expect(b.createdAt, DateTime.utc(2026, 12, 13, 8));
    });

    test('GitHub 以外のページや欠けた値は使わない', () {
      expect(RemoteBuild.fromRunJson(_run(url: 'https://evil.example/x')), isNull);
      expect(RemoteBuild.fromRunJson(_run(url: 'http://github.com/x')), isNull);
      expect(RemoteBuild.fromRunJson({..._run(), 'run_number': '120'}), isNull);
      expect(RemoteBuild.fromRunJson({..._run()}..remove('head_sha')), isNull);
    });
  });

  group('isNewerBuild', () {
    test('実行番号が大きく、コミットが違えば新しい', () {
      expect(isNewerBuild(_current, RemoteBuild.fromRunJson(_run())!), isTrue);
    });

    test('同じか古い実行番号は新しくない', () {
      expect(isNewerBuild(_current, RemoteBuild.fromRunJson(_run(number: 100))!), isFalse);
      expect(isNewerBuild(_current, RemoteBuild.fromRunJson(_run(number: 99))!), isFalse);
    });

    test('同じコミットのビルドし直しは新しくない', () {
      expect(
        isNewerBuild(_current, RemoteBuild.fromRunJson(_run(sha: 'aaaaaaa1111'))!),
        isFalse,
      );
    });

    test('開発ビルドには通知しない', () {
      expect(isNewerBuild(const BuildInfo(), RemoteBuild.fromRunJson(_run())!), isFalse);
    });
  });

  group('fetchLatestBuild', () {
    test('main への push で成功した build.yaml の実行を 1 件だけ問い合わせる', () async {
      late Uri asked;
      final client = MockClient((req) async {
        asked = req.url;
        expect(req.headers['User-Agent'], 'MatrixVoice-UpdateCheck');
        return _ok([_run()]);
      });
      final b = await fetchLatestBuild(client, _repo);
      expect(b?.runNumber, 120);
      expect(asked.host, 'api.github.com');
      expect(asked.path, '/repos/shiroha-a/niboshi/actions/workflows/build.yaml/runs');
      expect(asked.queryParameters, {
        'branch': 'main',
        'event': 'push',
        'status': 'success',
        'per_page': '1',
      });
    });

    test('実行が 1 件も無ければ null', () async {
      final client = MockClient((_) async => _ok([]));
      expect(await fetchLatestBuild(client, _repo), isNull);
    });

    test('利用制限・エラー・壊れた応答は UpdateCheckException', () async {
      for (final res in [
        http.Response('', 403),
        http.Response('', 500),
        http.Response('not json', 200),
        http.Response('{"workflow_runs": 1}', 200),
      ]) {
        final client = MockClient((_) async => res);
        await expectLater(
          fetchLatestBuild(client, _repo),
          throwsA(isA<UpdateCheckException>()),
        );
      }
    });
  });

  group('availableUpdateProvider', () {
    late int calls;
    late int status;
    late List<Map<String, Object?>> runs;

    ProviderContainer make({BuildInfo info = _current}) => ProviderContainer.test(
      overrides: [
        buildInfoProvider.overrideWithValue(info),
        updateHttpClientProvider.overrideWithValue(
          MockClient((_) async {
            calls++;
            return status == 200 ? _ok(runs) : http.Response('', status);
          }),
        ),
      ],
    );

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      calls = 0;
      status = 200;
      runs = [_run()];
    });

    test('新しいビルドがあれば通知し、閉じたら同じビルドでは通知しない', () async {
      final c = make();
      await c.read(updateSettingsProvider.future);
      await c.read(updateCheckProvider.notifier).check();
      expect(c.read(availableUpdateProvider)?.runNumber, 120);

      await c.read(updateSettingsProvider.notifier).dismiss(120);
      expect(c.read(availableUpdateProvider), isNull);

      // もっと新しいビルドが出たらまた通知する。
      runs = [_run(number: 121, sha: 'ccccccc3333')];
      await c.read(updateCheckProvider.notifier).check();
      expect(c.read(availableUpdateProvider)?.runNumber, 121);

      // 閉じたことは保存されている。
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('update_settings.v1'), contains('"dismissedRun":120'));
    });

    test('最新なら通知しない', () async {
      runs = [_run(number: 100, sha: 'aaaaaaa1111')];
      final c = make();
      await c.read(updateSettingsProvider.future);
      await c.read(updateCheckProvider.notifier).check();
      expect(c.read(updateCheckProvider).checkedAt, isNotNull);
      expect(c.read(availableUpdateProvider), isNull);
    });

    test('設定で切ったら通知しない', () async {
      final c = make();
      await c.read(updateSettingsProvider.future);
      await c.read(updateCheckProvider.notifier).check();
      await c.read(updateSettingsProvider.notifier).change((s) => s.copyWith(enabled: false));
      expect(c.read(availableUpdateProvider), isNull);
    });

    test('開発ビルドは問い合わせない', () async {
      final c = make(info: const BuildInfo());
      await c.read(updateSettingsProvider.future);
      await c.read(updateCheckProvider.notifier).check();
      expect(calls, 0);
      expect(c.read(availableUpdateProvider), isNull);
    });

    test('失敗したら理由を残し、前に見つけたビルドは消さない', () async {
      final c = make();
      await c.read(updateSettingsProvider.future);
      await c.read(updateCheckProvider.notifier).check();
      status = 500;
      await c.read(updateCheckProvider.notifier).check();
      final s = c.read(updateCheckProvider);
      expect(s.error, contains('HTTP 500'));
      expect(s.checking, isFalse);
      expect(c.read(availableUpdateProvider)?.runNumber, 120);

      // 次に成功したら理由は消える。
      status = 200;
      await c.read(updateCheckProvider.notifier).check();
      expect(c.read(updateCheckProvider).error, isNull);
    });
  });
}
