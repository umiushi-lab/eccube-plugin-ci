#!/bin/sh
# プラグインの配布物(オーナーズストアに上げる tar.gz)を作る。どのプラグインもこれ 1 本で作る。
#
#   sh ../eccube-plugin-ci/package.sh [--dir <サブディレクトリ>] [--ref <ブランチやタグ>] [--out <出す先のディレクトリ>]
#
# プラグインのリポジトリの中で打つ。
#   --dir  プラグインが XX42/ のようにサブディレクトリにあるとき(composer.json のある所)
#   --ref  省くと main。配布物は main から作る決まり
#   --out  省くと今のディレクトリ。名前は <コード>-<版>.tar.gz(composer.json の extra.code と version)
#
# - git archive で ref の中身だけを取る(手元の直しかけや .tmp/ は入らない)
# - Tests/ .github/ bin/ tools/ docs/ .gitignore は入れない
# - 直下に composer.json を持つサブディレクトリ(リポジトリの直下のプラグインと並べて置いた 4.1 版など)は、別のプラグインなので入れない
# - ustar で固め直す。git archive の pax ヘッダーは PHP 8.1 までの PharData(EC-CUBE がプラグインを開くのに使う)で読めないことがある
# - 最後に PharData で開けるか、composer.json が一番上にあるかを確かめる
set -e

DIR=.
REF=main
OUT=$(pwd)
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) DIR=$2; shift 2 ;;
    --ref) REF=$2; shift 2 ;;
    --out) OUT=$2; shift 2 ;;
    *) echo "わからない引数: $1" >&2; exit 2 ;;
  esac
done

ROOT=$(git rev-parse --show-toplevel)
PREFIX=$(cd "$DIR" && git rev-parse --show-prefix)
OUT=$(cd "$OUT" && pwd)

COMPOSER=$(git -C "$ROOT" show "$REF:${PREFIX}composer.json")
CODE=$(printf '%s' "$COMPOSER" | php -r '$j = json_decode(stream_get_contents(STDIN), true); echo $j["extra"]["code"];')
VERSION=$(printf '%s' "$COMPOSER" | php -r '$j = json_decode(stream_get_contents(STDIN), true); echo $j["version"];')
[ -n "$CODE" ] && [ -n "$VERSION" ] || { echo "composer.json に extra.code か version がない" >&2; exit 1; }

FILE="$OUT/$CODE-$VERSION.tar.gz"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

git -C "$ROOT" archive "$REF:${PREFIX%/}" | tar -x -C "$WORK" 2>/dev/null || git -C "$ROOT" archive "$REF" | tar -x -C "$WORK"
rm -rf "$WORK/Tests" "$WORK/.github" "$WORK/bin" "$WORK/tools" "$WORK/docs" "$WORK/.gitignore" "$WORK/.tmp"
for c in "$WORK"/*/composer.json; do [ -f "$c" ] && rm -rf "$(dirname "$c")"; done
rm -f "$FILE"
(cd "$WORK" && tar --format=ustar --owner=0 --group=0 -czf "$FILE" $(ls -A))

php -r '
$p = new PharData($argv[1]);
if (!isset($p["composer.json"])) { fwrite(STDERR, "composer.json が一番上にない\n"); exit(1); }
' "$FILE"
echo "$FILE"
