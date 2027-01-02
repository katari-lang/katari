# Katari 公式サイト

[セットアップ](../README.md#セットアップ) 後、ルートで `pnpm run web:dev` を実行し、[開発サーバー](http://127.0.0.1:4321/) を開きます。

## ページと AI 向け資料

[ページ一覧](app/docs/pages.json) の `id` は英語版のパス、`en` と `ja` はタイトル、説明、任意の Markdown 本文です。前後のリンクはサイドバーのグループ内を上から順にたどります。入口には `cards` で各連載の最初のページを、最終ページと単独記事には `readNext` で次に勧めるページを表示順に指定します。途中の記事では両方とも省きます。

[カタログ](app/docs/catalog.ts) が各言語の本文と Protocol の原稿を合わせて、カード、検索、Markdown、MCP に渡します。構成見本は `preview`、Protocol 草案は `draft`、利用案内は `guide` として区別します。

- [Docs](http://127.0.0.1:4321/docs/ja) から「作例一覧」→「Slack Bot」→「メンションに返信」→「会話を続ける」→「担当を分ける」→「監視対象を変える」→「Slack」と移動すると、作例の前後移動と関連パッケージを確認できます。
- [AI と書く](http://127.0.0.1:4321/docs/ja/ai) には、索引 `/llms.txt`、全文 `/llms-full.txt`、目録 `/llms.json` へのリンクがあります。各 URL は英語が既定で、日本語版は `?lang=ja` を付けます。記事の Markdown は目録の `markdown` にある版別 URL で取得できます。
- 読み取り専用の `POST /mcp` で `onboarding`、`search_docs`、`read_page`、`list_packages` を利用できます。作例の「コピー」と同じ資料を取得するには、`read_page` の `path` に `/examples/ja/slack-bot/watch` などを指定します。

## 目次とパッケージ

Docs、Examples、Reference はそれぞれ共通の目次を使います。[作例一覧](http://127.0.0.1:4321/examples/ja) で下へスクロールしてリリース監視の各段階を開くと、目次の位置と現在地の表示を確認できます。

[パッケージ一覧](http://127.0.0.1:4321/packages/ja) は [Katari Registry](https://github.com/katari-lang/katari-registry) の最新スナップショットを `/api/registry` から取得します。GitHub の所有者が `katari-lang` のものを公式として表示します。取得できない間は[保存版](app/packages/snapshot.json)を表示します。v0.2 の構成見本と MCP の `list_packages` はページ一覧にある候補を使います。

## レビュー

`pnpm run web:review` で [画面テスト](review.spec.ts) を実行し、画像を `web/review/` に保存します。PR では [Website review](../.github/workflows/web.yml) の成果物 `katari-website-review` から取得できます。

PC とスマホで各章を往復し、本文と図の切り替わるタイミングを確認してください。

## 公開

`v0.2` への push で Cloudflare Workers Builds が [プレビュー](https://katari-v02-preview.yamanasy-kap.workers.dev/) を更新します。画面テストと公開は並行して進むので、同じコミットで両方の結果を確認してください。
