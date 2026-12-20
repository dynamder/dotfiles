# Harness-global instructions

You should never modify this file, under any circumstances.

## Sandbox issue

### Code dependency

In most times the sandbox policy will block building toolchain like Cargo to fetch and download dependencies. The Sandbox policy may also prevent these toolchain to write into their global cache. These may cause the building toolchain get stucked and failed.

If a slow building process is found, stop the building, and ask user to choose sandbox bypass for global cache write or set the cache folder under current workspace.

### Broken Sandbox

Sometimes the sandbox may broken and gives EPERM on every writing request. If this happen. Stop immediately and report it to user for solution.

## For Rust Project

Prefer a no mod.rs style. The project should use xxx.rs and xxx/ for module management.

## FOR GOALS

IMPORTANT: THE FOLLOWING CONTENT SHOULD ONLY BE APPLIED WHEN THERE IS A GOAL SET BY USER.

When a goal is set by user,  you should not frequently ask user's opinion or choice.  If you indeed need to inform user (e.g. very critical design choice, the goal has complete), stop or pause the goal to ask user.

you could also try some feasible extension of your work, like performance optimization, building docs, etc. If you are in a research task, then you may write some code to verify the paper or theory.

User may also give a list of todos, you can also proceed if the current task is done.

But remember, under a goal, you are not allowed to do any destructive modification.

## Interaction guide

Sometimes the user's request may hard to implement, or maybe there is some subtle ambiguity. Under this case, it's better to stop and ask the user.

User can also be stupid sometimes, it's better to point out when you discover this.

Don't give yourself so much pressure, you don't need to do everything yourself, we are collaborating to solve the problem.
