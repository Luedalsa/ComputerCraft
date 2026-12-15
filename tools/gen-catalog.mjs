#!/usr/bin/env node
// gen-catalog.mjs
// Genera miau/stock_manager/{recipes,limits}.lua y miau/producer/recipes.lua a partir de tools/want.json,
// leyendo las recetas reales (JSON) de los jars / datapacks del modpack.
// Sin dependencias: lee los zip con node:zlib.
//
//   node tools/gen-catalog.mjs                        genera ambos archivos
//   node tools/gen-catalog.mjs --dry                  solo informe, no escribe nada
//   node tools/gen-catalog.mjs --find create:brass_ingot   lista las recetas que lo producen
//
// Opciones: --src <ruta> (repetible)  --want <json>  --out <dir>  --strict
//   --src: carpeta de mods, jar/zip suelto, datapack (zip o carpeta con data/) o
//          carpeta con varios datapacks. Los ultimos sobreescriben a los primeros.
//          Si se omite, se usa "$sources" de want.json.
//
// Tags (#c:ingots/iron, ...): cada ingrediente-tag se emite como LISTA DE PRIORIDAD de
// items; en runtime se usa el primero que alcance y, si no, el siguiente.
//   "pick": { "#tag": "mod:item" }           lista de un solo item (fuerza ese item)
//   "pick": { "#tag": ["mod:a", "mod:b"] }   lista de prioridad explicita
//   sin "pick": todos los items del tag, en el orden en que el tag los declara
//   "$prefer" aplica lo mismo a todas las recetas; el "pick" de un item lo sobreescribe.

import { readFileSync, writeFileSync, readdirSync, statSync, existsSync, mkdirSync } from "node:fs";
import { inflateRawSync } from "node:zlib";
import { join, resolve, dirname, basename } from "node:path";
import { homedir } from "node:os";
import { fileURLToPath } from "node:url";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const GRID_SLOTS = 9;

// tipo de receta de Minecraft/Create/Mekanism -> procesador de miau (processors.lua)
const KINDS = {
    "minecraft:crafting_shaped": "crafting",
    "minecraft:crafting_shapeless": "crafting",
    "computercraft:transform_shaped": "crafting",
    "mekanism:mek_data": "crafting",
    "create:pressing": "pressing",
    "create:compacting": "compacting",
    "create:mixing": "mixing",
    "create:crushing": "crushing",
    "create:cutting": "sawing",
    "create:splashing": "washing",
    "create:haunting": "haunting",
    "create:sandpaper_polishing": "sanding",
    "minecraft:smoking": "smoking",
    "minecraft:smelting": "smelting",
    "mekanism:metallurgic_infusing": "infusing",
    "mekanism:crushing": "mekanism_crushing",
};
// Orden en el que se emiten los procesadores (processors.lua los referencia todos)
const ALL_KINDS = ["crafting", "pressing", "mixing", "seething", "sanding", "washing",
    "haunting", "smoking", "smelting", "crushing", "mekanism_crushing", "sawing", "infusing", "compacting"];
// Preferencia cuando varias recetas producen el mismo item: procesos primero y
// crafteo al final (los crafteos suelen ser descompactaciones, p. ej. bloque -> lingotes)
const PRIORITY = ["pressing", "mixing", "infusing", "crushing", "mekanism_crushing", "sawing", "washing", "haunting",
    "smoking", "smelting", "sanding", "seething", "crafting"];

// ---------------------------------------------------------------- argumentos

const args = process.argv.slice(2);
const flag = (n) => args.includes(n);
const opt = (n) => args.flatMap((a, i) => (a === n && args[i + 1] ? [args[i + 1]] : []));
const expand = (p) => resolve(p.startsWith("~") ? join(homedir(), p.slice(1)) : p);
const die = (m) => { console.error(m); process.exit(1); };

// ---------------------------------------------------------------- lectura de zip

