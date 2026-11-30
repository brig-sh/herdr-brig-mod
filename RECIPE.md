# Brig sandboxes

Two dialogs that put each coding agent in its own Brig microVM. **New Brig
sandbox** asks for a project folder, a name, a policy and whether to start
Claude Code, then boots the sandbox, adds it as a machine and opens a space on
it in the project. **Remove Brig sandbox** lists those sandboxes and removes
one, machine first.

![Brig sandboxes](preview.png)

## What you see

**New Brig sandbox**: a dialog 560px wide on the `popover` color, 16px padding,
12px gaps, 13px text. A 15px semibold title. Then rows, each a 110px `muted`
label and its control:

- *Profile*: chips, one per runnable Brig profile (`brig agent ls --json`);
  only when there are several. The chosen chip has an `accent` border and the
  `selected` background; the others a `border` outline and `muted` text.
- *Project folder*: a 30px text input (`input` border, `background` fill),
  then **Choose…** and **None** outline buttons. Under it, an 11.5px line:
  `blocked` for a refusal, `working` for a git checkout (its `.git` is
  writable from the sandbox) or a linked worktree note, `dim` for
  "Mounted read-write at /work/<name>".
- *Name*: a text input. An invalid or taken name shows its reason under it in
  `blocked`.
- *Policy*: chips, "none" first, then every policy not bound to the whole
  profile; a `dim` line lists the bound ones.
- *Start*: two chips, the profile's program (its `binary`, from
  `agent <profile>`, chosen by default) and "shell". Hidden for a profile of
  `kind: shell`, which always opens a shell. Changing the profile resets it.
- With a folder whose top holds a `Brigfile` (and a Brig whose `brig sh`
  takes `--target`): a *Use* row, chips "Brigfile target" (chosen) and
  "profile"; then *Target* chips, the default first and marked
  "(default)", in place of *Profile*, *Policy* and *Start*. A `dim` line says
  the target sets the profile, policies and size. The button reads
  **Review plan**. With an older Brig, a `working` line says to update it.
