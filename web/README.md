# Katari 公式サイト

ルートで `pnpm install --frozen-lockfile` と `pnpm run web:dev` を実行し、[ローカルのトップページ](http://127.0.0.1:4321/) を開く。開発サーバーは Python 3 を使う。`public/index.html` をブラウザで直接開いてもよい。

KATARI には [Lexend Zetta](https://fonts.google.com/specimen/Lexend+Zetta)、カードと章の見出しには [Lexend Tera](https://fonts.google.com/specimen/Lexend+Tera)、標語には [Lexend Peta](https://fonts.google.com/specimen/Lexend+Peta)、本文とボタンには [Lexend Mega](https://fonts.google.com/specimen/Lexend+Mega) を使う。[Fontsource](https://fontsource.org/) 配布の Latin 可変フォントと共通のライセンスを [public/assets/](public/assets/) に同梱している。

## レビュー

`pnpm run web:review` を実行すると、Playwright で画面幅を変えて見出しの収まりと章への移動、端末のライト・ダーク設定への追従を検査する。ブラウザは Playwright の Chromium を優先し、未導入の場合はインストール済みの Chrome を使う。どちらもなければ `pnpm exec playwright install chromium` で用意する。

[review/](review/) にスマホ・タブレット・PC のライトとダークの画像を生成する。サイトに関係する PR と `v0.2` への push では Website review が実行される。画像は `katari-website-review`、検査済みの静的ファイルは `katari-website-preview` から取得できる。CI では外部への公開を行わない。

人の目で次の点を確認する。

1. スマホの縦向きではロゴが右上で正位置を保ち、その下の KATARI と標語だけが時計回りに90度回転しているか。カメラに隠れないか。PC では左端のロゴと右端まで広がる KATARI が上端に揃い、ロゴの下端と標語の下端が揃うか。
2. スマホの縦向きでは左上にボタン、左下にカードが1列に並ぶか。アドレスバーの表示・非表示を切り替えてページ先頭に戻っても、カードの下と左の余白が揃うか。
3. カード左上で章名が少し切れても読み取れ、本文と矢印に重ならないか。章に移動した先では同じ書体で見出し全体が見えるか。
4. ライト・ダークの両方で Get Started だけが青緑の塗りで目立つか。カードとボタンはポインターを重ねると薄く色づくか。
5. 指やキーボードでカードを選び、目的の章とその末尾の Get Started を見つけられるか。

章の本文は仮原稿。Get Started と Docs は v0.1 の公開ドキュメントにつないでいる。

## v0.2 の公開プレビュー

[Cloudflare Pages のプレビュー](https://katari-v02-preview.pages.dev/) は URL を知っていれば誰でも閲覧できる。既存の公式サイトとは別のプロジェクトで、カスタムドメインは設定しない。

1. ルートで `pnpm run web:review` を実行し、上の項目と `web/public/` に含まれるファイルを確認する。
2. Wrangler に未ログインなら `pnpm dlx wrangler@4.152.0 login --device --scopes account:read user:read pages:write` で Katari のアカウントにログインする。
3. `pnpm run web:publish` で再検査し、成功した場合だけ現在の `web/public/` を `katari-v02-preview` の `preview` ブランチへ送る。Git の push は行わない。
4. 上の URL を実機で開き、章への移動と配色を確認する。
