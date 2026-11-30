// New Brig sandbox: the questions herdr-brig asks in a popup, as a dialog.
// Boots a Brig microVM sandbox for a project, adds it as a machine reached
// through `brig exec`, and opens a space on it in the project, running the
// profile's program or a shell. The Brig work is done by ./brig-sandbox, run
// as argv only; create runs detached, so closing this dialog does not stop it
// half way, and reopening it shows where it got to.

import { View, div } from "gpui-kit";
import { v_flex, h_flex, InputState, Input } from "gpui-base";
import { exec, hc, run, notify, theme, props, closeOverlay, focused, spaces, machines, appHome, home, pickFolder, checking } from "herdr";
import { defaultName, validName, defaultFolder } from "./names.js";

// This mod's folder. mod.clone rewrites it in a copy.
const SELF = "mods/brig-new";
const SPINNER = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"];

export default class BrigNew extends View {
  init(_props, cx) {
    this.helper = `${appHome()}/${SELF}/brig-sandbox`;
    this.phase = "loading"; // loading | form | work
    this.fatal = "";
    this.profiles = [];
    this.profile = null;
    this.policies = []; // { name, bound }
    this.policy = "";
    this.folder = null;
    this.folderError = "";
    this.worktree = false;
    this.gitRepo = false;
    this.checkSeq = 0;
    this.nameEdited = false;
    this.autoName = "scratch"; // the last name set from code, not typed
    this.shownFolder = ""; // the last folder text set from code
    this.taken = new Set();
    this.agent = null; // { binary, kind } of the chosen profile
    this.shell = false; // open a shell instead of the profile's program
    this.error = "";
    this.job = null; // { ref, step }

    this.name = InputState.new({ value: "scratch", placeholder: "sandbox name" });
    this.name.on("change", (_e, cx) => { if (this.name.value() !== this.autoName) this.nameEdited = true; this.error = ""; cx.notify(); });
    this.name.on("submit", (_e, cx) => this.create(cx));
    this.folderInput = InputState.new({ value: "", placeholder: "none: the sandbox sees only its own home" });
    this.folderInput.on("change", (_e, cx) => { if (this.folderInput.value() !== this.shownFolder) this.setFolder(this.folderInput.value().trim() || null, cx, false); });
    this.folderInput.on("submit", (_e, cx) => this.create(cx));
    this.handle = cx.focus_handle();
    this.handle.focus();

    if (checking()) { this.phase = "form"; return; }
    cx.spawn(async (cx) => this.load(cx));
  }

  async sh(args, timeout) {
    return exec("/bin/bash", [this.helper, ...args], timeout ? { timeout } : undefined);
  }

  async load(cx) {
    try {
      // A create still running, or finished while the dialog was closed.
      const p = await this.sh(["progress"]);
      // Lines: ref, job (create | remove), then the job's last line.
      const first = p.stdout.split("\n").filter(Boolean).map((l) => l.split("\t")).find((l) => l[1] === "create");
      if (first) {
        this.job = { ref: first[0], step: first[2] === "step" ? first[3] : "" };
        this.phase = "work";
        cx.notify();
        this.poll(cx);
        return;
      }
      const r = await this.sh(["profiles"]);
      if (r.code !== 0) throw new Error(r.stderr.trim() || "brig agent ls failed.");
      this.profiles = r.stdout.split("\n").filter(Boolean);
      this.profile = this.profiles[0];
      await this.loadPolicies();
      this.agent = await this.loadAgent();
      const m = await hc(["machine", "ls", "--json"]).catch(() => null);
      if (m?.code === 0) for (const x of JSON.parse(m.stdout).machines ?? []) this.taken.add(x.name);
      const f = defaultFolder(focused(), spaces());
      if (f) await this.setFolder(f, cx, true);
      this.phase = "form";
      cx.notify();
      cx.timer.after(50, () => this.name.focus());
    } catch (e) {
      this.fatal = String(e.message ?? e);
      this.phase = "form";
      cx.notify();
    }
  }

  // The program the chosen profile starts, which the space opens with.
  async loadAgent(profile = this.profile) {
    const r = await this.sh(["agent", profile]).catch(() => null);
    const [binary, kind] = r?.code === 0 ? r.stdout.split("\n") : [];
    return binary ? { binary, kind: kind || "agent" } : null;
  }

  async loadPolicies() {
    const r = await this.sh(["policies", this.profile]);
    this.policies = r.code === 0 ? r.stdout.split("\n").filter(Boolean).map((l) => { const [name, b] = l.split("\t"); return { name, bound: b === "1" }; }) : [];
    if (this.policies.find((p) => p.name === this.policy)?.bound !== false) this.policy = "";
  }

