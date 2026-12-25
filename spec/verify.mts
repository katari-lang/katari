// Model checking is separate from random simulation. A negative control must violate
// the invariant. A type error, timeout or crashed checker is never a counterexample.
import { spawnSync } from "node:child_process";
import { cpSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { delimiter, join } from "node:path";
import simulations from "./quint/simulations.json" with { type: "json" };

const directory = import.meta.dirname;
const source = join(directory, "quint");
const quint = join(directory, "../node_modules/.bin/quint");
/** One model and the verdict its checker must produce, including deliberate counterexamples. */
type Verification = {
  file: string;
  main: string;
  invariant: string;
  holds: boolean;
  backend: "tlc" | "apalache";
};

const suites: Verification[] = [
  {
    main: "floorSound",
    file: "floorModel.qnt",
    invariant: "exactFloor",
    holds: true,
    backend: "apalache",
  },
  {
    main: "floorWithoutMemory",
    file: "floorModel.qnt",
    invariant: "exactFloor",
    holds: false,
    backend: "apalache",
  },
  ...["deliveryModel.qnt", "grantModel.qnt", "reportModel.qnt", "lifetimeModel.qnt"].flatMap(
    (file) => {
      const cases = simulations.filter((candidate) => candidate.file === file);
      if (!cases.some((test) => test.holds) || !cases.some((test) => !test.holds)) {
        throw new Error(`Missing invariant or negative control for ${file}`);
      }
      return cases.map(
        ({ main, invariant, holds }): Verification => ({
          file,
          main,
          invariant,
          holds,
          backend: "tlc",
        }),
      );
    },
  ),
];
const selected = suites.filter((test) => test.main.includes(process.argv[2] ?? ""));
if (!selected.length) throw new Error("No matching model");
// Keep other tools on their own JDK. A local JRE under ~/.quint is optional.
const supportsVerification = () => {
  const java = spawnSync("java", ["-version"], { encoding: "utf8" });
  return java.status === 0 && Number(java.stderr.match(/version "(\d+)/)?.[1]) >= 21;
};
if (!supportsVerification()) {
  process.env.JAVA_HOME = join(homedir(), ".quint", "jre-21");
  process.env.PATH = join(process.env.JAVA_HOME, "bin") + delimiter + process.env.PATH;
  if (!supportsVerification()) throw new Error("Use Java 21+ on PATH or at ~/.quint/jre-21");
}

const workspace = mkdtempSync(join(tmpdir(), "katari-verify-"));
const verify = ({ main, file, backend, invariant, holds }: Verification) => {
  const options =
    backend === "tlc"
      ? ["--tlc-config", "tlc.json", "--invariant", invariant]
      : holds
        ? ["--inductive-invariant", invariant]
        : ["--max-steps", "2", "--invariant", invariant];
  const expected = holds ? "holds" : "counterexample";
  const label = `${backend} ${main}: ${invariant} ${expected}`;
  console.log(`Checking ${label}`);
  const result = spawnSync(
    quint,
    ["verify", file, "--main", main, "--backend", backend, "--verbosity", "3", ...options],
    { cwd: workspace, encoding: "utf8", maxBuffer: 16 * 1024 * 1024, timeout: 300_000 },
  );
  const output = result.stdout + result.stderr;
  const states = output.match(/(\d+) distinct states found, 0 states left on queue/);
  const complete =
    backend === "tlc"
      ? Number(states?.[1]) > 1 && output.includes("Model checking completed")
      : output.includes("[2/2]") && output.match(/The outcome is: NoError/g)?.length === 2;
  const violation =
    backend === "tlc"
      ? output.includes("Invariant q_inv is violated")
      : /state invariant \d+ violated/.test(output);
  const passed = holds
    ? result.status === 0 && output.includes("[ok]") && complete
    : result.status === 1 && output.includes("[violation]") && violation;
  if (!passed || result.error) {
    console.error(output);
    throw result.error ?? new Error(`Failed to verify ${label}`);
  }
  console.log(`ok  ${label}${states && holds ? ` (${states[1]} states)` : ""}`);
};

try {
  cpSync(source, workspace, { recursive: true });
  writeFileSync(
    join(workspace, "tlc.json"),
    JSON.stringify({ workers: "2", stackSize: "-Xss16m", maxHeap: "-Xmx3g" }),
  );
  for (const test of selected.filter((test) => test.backend === "apalache")) verify(test);

  // TLC rejects integers above 2^31-1 even in an unused definition. The grant and
  // report invariants check that clocks stay zero and each counter fits this domain.
  // The lifetime model uses fixed IDs with suffix 1, at timestamps 0 and 1.
  const file = join(workspace, "lifetime.qnt");
  const lifetime = readFileSync(file, "utf8");
  const declaration = "pure val SUFFIX_SPACE = 1208925819614629174706176";
  if (lifetime.split(declaration).length !== 2) throw new Error("Review TLC identifier bounds");
  writeFileSync(file, lifetime.replace(declaration, "pure val SUFFIX_SPACE = 1024"));
  for (const test of selected.filter((test) => test.backend === "tlc")) verify(test);
} finally {
  rmSync(workspace, { recursive: true, force: true });
}