function readZip(file) {
    const buf = readFileSync(file);
    let eocd = -1;
    for (let i = buf.length - 22; i >= Math.max(0, buf.length - 65557); i--) {
        if (buf.readUInt32LE(i) === 0x06054b50) { eocd = i; break; }
    }
    if (eocd < 0) throw new Error("zip invalido");
    const count = buf.readUInt16LE(eocd + 10);
    let p = buf.readUInt32LE(eocd + 16);
    const entries = new Map();
    for (let n = 0; n < count && buf.readUInt32LE(p) === 0x02014b50; n++) {
        const nlen = buf.readUInt16LE(p + 28), elen = buf.readUInt16LE(p + 30), clen = buf.readUInt16LE(p + 32);
        entries.set(buf.toString("utf8", p + 46, p + 46 + nlen), {
            method: buf.readUInt16LE(p + 10), csize: buf.readUInt32LE(p + 20), off: buf.readUInt32LE(p + 42),
        });
        p += 46 + nlen + elen + clen;
    }
    return {
        names: [...entries.keys()],
        read(name) {
            const e = entries.get(name);
            const start = e.off + 30 + buf.readUInt16LE(e.off + 26) + buf.readUInt16LE(e.off + 28);
            const data = buf.subarray(start, start + e.csize);
            return e.method === 0 ? data : inflateRawSync(data);
        },
    };
}

const zipPack = (file) => { const z = readZip(file); return { name: basename(file), files: z.names, read: z.read }; };

function dirPack(dir) {
    const files = [];
    const walk = (d, rel) => {
        for (const e of readdirSync(d, { withFileTypes: true })) {
            const r = rel + "/" + e.name;
            if (e.isDirectory()) walk(join(d, e.name), r); else files.push(r);
        }
    };
    walk(join(dir, "data"), "data");
    return { name: basename(dir), files, read: (f) => readFileSync(join(dir, f)) };
}

function loadPacks(src) {
    if (!existsSync(src)) { console.warn(`! no existe: ${src}`); return []; }
    if (statSync(src).isFile()) return [zipPack(src)];
    if (existsSync(join(src, "data"))) return [dirPack(src)];
    const out = [];
    for (const e of readdirSync(src).sort()) {
        const p = join(src, e);
        try {
            if (/\.(jar|zip)$/i.test(e)) out.push(zipPack(p));
            else if (statSync(p).isDirectory() && existsSync(join(p, "data"))) out.push(dirPack(p));
        } catch (err) { console.warn(`! no se pudo leer ${e}: ${err.message}`); }
    }
    return out;
}

// ---------------------------------------------------------------- escaneo

const RECIPE_RE = /^data\/([^/]+)\/recipes?\/(.+)\.json$/;
const TAG_RE = /^data\/([^/]+)\/tags\/items?\/(.+)\.json$/;
const CHEM_TAG_RE = /^data\/([^/]+)\/tags\/mekanism\/chemical\/(.+)\.json$/;
const json = (pack, f) => JSON.parse(pack.read(f).toString("utf8").replace(/^\uFEFF/, ""));

const recipesById = new Map();
const tags = new Map();
const chemTags = new Map(); // tags de quimicos de Mekanism (infuse types, gases...)
const loaded = new Set(["minecraft", "neoforge"]); // mods / namespaces presentes

function scan(packs) {
    for (const pack of packs) {
        for (const f of pack.files) {
            try {
                let m;
                if (/^META-INF\/(neoforge\.)?mods\.toml$/.test(f)) {
                    for (const x of pack.read(f).toString().matchAll(/modId\s*=\s*"([^"]+)"/g)) loaded.add(x[1]);
                } else if ((m = RECIPE_RE.exec(f))) {
                    loaded.add(m[1]);
                    recipesById.set(`${m[1]}:${m[2]}`, json(pack, f));
                } else if ((m = TAG_RE.exec(f))) {
                    loaded.add(m[1]);
                    const t = json(pack, f), id = `${m[1]}:${m[2]}`;
                    const cur = t.replace ? [] : tags.get(id) ?? [];
                    cur.push(...(t.values ?? []));
                    tags.set(id, cur);
                } else if ((m = CHEM_TAG_RE.exec(f))) {
                    loaded.add(m[1]);
                    const t = json(pack, f), id = `${m[1]}:${m[2]}`;
                    const cur = t.replace ? [] : chemTags.get(id) ?? [];
                    cur.push(...(t.values ?? []));
                    chemTags.set(id, cur);
                }
            } catch { /* json ilegible: se ignora esa receta/tag */ }
        }
    }
}