  // Sets the folder to mount (null: none) and checks it. A suggestion that
  // fails the check is dropped silently; a folder you typed shows why.
  async setFolder(folder, cx, fromCode, silent = false) {
    const seq = ++this.checkSeq;
    this.pending = Boolean(folder);
    this.folder = folder;
    this.folderError = "";
    this.worktree = false;
    this.gitRepo = false;
    if (fromCode) this.showFolder(folder);
    if (!this.nameEdited) this.setName(defaultName(folder));
    cx?.notify();
    if (!folder) return;
    const path = folder.replace(/^~(?=\/|$)/, home());
    const r = await this.sh(["check-dir", path]).catch((e) => ({ code: 1, stdout: "", stderr: String(e) }));
    if (seq !== this.checkSeq) return; // a later folder won
    this.pending = false;
    if (r.code !== 0) {
      if (silent) { this.folder = null; this.showFolder(null); if (!this.nameEdited) this.setName(defaultName(null)); }
      else {
        this.folderError = r.stderr.trim();
        if (!this.nameEdited) this.setName(defaultName(null)); // not named after a folder it won't mount
      }
    } else {
      const [phys, note] = r.stdout.split("\n");
      this.folder = phys;
      this.worktree = note === "worktree";
      this.gitRepo = note === "git";
    }
    cx?.notify();
  }

  showFolder(folder) {
    this.shownFolder = folder ?? "";
    this.folderInput.set_value(this.shownFolder);
  }

  setName(name) {
    this.autoName = name;
    this.name.set_value(name);
  }

  nameValue() {
    return this.name.value().trim();
  }

  blocked() {
    const n = this.nameValue();
    if (this.fatal || !this.profile) return "";
    if (!validName(n)) return /^t[0-9]/.test(n) ? "Enter a name that doesn't start with t and a digit, which Herdr reads as a terminal's id." : "Enter a name of up to 31 lowercase letters, digits, or hyphens that starts with a letter or digit.";
    if (this.taken.has(n)) return `Herdr already has a machine named ${n}. Remove it, or choose another name.`;
    if (this.folderError || this.pending) return " ";
    return null;
  }

  create(cx) {
    if (this.phase !== "form" || this.blocked() !== null) return;
    const args = ["start", "create", this.profile, this.nameValue(), this.folder ?? "-"];
    if (this.policy) args.push(this.policy);
    this.error = "";
    this.phase = "work";
    this.job = { ref: `${this.profile}@${this.nameValue()}`, step: "Starting" };
    cx.notify();
    cx.spawn(async (cx) => {
      const r = await this.sh(args).catch((e) => ({ code: 1, stdout: "", stderr: String(e) }));
      if (r.code !== 0) {
        this.error = r.stderr.trim() || "Could not start.";
        this.phase = "form";
        cx.notify();
        return;
      }
      this.poll(cx);
    });
  }

  // Follows the job's progress file once a second until it ends.
  poll(cx) {
    cx.spawn(async (cx) => {
      const r = await this.sh(["progress", this.job.ref]).catch(() => null);
      const [kind, a, b] = (r?.stdout ?? "").trim().split("\t");
      if (kind === "done") return this.finish(a, b, cx);
      if (kind === "error") {
        await this.sh(["ack", this.job.ref]).catch(() => null);
        this.error = a;
        this.phase = this.profile ? "form" : "loading";
        if (!this.profile) await this.load(cx);
        cx.notify();
        return;
      }
      if (kind === "step") this.job.step = a;
      cx.notify();
      cx.timer.after(1000, (cx) => this.poll(cx));
    });
  }

  // The machine takes a moment to reach the app after hc adds it: wait for
  // it, then open the space.
  async finish(machine, folder, cx) {
    this.job.step = `Opening a space on ${machine}`;
    cx.notify();
    for (let i = 0; i < 60; i++) {
      if (machines().some((m) => m.name === machine && m.layout === "ready")) break;
      await new Promise((res) => cx.timer.after(500, () => res()));
    }
    try {
      const args = { name: machine, machine, folder };
      // Reopened on a job that was already running, the dialog never loaded
      // the profile: look it up from the job's reference.
      const agent = this.agent ?? (await this.loadAgent(this.job.ref.split("@")[0]));
      if (agent && agent.kind !== "shell" && !this.shell) args.argv = [agent.binary];
      run("space.new", args);
    } catch (e) {
      this.error = `The sandbox is up, but the space did not open: ${e.message ?? e}. Open one on ${machine} from the sidebar.`;
    }
    await this.sh(["ack", this.job.ref]).catch(() => null);
    if (this.error) {
      // Adopted on opening, the form was never loaded: load it now.
      this.phase = "form";
      if (!this.profile) await this.load(cx);
      cx.notify();
      return;
    }
    notify({ title: `Sandbox ${machine} is running`, body: folder, level: "success" });
    closeOverlay(props().overlay);
  }

  key(e, cx) {
    if (e.key === "enter") { this.create(cx); cx.stop_propagation(); }
  }

