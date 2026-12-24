# Katari Protocol

エンドポイント間で観測できる通信を定めます。操作の順序と状態遷移は [Quint](quint/)、通信データの形は [JSON Schema](schema/katari-protocol.schema.json) が正です。

## 読み方

最初に [scenarios.qnt](quint/scenarios.qnt) を開くと、親が子を起動し、Sink を引き渡してから停止するまでの具体例を追えます。配送の重複や順序の入れ替わりを含む検査は [protocolModel.qnt](quint/protocolModel.qnt) にあります。

| 関心 | 定義 |
| --- | --- |
| エンドポイントの識別と認証 | [auth](quint/auth.qnt) |
| RPC の再送、重複処理の防止、分割配送 | [rpc](quint/rpc.qnt)、[transfer](quint/transfer.qnt) |
| リソース、Grant の委譲・失効、作成の受付期限 | [resource](quint/resource.qnt)、[lifetime](quint/lifetime.qnt) |
| Component、Instance、引数の更新と終了 | [component](quint/component.qnt) |
| Sink とイベント | [standardKinds](quint/standardKinds.qnt) |
| 共通の定義、既定値 | [common](quint/common.qnt)、[defaults](quint/defaults.qnt) |
| 受理・拒否される値、型のメタスキーマ | [cases](schema/katari-protocol.cases.json)、[meta](schema/katari-types.meta.json) |

## 検査する

ルートから `pnpm install --frozen-lockfile --filter katari` で Protocol に必要な依存関係を導入します。モデル検査には Java 21 以上を使います。PATH の Java が古い場合は `~/.quint/jre-21/bin/java` も探します。Quint の実行バックエンドは初回にダウンロードされる場合があります。

```sh
pnpm run spec:test
pnpm run spec:verify
pnpm run spec:simulate
```

- [check.mts](check.mts) の `test` は全モジュールの型検査、`run …Test` の単体テスト、スキーマの正常例・異常例を確認します。
- [verify.mts](verify.mts) は TLC で delivery・grant・report・lifetime の有限モデルを探索します。Apalache では時刻の巻き戻しに対する受付下限の不変条件を帰納的に検査し、記録を省いた対照モデルでは反例を探します。
- `simulate` は [simulations.json](quint/simulations.json) のステップ数とサンプル数で乱択検査します。`holds: false` は規則を外した対照で、指定の不変条件を破る実行が見つかった場合に成功します。タイムアウトや検査器の異常終了は反例に数えません。

対象を絞る例です。

```sh
pnpm run spec:verify grant
pnpm run spec:simulate failure
pnpm run spec:quint run --help
```

乱択検査の並列数は環境変数 `SPEC_THREADS` で変更できます。既定は 6 です。CI では失敗経路を選んで乱択検査します。モデルを変更した場合は全件も実行し、新しい規則が効く状況への到達を `--witnesses` で確認してください。

## 保証の範囲

TLC に渡す一時コピーでは大きな整数の制約に合わせ、ID の接尾辞の空間を 1024 に縮めます。モデルの境界や時計の仮定を変えるときは、この置き換えの妥当性も確認してください。有限探索の結果は対象モデルの範囲に限られ、乱択検査の成功から網羅性は主張できません。
