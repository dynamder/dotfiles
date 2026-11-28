/**
 * Offline smoke test for dsh-brush-local: instantiate the executor against a
 * mock Cordis context and assert the parts that would otherwise only fail after
 * a DSH restart — the Service base construction, the settings-section install,
 * Config decoding, resolve(), the brush argv, and the PATH merge.
 *
 * Run: node --input-type=module test/smoke.mjs
 */

import assert from "node:assert/strict";
import { SandboxBrushExecutor, BrushLocalExecutor, mergePath, apply } from "dsh-brush-local";

/**
 * A chainable no-op Proxy for the parts of the Cordis context this plugin never
 * inspects but whose construction the Service base still touches.
 */
function noopProxy() {
	const fn = () => noopProxy();
	return new Proxy(fn, {
		get: (_t, prop) => {
			if (prop === Symbol.toPrimitive || prop === "toString") return () => "[noop]";
			return noopProxy();
		},
		apply: () => noopProxy(),
	});
}

/**
 * Minimal stand-in for the Cordis context surface this plugin touches.
 * `inject` always invokes the callback so the settings path is exercised.
 */
function mockCtx({ defaultMode = "read-only", workspaceRoot = "D:\\dsh" } = {}) {
	const calls = { installSection: [], effect: 0, plugin: [] };
	const ctx = {
		subprocess: { spawn: () => { throw new Error("spawn not exercised in smoke test"); } },
		sandbox: {
			confine: async (argv) => ({
				argv,
				enforcement: "full",
				denialSignatures: ["access is denied"],
				runnerFailureRules: [],
			}),
		},
		sandboxPolicy: {
			defaultMode,
			workspaceRoot,
			resolve: () => ({ mode: defaultMode, workspaceRoot }),
		},
		settings: {
			installSection(owner, ns, schema, entry, hooks) {
				calls.installSection.push({ ns, entry, schema });
				// Mirror the real service: the source is wired synchronously and the
				// base entry is what the resolved section returns.
				hooks.setSource(() => entry);
				hooks.onChange();
			},
		},
		inject(names, cb) {
			if (names.includes("settings")) cb(ctx);
		},
		effect: () => {
			calls.effect += 1;
		},
		// A real context returns undefined for an unregistered service; returning a
		// truthy stand-in here would trip the duplicate-provider guard.
		get: (name) => (name === "shell" ? undefined : noopProxy()),
		plugin(plugin, cfg) {
			calls.plugin.push({ plugin, cfg });
		},
		reflect: noopProxy(),
		__calls: calls,
	};
	return ctx;
}

const config = {
	cwd: "D:\\dsh",
	timeoutMs: 120000,
	maxTimeoutMs: 600000,
	maxOutputBytes: 64000,
	maxSpillBytes: 64 * 1024 * 1024,
	graceMs: 3000,
	brushPath: "C:\\Users\\atomt\\.cargo\\bin\\brush.exe",
	pathPrepend: ["C:\\Program Files\\coreutils\\bin"],
	allowShellTakeover: true,
};

const ctx = mockCtx();
const executor = new SandboxBrushExecutor(ctx, config);

assert.equal(executor.sandboxMode, "read-only", "sandboxMode must surface the deployment default");
assert.equal(executor.resolvedBrushPath, config.brushPath, "configured brushPath must win");
// The base LocalBashExecutor registers the one `shell` namespace; this plugin must
// NOT register a second one (a duplicate registration fails the settings service).
assert.equal(ctx.__calls.installSection.length, 1, "the shell settings section must be installed exactly once");
assert.equal(ctx.__calls.installSection[0].ns, "shell", "the section namespace must be the capability's");
assert.equal(
	ctx.__calls.installSection[0].entry.brushPath,
	config.brushPath,
	"the composition entry carrying brushPath must be the registered base",
);
// Settings registration re-runs the schema over the composition entry, which
// strips brushPath/pathPrepend; the plugin must not depend on `this.config` for them.
assert.equal(
	executor.resolvedPathPrepend[0],
	"C:\\Program Files\\coreutils\\bin",
	"pathPrepend must be captured at construction, not read back from the settings section",
);

// --- the apply() gate: the ONLY place the takeover decision may be made ---

