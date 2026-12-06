#!/usr/bin/env node
// gen-manifest.mjs
// Genera manifest.json (raiz del repo) con la lista de archivos que las computadoras de CC
// descargan: ruta, tamano en bytes y sha del blob de git. update.lua lo baja desde
// raw.githubusercontent.com en lugar de llamar a api.github.com (limite de 60/h por IP).
// Usa el contenido en el indice de git (lo staged), asi funciona igual en un pre-commit.
//
//   node tools/gen-manifest.mjs           escribe manifest.json
//   node tools/gen-manifest.mjs --check   no escribe; sale con 1 si esta desactualizado

import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync, existsSync } from "node:fs";
import { resolve, dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const OUT = join(ROOT, "manifest.json");
const INCLUDE = ["common/", "miau/"]; // lo que usan las computadoras (no tools/, AGENTS.md, etc.)

const git = (args, input) =>
    execFileSync("git", args, { cwd: ROOT, encoding: "utf8", input, maxBuffer: 64 * 1024 * 1024 });

const entries = git(["ls-files", "-s", "-z"])
    .split("\0")
    .filter(Boolean)
    .map((line) => {
        const m = /^(\d+) ([0-9a-f]+) \d\t(.+)$/s.exec(line);
        return { mode: m[1], sha: m[2], path: m[3] };
    })
    .filter((e) => e.mode !== "160000" && INCLUDE.some((p) => e.path.startsWith(p)))
    .sort((a, b) => (a.path < b.path ? -1 : a.path > b.path ? 1 : 0));

const sizes = git(["cat-file", "--batch-check=%(objectname) %(objectsize)"], entries.map((e) => e.sha).join("\n") + "\n")
    .trim()
    .split("\n")
    .map((l) => Number(l.split(" ")[1]));

const files = entries.map((e, i) => ({ path: e.path, size: sizes[i], sha: e.sha }));
const body =
    '{\n  "version": 1,\n  "files": [\n' +
    files.map((f) => "    " + JSON.stringify(f)).join(",\n") +
    "\n  ]\n}\n";

if (process.argv.includes("--check")) {
    const current = existsSync(OUT) ? readFileSync(OUT, "utf8") : "";
    if (current !== body) {
        console.error("manifest.json desactualizado: ejecuta node tools/gen-manifest.mjs");
        process.exit(1);
    }
    console.log("manifest.json al dia (" + files.length + " archivos)");
} else {
    writeFileSync(OUT, body);
    console.log("manifest.json: " + files.length + " archivos");
}
