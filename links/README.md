# つながるプラグインの一覧

各プラグインの設定画面の「つながるプラグイン」は、https://umiushi-lab.com/ec-cube/plugin-links.json(会社のサイトのリポジトリ nobuhiko/nobuhiko.github.io の `ec-cube/plugin-links.json`)を 1 日に 1 回取りに行って並べる(`shared/PluginLinks.php.tpl`)。取れないときは、プラグインに入れてある一覧(コントローラーの `LINKS`)で出す。

- `plugins`: プラグインのコードごとの名前・アイコン(Font Awesome 4 の `fa-...`)・ストアの商品番号(`store`、ec-cube.net の product_id。公開されたものだけ。あると「ストアで見る」がその商品のページに飛ぶ)
- `links`: 設定画面を出すプラグインのコード → 並べる相手(`code`、入れると何ができるかの 1 行 `gives`、つながるのに要る相手のルート `route`、AI への聞き方の例 `ask`。`ask` は AI アシスタント連携の設定画面だけが使う)
- 文字と番号だけ。HTML は入れない(プラグイン側で 60 文字に切り、エスケープして出す)
- サイトの main に入れると、遅くとも 1 日で各お店に届く。新しいプラグインを出したら、そこに足す(公開されてから)