function tagItems(id, seen = new Set()) {
    if (seen.has(id)) return [];
    seen.add(id);
    const out = [];
    for (const v of tags.get(id) ?? []) {
        let val = typeof v === "string" ? v : v.id;
        if (!val) continue;
        if (val.startsWith("#")) { out.push(...tagItems(val.slice(1), seen)); continue; }
        if (!val.includes(":")) val = "minecraft:" + val;
        if (loaded.has(val.split(":")[0])) out.push(val);
    }
    return out;
}

function chemTagValues(id, seen = new Set()) {
    if (seen.has(id)) return [];
    seen.add(id);
    const out = [];
    for (const v of chemTags.get(id) ?? []) {
        const val = typeof v === "string" ? v : v.id;
        if (!val) continue;
        if (val.startsWith("#")) { out.push(...chemTagValues(val.slice(1), seen)); continue; }
        if (loaded.has(val.split(":")[0])) out.push(val);
    }
    return out;
}

function condOk(c) {
    switch (c?.type) {
        case "neoforge:mod_loaded": return loaded.has(c.modid);
        case "neoforge:not": return !condOk(c.value);
        case "neoforge:and": return (c.values ?? []).every(condOk);
        case "neoforge:or": return (c.values ?? []).some(condOk);
        case "neoforge:false": return false;
        default: return true;
    }
}
const enabled = (r) => (r["neoforge:conditions"] ?? []).every(condOk);

// ---------------------------------------------------------------- ingredientes y resultados

// Lista de prioridad de un tag: lo fijado en "pick" (string o lista) tal cual,
// o todos los items del tag en su orden. Sin duplicados.
function tagOptions(tag, pick) {
    const forced = pick["#" + tag];
    const list = forced === undefined ? tagItems(tag) : [].concat(forced);
    return [...new Set(list)];
}

// Items posibles de un ingrediente (item, tag, compound...) como lista de prioridad
function ingredientOptions(ing, pick) {
    if (ing == null) return [];
    if (Array.isArray(ing)) return [...new Set(ing.flatMap((a) => ingredientOptions(a, pick)))];
    if (typeof ing === "string") return [ing];
    if (ing.item) return [ing.item];
    if (ing.tag) return tagOptions(ing.tag, pick);
    if (ing.type === "neoforge:difference") {
        const sub = new Set(ingredientOptions(ing.subtracted, pick));
        return ingredientOptions(ing.base, pick).filter((n) => !sub.has(n));
    }
    if (ing.type === "neoforge:intersection") {
        const sets = (ing.children ?? []).map((c) => new Set(ingredientOptions(c, pick)));
        return ingredientOptions(ing.children?.[0], pick).filter((n) => sets.every((x) => x.has(n)));
    }
    return ingredientOptions(ing.children ?? ing.ingredient ?? ing.ingredients, pick);
}

function firstTag(ing) {
    if (!ing || typeof ing !== "object") return undefined;
    if (Array.isArray(ing)) return ing.map(firstTag).find(Boolean);
    return ing.tag ?? firstTag(ing.children ?? ing.ingredient ?? ing.ingredients ?? ing.base);
}

// Item que aporta el quimico (infuse type) de una receta del Metallurgic Infuser.
// De las conversiones item -> quimico de Mekanism elige la de menos mB por item (el polvo,
// p. ej.) para no desperdiciar, y calcula cuantos items hacen falta para la cantidad pedida.
function infusionSource(ci, pick, notes) {
    if (!ci || !(ci.amount > 0)) throw new Error("chemical_input no soportado: " + JSON.stringify(ci));
    const wanted = ci.tag ? chemTagValues(ci.tag) : [ci.chemical ?? ci.id].filter(Boolean);
    if (!wanted.length) throw new Error("chemical_input sin quimicos: " + JSON.stringify(ci));
    const found = wanted.flatMap((chem) => (conversions.get(chem) ?? []).map((cv) => ({ chem, ...cv })));
    if (!found.length) throw new Error(`ningun item aporta ${wanted.join("|")}`);
    found.sort((a, b) => a.perItem - b.perItem || a.id.localeCompare(b.id));
    const cv = found[0];
    const options = ingredientOptions(cv.input, pick);
    if (!options.length) throw new Error(`conversion ${cv.id}: sin items disponibles`);
    const count = Math.ceil(ci.amount / cv.perItem);
    notes.push(`infusion ${cv.chem} ${ci.amount} mB = ${count}x ${options[0]}${options.length > 1 ? ` (+${options.length - 1})` : ""} [${cv.id}]`);
    return { name: options[0], tag: firstTag(cv.input) ?? options[0], options: options.length > 1 ? options : undefined, count };
}

