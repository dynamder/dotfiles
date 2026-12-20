### Bash lane via brush (Windows)

Prefer the `bash` tool for search and pipeline work. The bash tool is backed by
brush shell and uutils/coreutils.

**BROKEN under the sandbox — never call these from bash:**
`awk`, `gawk`, Names resolve to `C:\Program Files\Git\usr\bin\*`
(msys2) and abort on startup. Use instead:
The `sed`, `diff` is aliased to windows alternative `sd` and `difft`.

| Don't               | Do                                          |
| ------------------- | ------------------------------------------- |
| `sed -i 's/a/b/' f` | `sd 'a' 'b' f` (Rust, installed)            |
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

Direct heredoc may fill up the windows pipe buffer, or spawn subprocess cause stdin deadlock, or the CRLF delimiters mismatch. So avoid direct heredoc.
Ensure all .sh file use LF ending rather than CRLF.

### Browser

Use obscura. Chrome and Edge are blocked by the sandbox.
