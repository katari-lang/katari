# docs

Katari の設計文書。現行の文書と、設計の経緯を残した記録を分けて置く。

## 現行の文書

現行の内容は、この節に挙げたものだけで決まる。

### v0.2（設計中）

- [roadmap.md](v0.2/roadmap.md) — v0.2 の進め方と、フェーズごとの成果物
- [spec/quint/](v0.2/spec/quint/) — Katari Protocol の振る舞いの仕様（Quint）。これが正である
- [spec/schema/katari-protocol.schema.json](v0.2/spec/schema/katari-protocol.schema.json) — Katari Protocol のデータの形（JSON Schema）。これが正である
- [spec/katari-protocol-slop.md](v0.2/spec/katari-protocol-slop.md) — Katari Protocol の解説と根拠（下書き）
- [spec/standard-kinds-slop.md](v0.2/spec/standard-kinds-slop.md) — 標準の種別（sink、blob）の解説と根拠（下書き）。正は `spec/quint/standardKinds.qnt` と上の型定義である

仕様は `v0.2/spec/` にトピックごとに 1 ファイルで置き、決まったものから増やす。表層構文は再検討中で、まだ `spec/` にない。

### v0.1（main のコード）

main のコードは v0.1 系であり、v0.2 の文書には従わない。v0.1 の現行の内容は次のものが持つ。

- 言語と使い方：katari-web リポジトリの `content/docs/v0.1`
- ライブラリの API：各宣言の docstring（`katari docs` が出力し、katari-web の `content/reference` に載る）
- 運用：[deploying.md](deploying.md)
- それ以外の細部：コード

## 記録

- `v0.1/records/` — v0.1 系の設計記録、マイルストーン、リリースの引き継ぎ、セキュリティ監査、記事の下書き
- `v0.2/records/` — v0.2 の設計記録：旧版の仕様、usage 評価とその採否、構文の案、Katari Protocol の設計記録

記録は、なぜそうなったかを知るために読む。記録同士の食い違いは解消しない。記録の中の「現行は〜」という記述は、書いた時点のものである。

## 書き方

- 現行の文書は、版を分けずにその場で書き換える。以前の版は git の履歴に残る。
- 記録のファイル名は `YYYY-MM-DD-<topic>.md` とし、書いた後は本文の内容を変えない。
- 記録の冒頭には状態を 1 行で書く：`状態：現行`、`状態：一部置換（→ <file> §n）`、`状態：置換（→ <file>）`、`状態：不採用`、`状態：未実装`。書いた後に変えてよいのはこの行だけである。
- 新しい記録が古い記録を置き換えたら、同じ commit で古い記録の状態の行を書き換える。
- 特定の版の仕様を対象にする評価は、`対象：spec/<file>.md @ <commit>` のようにコミットで版を指定する。

v0.1 の記録には、状態の行がまだ付いていないものがある。
