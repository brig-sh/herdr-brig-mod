# herdr-brig-mod

Run each coding agent in its own [Brig](https://github.com/brig-sh/brig)
microVM, and manage them all from the [Herdr](https://herdr.dev) desktop app.

![The New Brig sandbox dialog](preview.png)

One key opens a dialog that creates a sandbox for a project, adds it to Herdr
as a machine, and opens a space on it in the project, running the profile's
agent or a shell.
Another key removes a sandbox. The agent reaches only the host folders and
credentials Brig names for it: the project you mount, its guest home, and the
logins you forward.

The app reaches the sandbox through `brig exec`, so the guest has no open port
and `~/.ssh/config` is not touched. This is the Herdr app counterpart of
[herdr-brig](https://github.com/brig-sh/herdr-brig), the plugin for the herdr
terminal app; the two work side by side.

## Requirements

- macOS (Apple Silicon) or Linux with KVM.
- [Brig](https://github.com/brig-sh/brig) with at least one profile:
  `brig agent ls` lists them, in a release with session token refresh (the
  guest asks the broker for a new token when its own expires; version to
  come). Without it, a terminal opened 12 hours after the sandbox's core
  started gets an expired token: see [Limits](#limits).
- The Herdr app, with herdr-core (`hc`) 0.1.22 or later. With herdr-core
  0.1.23 or later, remove any sandbox made before this version of the mods:
  see [Sandboxes made before herdr-core 0.1.23](#sandboxes-made-before-herdr-core-0123).

## What it runs

Before you add it, know that both mods run programs on your computer and read
nothing outside their own folder except what those programs print:

- `brig` (`agent ls --json`, `agent show --json`, `policy ls|attach|check|detach`, `run -d`, `exec` to restart hc's core in a new sandbox, `ls`, `rm`),
- `hc` (`machine ls|add|rm`; `add` copies `hc` into the guest),
- `pgrep`, to wait for a `brig exec` to end before removing a sandbox,
- `setsid` or `perl`, to start a create or remove that outlives the dialog.

Progress of a create or remove is kept in
`~/.local/state/brig-sandbox/<profile>@<name>.status` (or under
`$XDG_STATE_HOME`) until the dialog has shown how it ended.

## Install

1. Copy (or link) the two mod folders into the app's home:

   ```bash
   git clone https://github.com/brig-sh/herdr-brig-mod
   cp -R herdr-brig-mod/mods/brig-new herdr-brig-mod/mods/brig-remove ~/.config/herdr-app/mods/
   ```

   If a name is taken, rename the folder and its `SELF` constant in
   `main.js`. Each mod carries its own copy of the helper, so either works
   alone.

2. Check them:

   ```bash
   herdr-app check ~/.config/herdr-app/mods/brig-new
   herdr-app check ~/.config/herdr-app/mods/brig-remove
   ```

3. Bind the keys. Merge [`keys.json`](keys.json) into the `global` section of
   `~/.config/herdr-app/keys.json`:

   ```json
   "ctrl-b m": "mod.open:brig-new",
   "ctrl-b shift-m": "mod.open:brig-remove"
   ```

   Any other keys work; the actions are `mod.open:brig-new` and
   `mod.open:brig-remove`. Without bindings, open them with
   `herdr-app do mod.open '{"name":"brig-new"}'`.

4. Give the profile you will use its logins, as `brig agent ls` lists under
   "secrets" for it. For a Claude Code profile:

   ```bash
   brig secret import <profile>
   ```

   This copies your Claude Code login from the keychain into Brig's secret
   store. Repeat it when the login expires: Claude Code in the sandbox then
   says "Not logged in". To keep the login on the host instead, choose a
   policy with a broker route (see [Policies](#policies)).

## New sandbox

`ctrl-b m` opens:

| Field | Default | Notes |
| --- | --- | --- |
| Profile | The first listed | Every profile `brig agent ls` lists, except unpublished and graphical (`gui`) ones: any with a shell works. Shown only when there is more than one. |
| Project folder | The focused terminal's folder, or none | Mounted read-write at `/work/<folder name>`. Type one, **Choose…** one, or **None** to mount nothing. |
| Name | The folder's name, or `scratch` | `[a-z0-9-]`, at most 31 characters, and not `t` and a digit, which Herdr reads as a terminal's id. Also the machine's and the space's name. |
| Policy | none | Your policies from `brig policy ls`, bound to this sandbox only. Policies bound to the whole profile apply as well and are listed below. |
| Start | The profile's program | The program the profile names (`binary` in `brig agent show <profile>`), such as `claude` or `codex`, or **shell** for a shell instead. Not shown for a `shell` profile, which always opens a shell. |

The suggested folder is the focused terminal's only when that terminal is on
this computer: a terminal on a sandbox reports whatever folder its guest says.

**Create** (or Enter) runs, in the background:

| Step | Command |
| --- | --- |
| Bind policy | `brig policy attach <policy> <profile> -n <name>`, then `brig policy check` |
| Boot | `brig run -d <profile>@<name> <folder>`, or `--no-project` |
| Add machine | `hc machine add --via '<via>' --name <name> --install`, where `<via>` is `brig -q exec <profile>@<name> -- sh -c` with a `herdr-core server start` before hc's own command (see below) |
| Core environment | `brig -q exec <profile>@<name> -- sh -c 'herdr-core server restart --fresh'` |
| Open space | `space.new` on the machine, in `/work/<folder name>` or `/root` |

About 15 seconds with the image cached. You can close the dialog: the create
keeps going, and opening the dialog again shows where it got to, or opens the
space if it has finished. If a step fails, what was made is removed again and
the dialog says why.

It refuses, before anything is made:

- a name Brig already has a sandbox for, in any state (one made by herdr-brig
  included), or Herdr already has a machine for;
- a policy that cannot apply together with what the profile binds;
- a folder where a guest's writes would become code or configuration your
  computer runs: `/`, your home and anything above it, every top-level dot
  folder in your home and `~/Library`, a folder on `PATH` (in, or holding
  one), the system folders, and the Herdr app's home together with every
  folder a mod runs from, symlinks followed, since the app reloads a changed
  mod at once.

A mounted git checkout is your working copy: the guest can write its `.git`,
including hooks and config that git on your computer runs, as you, at your
next git command there. When the folder holds a `.git` folder, the dialog
says so. Before running git in it again, read what changed with commands
that run nothing: `git config --local --list` and `ls -la .git/hooks`. See
Brig's [security.md](https://github.com/brig-sh/brig/blob/main/docs/security.md#what-the-host-runs-from-the-project).
A linked worktree or submodule is mounted, but git does not work in the
sandbox; the dialog says so.

### Policies

A policy decides what the sandbox may reach, and can route a credential
through Brig's broker so it never enters the guest. See Brig's
[policies.md](https://github.com/brig-sh/brig/blob/main/docs/policies.md) and
the example in [herdr-brig's README](https://github.com/brig-sh/herdr-brig#policies).
Removing the sandbox removes its binding.

## Remove sandbox

`ctrl-b shift-m` lists the machines that are Brig sandboxes made this way. Pick one
and confirm. It runs, in the background:

```bash
hc machine rm <name>
brig rm <profile>@<name>
brig policy detach <each policy> <profile> -n <name>
```

The machine goes first: Herdr reconnects to a machine it knows, and the
reconnect's `brig exec` would boot the sandbox again. The removal then waits
for any `brig exec` still running, watches `brig ls` for 15 s, and removes the
sandbox again if it came back, up to 5 times; after that it gives you the
`brig rm` to run.

`brig rm` deletes the guest home. The mounted project stays.

### Sandboxes made before herdr-core 0.1.23

Brig hands a sandbox its variables, such as `ANTHROPIC_BASE_URL` and the
broker's session token, in the environment of each `brig exec` only. Since
herdr-core 0.1.23, a core that a connection starts takes a clean login
environment instead of the one it was started from, so terminals on the
sandbox lose those variables and Claude Code fails with
`getaddrinfo EAI_AGAIN api.anthropic.com` or says it is not logged in
([#1](https://github.com/brig-sh/herdr-brig-mod/issues/1)).

These mods now add the machine with a `--via` that runs
`herdr-core server start` in the guest first, which keeps the exec's
environment, and restart the core once with `server restart --fresh` after
hc installs itself there, since that install leaves a core with the clean
environment. A machine added by an earlier version still has the plain
`brig -q exec <profile>@<name> -- sh -c`. Its terminals lack Brig's
variables, and `ctrl-b shift-m` no longer lists it. Find and remove each one
by hand, then create it again:

```bash
hc machine ls --json | grep -o '"name":"[^"]*"[^}]*"target":"brig -q exec [^"]*-- sh -c"'
hc machine rm <name>
brig rm <profile>@<name>
brig policy detach <each policy> <profile> -n <name>   # if you bound one
```

`brig policy ls` shows the policies bound to `<profile> -n <name>`. Remove the
machine before the sandbox: Herdr reconnects to a machine it knows, and that
would boot the sandbox again. `brig rm` deletes the guest home; the mounted
project stays.

## Working with a sandbox

Each sandbox is a Herdr machine named after it, and a Brig sandbox
`<profile>@<name>`:

| Location | This computer | Guest |
| --- | --- | --- |
| Project | the folder you chose | `/work/<folder name>` |
| Guest home | `~/.brig/homes/brig-<profile>-<name>` | `/root` |

Open more terminals on it from the sidebar. Run a command in it without the
app: `brig exec <profile>@<name> -- <command>`, or a shell with
`brig sh <profile>@<name>`. `hc` reaches it too: `hc run --on <name> -- <cmd>`.

## Limits

- **No ssh host.** Unlike herdr-brig, this does not add `herdr+<name>` to
  `~/.ssh/config`, so `ssh`/`scp herdr+<name>` work only if herdr-brig's block
  is there. Use `brig exec` or `brig sh`.
- **Session tokens.** The broker's session tokens last 12 hours, and a
  sandbox's terminals inherit the token of the `brig exec` that started its
  core. Claude Code and git over HTTPS do not depend on it: they ask the
  broker for a new token when theirs expires or is refused. Tools that read a
  token only from the environment, such as `gh` (`GH_TOKEN`) and MCP servers,
  get the core's token, and fail with `401 … the session token was refused`
  once it expires. Restart the core to give new terminals a new one:
  `brig -q exec <profile>@<name> -- sh -c '$HOME/.local/bin/herdr-core server restart --fresh'`.
- **Network.** Under a policy with `egress: default: deny`, the guest reaches
  only the hosts and routes the policy names.
- **One app.** Machines live in this app's herdr-core. A sandbox made by
  herdr-brig (the terminal app) is not listed here, and this cannot remove it.

## Tested

2026-11-27, brig v0.6.1, hc 0.1.22, macOS arm64: the `--via` connection,
`hc` install into the guest, a space with Claude Code in `/work/<folder>`, a
create finished by reopening the dialog, and a remove that kept going after
its dialog closed and left `brig ls`, `hc machine ls` and the app clean, with
nothing back after 30 s. See [docs/via-spike.md](docs/via-spike.md).

2026-12-14, brig v0.7.2-dev, hc 0.1.23, macOS arm64: a create and remove
through the helper, a terminal on the machine with the profile's Brig
variables, and a core stopped in the guest started again with them by the
next connection.

## Development

| Path | Contents |
| --- | --- |
| `mods/brig-new/` | The new-sandbox dialog (`main.js`, `names.js`) and the helper `brig-sandbox` |
| `mods/brig-remove/` | The remove dialog and its copy of the helper |
| `script/sync-helper` | Copies the helper from `brig-new` to `brig-remove` |
| `test/` | Helper tests against fake `brig`, `hc` and `pgrep`; name checks under node |

```bash
/bin/bash test/run.sh                  # macOS bash 3.2; also run with bash 5
script/sync-helper                     # after editing mods/brig-new/brig-sandbox
herdr-app check "$PWD/mods/brig-new"
```

Work on a checkout by linking its mod folders into
`~/.config/herdr-app/mods/`; the app reloads them on save. The helper is
usable from a shell too: `mods/brig-new/brig-sandbox` with no arguments prints
its subcommands.

Rules:

- Answers reach `brig` and `hc` as argv, never as shell text. The one shell
  line, the `--via` command, holds only a profile and name checked against
  `^[a-z0-9][a-z0-9-]*$` and `^[a-z0-9][a-z0-9-]{0,30}$`.
- Bash 3.2: no `read -i`, associative arrays or `mapfile`. No `jq`.
- Keep the two helper copies identical; the tests fail otherwise.

## License

Apache License 2.0. See [LICENSE](LICENSE).
