/**
 * dsh-brush-local — a sandbox-consuming shell executor for the DeepSeek Harness
 * whose command interpreter is `brush` (a pure-Rust, bash-compatible shell)
 * instead of POSIX `bash`.
 *
 * TARGET VERSION: the @deepseek-ai/dsh-* 0.2.x family (the running desktop app
 * reports runtimeVersion 0.2.0-rc.2).
 *
 * WHY BRUSH
 * ---------
 * DSH's Windows file sandbox (restricted token + ACL runner) blocks the creation
 * of named sections and named pipes. msys2/Cygwin's fork and signal machinery
 * depends on exactly those, so EVERY Git-for-Windows / msys2 Unix binary dies at
 * startup under the sandbox with:
 *
 *     fatal error - couldn't create signal pipe, Win32 error 5
 *     fatal error - CreateFileMapping S-1-5-..., Win32 error 5
 *
 * `brush` is a native Win32 Rust binary with no msys2 dependency, so it starts
 * and runs normally inside the sandbox, and uutils coreutils
 * (`C:\Program Files\coreutils\bin`) supplies the POSIX tools natively.
 * Measurements: D:\dsh\bash-lane-spec.md
 *
 * STRUCTURE — mirrors the shipped pairing `dsh-pwsh-local` + `dsh-pwsh-sandbox`
 * ---------------------------------------------------------------------------
 *   - {@link BrushLocalExecutor} extends `LocalBashExecutor` and overrides only
 *     the two seam methods a different interpreter needs: `argv(spec)` (the
 *     `bash -c` string domain becomes `brush -c`) and `spawnSpec(...)` (to
 *     prepend the native POSIX toolchain to PATH). Deadlines, output budgets,
 *     spill files, background handles and termination escalation are inherited
 *     from `LocalBashExecutor` untouched — the same shape `PwshLocalExecutor`
 *     uses for its own binary.
 *   - {@link SandboxBrushExecutor} is a call-for-call mirror of
 *     `SandboxPwshExecutor`: it wraps the exact brush argv through
 *     `ctx.sandbox.confine`, reports mode/enforcement/denial facts, and fails
 *     closed with `SandboxUnavailableError` on positive runner-failure evidence.
 *
 * The default export is the confining executor, so mounting this package as a
 * plugin registers a sandboxed `ctx.shell` — the one capability seam the `bash`
 * and `pwsh` tools consume. Because exactly one provider may own that seam, the
 * composition must disable the pwsh executor in the same change.
 *
 * WHAT CHANGED FROM THE 0.1.6-TARGETED VERSION (why it could never work)
 * ---------------------------------------------------------------------
 * The previous revision of this package was written against a 0.1.6
 * `LocalBashExecutor` — `resolve`/`run`/`start`, plus a constructor that called
 * `settings.installSection(ctx, "shell", …)`. Two consequences made it unusable
 * next to a 0.2.x framework:
 *
 *   1. `execute` did not exist on the inherited class, and `execute` is exactly
 *      what the 0.2.x tool layer calls; every command would have failed.
 *   2. Two providers in one context would have collided on the `shell` settings
 *      namespace, so it carried an `allowShellTakeover` flag and two SILENT
 *      stand-down branches. Disabling the incumbent while the replacement
 *      silently declined left zero `ctx.shell` providers, which makes every
 *      shell row fail to activate and `mountPreset` reject the preset — a
 *      harness-wide outage.
 *
 * 0.2.x removed both hazards: nothing installs the `shell` namespace from an
 * executor constructor (the framework resolves `Config`, with `.volatile()`
 * fields updatable at runtime), and the argv seam is a documented subclass hook.
 * This revision therefore keeps NO takeover flag: registering a second provider
 * fails loudly with cordis' duplicate-service error, which is the correct guard.
 *
 * MANIFEST NOTE (the reason this row was once disabled)
 * ----------------------------------------------------
 * `dsh-app-boot`'s profile preflight validates every `@deepseek-ai/dsh`/`dsh-*`
 * peer against the runtime version and sets `disabled` on the whole row when one
 * is incompatible. The first manifest of this revision pinned the peers to an
 * exact version; `workspace:^` is the idiom the checker maps to "the current
 * runtime", so the declaration survives a runtime update instead of silently
 * removing the shell lane from the profile.
 *
 * @module dsh-brush-local
 */

