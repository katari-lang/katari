# Katari v0.2

Katari は複数の AI エージェントの処理を宣言し、並行して長期間実行するための言語と実行環境です。このブランチでは、エンドポイント間の通信仕様と公式サイトを開発しています。

- [Protocol](spec/README.md) では、Quint で定めた振る舞いと JSON Schema で定めたデータの形を検査します。
- [Web](web/README.md) では、Next.js で作った [v0.2 プレビュー](https://katari-v02-preview.yamanasy-kap.workers.dev/) を Cloudflare Workers で動かします。
- [AGENTS.md](AGENTS.md) に設計、コーディング、レビューの規約があります。

## 開発を始める

[.node-version](.node-version) の Node.js と [package.json](package.json) の `packageManager` に指定された pnpm を使います。以下のコマンドはすべてリポジトリのルートで実行します。

```sh
pnpm install --frozen-lockfile
pnpm --filter @katari/web exec playwright install chromium
pnpm run check
```

Linux で Chromium の共有ライブラリも必要な場合は、ブラウザのインストールに `--with-deps` を付けます。Protocol だけを扱う場合は [専用の手順](spec/README.md) で始められます。

## 検査の選び方

| コマンド | 対象 |
| --- | --- |
| `pnpm run check` | 通常の一括検査。lint → spec:test → web:review の順に実行 |
| `pnpm run lint` | [Biome](biome.json) で TypeScript、CSS、設定ファイルの書式・lint・import 順を検査 |
| `pnpm run format` | Biome の対象ファイルの書式を書き換え |
| `pnpm run typecheck` | Protocol の検査コードと Web の TypeScript をビルドせずに検査 |
| `pnpm run spec:test` | 検査スクリプトの型、Quint の型と単体テスト、JSON Schema の例を検査 |
| `pnpm run spec:verify` | Java 21 以上で TLC と Apalache を実行 |
| `pnpm run spec:simulate` | モデルの乱択検査。引数にモジュール名の一部を指定可能 |
| `pnpm run web:dev` | Next.js の開発サーバーを起動 |
| `pnpm run web:review` | 型検査を含む Worker ビルド、Playwright 検査、画像生成 |
| `pnpm run web:publish` | Web の検査後、検査済みの Worker をプレビュー先に公開 |

`check` では各領域で型検査を行います。モデル検査と乱択検査は実行時間や必要な環境が異なるため、Protocol のモデルを変更したときに追加で実行します。公開は独立した操作です。

## GitHub Actions

サイトや仕様に関係する PR と `v0.2` への push で、変更した領域に対応するワークフローが動きます。ルートの依存関係など共有設定の変更では両方を動かします。

- [Protocol checks](.github/workflows/spec.yml) は書式・lint、`spec:test`、失敗経路の乱択検査、`spec:verify` を実行します。
- [Website review](.github/workflows/web.yml) は書式・lint と `web:review` を実行し、レビュー画像を保存します。PR の実行には公開用の認証情報を渡しません。`v0.2` の push では、検査を通った Worker を [固定のプレビュー](https://katari-v02-preview.yamanasy-kap.workers.dev/) に反映します。詳細は [公開手順](web/README.md#公開) にあります。
