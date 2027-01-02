import saved from "./snapshot.json";

/** One compiler-compatible set of packages published by Katari Registry. */
export type Snapshot = typeof saved;
export const fallback = saved;