import z from "@deepseek-ai/schemastery";
import { LocalBashExecutor } from "@deepseek-ai/dsh-bash-local";
import { SandboxUnavailableError } from "@deepseek-ai/dsh-sandbox";
import { accessSync, constants, lstatSync, statSync } from "node:fs";
import { join } from "node:path";

/** Resolved when no `brushPath` is configured. */
const DEFAULT_BRUSH_COMMAND = "brush";

/**
 * Default PATH entries the bash lane needs to behave like POSIX. uutils
 * coreutils ships native Rust implementations of grep/find/xargs/tr/cut/sort/…
 * that work inside the sandbox; the msys2 copies later on PATH do not.
 */
const DEFAULT_PATH_PREPEND = ["C:\\Program Files\\coreutils\\bin"];

/** Node-local spawn codes proven to identify executable resolution or permission failure. */
const EXECUTABLE_SPAWN_CODES = new Set(["EACCES", "ENOENT"]);

/**
 * Denial phrases brush itself emits when the OS refuses a file operation.
 *
 * The confinement wrap's signature list is written for the pwsh and bash
 * dialects; brush reports the same ACL rejection as a Win32 error, e.g.
 *
 *     error: failed to redirect to D:\ws\out.txt: 拒绝访问。 (os error 5)
 *
 * Without these the tool layer sees a failed command but no denial fact, so it
 * renders no denial marker and offers no escalation. The operation is still
 * blocked either way — only the evidence would be lost. The generic
 * `os error 5` phrase can also describe a plain ACL rejection on a path no
 * sandbox would have allowed; that is accepted here because the denied fact is
 * advisory rendering, never an authorization decision.
 */
const BRUSH_DENIAL_SIGNATURES = ["拒绝访问", "access is denied", "os error 5"];

/**
 * Probe a candidate executable without following reparse points, so a Windows
 * Store execution alias still counts as spawnable (the same test
 * `dsh-pwsh-local` applies to its own binary).
 * @param candidate - absolute path to test.
 * @returns whether the entry exists as a file or link.
 */
function candidateExists(candidate) {
	try {
		const stat = lstatSync(candidate);
		return stat.isFile() || stat.isSymbolicLink();
	} catch {
		return false;
	}
}

/**
 * Resolve the brush executable this executor spawns.
 * @param configured - an explicit `brushPath` config value, trusted as-is when non-empty.
 * @param env - the environment to probe; defaults to the process environment.
 * @returns the configured path, else the first `brush.exe`/`brush` on PATH, else `brush`.
 */
function resolveBrushPath(configured, env = process.env) {
	if (configured !== undefined && configured !== null && configured.length > 0) return configured;
	for (const name of ["brush.exe", "brush"]) {
		for (const entry of (env.PATH ?? "").split(";")) {
			const trimmed = entry.trim().replace(/^"|"$/g, "");
			if (trimmed.length === 0) continue;
			const candidate = join(trimmed, name);
			if (candidateExists(candidate)) return candidate;
		}
	}
	return DEFAULT_BRUSH_COMMAND;
}

/**
 * Whether a caller-owned working directory can actually be entered. Checked
 * independently so an unusable cwd is never misattributed to the sandbox runner
 * executable.
 * @param path - candidate working directory.
 * @returns whether it is a searchable directory.
 */
function isUsableWorkdir(path) {
	try {
		if (!statSync(path).isDirectory()) return false;
		accessSync(path, constants.X_OK);
		return true;
	} catch {
		return false;
	}
}

