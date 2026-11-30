# herdr-brig-mod

Run each coding agent in its own [Brig](https://github.com/brig-sh/brig)
microVM, and manage them all from the [Herdr](https://herdr.dev) desktop app.

One key opens a dialog that creates a sandbox for a project, adds it to Herdr
as a machine, and opens a space on it in the project, running the profile's
agent or a shell. For a project with a
[Brigfile](https://github.com/brig-sh/brig/blob/main/docs/brigfile.md), it
offers the project's targets instead, and boots one once you approve its plan.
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
  `brig agent ls` lists them. Brigfile targets need a Brig whose `brig sh`
  takes `--target` ([brig#720](https://github.com/brig-sh/brig/issues/720));
  with an older one, the dialog says so and offers the profiles.
- The Herdr app, with herdr-core (`hc`) 0.1.22 or later.

## What it runs

Before you add it, know that both mods run programs on your computer and read
nothing outside their own folder except what those programs print:

- `brig` (`agent ls --json`, `agent show --json`, `policy ls|attach|check|detach`, `run -d`, `ls`, `rm`;
  for a Brigfile, `sh --help`, `target ls`, `plan --target` and `run`/`rm --target`),
- `hc` (`machine ls|add|rm`; `add` copies `hc` into the guest),
- `pgrep`, to wait for a `brig exec` to end before removing a sandbox,
- `setsid` or `perl`, to start a create or remove that outlives the dialog.

Progress of a create or remove is kept in
`~/.local/state/brig-sandbox/<profile>@<name>.status`, or
`+target@<name>.status` for a session of a target (under `$XDG_STATE_HOME`
when it's set), until the dialog has shown how it ended.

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
| Add machine | `hc machine add --via 'brig -q exec <profile>@<name> -- sh -c' --name <name> --install` |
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

### A project with a Brigfile

When the folder has a `Brigfile` at its top, the dialog lists its targets
(`brig target ls`), the default one first, instead of the profile and policy
rows. A **Use** row switches back to the profile form.

| Field | Default | Notes |
| --- | --- | --- |
| Target | The Brigfile's default target | The target sets the profile, policies and size. |
| Name | The folder's name | The session of the target, and the machine's and the space's name. |

**Review plan** (or Enter) asks Brig for the plan of that session and boots
nothing: it runs `brig run --target` with a digest that can't match, which
shows the plan and names the digest of the approval. The dialog shows the
plan as `brig run --target` does when it asks, and a **Start** row: the
program the target's profile starts, with the target's arguments (such as
`bash scripts/dev.sh`), or **shell**. Read the
plan: the Brigfile and the files it names belong to the repository, and the
sandbox can change them. Enter doesn't approve; **Approve and create** does,
and runs:

| Step | Command |
| --- | --- |
| Boot | `brig run -d --target <target> --session <name> -f <folder>/Brigfile --json --approve <digest>` |
| Add machine | `hc machine add --via 'brig -q exec --target <target> --session <name> -f <folder>/Brigfile -- sh -c' --name <name> --install` |
| Open space | `space.new` on the machine, in `/work/<folder name>`, running the program or a shell |

Brig boots only the plan you read: if the Brigfile or a file it names changes
in between, the digest no longer matches, nothing boots, and the dialog asks
you to review the plan again. Brig stores the approval, and
`brig rm --target` deletes it with the session.

Unlike a profile's sandbox, `brig exec --target` never boots a stopped
session. After the session stops (for example after a restart), the machine
can't connect until you start the session again with
`brig run --target <target> --session <name> -f <folder>/Brigfile`.

A target's folder path goes on the `--via` line, so it must hold only
letters, digits, `.`, `_`, `-` and `/`.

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

For a session of a Brigfile target, the list shows the target, the session
and the project, and the removal runs `hc machine rm <name>`, then
`brig rm --target <target> --session <name> -f <folder>/Brigfile`, which also
deletes the approval.

The machine goes first: Herdr reconnects to a machine it knows, and the
reconnect's `brig exec` would boot the sandbox again. The removal then waits
for any `brig exec` still running, watches `brig ls` for 15 s, and removes the
sandbox again if it came back, up to 5 times; after that it gives you the
`brig rm` to run.

`brig rm` deletes the guest home. The mounted project stays.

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
- **Session tokens.** Each connection is a new `brig exec` with a new session
  token. A terminal keeps the token it started with. After a broker restart,
  a running agent gets `401 … the session token was refused`; start it again
  in a new terminal.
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
  `^[a-z0-9][a-z0-9-]*$` and `^[a-z0-9][a-z0-9-]{0,30}$`, and for a target,
  its name (`^[a-z0-9][a-z0-9._-]*$`) and a Brigfile path of plain characters.
- Bash 3.2: no `read -i`, associative arrays or `mapfile`. No `jq`.
- Keep the two helper copies identical; the tests fail otherwise.

## License

Apache License 2.0. See [LICENSE](LICENSE).