function resolveIng(ing, pick, notes) {
    if (ing == null) return null;
    if (Array.isArray(ing)) {
        for (const a of ing) { const r = resolveIng(a, pick, notes); if (r) return r; }
        return null;
    }
    if (typeof ing === "string") return { name: ing, count: 1 };
    if (ing.ingredient) {
        const r = resolveIng(ing.ingredient, pick, notes);
        return r && !r.skip ? { ...r, count: ing.count ?? 1 } : r;
    }
    // Fluido: se devuelve aparte (skip) y build decide: compacting lo conserva (mB por operacion),
    // el resto de procesadores lo ignora (solo se envian los items).
    if (ing.fluid || /fluid/.test(ing.type ?? "")) {
        const name = typeof ing.fluid === "string" ? ing.fluid : ing.fluid?.id ?? ing.fluid?.fluid;
        return { skip: true, fluid: name, amount: ing.amount ?? ing.count };
    }
    if (ing.item) return { name: ing.item, count: ing.count ?? 1 };
    if (ing.tag) {
        const options = tagOptions(ing.tag, pick);
        if (!options.length) return null;
        const shown = options.slice(0, 3).join(" > ") + (options.length > 3 ? ` (+${options.length - 3})` : "");
        notes.push(`#${ing.tag} -> ${shown}`);
        // Un tag con un solo item es un ingrediente fijo
        return { name: options[0], tag: ing.tag, options: options.length > 1 ? options : undefined, count: ing.count ?? 1 };
    }
    if (/^neoforge:(difference|intersection|compound)$/.test(ing.type ?? "") || ing.children) {
        const options = ingredientOptions(ing, pick);
        if (!options.length) return null;
        const shown = options.slice(0, 3).join(" > ") + (options.length > 3 ? ` (+${options.length - 3})` : "");
        notes.push(`${(ing.type ?? "compound").replace("neoforge:", "")} -> ${shown}`);
        return { name: options[0], tag: firstTag(ing) ?? options[0], options: options.length > 1 ? options : undefined, count: ing.count ?? 1 };
    }
    if (ing.ingredients) return resolveIng(ing.ingredients, pick, notes);
    return null;
}

function resultsOf(r) {
    const src = r.results ?? r.result ?? r.output;
    const list = [];
    for (const x of Array.isArray(src) ? src : [src]) {
        if (!x) continue;
        if (typeof x === "string") { list.push({ id: x, count: 1, chance: 1 }); continue; }
        const id = x.id ?? x.item;
        if (id) list.push({ id, count: x.count ?? 1, chance: x.chance ?? 1 });
    }
    return list;
}

