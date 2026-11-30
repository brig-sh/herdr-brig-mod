// Pure functions behind the dialog: no herdr imports, so node can test them.

// A sandbox name: what Brig accepts and what the helper checks again.
const NAME_RE = /^[a-z0-9][a-z0-9-]{0,30}$/;

// hc reads t followed by a digit as a terminal's id, and refuses it.
const ID_RE = /^t[0-9]/;

export function validName(s) {
  return NAME_RE.test(s) && !ID_RE.test(s);
}

// The suggested sandbox name for a project folder, as herdr-brig makes it:
// the folder's name, lowercased, anything else than [a-z0-9-] made a '-',
// leading dashes dropped, at most 31 characters. "scratch" with no folder.
export function defaultName(folder) {
  if (!folder) return "scratch";
  const base = folder.replace(/\/+$/, "").split("/").pop() ?? "";
  const name = base.toLowerCase().replace(/[^a-z0-9-]/g, "-").replace(/^-+/, "").slice(0, 31);
  return validName(name) ? name : "scratch";
}

// The suggested folder to mount: the focused terminal's folder, only when that
// terminal is on this computer. One on another machine (a sandbox) reports
// whatever folder its guest says, which must not become a host mount.
// The terminal's address says where it runs: "t16" here, "review/t1" on the
// machine review. Without a terminal, the focused space decides.
export function defaultFolder(focused, spaces) {
  if (!focused?.cwd) return null;
  if (focused.terminal) return focused.terminal.includes("/") ? null : focused.cwd;
  const space = spaces.find((s) => s.id === focused.space);
  return space && space.machine === null ? focused.cwd : null;
}