/**
 * Merge a prepend list into a `PATH` value, de-duplicated case-insensitively so
 * an entry already present is not repeated. Existing order is preserved after
 * the prepended entries.
 * @param prepend - directories to put first, in order.
 * @param current - the PATH value to extend.
 * @returns the merged PATH value.
 */
function mergePath(prepend, current) {
	const seen = new Set();
	const out = [];
	for (const entry of [...prepend, ...(current ?? "").split(";")]) {
		const trimmed = entry.trim();
		if (trimmed.length === 0) continue;
		const key = trimmed.toLowerCase();
		if (seen.has(key)) continue;
		seen.add(key);
		out.push(trimmed);
	}
	return out.join(";");
}

/**
 * Attribute only Node ENOENT/EACCES failures whose path or syscall identifies
 * argv[0] after independently ruling out the caller-owned cwd. This is a
 * deliberate call-for-call mirror of `dsh-pwsh-sandbox`'s private helper: that
 * package keeps its own copy rather than importing one, and the framework does
 * not promise these helpers across versions. Importing only the error type keeps
 * the cross-package surface minimal.
 * @param error - the original spawn rejection.
 * @param runnerProgram - provider argv[0], the executable that establishes confinement.
 * @param workdir - the caller-owned spawn cwd, checked independently for usability.
 * @returns whether the rejection has executable-specific runner evidence.
 */
function isRunnerSpawnFailure(error, runnerProgram, workdir) {
	if (runnerProgram === undefined || !isUsableWorkdir(workdir)) return false;
	if (typeof error !== "object" || error === null) return false;
	const { code, path, syscall } = error;
	if (typeof code !== "string" || !EXECUTABLE_SPAWN_CODES.has(code)) return false;
	if (typeof syscall !== "string") return false;
	const exactSyscall = `spawn ${runnerProgram}`;
	if (path === undefined) return syscall === exactSyscall;
	if (typeof path !== "string" || path.length === 0 || path !== runnerProgram) return false;
	return syscall === "spawn" || syscall === exactSyscall;
}

/**
 * Match a non-zero exit against case-insensitive stderr signatures.
 * @param exitCode - process exit code; null means signal termination.
 * @param stderr - collected stderr text.
 * @param signatures - substrings identifying the selected backend's dialect.
 * @returns whether this is a non-zero exit whose stderr matches a signature.
 */
function matchesSignature(exitCode, stderr, signatures) {
	if (exitCode === null || exitCode === 0) return false;
	const lowered = stderr.toLowerCase();
	return signatures.some((signature) => lowered.includes(signature.toLowerCase()));
}

/**
 * Classify one settled process against the selected backend's structured
 * runner-failure rules. Each rule requires a nonzero exit, its optional
 * exit-code gate, and a fatal signature on one stderr line after exact
 * informational lines are excluded.
 * @param exitCode - process exit code; null means signal termination.
 * @param stderr - collected stderr text, left unchanged.
 * @param rules - structured runner-failure rules from the active wrap.
 * @returns the first matching fatal line, or undefined when evidence is insufficient.
 */
function classifyRunnerFailure(exitCode, stderr, rules) {
	if (exitCode === null || exitCode === 0) return undefined;
	const lines = stderr.split(/\r?\n/);
	for (const rule of rules) {
		if (rule.allowedExitCodes !== undefined && !rule.allowedExitCodes.includes(exitCode)) continue;
		const informationalLines = new Set((rule.informationalLines ?? []).map((line) => line.toLowerCase()));
		const fatalSignatures = rule.fatalSignatures
			.filter((signature) => signature.trim().length > 0)
			.map((signature) => signature.toLowerCase());
		for (const line of lines) {
			const lowered = line.toLowerCase();
			if (informationalLines.has(lowered)) continue;
			if (fatalSignatures.some((signature) => lowered.includes(signature))) return { detail: line };
		}
	}
	return undefined;
}