// No opt-in: completely inert, nothing mounted, nothing registered.
const inertCtx = mockCtx();
const inertResult = apply(inertCtx, { ...config, allowShellTakeover: false });
assert.equal(inertCtx.__calls.plugin.length, 0, "without the opt-in nothing may be mounted");
assert.equal(inertResult, undefined, "an inert apply must mount nothing");

// Opted in but the seam is already taken: stand down, never register a duplicate.
// A duplicate ctx.shell registration throws and can abort the boot, so this path
// must be impossible to reach.
const takenCtx = mockCtx();
takenCtx.get = (name) => (name === "shell" ? { owner: "pwsh-sandbox" } : undefined);
apply(takenCtx, config);
assert.equal(takenCtx.__calls.plugin.length, 0, "a taken seam must make apply stand down");

// Opted in and the seam is free: mount the executor.
const freeCtx = mockCtx();
freeCtx.plugin = (plugin, cfg) => {
	freeCtx.__calls.plugin.push({ plugin, cfg });
};
apply(freeCtx, config);
assert.equal(freeCtx.__calls.plugin.length, 1, "with a free seam and the opt-in, the executor must mount");
assert.equal(freeCtx.__calls.plugin[0].plugin, SandboxBrushExecutor, "the mounted plugin must be the executor");

const spec = executor.resolve({ command: "echo hi" });
assert.equal(spec.command, "echo hi");
assert.equal(spec.workdir, "D:\\dsh", "workdir must default to config.cwd");
assert.equal(spec.timeoutMs, 120000, "timeoutMs must come from config");
assert.equal(spec.sandboxPolicy.mode, "read-only", "resolve must stamp a per-call policy");

assert.deepEqual(
	executor.argv(spec),
	[config.brushPath, "-c", "echo hi"],
	"argv must be brush -c <command>",
);

const env = executor.spawnEnv({ env: undefined, dshEnv: undefined });
const pathEntries = env.PATH.split(";");
assert.equal(pathEntries[0], "C:\\Program Files\\coreutils\\bin", "coreutils must head PATH");
assert.equal(
	pathEntries.filter((p) => p.toLowerCase() === "c:\\program files\\coreutils\\bin").length,
	1,
	"coreutils must not be duplicated when already present",
);

const clamped = executor.resolve({ command: "x", timeoutMs: 10 ** 9 });
assert.equal(clamped.timeoutMs, 600000, "per-call timeout must clamp to maxTimeoutMs");

// The confinement wrap must be reachable and hand back the brush argv unchanged.
const confined = await executor.confine(spec, { mode: "read-only", workspaceRoot: "D:\\dsh" });
assert.deepEqual(confined.argv, executor.argv(spec), "confine must receive the brush argv");

// Full-access mode must not confine at all.
const full = new SandboxBrushExecutor(mockCtx({ defaultMode: "danger-full-access" }), config);
assert.equal(full.sandboxMode, "danger-full-access");

// The unconfined base class must still work if mounted instead.
const base = new BrushLocalExecutor(mockCtx(), config);
assert.equal(base.argv(spec)[0], config.brushPath, "the local executor must use brush too");
assert.equal(base.sandboxMode, undefined, "the local executor must not advertise a sandbox mode");

// An omitted pathPrepend arrives from the schema as [] and must still fall back
// to the default coreutils entry rather than disabling the prepend.
const noPrepend = new BrushLocalExecutor(mockCtx(), { ...config, pathPrepend: [] });
const noPrependPath = noPrepend.spawnEnv({ env: undefined, dshEnv: undefined }).PATH;
assert.equal(
	noPrependPath.split(";")[0],
	"C:\\Program Files\\coreutils\\bin",
	"an empty pathPrepend must fall back to the default coreutils entry",
);

// PATH merge must preserve the caller's own entries after the prepended ones.
const merged = mergePath(["C:\\a"], "C:\\b;C:\\a;C:\\c");
assert.equal(merged, "C:\\a;C:\\b;C:\\c", "mergePath must prepend, dedupe, and preserve order");

console.log("dsh-brush-local smoke test: OK");
console.log("  resolved brush :", executor.resolvedBrushPath);
console.log("  argv           :", JSON.stringify(executor.argv(spec)));
console.log("  PATH head      :", pathEntries.slice(0, 2).join(" | "));
console.log("  sandboxMode    :", executor.sandboxMode);
