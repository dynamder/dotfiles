## Platform: Windows

### RTK — always prefix (Windows)

RTK is installed here. **Always** prefix supported shell commands with `rtk`:

```bash
rtk git status
rtk log -n 10
rtk diff
rtk cargo test
rtk pytest -q
rtk rg "pattern" .
rtk read <file>
rtk find <glob> <dir>
```

On Windows `rtk ls` needs a native `ls` on PATH — use `rtk tree`,
`rtk find`, or `Get-ChildItem` instead.

### Bash lane via brush (Windows)

Prefer the `bash` tool for search and pipeline work. The bash tool is backed by
brush shell and uutils/coreutils.

**BROKEN under the sandbox — never call these from bash:**
`sed`, `awk`, `gawk`, `diff`. Names resolve to `C:\Program Files\Git\usr\bin\*`
(msys2) and abort on startup. Use instead:

| Don't               | Do                                          |
| ------------------- | ------------------------------------------- |
| `sed -i 's/a/b/' f` | `sd 'a' 'b' f` (Rust, installed)            |
| `diff a b`          | `difft a b` (difftastic); or `rtk git diff` |
| `awk '{print $2}'`  | no native replacement yet — use `jq`/`rtk`  |

**brush behaviour boundaries — write commands that respect these:**

- Paths: use native Windows form (`D:\ws` or `D:/ws`). The msys2 `/d/ws`
  spelling does NOT resolve.
- `cd` into a path outside the workspace can fail with
  `cd: i/o error: 系统找不到指定的文件`. Prefer the tool's `workdir` argument
  over `cd`.
- `$PWD` is a native path with backslashes — quote it before feeding it
  downstream.
- Every `bash` call is a fresh process; no state persists between calls.

If a command is denied by the sandbox, the `bash` tool exposes
`sandbox_permissions` — retry the exact same command once in the same turn with
the narrowest wider mode plus a one-sentence `justification`; the resulting
approval prompt is how the user consents. Never escalate speculatively.

### Browser

Use obscura. Chrome and Edge are blocked by the sandbox.
