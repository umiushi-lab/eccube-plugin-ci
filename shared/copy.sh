#!/bin/sh
# 「つながるプラグイン」の部品を、プラグインに写す。もとはここ。直したら、使っているプラグインに写し直す。
# usage: sh shared/copy.sh <プラグインのディレクトリ(composer.json のある所)> <コード> "<見出し 例: Receipt42 - 領収書プラグイン>"
#
# 写したあと、設定画面のコントローラーで LINKS を持ち、PluginLinks::build(self::LINKS) を 'links' で渡し、
# テンプレートで {{ include('@<コード>/admin/_links.twig') }} する。
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
D=$1; C=$2; H=$3
mkdir -p "$D/Service" "$D/Resource/template/admin"
sed -e "s#__CODE__#$C#g" -e "s#__HEADER__#$H#g" "$HERE/PluginLinks.php.tpl" > "$D/Service/PluginLinks.php"
sed -e "s#__HEADER__#$H#g" "$HERE/_links.twig.tpl" > "$D/Resource/template/admin/_links.twig"
php -l "$D/Service/PluginLinks.php" >/dev/null
