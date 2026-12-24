# Katari Protocol

エンドポイント間の通信手順を [Quint](quint/)、データの形を [JSON Schema](schema/katari-protocol.schema.json) で定義します。

[入門（日本語）](protocol.ja.md) · [English](protocol.md) · [起動から終了までの例](quint/scenarios.qnt) · [重複・順序の入れ替わり](quint/protocolModel.qnt) · [データの検査例](schema/katari-protocol.cases.json)

## 検査

リポジトリのルートで実行します。モデル検査には Java 21 以上が必要です。

```sh
pnpm install --frozen-lockfile --filter katari
pnpm run spec:test
pnpm run spec:verify
pnpm run spec:simulate
```

[モデル検査](verify.mts) では TLC の整数制限に合わせて ID の接尾辞を 1024 通りに絞ります。[乱択検査](quint/simulations.json) の `holds: false` は、規則を外すと反例が見つかることを確かめる対照です。
