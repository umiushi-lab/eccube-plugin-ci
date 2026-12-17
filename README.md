# eccube-plugin-ci

umiushi-lab の EC-CUBE プラグインを、EC-CUBE 4.1 / 4.2 / 4.3 × MySQL / PostgreSQL の組み合わせで試すための道具。
GitHub の用意したランナーは分数がすぐ尽きるので、自前のランナー(self-hosted runner)で回す。

1 つの組み合わせでやること:

1. EC-CUBE の本体を用意する(タグと PHP の版ごとに 1 度だけ `composer install` して、あとは写して使う)
2. DB のコンテナを立て、店を作る(`doctrine:schema:create` と `eccube:fixtures:load`)
3. プラグインの PHP の構文を確かめる
4. プラグインを入れて有効にする(`eccube:plugin:install` / `enable`)
5. `Tests/` があれば PHPUnit を回す
6. 無効にして外す(`disable` / `uninstall`)

DB のテーブルを作るところと、入れる・外すところが DB ごとに違って落ちやすいので、テストが無いプラグインでも意味がある。

| 版 | EC-CUBE のタグ | PHP | DB |
|---|---|---|---|
| 4.1 | 4.1.2-p5 | 7.4 | MySQL 8.0 / PostgreSQL 14 |
| 4.2 | 4.2.3-p2 | 8.1 | MySQL 8.0 / PostgreSQL 14 |
| 4.3 | 4.3.1-p1 | 8.3 | MySQL 8.0 / PostgreSQL 14 |

タグや版は環境変数で変えられる(`run.sh` の頭に書いてある)。

4.1 は、4.0/4.1 向けに別に作ったプラグイン(`RefundRequest4` など)だけを回す。呼ぶ側で `eccube: '["4.1"]'` を渡す。既定(4.2 と 4.3)には入れない。

## 手元で回す

要るのは docker と git だけ。

```sh
sh run.sh --plugin ../accounting-link-plugin --code AccountingLink --eccube 4.3 --db mysql
```

初回は PHP のイメージを作るのと EC-CUBE の `composer install` で 5〜10 分かかる。2 回目からは 1〜2 分。
キャッシュは `~/.cache/eccube-plugin-ci`(EC-CUBE の本体 1 つで 300MB ほど)。

## プラグインのリポジトリから呼ぶ

`examples/plugin-repo-test.yml` を、プラグインのリポジトリの `.github/workflows/test.yml` に置いて、`code` を直す。
プルリクエストと main への push で、4 つの組み合わせが自前のランナーで走る。

## 配布物を作る

どのプラグインも `package.sh` 1 本で作る(リポジトリごとに持たない)。プラグインのリポジトリの中で打つ。

```sh
sh ../eccube-plugin-ci/package.sh                    # 一番上にプラグインがあるとき
sh ../eccube-plugin-ci/package.sh --dir Receipt42    # サブディレクトリにあるとき
```

main から `<コード>-<版>.tar.gz` を作る。Tests/ .github/ bin/ tools/ docs/ は入れず、ustar で固め、PharData で開けるかを確かめる。

## つながるプラグイン(shared/)

設定画面に出す「つながるプラグイン」の欄の部品。プラグインは別々に売るので、コードは各プラグインに写して持つ。もとはここだけ。

```sh
sh ../eccube-plugin-ci/shared/copy.sh RefundRequest42 RefundRequest42 "RefundRequest42 - 返品申請プラグイン"
```

## 自前のランナーを立てる

組織(umiushi-lab)に 1 台つなげば、組織のどのリポジトリからも使える。

1. ランナーにするマシンに docker と git を入れる(Mac なら Docker Desktop)
2. GitHub の umiushi-lab の Settings → Actions → Runners → New runner を開き、出てくるコマンドをそのマシンで打つ
   - `./config.sh` を打つときに、ラベルに `eccube` を足す(`--labels eccube`)
3. 常に動かす: `sudo ./svc.sh install && sudo ./svc.sh start`(Mac は `./svc.sh install && ./svc.sh start`)
4. Settings → Actions → Runner groups の Default で、使えるリポジトリを private のものに絞る

ランナー 1 台で同時に走るのは 1 つだけ。4 つの組み合わせは順番に走る。速くしたいときは、同じマシンにもう 1 つ(別のフォルダで)つなぐ。

### 気をつけること

- 公開のリポジトリからは、このランナーを使わない。だれかのプルリクエストのコードが、ランナーのマシンで動いてしまう
- このリポジトリが公開なのは、private のプラグインのリポジトリから `run.sh` を取ってこられるようにするため。秘密の値は置かない

## 確かめたこと(2026-12-04)

EC-CUBE 4.3.1-p1 / PHP 8.3 で、MySQL 8.0 と PostgreSQL 14 の両方を通した(Linux の docker)。

| プラグイン | テスト | MySQL | PostgreSQL |
|---|---|---|---|
| AccountingLink | 66 本(2 本は AdminMcp が無いので飛ばす) | 通った | 通った |
| Aio | 18 本 | 通った | 通った |
| AdminMcp | なし(入れる・外すだけ) | 通った | 通った |
| RefundRequest42 | なし(入れる・外すだけ) | 通った | 通った |

自前のランナー(本人の Mac、Docker Desktop、Apple シリコン、名前は MacBook-Pro-eccube)で、AccountingLink を 4 通りとも通した(2026-12-05、4.2.3-p2 / PHP 8.1 を含む)。4 つで 6 分ほど。

Mac のランナーは `~/actions-runner/eccube` にあり、サービスとして常駐している。Mac が眠っているあいだは、ジョブは待ちになる。

最初の通しで、AccountingLink のテスト 1 本が MySQL でだけ落ちることが分かった(テストの中の CREATE TABLE が、MySQL ではテストのトランザクションを確定させてしまう)。こういう DB の違いを拾うための道具。