  render(cx) {
    const t = theme();
    const label = (s) => div().w(110).flex_none().text_color(t.muted).child(s);
    const row = (l, ...c) => h_flex().gap(10).items_center().child(label(l)).children(c);
    const note = (s, color) => h_flex().items_start().child(div().w(110).flex_none()).child(div().flex_1().min_w(0).text_size(11.5).text_color(color).child(s));
    const chip = (id, text, on, click) =>
      div().id(id).px(8).py(3).rounded(5).cursor_pointer().text_size(12)
        .border(1).border_color(on ? t.accent : t.border)
        .when(on, (el) => el.bg(t.selected).text_color(t.foreground))
        .when(!on, (el) => el.text_color(t.muted).hover((s) => s.bg(t.hover)))
        .on_click(click)
        .child(text);
    const input = (state) => Input.new(state).flex_1().h(30).px(8).items_center().rounded(6).border(1).border_color(t.input).bg(t.background).text_color(t.foreground);
    const button = (id, text, primary, click, enabled = true) =>
      div().id(id).px(12).py(5).rounded(6).text_size(12.5)
        .when(primary && enabled, (el) => el.bg(t.solid).text_color(t.solid_foreground).cursor_pointer().on_click(click))
        .when(primary && !enabled, (el) => el.bg(t.raised).text_color(t.dim))
        .when(!primary, (el) => el.border(1).border_color(t.border).text_color(t.foreground).cursor_pointer().hover((s) => s.bg(t.hover)).on_click(click))
        .child(text);

    const root = v_flex().id("brig-new").track_focus(this.handle).on_key_down((e, cx) => this.key(e, cx))
      .size_full().p(16).gap(12).bg(t.popover).text_size(13).text_color(t.foreground)
      .child(div().text_size(15).font_semibold().child("New Brig sandbox"));

    if (this.phase === "loading") return root.child(div().text_color(t.muted).child("…"));

    if (this.phase === "work") {
      return root
        .child(h_flex().gap(8).items_center()
          .child(div().text_color(t.accent).frames(SPINNER, 90))
          .child(div().child(this.job.step || "Working")))
        .child(div().text_size(11.5).text_color(t.dim).child(`${this.job.ref} · this keeps going if you close the dialog; reopen it to follow.`));
    }

    if (this.fatal) return root.child(div().text_color(t.blocked).child(this.fatal));

    const blocked = this.blocked();
    const bound = this.policies.filter((p) => p.bound).map((p) => p.name);
    const free = this.policies.filter((p) => !p.bound);
    return root
      .when(this.profiles.length > 1, (el) => el.child(row("Profile", h_flex().gap(6).flex_wrap().children(
        this.profiles.map((p) => chip(`pr-${p}`, p, p === this.profile, (_e, cx) => { this.profile = p; this.agent = null; this.shell = false; cx.spawn(async (cx) => { await this.loadPolicies(); this.agent = await this.loadAgent(); cx.notify(); }); cx.notify(); }))))))
      .child(row("Project folder",
        input(this.folderInput),
        button("choose", "Choose…", false, (_e, cx) => cx.spawn(async (cx) => { const f = await pickFolder({ prompt: "Choose a folder to mount in the sandbox" }); if (f) await this.setFolder(f, cx, true); })),
        button("none", "None", false, (_e, cx) => this.setFolder(null, cx, true))))
      .when(Boolean(this.folderError), (el) => el.child(note(this.folderError, t.blocked)))
      .when(this.gitRepo, (el) => el.child(note("The sandbox can write to this folder's .git directory, and git on this computer runs the hooks and config there as you. Before you run git here again, check them with git config --local --list and ls -la .git/hooks.", t.working)))
      .when(this.worktree, (el) => el.child(note("This folder is a linked worktree or submodule. Its files are mounted, but git doesn't work in the sandbox.", t.working)))
      .when(Boolean(this.folder) && !this.folderError, (el) => el.child(note(`Mounted read-write at /work/${this.folder.split("/").pop()}`, t.dim)))
      .child(row("Name", input(this.name)))
      .when(Boolean(blocked && blocked.trim()), (el) => el.child(note(blocked, t.blocked)))
      .child(row("Policy", h_flex().gap(6).flex_wrap()
        .child(chip("po-none", "none", this.policy === "", (_e, cx) => { this.policy = ""; cx.notify(); }))
        .children(free.map((p) => chip(`po-${p.name}`, p.name, p.name === this.policy, (_e, cx) => { this.policy = p.name; cx.notify(); })))))
      .when(bound.length > 0, (el) => el.child(note(`Already bound to every ${this.profile} sandbox: ${bound.join(", ")}`, t.dim)))
      .when(Boolean(this.agent) && this.agent.kind !== "shell", (el) => el.child(row("Start", h_flex().gap(6).flex_wrap()
        .child(chip("st-agent", this.agent.binary, !this.shell, (_e, cx) => { this.shell = false; cx.notify(); }))
        .child(chip("st-shell", "shell", this.shell, (_e, cx) => { this.shell = true; cx.notify(); })))))
      .when(Boolean(this.error), (el) => el.child(div().p(8).rounded(6).bg(t.raised).text_color(t.blocked).child(this.error)))
      .child(h_flex().justify_end().gap(8).items_center()
        .child(div().flex_1().text_size(11).text_color(t.dim).child("↵ create · esc close"))
        .child(button("create", "Create", true, (_e, cx) => this.create(cx), blocked === null)));
  }
}
