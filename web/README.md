# Katari 公式サイト

[v0.2 のプレビュー](https://katari-v02-preview.yamanasy-kap.workers.dev/) は専用の Cloudflare Worker で公開しています。URL を知っていれば誰でも閲覧できます。現行の公式サイトとは別に管理し、独自ドメインは設定しません。

## 開発

[ルートのセットアップ](../README.md) のあと、ルートで `pnpm run web:dev` を実行し、[開発サーバー](http://127.0.0.1:4321/) を開きます。

- [app/chapters.ts](app/chapters.ts) がカード、各章、[Concepts](app/docs/concepts/page.tsx) の共通データです。各章の ID を図と解説の相互リンクに使います。
- [app/layout.tsx](app/layout.tsx) がページ全体のメタデータを、[app/style.css](app/style.css) がレスポンシブな配置、配色、フォントを定めます。
- KATARI は Lexend Zetta、カードと章の見出しは Tera、標語は Peta、カードの本文とボタンは Mega です。章の本文、図、フッターは標準幅の Lexend です。[public/assets/](public/assets/) に可変フォントとライセンスを同梱しています。
- [app/inbox-graph.tsx](app/inbox-graph.tsx) が全章で使う図です。中空の四角は親を表します。メールの例は Concepts にあります。[app/story.tsx](app/story.tsx) が読み取り領域の中央にある章を判定し、[app/story.css](app/story.css) が図の配置とアニメーションを担当します。

章の本文と Concepts は v0.2 の設計案です。各章の下線付きリンクは対応する解説を新しいタブで開きます。Get Started と表紙の Docs は v0.1 の公開ドキュメントにつながっています。

## レビュー

`pnpm run web:review` は Next.js を OpenNext でビルドし、生成した Worker を Wrangler でローカル起動して [Playwright](review.spec.ts) から検査します。画像は [review/](review/) に保存し、CI では成果物 `katari-website-review` から取得できます。公開先にアクセスせず実行できます。

人の目で次の点を確認してください。

1. PC ではロゴと KATARI が上端と左右の端に揃うか。ロゴの下端と標語の下端が揃うか。
2. スマホの縦向きではロゴは右上の正位置、KATARI と標語は右に90度回転し、カメラに隠れないか。左上にボタン、左下に4枚のカードが並ぶか。
3. スマホでスクロールしてアドレスバーが出入りしても、表紙内でロゴやカードの配置が変わらないか。表紙はバーが見えている高さを基準にするため、バーが隠れると次の章の一部が見えることがあります。
4. カード左上の見出しが読めて、本文や矢印に重ならないか。章に移動した先では見出しの全体が見えるか。
5. ライト・ダークとも Get Started だけが青緑で目立つか。タップとキーボードで章へ移動し、末尾のボタンや Back to top に到達できるか。
6. 1 枚目のカードから進み、PC では右、スマホでは上に図が留まるか。任意の位置にスクロールでき、逆に戻っても本文と図が一致するか。最終章を過ぎると図がフッターに押し出されるか。
7. Reactive では左の入力から右の枝へ変化が伝わるか。上から入ると三角からひし形、下からはひし形から三角に替わり、変化前の形が薄く残るか。ブラウザーの戻る・進むで章と図が合うか。Persistent の斜線で待ち時間が伝わるか。OS の「視差効果を減らす」設定でも各章の結果が伝わるか。
8. Distributed で中央の親と 3 つの Agent の間を曲線の点線が仕切っているか。下線付きリンクが Get Started の上にあり、解説を開いても元のタブのスクロール位置が保たれるか。

## 公開

[Website review](../.github/workflows/web.yml) は検査と画像の保存を担当します。[Workers Builds](https://developers.cloudflare.com/workers/ci-cd/builds/) は GitHub からソースを取得して別途ビルドします。公開は Actions の完了を待たないため、レビュー時は両方の結果と対象コミットを確認してください。

### 固定プレビューの接続

Cloudflare の既存 Worker [`katari-v02-preview`](wrangler.jsonc) で Settings → Build から GitHub の `katari-lang/katari` を接続します。GitHub App のアクセスはこのリポジトリに限定します。ここでの Production branch はこの Worker の [固定 URL](https://katari-v02-preview.yamanasy-kap.workers.dev/) を更新するブランチです。公式ドメインへのルートは追加しません。

| 設定項目 | 値 |
| --- | --- |
| Production branch | `v0.2` |
| Root directory | `web` |
| Build command | `pnpm install --frozen-lockfile && pnpm run build:worker` |
| Deploy command | `pnpm exec opennextjs-cloudflare deploy` |
| Build variables | `SKIP_DEPENDENCY_INSTALL=1`、`NODE_VERSION=22.23.4`（[.node-version](../.node-version) と合わせる） |
| API token | Cloudflare 側で生成・管理。GitHub へのコピーは不要 |
| Preview builds | 初回接続時はオフ |

依存関係はビルドコマンドで一度だけインストールします。[ビルド環境](https://developers.cloudflare.com/workers/ci-cd/builds/build-image/) はルートの [package.json](../package.json) の `packageManager` から pnpm の版を選びます。

### 自動公開の確認

接続後に `web/` の変更を `v0.2` に push し、GitHub の対象コミットで [Cloudflare のチェック](https://developers.cloudflare.com/workers/ci-cd/builds/git-integration/github-integration/#check-run) を開きます。

- チェックが見当たらない場合は、Worker の接続先、Production branch、[ビルド対象のパス](https://developers.cloudflare.com/workers/ci-cd/builds/build-watch-paths/) を確認します。
- 失敗した場合は Details からビルドログを開き、依存関係のインストール、OpenNext のビルド、デプロイのどの段階で止まったかを確認します。
- 成功したら Worker の Deployments で対象コミットを照合し、[表紙](https://katari-v02-preview.yamanasy-kap.workers.dev/) と [Concepts](https://katari-v02-preview.yamanasy-kap.workers.dev/docs/concepts) を開きます。以前の版も同じ URL で応答するので、HTTP 200 だけでは更新を判定できません。

### PR のレビュー

- `v0.2` から `main` への Draft PR では固定 URL を使います。個別の PR では Actions の実行概要からスクリーンショットを取得できます。
- 外部 fork の Actions はワークフローや依存関係の変更を確認してから承認します。この承認は Cloudflare のビルドを制御しません。
- [Preview builds](https://developers.cloudflare.com/workers/ci-cd/builds/build-branches/) は有効にすると Production branch 以外への push も対象になります。外部 fork と旧版のブランチを対象外にできることを確認してから有効化します。Preview command は `npx wrangler preview` です。[GitHub 連携](https://developers.cloudflare.com/workers/ci-cd/builds/git-integration/github-integration/) は PR にブランチ単位の URL を投稿します。

### 手元からの公開

Workers Builds が使えないときは、レビュー済みの `v0.2` で次のコマンドを実行します。認証済みならログインは省略できます。

```sh
pnpm --filter @katari/web exec wrangler login --device --scopes account:read user:read workers_scripts:write
pnpm run web:publish
```

ビルドとテストを再実行し、成功した同じ Worker を OpenNext で公開します。公開後は固定 URL を実機で確認してください。