/**
 * Whether a settled exit is a confinement denial. Both paths that report
 * `denied` — the foreground result projection and the per-process settled facts
 * the job registry renders — funnel through here so they can never disagree:
 * the wrap's own signatures first, then the brush dialect the wrap does not
 * know about. A zero exit can never be a denial: {@link matchesSignature}
 * returns false before it looks at stderr.
 * @param exitCode - process exit code; null means signal termination.
 * @param stderr - collected stderr text.
 * @param signatures - case-insensitive denial substrings from the active wrap.
 * @returns whether the failed run matches a denial dialect.
 */
function isDenied(exitCode, stderr, signatures) {
	return matchesSignature(exitCode, stderr, signatures) || matchesSignature(exitCode, stderr, BRUSH_DENIAL_SIGNATURES);
}

/**
 * Classify a settled foreground run against the denial dialects.
 * @param result - settled foreground run.
 * @param signatures - case-insensitive denial substrings from the active wrap.
 * @returns whether the failed run matches a denial dialect.
 */
function classifyDenial(result, signatures) {
	return isDenied(result.exitCode, result.stderr.text, signatures);
}

/**
 * A bash-seam executor whose interpreter is `brush` rather than POSIX `bash`.
 *
 * Only two things differ from `LocalBashExecutor`:
 *   - {@link argv} returns the brush invocation instead of the `bash -c` one;
 *   - {@link spawnSpec} prepends the native POSIX toolchain to PATH.
 *
 * Everything else — command defaulting, deadline and cause classification,
 * output caps, spill files, the model-facing stdout/stderr merge, background
 * handle ownership and teardown — is inherited, so this executor keeps every
 * guarantee the `shell` seam documents.
 */
export class BrushLocalExecutor extends LocalBashExecutor {
	/**
	 * The executor's own config: the inherited budgets plus the two
	 * brush-specific fields. Declaring them here (rather than copying values out
	 * of the raw entry) is what makes the framework resolve them, and the
	 * `.volatile()` marker is what lets `settings.yaml` change them at runtime —
	 * the same treatment `dsh-pwsh-local` gives `pwshPath`.
	 */
	static Config = z.object({
		...LocalBashExecutor.Config.dict,
		brushPath: z.string().volatile(),
		pathPrepend: z.array(z.string()).volatile(),
	});

	/** The declared `brushPath` the current resolution came from. */
	declaredBrushPath;

	/** The resolved brush executable. */
	resolvedBrushPath;

	/** The brush executable every command runs through; a changed declared path is re-probed on the next read. */
	get brushPath() {
		const declared = this.config.brushPath.get();
		if (declared !== this.declaredBrushPath) {
			this.resolvedBrushPath = resolveBrushPath(declared);
			this.declaredBrushPath = declared;
		}
		return this.resolvedBrushPath;
	}

	/** PATH entries to put ahead of the inherited PATH, defaulting to the native POSIX toolchain. */
	get pathPrepend() {
		const configured = this.config.pathPrepend.get();
		return configured !== undefined && configured !== null && configured.length > 0
			? configured
			: DEFAULT_PATH_PREPEND;
	}

	constructor(ctx, config) {
		super(ctx, config);
		this.declaredBrushPath = config.brushPath.get();
		this.resolvedBrushPath = resolveBrushPath(this.declaredBrushPath);
	}

	/**
	 * The brush invocation argv for one resolved spec.
	 *
	 * `-c` takes the command as ONE argv element, so brush parses the text and no
	 * shell-quoting layer is interposed — the same string domain `bash -c` uses.
	 * Paths stay in native Win32 form (`D:\ws` or `D:/ws`); the msys2 `/d/ws`
	 * spelling does not resolve on this platform.
	 * @param spec - the resolved execution spec.
	 * @returns the exact argv to hand to the subprocess service.
	 */
	argv(spec) {
		return [this.brushPath, "-c", spec.command];
	}

	/**
	 * Run the resolved spec through brush. This override is the whole point of
	 * the package: the base implementation hardcodes `bash -c`.
	 * @param spec - a resolved spec from {@link LocalBashExecutor.resolve}.
	 * @returns the live execution handle.
	 */
	async execute(spec) {
		return this.executeArgv(spec, this.argv(spec));
	}

