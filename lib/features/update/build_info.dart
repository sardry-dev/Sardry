// このアプリがどのビルドか（CI が --dart-define で埋め込む）。
//
// GitHub Actions のビルドでは .github/workflows/build.yaml が次を渡す。
// - MV_BUILD_RUN: ワークフローの実行番号（github.run_number）
// - MV_BUILD_SHA: ビルドしたコミット（github.sha）
// - MV_BUILD_REPO: リポジトリ（github.repository。フォークは自分のリポジトリを見る）
//
// 手元の `flutter build` / `flutter run` では何も渡らないので、開発ビルドとして扱う。

import 'package:meta/meta.dart';

@immutable
class BuildInfo {
  const BuildInfo({this.runNumber, this.commitSha, this.repository});

  /// --dart-define で埋め込まれた値。
  factory BuildInfo.fromEnvironment() {
    const run = String.fromEnvironment('MV_BUILD_RUN');
    const sha = String.fromEnvironment('MV_BUILD_SHA');
    const repo = String.fromEnvironment('MV_BUILD_REPO');
    return BuildInfo(
      runNumber: int.tryParse(run),
      commitSha: sha.isEmpty ? null : sha,
      repository: _validRepo(repo),
    );
  }

  /// Actions の実行番号。開発ビルドは null。
  final int? runNumber;
  final String? commitSha;

  /// `owner/name`。
  final String? repository;

  /// CI でビルドされ、新しいビルドを確かめられるか。
  bool get isCiBuild => runNumber != null && repository != null;

  String? get shortSha =>
      commitSha == null || commitSha!.length < 7 ? commitSha : commitSha!.substring(0, 7);

  /// 「ビルド #123（abc1234）」「開発ビルド」。
  String get label {
    final run = runNumber;
    if (run == null) return '開発ビルド';
    final sha = shortSha;
    return sha == null ? 'ビルド #$run' : 'ビルド #$run（$sha）';
  }

  static final _repoPattern = RegExp(r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$');

  static String? _validRepo(String s) => _repoPattern.hasMatch(s) ? s : null;
}

/// 実行中のアプリのビルド情報。
final currentBuild = BuildInfo.fromEnvironment();