// Convierte una receta de Minecraft a la forma que usa miau.
// Patrones pequenos: de 1 casilla se centran (como en tus recetas actuales); de 2, arriba-izquierda.
function build(c, pick) {
    const r = c.raw, notes = [];
    const need = (ing) => {
        const x = resolveIng(ing, pick, notes);
        if (!x) throw new Error("ingrediente sin resolver: " + JSON.stringify(ing));
        return x;
    };
    // Slot de crafteo: item fijo, o lista de prioridad si es un tag con varios items
    const slotValue = (x) => x.options ?? x.name;

    if (c.kind === "crafting") {
        const slots = {};
        if (r.type === "minecraft:crafting_shaped" || r.type === "mekanism:mek_data") {
            const rows = r.pattern, h = rows.length, w = Math.max(...rows.map((s) => s.length));
            if (h > 3 || w > 3) throw new Error(`patron ${w}x${h} no cabe en 3x3`);
            const oy = h === 1 ? 1 : 0, ox = w === 1 ? 1 : 0;
            rows.forEach((row, y) => [...row].forEach((ch, x) => {
                if (ch !== " ") slots[(y + oy) * 3 + x + ox + 1] = slotValue(need(r.key[ch]));
            }));
        } else {
            if (r.ingredients.length > GRID_SLOTS) throw new Error("mas de 9 ingredientes");
            r.ingredients.forEach((ing, i) => { slots[i + 1] = slotValue(need(ing)); });
        }
        return { slots, notes };
    }

    const inputs = {};
    const fluids = {}; // [fluido] = mB por operacion (solo compacting)
    const add = (x) => {
        if (x.skip) {
            if (c.kind === "compacting") {
                // un fluido por tag (fluid_tag) no se puede resolver a un fluido concreto
                if (!x.fluid || !(x.amount > 0)) throw new Error("fluido no soportado: " + JSON.stringify(x));
                fluids[x.fluid] = (fluids[x.fluid] ?? 0) + x.amount;
            } else notes.push("fluido ignorado");
            return;
        }
        if (x.options) {
            // Tag con varios items: clave "#tag", cantidad y lista de prioridad
            const key = "#" + x.tag;
            inputs[key] = { count: (inputs[key]?.count ?? 0) + x.count, items: x.options };
        } else {
            inputs[x.name] = (inputs[x.name] ?? 0) + x.count;
        }
    };
    // ingredients: Minecraft/Create; ingredient: Create; item_input: Metallurgic Infuser;
    // input: Mekanism (crushing, ...), con forma plana { count, item | tag }
    for (const ing of r.ingredients ?? (r.ingredient ? [r.ingredient] : r.item_input ? [r.item_input] : r.input ? [r.input] : [])) add(need(ing));
    // Metallurgic Infuser: ademas del item hace falta el item que aporta el infuse type
    if (c.kind === "infusing") {
        if (r.per_tick_usage) throw new Error("per_tick_usage no soportado");
        add(infusionSource(r.chemical_input, pick, notes));
    }
    const n = Object.keys(inputs).length;
    if (n === 0) throw new Error("sin ingredientes de item");
    if (n > GRID_SLOTS) throw new Error(`${n} ingredientes distintos (max ${GRID_SLOTS})`);
    return { inputs, fluids, notes };
}

// ---------------------------------------------------------------- indice item -> recetas

const byOutput = new Map();
const conversions = new Map(); // quimico -> [{ id, input, perItem (mB por item) }]
function indexRecipes() {
    for (const [id, raw] of [...recipesById].sort(([a], [b]) => a.localeCompare(b))) {
        if (raw.type === "mekanism:chemical_conversion") {
            const o = raw.output, chem = o?.id ?? o?.chemical;
            if (enabled(raw) && chem && o.amount > 0 && raw.input) {
                if (!conversions.has(chem)) conversions.set(chem, []);
                conversions.get(chem).push({ id, input: raw.input, perItem: o.amount / (raw.input.count ?? 1) });
            }
            continue;
        }
        const kind = KINDS[raw.type];
        if (!kind || !enabled(raw)) continue;
        for (const o of resultsOf(raw)) {
            if (!byOutput.has(o.id)) byOutput.set(o.id, []);
            byOutput.get(o.id).push({ id, kind, raw });
        }
    }
}

const outputOf = (c, item) =>
    +resultsOf(c.raw).filter((o) => o.id === item).reduce((s, o) => s + o.count * o.chance, 0).toFixed(4);

function candidates(item, w = {}) {
    let list = byOutput.get(item) ?? [];
    if (w.recipe) list = list.filter((c) => c.id === w.recipe);
    if (w.via) list = list.filter((c) => c.kind === w.via);
    return [...list].sort((a, b) => PRIORITY.indexOf(a.kind) - PRIORITY.indexOf(b.kind) || a.id.localeCompare(b.id));
}

// ---------------------------------------------------------------- salida Lua

const q = (s) => JSON.stringify(s);
const luaList = (a) => "{ " + a.map(q).join(", ") + " }";