	/**
	 * Map one resolved spec and the brush argv onto a subprocess spawn, with the
	 * POSIX toolchain prepended to PATH so `grep`, `find`, `sort`, `uniq`, … resolve
	 * to the native uutils builds rather than to the msys2 ones that cannot start
	 * under the sandbox.
	 * @param spec - the resolved execution spec.
	 * @param argv - the exact argv for this spawn.
	 * @param stdoutMaxBytes - the per-stream stdout budget.
	 * @param signal - the execution cancellation signal.
	 * @returns the fully-specified subprocess spawn request.
	 */
	spawnSpec(spec, argv, stdoutMaxBytes, signal) {
		const base = super.spawnSpec(spec, argv, stdoutMaxBytes, signal);
		const current = base.env?.PATH ?? process.env.PATH ?? "";
		return {
			...base,
			env: {
				...base.env,
				PATH: mergePath(this.pathPrepend, current),
			},
		};
	}
}

/**
 * Sandbox-consuming brush executor — the brush sibling of `SandboxPwshExecutor`
 * and a deliberate call-for-call mirror of it, so the two share one
 * classification dialect.
 *
 * It wraps the exact brush argv through `ctx.sandbox` (which on Windows resolves
 * to the ACL restricted-token runner chain), inherits the local process
 * mechanics, and reports the selected mode, enforcement and denial facts.
 * Positive runner-executable evidence identifies a broken confinement runner:
 * foreground calls throw `SANDBOX_UNAVAILABLE`, while background processes carry
 * `runnerFailed`. The tool layer owns the escalation approval flow; this
 * executor reports the sandbox facts the tool renders.
 *
 * Registers as `ctx.shell`. Because the seam admits exactly one provider, the
 * composition must disable `pwsh-sandbox` in the same change that mounts this —
 * and mounting both must fail loudly rather than silently.
 */
export class SandboxBrushExecutor extends BrushLocalExecutor {
	static inject = ["subprocess", "sandbox", "sandboxPolicy"];

	/** The deployment default sandbox mode, retained as the capability fact the tool layer reads. */
	mode;

	/**
	 * Per-process confinement facts retained until settlement. Providers may vary
	 * enforcement and diagnostic dialect between overlapping calls, so a shared
	 * latest-wrap value would classify a process against the wrong facts.
	 * Unconfined processes have no entry.
	 */
	processFacts = new Map();

	constructor(ctx, config) {
		super(ctx, config);
		this.mode = ctx.sandboxPolicy.defaultMode;
	}

	/** The configured default mode — the capability fact the tool layer reads. */
	get sandboxMode() {
		return this.mode;
	}

	/**
	 * Stamp a complete per-call policy onto the spec. Tool calls supply the calling
	 * session's resolved mode and root; lower-level callers fall back to the
	 * deployment policy.
	 * @param request - the caller's request.
	 * @returns the fully-specified spec.
	 */
	resolve(request) {
		return {
			...super.resolve(request),
			sandboxPolicy: request.sandboxPolicy ?? this.ctx.sandboxPolicy.resolve(),
		};
	}

