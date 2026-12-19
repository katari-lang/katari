// Checks the v0.2 protocol specification: the Quint modules under docs/v0.2/spec/quint and the
// JSON Schema under docs/v0.2/spec/schema.
//
//   node scripts/check-spec.mjs test       type-checks every module, runs the unit tests, validates the schema cases
//   node scripts/check-spec.mjs simulate   runs the random simulations and compares each outcome with the expected one

import { spawnSync } from "node:child_process";
import { readdirSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import Ajv2020 from "ajv/dist/2020.js";
import addFormats from "ajv-formats";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const quintDirectory = join(root, "docs/v0.2/spec/quint");
const schemaDirectory = join(root, "docs/v0.2/spec/schema");
const quintBinary = join(root, "node_modules/.bin/quint");

// Each simulation names the instance module to run, the invariant to check, and whether the
// invariant is expected to hold. The instances that are expected to break exist to show that a
// rule is needed: they drop one rule and the simulator must find the counterexample.
const simulations = JSON.parse(readFileSync(join(quintDirectory, "simulations.json"), "utf8"));

// The simulator takes every core by default. A lower count keeps the machine usable while it runs.
const threads = process.env.SPEC_THREADS ?? "6";

const quint = (argumentList) =>
  spawnSync(quintBinary, argumentList, { cwd: quintDirectory, encoding: "utf8" });

const failures = [];
const report = (passed, label, detail) => {
  console.log(`${passed ? "ok  " : "FAIL"} ${label}`);
  if (!passed) {
    failures.push(label);
    if (detail) console.log(detail);
  }
};

const runTests = () => {
  const files = readdirSync(quintDirectory).filter((name) => name.endsWith(".qnt"));
  for (const file of files) {
    const typechecked = quint(["typecheck", file]);
    report(typechecked.status === 0, `typecheck ${file}`, typechecked.stdout + typechecked.stderr);
    // A module that defines no test makes `quint test` fail, so only the files that do are tested.
    if (/^\s*run \w+Test\b/m.test(readFileSync(join(quintDirectory, file), "utf8"))) {
      const tested = quint(["test", file]);
      report(tested.status === 0, `test ${file}`, tested.stdout + tested.stderr);
    }
  }

  const schema = JSON.parse(
    readFileSync(join(schemaDirectory, "katari-protocol.schema.json"), "utf8"),
  );
  const cases = JSON.parse(
    readFileSync(join(schemaDirectory, "katari-protocol.cases.json"), "utf8"),
  );
  const validator = new Ajv2020({ strict: false, allErrors: true });
  addFormats(validator);
  validator.addSchema(schema, "protocol");
  const check = (definition, instance, expected) => {
    const validate = validator.getSchema(`protocol#/$defs/${definition}`);
    const label = `schema ${definition} ${expected ? "accepts" : "rejects"} ${JSON.stringify(instance).slice(0, 60)}`;
    report(validate !== undefined && validate(instance) === expected, label);
  };
  for (const [definition, body] of Object.entries(schema.$defs)) {
    for (const example of body.examples ?? []) check(definition, example, true);
  }
  for (const item of cases) check(item.definition, item.instance, item.valid);
};

const runSimulations = (only) => {
  for (const simulation of simulations) {
    if (only !== undefined && !simulation.main.includes(only)) continue;
    const argumentList = [
      "run",
      simulation.file,
      "--main",
      simulation.main,
      "--invariant",
      simulation.invariant,
      "--max-steps",
      String(simulation.steps),
      "--max-samples",
      String(simulation.samples),
      "--n-threads",
      threads,
      "--verbosity",
      "1",
    ];
    if (simulation.init !== undefined) argumentList.push("--init", simulation.init);
    if (simulation.step !== undefined) argumentList.push("--step", simulation.step);
    const result = quint(argumentList);
    const output = result.stdout + result.stderr;
    const held = output.includes("[ok]");
    const violated = output.includes("[violation]");
    const step = simulation.step === undefined ? "" : ` (${simulation.step})`;
    const label = `${simulation.main}${step}: ${simulation.invariant} ${simulation.holds ? "holds" : "is violated"}`;
    report(simulation.holds ? held : violated, label, output);
  }
};

const mode = process.argv[2];
if (mode === "test") runTests();
else if (mode === "simulate") runSimulations(process.argv[3]);
else {
  console.error("usage: check-spec.mjs test | simulate [instance name filter]");
  process.exit(2);
}

if (failures.length > 0) {
  console.error(`${failures.length} check(s) failed`);
  process.exit(1);
}
