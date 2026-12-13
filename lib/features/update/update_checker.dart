// GitHub Actions に、いま動いているものより新しいビルドがあるかを確かめる。
//
// まだ Releases は出していないので、main への push で成功した build.yaml の実行を見る。
// ビルドの成果物は実行ページ（html_url）の Artifacts からダウンロードできる。
//
// GitHub API は認証なしで呼ぶ（公開リポジトリ。IP ごとに 1 時間 60 回まで）。

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:meta/meta.dart';

import 'build_info.dart';

/// 見に行くワークフローのファイル名。
const kBuildWorkflowFile = 'build.yaml';

/// 新しいビルドを探すブランチ。
const kBuildBranch = 'main';

/// Actions で成功したビルド 1 件。
@immutable
class RemoteBuild {
  const RemoteBuild({
    required this.runNumber,
    required this.commitSha,
    required this.pageUrl,
    this.title,
    this.createdAt,
  });

  final int runNumber;
  final String commitSha;

  /// 実行ページ（成果物のダウンロード先）。
  final Uri pageUrl;

  /// コミットメッセージの 1 行目（display_title）。
  final String? title;
  final DateTime? createdAt;

  String get shortSha =>
      commitSha.length < 7 ? commitSha : commitSha.substring(0, 7);

  /// GitHub API の workflow run（1 件）から作る。必要な値が欠けていれば null。
  static RemoteBuild? fromRunJson(Map<String, Object?> run) {
    final number = run['run_number'];
    final sha = run['head_sha'];
    final url = run['html_url'];
    if (number is! int || sha is! String || url is! String) return null;
    final page = Uri.tryParse(url);
    // 開くのは GitHub のページだけにする。
    if (page == null || page.scheme != 'https' || page.host != 'github.com') {
      return null;
    }
    final title = run['display_title'];
    final created = run['created_at'];
    return RemoteBuild(
      runNumber: number,
      commitSha: sha,
      pageUrl: page,
      title: title is String && title.isNotEmpty ? title.split('\n').first : null,
      createdAt: created is String ? DateTime.tryParse(created) : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RemoteBuild &&
      other.runNumber == runNumber &&
      other.commitSha == commitSha &&
      other.pageUrl == pageUrl;

  @override
  int get hashCode => Object.hash(runNumber, commitSha, pageUrl);
}

/// [latest] が [current] より新しいビルドか。
///
/// 実行番号はワークフローごとに増えていく。同じコミットのビルドし直しは新しいとみなさない。
bool isNewerBuild(BuildInfo current, RemoteBuild latest) {
  final run = current.runNumber;
  if (run == null) return false;
  if (latest.runNumber <= run) return false;
  return latest.commitSha != current.commitSha;
}

/// 確かめられなかったとき。
class UpdateCheckException implements Exception {
  const UpdateCheckException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// main の最新の成功したビルドを取る。1 件も無ければ null。
Future<RemoteBuild?> fetchLatestBuild(
  http.Client client,
  String repository, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  final uri = Uri.https(
    'api.github.com',
    '/repos/$repository/actions/workflows/$kBuildWorkflowFile/runs',
    {
      'branch': kBuildBranch,
      'event': 'push',
      'status': 'success',
      'per_page': '1',
    },
  );
  final res = await client
      .get(
        uri,
        headers: const {
          'Accept': 'application/vnd.github+json',
          'X-GitHub-Api-Version': '2022-11-28',
          'User-Agent': 'MatrixVoice-UpdateCheck',
        },
      )
      .timeout(timeout);
  if (res.statusCode == 403 || res.statusCode == 429) {
    throw const UpdateCheckException('GitHub の利用制限に達しました。しばらくしてから確かめてください');
  }
  if (res.statusCode != 200) {
    throw UpdateCheckException('GitHub から応答がありません（HTTP ${res.statusCode}）');
  }
  final Object? body;
  try {
    body = jsonDecode(utf8.decode(res.bodyBytes));
  } on FormatException {
    throw const UpdateCheckException('GitHub の応答を読めません');
  }
  if (body is! Map) throw const UpdateCheckException('GitHub の応答を読めません');
  final runs = body['workflow_runs'];
  if (runs is! List) throw const UpdateCheckException('GitHub の応答を読めません');
  for (final r in runs) {
    if (r is! Map) continue;
    final build = RemoteBuild.fromRunJson(r.cast<String, Object?>());
    if (build != null) return build;
  }
  return null;
}