	/**
	 * Execute under the resolved sandbox policy. Full access short-circuits the
	 * runner; every other mode confines the exact brush argv first.
	 * @param spec - a resolved spec from {@link resolve}.
	 * @returns the prepared handle.
	 */
	async execute(spec) {
		const policy = spec.sandboxPolicy;
		const { mode } = policy;
		if (mode === "danger-full-access") {
			return SandboxBrushExecutor.decorateResult(await super.execute(spec), (result) => ({
				...result,
				sandbox: { mode, denied: false },
			}));
		}
		let confined;
		const ex = await this.executeArgv(
			spec,
			async (signal) => {
				const prepared = await this.confine(spec, { ...policy, mode }, signal);
				signal.throwIfAborted();
				confined = prepared;
				return prepared.argv;
			},
			(process) => {
				const facts = confined;
				this.processFacts.set(process, {
					mode,
					enforcement: facts.enforcement,
					denialSignatures: facts.denialSignatures,
					runnerFailureRules: facts.runnerFailureRules,
					runnerProgram: facts.argv[0],
					workdir: spec.workdir,
				});
			},
		);
		return SandboxBrushExecutor.decorateResult(
			ex,
			(result) => {
				if (confined === undefined) return { ...result, sandbox: { mode, denied: false } };
				const { enforcement, denialSignatures, runnerFailureRules } = confined;
				const runnerFailure = classifyRunnerFailure(result.exitCode, result.stderr.text, runnerFailureRules);
				if (runnerFailure !== undefined) throw new SandboxUnavailableError(mode, runnerFailure.detail);
				return {
					...result,
					sandbox: { mode, denied: classifyDenial(result, denialSignatures), enforcement },
				};
			},
			(error) => {
				if (spec.signal?.aborted === true) spec.signal.throwIfAborted();
				if (confined !== undefined && isRunnerSpawnFailure(error, confined.argv[0], spec.workdir)) {
					throw new SandboxUnavailableError(mode, String(error));
				}
				throw error;
			},
		);
	}

	/**
	 * Decorate the handle's foreground projection in place, memoized once. The
	 * handle keeps its identity (never wrapped in a second object) because the
	 * per-process facts and `onProcessDone` key on the exact instance.
	 * @param ex - the live handle from `executeArgv`.
	 * @param map - maps a settled result.
	 * @param mapError - maps a settlement rejection.
	 * @returns the same handle, with `result()` decorated.
	 */
	static decorateResult(ex, map, mapError) {
		const base = ex.result.bind(ex);
		let decorated;
		ex.result = () => {
			decorated ??= base().then(map, mapError);
			return decorated;
		};
		return ex;
	}

	/**
	 * Stamp per-process sandbox facts before `done` settles. Full-access processes
	 * have no facts; signal deaths are not denials.
	 * @param proc - the settled process handle.
	 * @param stderr - the process's retained stderr tail.
	 * @param providerRejected - whether the subprocess promise rejected without an outcome.
	 * @param providerError - the provider rejection reason.
	 */
	onProcessDone(proc, stderr, providerRejected, providerError) {
		const facts = this.processFacts.get(proc);
		if (facts !== undefined) {
			this.processFacts.delete(proc);
			const runnerFailed = providerRejected
				? isRunnerSpawnFailure(providerError, facts.runnerProgram, facts.workdir)
				: classifyRunnerFailure(proc.exitCode, stderr, facts.runnerFailureRules) !== undefined;
			proc.sandbox = {
				mode: facts.mode,
				denied: !runnerFailed && isDenied(proc.exitCode, stderr, facts.denialSignatures),
				enforcement: facts.enforcement,
				...(runnerFailed ? { runnerFailed } : {}),
			};
		}
		super.onProcessDone(proc, stderr, providerRejected, providerError);
	}

	/**
	 * Wrap one brush invocation via the `ctx.sandbox` provider. Provider errors
	 * propagate unchanged; the returned argv is handed directly to the local
	 * executor's subprocess path.
	 * @param spec - resolved execution spec whose brush argv is confined.
	 * @param policy - resolved confined execution policy.
	 * @param signal - cancellation of confinement preparation.
	 * @returns the provider's exact argv and settlement-classification facts.
	 */
	confine(spec, policy, signal) {
		return this.ctx.sandbox.confine(this.argv(spec), policy, signal);
	}
}

export { DEFAULT_BRUSH_COMMAND, DEFAULT_PATH_PREPEND, classifyDenial, classifyRunnerFailure, isDenied, isRunnerSpawnFailure, isUsableWorkdir, matchesSignature, mergePath, resolveBrushPath };
export default SandboxBrushExecutor;
