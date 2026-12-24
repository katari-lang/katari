# Katari 公式サイト

ルートで `pnpm install --frozen-lockfile` と `pnpm run web:dev` を実行し、[ローカルのトップページ](http://127.0.0.1:4321/) を開く。開発サーバーは Python 3 を使う。`public/index.html` をブラウザで直接開いてもよい。

## レビュー

`pnpm run web:review` を実行すると、Playwright で画面幅を変えて見出しの収まりと章への移動、配色の切り替えを検査する。ブラウザは Playwright の Chromium を優先し、未導入の場合はインストール済みの Chrome を使う。どちらもなければ `pnpm exec playwright install chromium` で用意する。

[review/](review/) にスマホ・タブレット・PC のライトとダークの画像を生成する。PR の場合は Website review の成果物 `katari-website-review` からも確認できる。本番へのデプロイは行わない。

人の目で次の点を確認する。

1. ロゴと KATARI の比率、標語、ボタンの順に視線が移るか。
2. 章名がカードの上にはみ出す量と、隣のカードや本文との間隔は適切か。
3. 指やキーボードでカードを選び、目的の章とその末尾の Get Started を見つけられるか。

章の本文は仮原稿。Get Started と Docs は v0.1 の公開ドキュメントにつないでいる。
