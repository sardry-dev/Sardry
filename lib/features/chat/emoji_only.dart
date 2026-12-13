// 絵文字だけのメッセージを大きく表示するための判定。
//
// matrix SDK の `Event.onlyEmotes` / `numberEmotes` は U+2000〜U+3300 を丸ごと絵文字として
// 扱うため、ひらがな・カタカナ・全角記号（「てす」「あ」「〜」など）まで絵文字と判定してしまう
// （issue #86）。ここでは書記素クラスタ単位で、Unicode の絵文字プロパティを持つものだけを数える。

import 'package:flutter/widgets.dart' show StringCharacters;

/// 大きく表示する絵文字の最大個数。
const kJumboEmojiMax = 3;

/// 絵文字を表す書記素クラスタか。
///
/// 絵文字の基底文字（Extended_Pictographic）、既定で絵文字表示の文字（Emoji_Presentation、
/// 国旗の地域指示子を含む）、キーキャップ（1️⃣ など）を含むクラスタを絵文字とみなす。
final _emojiCluster = RegExp(
  // valid_regexps は `unicode: true` の \p{…} を解釈できず誤検知する（実行時は正しく動く）。
  // ignore: valid_regexps
  r'\p{Extended_Pictographic}|\p{Emoji_Presentation}|⃣',
  unicode: true,
);

/// 本文が絵文字（と空白）だけなら絵文字の個数を、そうでなければ null を返す。
int? emojiOnlyCount(String body) {
  var count = 0;
  for (final cluster in body.characters) {
    if (cluster.trim().isEmpty) continue;
    if (!_emojiCluster.hasMatch(cluster)) return null;
    count++;
  }
  return count == 0 ? null : count;
}

/// 絵文字だけで、かつ [kJumboEmojiMax] 個以下なら大きく表示する。
bool isJumboEmoji(String body) {
  final count = emojiOnlyCount(body);
  return count != null && count <= kJumboEmojiMax;
}
