// Checks the v0.2 protocol specification: the Quint modules under spec/quint and the
// JSON Schema under spec/schema.
//
//   node spec/check.mts test       type-checks every module, runs the unit tests, validates the schema cases
//   node spec/check.mts simulate   runs the random simulations and compares each outcome with the expected one

import { spawnSync } from "node:child_process";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { Ajv2020 } from "ajv/dist/2020.js";
import formats from "ajv-formats";
import simulations from "./quint/simulations.json" with { type: "json" };
import cases from "./schema/katari-protocol.cases.json" with { type: "json" };
import schema from "./schema/katari-protocol.schema.json" with { type: "json" };
import metaSchema from "./schema/katari-types.meta.json" with { type: "json" };

const directory = import.meta.dirname;
const quintDirectory = join(directory, "quint");
const quintBinary = join(directory, "../node_modules/.bin/quint");

// The simulator takes every core by default. A lower count keeps the machine usable while it runs.
const threads = process.env.SPEC_THREADS ?? "6";

const quint = (argumentList: string[]) => {
  const result = spawnSync(quintBinary, argumentList, { cwd: quintDirectory, encoding: "utf8" });
  // Capture can fail even when the child exits successfully.
  if (result.error) throw result.error;
  return result;
};

const failures: string[] = [];
const report = (passed: boolean, label: string, detail?: string) => {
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
};

const checkSchema = () => {
  const validator = new Ajv2020({ strict: false, allErrors: true });
  formats.default(validator);
  validator.addMetaSchema(metaSchema);
  validator.addSchema(schema, "protocol");
  const check = (definition: string, instance: unknown, expected: boolean) => {
    const validate = validator.getSchema(`protocol#/$defs/${definition}`);
    const label = `schema ${definition} ${expected ? "accepts" : "rejects"} ${JSON.stringify(instance).slice(0, 60)}`;
    report(validate !== undefined && validate(instance) === expected, label);
  };
  for (const [definition, body] of Object.entries(schema.$defs)) {
    if (!("examples" in body)) continue;
    for (const example of body.examples) check(definition, example, true);
  }
  for (const item of cases) check(item.definition, item.instance, item.valid);

  // Each built-in must work through the public response schema. Testing the
  // table in isolation would miss a disconnected reference.
  for (const { properties } of schema.$defs.knownErrors.anyOf) {
    const code = properties.code.const;
    const type = properties.data.properties.type.const;
    const response = (reason: string) => ({
      jsonrpc: "2.0",
      id: "0191e7a0-7c3a-7b1e-8d2f-3a4b5c6d7e8f",
      error: { code, message: "Example", data: { type: reason } },
    });
    check("response", response(type), true);
    check("response", response("tag:example.org,2026:other"), false);
  }

  // Exercise the Bytes pattern above the direct HTTP body limit without checking a large fixture into git.
  const largeBytes = Buffer.alloc(5 * 1024 * 1024, 0xff).toString("base64");
  const validateData = validator.getSchema("protocol#/$defs/data");
  if (!validateData) throw new Error("Missing data definition");
  report(
    validateData({ file: { $bytes: largeBytes } }) === true,
    "schema accepts 5 MiB of Bytes in Data",
  );
  report(
    validateData({ file: { $bytes: `${largeBytes}!` } }) === false,
    "schema checks the end of large Bytes",
  );
};

const runSimulations = (only?: string) => {
  const selected = simulations.filter((test) => test.main.includes(only ?? ""));
  if (selected.length === 0) throw new Error("No matching simulation");
  for (const simulation of selected) {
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
    const held = result.status === 0 && output.includes("[ok]");
    const violated = result.status === 1 && output.includes("[violation]");
    const step = simulation.step === undefined ? "" : ` (${simulation.step})`;
    const label = `${simulation.main}${step}: ${simulation.invariant} ${simulation.holds ? "holds" : "is violated"}`;
    report(simulation.holds ? held : violated, label, output);
  }
};

const mode = process.argv[2];
if (mode === "test") {
  runTests();
  checkSchema();
} else if (mode === "simulate") runSimulations(process.argv[3]);
else {
  console.error("usage: spec/check.mts test | simulate [instance name filter]");
  process.exit(2);
}

if (failures.length > 0) {
  console.error(`${failures.length} check(s) failed`);
  process.exit(1);
}