- Review (a target): a `muted` sentence that the session asks to run as
  shown, then the plan in a 280px scroll box (`border` outline, `background`
  fill, Menlo 11px, one line per row), a *Start* row (the profile's program
  and the target's arguments, or "shell"), and **Back** and
  **Approve and create**. Enter does nothing there.
- A footer: "↵ create · esc close" in 11px `dim` on the left, a **Create**
  button (`solid` fill, `solid_foreground` text; `raised`/`dim` when
  disabled) on the right.

While it works: a braille spinner in `accent` and the step ("Booting
claude-code@api", "Adding machine api", "Opening a space on api"), and a `dim` line
saying it keeps going if the dialog closes.

**Remove Brig sandbox**: 480px wide, same look. A list of 36px rows, machine
name on the left and `<profile>@<name>` in 11.5px `dim` on the right; the chosen
row `selected`. Confirming shows "Remove claude-code@api?", what it deletes in
`muted`, and **Back** / **Remove** (`blocked` fill) buttons.

## How it behaves

- Keys (`keys.json`): `ctrl-b m` opens New, `ctrl-b shift-m` opens Remove.
- New: the folder starts as the focused terminal's, only when that terminal's
  space is on this computer (`machine` null) and the helper accepts it; else
  none. The name follows the folder (lowercased, other characters made `-`,
  31 max, `scratch` without a folder) until typed over. Create stays disabled
  while the folder is being checked, is refused, or the name is invalid or
  already a machine. Enter creates.
- Create runs detached. The dialog polls once a second. On success it waits
  (up to 30 s) for the machine to show as `ready` in `machines()`, runs
  `space.new {name, machine, folder, argv: [<binary>]}` (no `argv` for a
  shell), toasts "Sandbox
  <name> is running" and closes. On failure it shows the reason and keeps the form.
- Closing either dialog does not stop its job. Reopening shows the job's
  progress, or finishes it (opens the space; toasts the removal).
- Remove: ↑↓ and Enter pick, Enter confirms, ← goes back; Esc closes.

## Built from

- Two mods, `brig-new` and `brig-remove`, each `place: "none"` with an
  `overlay: {kind: "dialog"}` in `mod.json`, opened with `mod.open`.
- Each runs its own copy of a bash helper, `brig-sandbox`, as
  `exec("/bin/bash", [appHome()/mods/<self>/brig-sandbox, ...args])`.
  Subcommands: `profiles`, `policies <profile>` (`name\tbound`), `agent <profile>`
  (`binary`, then `kind`),
  `check-dir <dir>` (physical path, then `worktree` or `git`), `targets <dir>`
  (`name\t1` for the default, first, then `name\t0`; nothing without a
  Brigfile), `target-plan <dir> <target> <name>` (digest, sandbox, binary,
  kind, the plan as one line of JSON, then the plan text), `list`
  (`machine\tref\tlabel`), `start create <profile> <name> <dir|-> [<policy>]`,
  `start create-target <dir> <target> <name> <digest> <argv-json|->`,
  `start remove <ref> <machine>`, `progress [<ref>]`, `ack <ref>`. A
  target's session is the job `+target@<name>`.
- `start` validates, then starts the job under `setsid` (or perl's) and
  returns. The job writes `job\t<kind>`, then `step\t…` lines and ends with
  `done\t<machine>\t<folder>` (a target's adds `\t<argv-json|->`), `removed` or `error\t<reason>`, in
  `$XDG_STATE_HOME/brig-sandbox/<ref>.status`.
- Create: `brig policy attach` + `brig policy check`, `brig run -d`,
  `hc machine add --via 'brig -q exec <ref> -- sh -c' --name <name> --install`.
  A target: `brig run -d --target <t> --session <name> -f <dir>/Brigfile --json --approve <digest>`,
  `hc machine add --via 'brig -q exec --target <t> --session <name> -f <dir>/Brigfile -- sh -c'`;
  the plan comes from the same `brig run` line with an all-zero digest, which
  exits 8, prints the plan on stderr and names the real digest.
  Remove: `hc machine rm`, then `brig rm` with a wait for `brig exec`
  processes and a 15 s watch of `brig ls`, up to 5 times, then
  `brig policy detach`.
- `herdr` functions: `exec`, `hc`, `run("space.new")`, `notify`,
  `closeOverlay`, `focused`, `spaces`, `machines`, `pickFolder`, `appHome`,
  `home`, `theme`, `checking`.

## Watch out

- Do not pass `--temp` to `hc machine add`: the app leaves temp machines out.
- `space.new` on a machine added a moment ago is refused; wait for
  `machines()` to list it `ready`.
- `mod.open` takes no props, so new and remove are two mods; give each its
  own copy of the helper and never a path into the other's folder.
- The folder check must refuse the app's home and every folder a mod runs
  from (follow symlinks in `mods/`, files and dangling links too), or a guest
  could write mod code the app reloads on the host.
- `InputState.set_value` may raise `change`: ignore a change equal to what
  the code just set, or the name stops following the folder.
- Guard `init` with `checking()` so `herdr-app check` never runs Brig.
- `hc` refuses a machine name that starts with `t` and a digit (a terminal's
  id).
- `brig exec --target` never boots a session: a stopped one can't connect.
- Never approve for the user: the dialog shows Brig's plan and boots only
  on a click on **Approve and create**, with the digest that plan named.
- Claude Code says "Not logged in" when the `claude-credentials` secret has
  expired: `brig secret import <profile>`.

## Done when

- `herdr-app check` passes for both mods.
- The helper tests pass under macOS `/bin/bash` and bash 5.
- New with a project: a space on the new machine in `/work/<folder>` with
  the profile's program running (or a shell, when chosen), within about 20 s.
- New, closed mid-create, reopened: the space opens.
- A name Brig already has, or `~/.ssh` as the folder, is refused before
  anything is booted.
- Remove: `brig ls`, `hc machine ls` and the app's spaces no longer show it,
  and it does not come back within 30 s.
