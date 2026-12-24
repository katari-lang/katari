# Katari v0.2

Katari は複数の AI エージェントの処理を宣言し、並行して長期間実行するための言語と実行環境です。

[Protocol](spec/README.md) · [公式サイトの開発](web/README.md) · [プレビュー](https://katari-v02-preview.yamanasy-kap.workers.dev/) · [開発規約](AGENTS.md)

## セットアップ

[Node.js](.node-version) と [pnpm](package.json) の指定バージョンを使い、リポジトリのルートで実行します。

```sh
pnpm install --frozen-lockfile
pnpm --filter @katari/web exec playwright install chromium
pnpm run check
```
