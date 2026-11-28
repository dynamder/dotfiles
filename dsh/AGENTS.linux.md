## Platform: Linux

### Shell

The bash tool is a real Linux bash, confined by the shipped `dsh-bash-sandbox`
provider. `sed`, `awk`, `grep`, `diff` and normal POSIX pipelines work; there is
no brush/msys2 lane and no native-Windows path spelling to worry about. Use
`workdir` instead of `cd` anyway, because each call is a fresh process.

### RTK

`rtk` is optional on this machine. Use it only if `command -v rtk` succeeds;
otherwise run the raw command. Never fail a task because RTK is absent.

### Browser

Use obscura when the skill is installed (it keeps rendering deterministic);
Chromium/Chrome is usable under the Linux sandbox when obscura is unavailable.
