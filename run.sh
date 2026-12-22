#!/usr/bin/env bash
# EC-CUBE を 1 つ立てて、プラグインを入れ、テストを回して、外すところまでを通す。
# 要るのは docker と git だけ(PHP や DB はコンテナで動かす)。手元の Mac でも、自前ランナーでも同じように動く。
#
#   sh run.sh --plugin ../accounting-link-plugin --code AccountingLink --eccube 4.3 --db mysql
#
#   --plugin  プラグインのフォルダ(composer.json がある所)
#   --code    プラグインのコード(composer.json の extra.code)
#   --eccube  4.1・4.2・4.3 のどれか(タグを決めたいときは ECCUBE_TAG=4.3.1-p1 のように環境変数で)
#   --db      mysql か pgsql
#
# 環境変数
#   ECCUBE_TAG  EC-CUBE のタグ(既定: 4.1 → 4.1.2-p5、4.2 → 4.2.3-p2、4.3 → 4.3.1-p1)
#   PHP         PHP の版(既定: 4.1 → 7.4、4.2 → 8.1、4.3 → 8.3)
#   CI_CACHE    EC-CUBE の本体と composer のキャッシュを置く所(既定: ~/.cache/eccube-plugin-ci)
#   CI_LOGS     失敗したときに EC-CUBE の var/log を写す先(任意)
#   CI_KEEP     1 にすると、終わったあとも作業場所(Docker のボリューム)を消さずに残す
#
# 作業場所(EC-CUBE の写しとプラグイン)は、回すたびに Docker の名前付きボリュームを作って、そこに置く。
# Mac の一時フォルダに数万のファイルを書いては消すと、Mac がそれを見張って通知を出すので、Mac のディスクには書かない。
# ボリュームは、通っても落ちても止められても、最後に消す(CI_KEEP のときだけ残す)。
# kill -9 などで消し損ねたものは docker volume ls --filter label=eccube-plugin-ci で見つかる
set -euo pipefail

PLUGIN= CODE= ECCUBE= DB=
while [ $# -gt 0 ]; do
  case "$1" in
    --plugin) PLUGIN=$2; shift 2 ;;
    --code) CODE=$2; shift 2 ;;
    --eccube) ECCUBE=$2; shift 2 ;;
    --db) DB=$2; shift 2 ;;
    *) echo "知らない引数: $1" >&2; exit 2 ;;
  esac
done
[ -n "$PLUGIN" ] && [ -n "$CODE" ] && [ -n "$ECCUBE" ] && [ -n "$DB" ] || { sed -n '2,16p' "$0" >&2; exit 2; }
[ -f "$PLUGIN/composer.json" ] || { echo "$PLUGIN/composer.json がありません" >&2; exit 2; }
PLUGIN=$(cd "$PLUGIN" && pwd)

case "$ECCUBE" in
  4.1) ECCUBE_TAG=${ECCUBE_TAG:-4.1.2-p5}; PHP=${PHP:-7.4} ;;
  4.2) ECCUBE_TAG=${ECCUBE_TAG:-4.2.3-p2}; PHP=${PHP:-8.1} ;;
  4.3) ECCUBE_TAG=${ECCUBE_TAG:-4.3.1-p1}; PHP=${PHP:-8.3} ;;
  *) echo "--eccube は 4.1・4.2・4.3 のどれか" >&2; exit 2 ;;
esac

case "$DB" in
  mysql)
    DB_IMAGE=${DB_IMAGE:-mysql:8.0}
    DB_ENV=(-e MYSQL_ROOT_PASSWORD=password)
    DB_READY='mysqladmin ping -h 127.0.0.1 -uroot -ppassword --silent'
    DATABASE_URL=mysql://root:password@db:3306/eccube_db
    DATABASE_SERVER_VERSION=8.0
    DATABASE_CHARSET=utf8mb4 ;;
  pgsql)
    DB_IMAGE=${DB_IMAGE:-postgres:14}
    DB_ENV=(-e POSTGRES_USER=postgres -e POSTGRES_PASSWORD=password)
    DB_READY='pg_isready -h 127.0.0.1 -U postgres'
    DATABASE_URL=postgres://postgres:password@db:5432/eccube_db
    DATABASE_SERVER_VERSION=14
    DATABASE_CHARSET=utf8 ;;
  *) echo "--db は mysql か pgsql" >&2; exit 2 ;;