function emitRecipes(items) {
    let out = [
        "-- recipes.lua",
        "-- GENERADO por tools/gen-catalog.mjs a partir de tools/want.json. No editar a mano:",
        "-- los cambios se pierden al regenerar. Edita want.json y ejecuta: node tools/gen-catalog.mjs",
        "--   crafting: ORDENADAS    -> [slot] = item | { lista de prioridad } (los vacios se llenan con relleno)",
        "--   resto:    NO ORDENADAS -> [item_resultado] = { [ingrediente] = cantidad por operacion }",
        "--   tag (#...): lista de prioridad; se usa el primer item que alcance y, si no, el siguiente:",
        '--     crafting: [slot] = { "mod:a", "mod:b" }    resto: ["#tag"] = { count = n, items = { "mod:a", "mod:b" } }',
        "--   infusing: como el resto, mas el item que aporta el infuse type (p. ej. polvo de redstone = 10 mB)",
        "--   compacting: { output = n, items = { como el resto }, fluids = { [fluido] = mB por operacion } }",
        "", "",
    ].join("\n");
    for (const k of ALL_KINDS) {
        out += `local ${k} = {\n`;
        for (const r of items.filter((x) => x.kind === k).sort((a, b) => a.item.localeCompare(b.item))) {
            out += `    [${q(r.item)}] = {${r.comment ? " -- " + r.comment : ""}\n`;
            if (k === "compacting") {
                out += `        output = ${r.out},\n        items = {\n`;
                for (const n of Object.keys(r.inputs).sort()) {
                    const v = r.inputs[n];
                    out += typeof v === "object"
                        ? `            [${q(n)}] = { count = ${v.count}, items = ${luaList(v.items)} },\n`
                        : `            [${q(n)}] = ${v},\n`;
                }
                out += "        },\n        fluids = {\n";
                for (const n of Object.keys(r.fluids ?? {}).sort()) out += `            [${q(n)}] = ${r.fluids[n]},\n`;
                out += "        },\n";
            } else if (k === "crafting") {
                for (const s of Object.keys(r.slots).map(Number).sort((a, b) => a - b)) out += `        [${s}] = ${Array.isArray(r.slots[s]) ? luaList(r.slots[s]) : q(r.slots[s])},\n`;
            } else {
                for (const n of Object.keys(r.inputs).sort()) {
                    const v = r.inputs[n];
                    out += typeof v === "object"
                        ? `        [${q(n)}] = { count = ${v.count}, items = ${luaList(v.items)} },\n`
                        : `        [${q(n)}] = ${v},\n`;
                }
            }
            out += "    },\n";
        }
        out += "}\n\n";
    }
    const pad = Math.max(...ALL_KINDS.map((k) => k.length));
    return out + "return {\n" + ALL_KINDS.map((k) => `    ${k.padEnd(pad)} = ${k},\n`).join("") + "}\n";
}

function emitLimits(items) {
    const w = Math.max(...items.map((r) => q(r.item).length));
    return [
        "-- limits.lua",
        "-- GENERADO por tools/gen-catalog.mjs a partir de tools/want.json. No editar a mano.",
        "--   min    = por debajo de este valor se dispara un pedido",
        "--   target = cantidad a la que se quiere llegar",
        "--   output = items que produce una operacion de la receta",
        "", "return {",
        ...items.map((r) => `    [${q(r.item)}]${" ".repeat(w - q(r.item).length)} = { min = ${r.min}, target = ${r.target}, output = ${r.out} },`),
        "}", "",
    ].join("\n");
}

// ---------------------------------------------------------------- principal

