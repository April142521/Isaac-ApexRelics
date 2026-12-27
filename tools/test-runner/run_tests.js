"use strict";

const fs = require("fs");
const path = require("path");
const { lua, lauxlib, lualib, to_luastring, to_jsstring } = require("fengari");

const MOD_ROOT = path.resolve(__dirname, "..", "..");
const VALID_PROFILES = new Set(["1.0.12e", "repentance_plus"]);

function parseArgs(argv) {
    let profile = "1.0.12e";
    let runAll = false;
    const files = [];

    for (let i = 0; i < argv.length; i++) {
        const arg = argv[i];
        if (arg === "--profile") {
            const value = argv[++i];
            if (!value || !VALID_PROFILES.has(value)) {
                throw new Error(`Invalid --profile value: ${value || "(missing)"}. Expected 1.0.12e or repentance_plus.`);
            }
            profile = value;
        } else if (arg === "--all") {
            runAll = true;
        } else if (arg.startsWith("-")) {
            throw new Error(`Unknown option: ${arg}`);
        } else {
            files.push(arg);
        }
    }

    if (runAll) {
        const testsDir = path.join(MOD_ROOT, "tests");
        if (fs.existsSync(testsDir)) {
            const entries = fs.readdirSync(testsDir)
                .filter((name) => name !== "mock_isaac.lua"
                    && ((name.startsWith("test_") && name.endsWith(".lua")) || name.endsWith("_spec.lua")))
                .sort();
            for (const entry of entries) {
                files.push(path.join("tests", entry));
            }
        }
    }

    const seen = new Set();
    const dedupedFiles = [];
    for (const file of files) {
        const absKey = path.resolve(MOD_ROOT, file);
        const normKey = process.platform === "win32" ? absKey.toLowerCase() : absKey;
        if (!seen.has(normKey)) {
            seen.add(normKey);
            dedupedFiles.push(file);
        }
    }

    if (dedupedFiles.length === 0) {
        throw new Error("No test files specified. Usage: node tools/test-runner/run_tests.js [--profile 1.0.12e|repentance_plus] <test_file.lua ...|--all>");
    }

    return { profile, files: dedupedFiles };
}

function luaQuote(str) {
    return JSON.stringify(str.replace(/\\/g, "/"));
}

function createLuaState(profile) {
    const L = lauxlib.luaL_newstate();
    lualib.luaL_openlibs(L);

    lua.lua_pushjsfunction(L, (state) => {
        const relPath = to_jsstring(lua.lua_tostring(state, 1));
        if (!relPath) {
            lua.lua_pushnil(state);
            return 1;
        }
        const resolved = path.resolve(MOD_ROOT, relPath);
        const modPrefix = MOD_ROOT.endsWith(path.sep) ? MOD_ROOT : MOD_ROOT + path.sep;
        if (resolved !== MOD_ROOT && !resolved.startsWith(modPrefix)) {
            lua.lua_pushnil(state);
            return 1;
        }
        if (!fs.existsSync(resolved) || !fs.statSync(resolved).isFile()) {
            lua.lua_pushnil(state);
            return 1;
        }
        const content = fs.readFileSync(resolved, "utf8");
        lua.lua_pushstring(state, to_luastring(content));
        return 1;
    });
    lua.lua_setglobal(L, to_luastring("__APEX_READ_FILE"));

    const modRootForward = MOD_ROOT.replace(/\\/g, "/");
    const bootstrap = [
        `package.path = ${luaQuote(`${modRootForward}/?.lua;`)} .. ${luaQuote(`${modRootForward}/?/init.lua;`)} .. package.path`,
        `_G.__APEX_MOD_ROOT = ${luaQuote(modRootForward)}`,
        `_G.__APEX_TEST_PROFILE = ${luaQuote(profile)}`,
    ].join("\n");

    const status = lauxlib.luaL_dostring(L, to_luastring(bootstrap));
    if (status !== lua.LUA_OK) {
        const err = to_jsstring(lua.lua_tostring(L, -1));
        lua.lua_close(L);
        throw new Error(`Lua bootstrap failed: ${err}`);
    }

    return L;
}

function runSpecFile(relOrAbsPath, profile) {
    const fullPath = path.isAbsolute(relOrAbsPath)
        ? relOrAbsPath
        : path.resolve(MOD_ROOT, relOrAbsPath);

    if (!fs.existsSync(fullPath)) {
        return { file: relOrAbsPath, passed: 0, failed: 1, failures: [{ name: "(load)", error: `File not found: ${fullPath}` }] };
    }

    const L = createLuaState(profile);
    try {
        const harness = `
            local spec = dofile(${luaQuote(fullPath)})
            if type(spec) ~= "table" then
                error("Spec file must return a table of test functions")
            end
            local names = {}
            for k, v in pairs(spec) do
                if type(v) == "function" then
                    names[#names + 1] = tostring(k)
                end
            end
            table.sort(names)
            local passed = 0
            local failures = {}
            for _, name in ipairs(names) do
                local ok, err = xpcall(spec[name], function(e)
                    return debug.traceback(tostring(e), 2)
                end)
                if ok then
                    passed = passed + 1
                else
                    failures[#failures + 1] = name .. "\\n" .. tostring(err)
                end
            end
            return passed, #failures, table.concat(failures, "\\n---\\n")
        `;

        const status = lauxlib.luaL_dostring(L, to_luastring(harness));
        if (status !== lua.LUA_OK) {
            const err = to_jsstring(lua.lua_tostring(L, -1));
            return { file: relOrAbsPath, passed: 0, failed: 1, failures: [{ name: "(execute)", error: err }] };
        }

        const passed = lua.lua_tointeger(L, -3);
        const failed = lua.lua_tointeger(L, -2);
        const failText = to_jsstring(lua.lua_tostring(L, -1)) || "";
        const failures = failed > 0
            ? failText.split("\n---\n").map((block) => {
                const idx = block.indexOf("\n");
                return idx >= 0
                    ? { name: block.slice(0, idx), error: block.slice(idx + 1) }
                    : { name: block, error: "" };
            })
            : [];

        return { file: relOrAbsPath, passed, failed, failures };
    } finally {
        lua.lua_close(L);
    }
}

function main() {
    const { profile, files } = parseArgs(process.argv.slice(2));
    let totalPassed = 0;
    let totalFailed = 0;

    console.log(`[ApexRelics test-runner] profile=${profile}`);
    for (const file of files) {
        const result = runSpecFile(file, profile);
        totalPassed += result.passed;
        totalFailed += result.failed;
        const label = result.failed === 0 ? "PASS" : "FAIL";
        console.log(`  [${label}] ${result.file} (${result.passed} passed, ${result.failed} failed)`);
        for (const f of result.failures) {
            console.error(`    x ${f.name}`);
            if (f.error) {
                for (const line of f.error.split("\n")) {
                    console.error(`      ${line}`);
                }
            }
        }
    }

    console.log(`[ApexRelics test-runner] total: ${totalPassed} passed, ${totalFailed} failed`);
    process.exit(totalFailed === 0 ? 0 : 1);
}

main();