esac

HERE=$(cd "$(dirname "$0")" && pwd)
CACHE=${CI_CACHE:-$HOME/.cache/eccube-plugin-ci}
SRC=$CACHE/src/$ECCUBE_TAG-php$PHP
# Dockerfile を変えたら作り直されるよう、イメージの名前に Dockerfile の中身のハッシュを入れる
# PHP 7 系の土台(Debian 11)は、パッケージを archive.debian.org から取る別の Dockerfile で作る
case "$PHP" in 7.*) DOCKERFILE=$HERE/docker/php-bullseye.Dockerfile ;; *) DOCKERFILE=$HERE/docker/php.Dockerfile ;; esac
IMAGE=eccube-plugin-ci-php:$PHP-$( (cat "$DOCKERFILE"; echo "$PHP") | git hash-object --stdin | cut -c1-8)
ID=epci-$(echo "$CODE" | tr 'A-Z' 'a-z')-$ECCUBE-$DB-$$
VOL=$ID
USER_FLAGS=(--user "$(id -u):$(id -g)" -e HOME=/tmp -e COMPOSER_HOME=/composer)
mkdir -p "$CACHE/src" "$CACHE/composer"

log() { printf '\n=== %s\n' "$*"; }

cleanup() {
  # 止められたときも、ボリュームを使っているコンテナを先に止めてから消す
  # -v: DB のイメージが作る名前のない保存領域も一緒に消す。無いと 1 回ごとに 1 個残る
  docker rm -f -v "$ID-prep" "$ID-app" "$ID-db" >/dev/null 2>&1 || true
  docker network rm "$ID" >/dev/null 2>&1 || true
  if [ -n "${CI_KEEP:-}" ]; then
    echo "作業場所を残した: docker volume $VOL(中を見る: docker run --rm -it -v $VOL:/app -w /app $IMAGE bash)"
  else
    docker volume rm "$VOL" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT
# Ctrl-C や Actions の取り消し(SIGINT・SIGTERM)でも、EXIT の後始末を通す
trap 'exit 130' INT
trap 'exit 143' TERM

if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
  log "PHP $PHP のイメージを作る(初回だけ)"
  docker build -q --build-arg PHP="$PHP" -t "$IMAGE" -f "$DOCKERFILE" "$HERE/docker" >/dev/null
fi

# EC-CUBE の本体(composer install 済み)は、タグと PHP の版ごとに 1 度だけ作って使い回す。
# 同じマシンで複数のジョブが同時に走っても壊れないよう、作るあいだは flock で順番にする。
log "EC-CUBE $ECCUBE_TAG の本体"
(
  # flock が無い所(Mac)では順番にしない。同じ Mac で同時に走らせなければ困らない
  command -v flock >/dev/null && flock 9
  if [ ! -f "$SRC/.ready" ]; then
    rm -rf "$SRC"
    git clone -q -c advice.detachedHead=false --depth 1 -b "$ECCUBE_TAG" https://github.com/EC-CUBE/ec-cube.git "$SRC"
    docker run --rm "${USER_FLAGS[@]}" -v "$SRC:/app" -v "$CACHE/composer:/composer" -w /app "$IMAGE" \
      composer install --no-interaction --no-progress --prefer-dist
    touch "$SRC/.ready"
  fi
) 9>"$CACHE/src/.lock"

log "作業場所(docker volume $VOL)"
docker volume create --label eccube-plugin-ci "$VOL" >/dev/null
# 写すのはコンテナの中で。Mac のディスクには書かない
docker run --rm --name "$ID-prep" -v "$SRC:/src:ro" -v "$PLUGIN:/plugin:ro" -v "$VOL:/app" -e CODE="$CODE" \
  -e OWNER="$(id -u):$(id -g)" "$IMAGE" bash -euo pipefail -c '
    cp -a /src/. /app/
    rm -f /app/.ready
    mkdir -p "/app/app/Plugin/$CODE"
    tar -C /plugin --exclude=.git --exclude=.github -cf - . | tar -C "/app/app/Plugin/$CODE" -xf -
    # 直下に composer.json を持つサブディレクトリは別のプラグイン(並べて置いた 4.1 版など)。読まれると困るので外す
    for c in "/app/app/Plugin/$CODE"/*/composer.json; do [ -f "$c" ] && rm -rf "$(dirname "$c")"; done
    chown -R "$OWNER" /app
  '

log "DB($DB_IMAGE)"
docker network create "$ID" >/dev/null
docker run -d --name "$ID-db" --network "$ID" --network-alias db "${DB_ENV[@]}" "$DB_IMAGE" >/dev/null
for i in $(seq 1 60); do
  docker exec "$ID-db" sh -c "$DB_READY" >/dev/null 2>&1 && break
  [ "$i" = 60 ] && { docker logs "$ID-db" | tail -20; echo "DB が起きない" >&2; exit 1; }
  sleep 2
done
# MySQL は ping に答えてから、初期化のための再起動をはさむことがあるので、もう一度待つ
sleep 3
for i in $(seq 1 30); do docker exec "$ID-db" sh -c "$DB_READY" >/dev/null 2>&1 && break; sleep 2; done

log "EC-CUBE $ECCUBE_TAG / PHP $PHP / $DB で $CODE を試す"
set +e
docker run --rm --name "$ID-app" --network "$ID" "${USER_FLAGS[@]}" -v "$VOL:/app" -w /app \
  -e DATABASE_URL="$DATABASE_URL" -e DATABASE_SERVER_VERSION="$DATABASE_SERVER_VERSION" -e DATABASE_CHARSET="$DATABASE_CHARSET" \
  -e ECCUBE_AUTH_MAGIC=ci-auth-magic -e MAILER_DSN=null://null -e MAILER_URL=null://localhost \
  -e SYMFONY_DEPRECATIONS_HELPER=weak -e CODE="$CODE" "$IMAGE" bash -euo pipefail -c '
    step() { printf "\n--- %s\n" "$*"; }
    echo "APP_ENV=dev" > .env

    step "店を作る"
    bin/console doctrine:database:create --if-not-exists
    bin/console doctrine:schema:create
    bin/console eccube:fixtures:load

    step "構文"
    find "app/Plugin/$CODE" -name "*.php" -not -path "*/vendor/*" -print0 | xargs -0 -n1 -P4 php -l >/dev/null

    step "インストールと有効化"
    bin/console eccube:plugin:install --code="$CODE"
    bin/console eccube:plugin:enable --code="$CODE"
    # 有効なプラグインは、コンテナを作るときに dtb_plugin を読んで決まる。
    # 有効にする前に作られたコンテナが残っていると、プラグインのイベントやタグが外れたままテストが走るので、
    # キャッシュはフォルダごと消し、作り直したコンテナで有効になっているかを確かめてから進む
    rm -rf var/cache/*
    if ! bin/console debug:container --parameter=eccube.plugins.enabled --format=json | grep -q "\"$CODE\""; then
      echo "コンテナで $CODE が有効になっていない" >&2
      bin/console debug:container --parameter=eccube.plugins.enabled >&2
      exit 1
    fi

    if [ -d "app/Plugin/$CODE/Tests" ]; then
      step "テスト"
      # プラグインが自分の phpunit.xml.dist を持っていれば、それを使う(bootstrap が違うことがある)
      if [ -f "app/Plugin/$CODE/Tests/phpunit.xml.dist" ]; then
        vendor/bin/phpunit --testdox -c "app/Plugin/$CODE/Tests/phpunit.xml.dist"
      else
        vendor/bin/phpunit --testdox "app/Plugin/$CODE/Tests"
      fi
    else
      echo "(Tests が無いので、テストは飛ばす)"
    fi

    step "無効化と削除"
    bin/console eccube:plugin:disable --code="$CODE"
    bin/console cache:clear --no-warmup
    bin/console eccube:plugin:uninstall --code="$CODE"
  '
STATUS=$?
set -e

if [ "$STATUS" != 0 ] && [ -n "${CI_LOGS:-}" ]; then
  mkdir -p "$CI_LOGS"
  CI_LOGS=$(cd "$CI_LOGS" && pwd)
  docker run --rm "${USER_FLAGS[@]}" -v "$VOL:/app:ro" -v "$CI_LOGS:/out" "$IMAGE" \
    sh -c 'cp -a /app/var/log/. /out/' 2>/dev/null || true
fi
[ "$STATUS" = 0 ] && log "通った: $CODE / EC-CUBE $ECCUBE_TAG / $DB" || log "落ちた: $CODE / EC-CUBE $ECCUBE_TAG / $DB"
exit "$STATUS"