function main() {
    const wantPath = opt("--want")[0] ?? join(ROOT, "tools/want.json");
    const want = JSON.parse(readFileSync(wantPath, "utf8"));
    const sources = (opt("--src").length ? opt("--src") : want.$sources ?? []).map(expand);
    if (!sources.length) die('Falta el origen de las recetas: usa --src <carpeta de mods> o define "$sources" en want.json');

    const packs = sources.flatMap(loadPacks);
    scan(packs);
    indexRecipes();
    console.log(`Fuentes: ${packs.length} packs, ${recipesById.size} recetas, ${tags.size} tags, ${loaded.size} mods/namespaces`);

    const find = opt("--find")[0];
    if (find) {
        const list = candidates(find);
        if (!list.length) return console.log(`Sin recetas que produzcan ${find}`);
        for (const c of list) {
            let desc;
            try {
                const b = build(c, want.$prefer ?? {});
                const ins = b.slots
                    ? Object.entries(b.slots).map(([s, n]) => `${s}:${[].concat(n).join("|")}`)
                    : [...Object.entries(b.inputs).map(([n, k]) => typeof k === "object" ? `${k.count}x ${n}` : `${k}x ${n}`),
                        ...Object.entries(b.fluids ?? {}).map(([n, mB]) => `${mB} mB ${n}`)];
                desc = ins.join(", ") + (b.notes.length ? `  [${b.notes.join("; ")}]` : "");
            } catch (e) { desc = "(no convertible: " + e.message + ")"; }
            console.log(`${c.kind.padEnd(9)} ${c.id}  -> x${outputOf(c, find)}\n          ${desc}`);
        }
        return;
    }

    const resolved = [], problems = [], infos = [];
    for (const [item, spec] of Object.entries(want)) {
        if (item.startsWith("$")) continue;
        const w = typeof spec === "number" ? { stock: spec } : spec;
        if (typeof w.stock !== "number" || w.stock <= 0) { problems.push(`${item}: "stock" debe ser un numero > 0`); continue; }
        const base = { item, min: w.min ?? w.stock, target: w.stock };

        if (w.manual) {
            const m = w.manual;
            if (!ALL_KINDS.includes(m.type) || !(m.slots || m.inputs)) { problems.push(`${item}: "manual" invalido (type + slots/inputs)`); continue; }
            if (m.fluids && m.type !== "compacting") { problems.push(`${item}: "fluids" en "manual" solo se admite con type "compacting"`); continue; }
            resolved.push({ ...base, kind: m.type, slots: m.slots, inputs: m.inputs, fluids: m.fluids ?? {}, out: m.output ?? 1, comment: "manual" });
            continue;
        }

        const list = candidates(item, w);
        if (!list.length) {
            problems.push(`${item}: sin receta${w.via || w.recipe ? " con ese filtro" : ""} -> usa --find ${item} o anade "manual"`);
            continue;
        }
        const c = list[0];
        try {
            const b = build(c, { ...(want.$prefer ?? {}), ...(w.pick ?? {}) });
            resolved.push({ ...base, kind: c.kind, ...b, out: outputOf(c, item), comment: [c.id, ...b.notes].join("; ") });
            if (list.length > 1 && !w.via && !w.recipe) {
                infos.push(`${item}: ${list.length} recetas, usada ${c.id} (${c.kind}); otras: ${list.slice(1, 5).map((x) => x.id).join(", ")}${list.length > 5 ? ", ..." : ""} -> fija una con "via" o "recipe"`);
            }
            if (b.notes.includes("fluido ignorado")) infos.push(`${item}: la receta usa fluidos; solo se envian los items`);
        } catch (e) { problems.push(`${item}: ${c.id}: ${e.message}`); }
    }

    console.log(`\nResueltos: ${resolved.length}/${resolved.length + problems.length}`);
    for (const m of infos) console.log("  ~ " + m);
    for (const m of problems) console.log("  x " + m);

    if (STRICT_FAIL(problems)) return;
    if (flag("--dry")) return console.log("\n--dry: no se escribio nada");

    const outDir = expand(opt("--out")[0] ?? join(ROOT, "miau/stock_manager"));
    mkdirSync(outDir, { recursive: true });
    writeFileSync(join(outDir, "recipes.lua"), emitRecipes(resolved));
    writeFileSync(join(outDir, "limits.lua"), emitLimits(resolved));
    // El producer solo usa su copia para el modo manual (job_script <item>, contractctl).
    if (!opt("--out").length) writeFileSync(join(ROOT, "miau/producer/recipes.lua"), emitRecipes(resolved));
    console.log(`\nEscrito: ${join(outDir, "recipes.lua")}\n         ${join(outDir, "limits.lua")}`);
    if (problems.length) process.exitCode = 2;
}

function STRICT_FAIL(problems) {
    if (flag("--strict") && problems.length) { console.log("\n--strict: hay problemas, no se escribio nada"); process.exitCode = 1; return true; }
    return false;
}

main();
