# Katari 公式サイト

[セットアップ](../README.md#セットアップ) 後、ルートで `pnpm run web:dev` を実行し、[開発サーバー](http://127.0.0.1:4321/) を開きます。

## レビュー

`pnpm run web:review` で [画面テスト](review.spec.ts) を実行し、画像を `web/review/` に保存します。PR では [Website review](../.github/workflows/web.yml) の成果物 `katari-website-review` から取得できます。

PC とスマホで各章を往復し、本文と図の切り替わるタイミングを確認してください。

## 公開

`v0.2` への push で Cloudflare Workers Builds が [プレビュー](https://katari-v02-preview.yamanasy-kap.workers.dev/) を更新します。画面テストと公開は並行して進むので、同じコミットで両方の結果を確認してください。
