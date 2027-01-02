// -*- mode: Bluespec; -*-
/// 各層が共有する小さな道具。
module common {
  type Option[a] = Some(a) | None

  pure def has(table: k -> v, key: k): bool = table.keys().contains(key)

  pure def without(table: k -> v, key: k): k -> v =
    table.keys().exclude(Set(key)).mapBy(other => table.get(other))

  pure def lookup(table: k -> v, key: k): Option[v] =
    if (table.has(key)) Some(table.get(key)) else None

  pure def maximum(left: int, right: int): int = if (left > right) left else right
}
