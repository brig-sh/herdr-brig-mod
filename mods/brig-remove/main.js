// Remove Brig sandbox: pick one of the sandboxes brig-new made, confirm, and
// it goes: the machine is forgotten first, so Herdr does not reconnect and
// boot it again, then the sandbox and its guest home are removed. The
// project folder stays. The work is done by ./brig-sandbox, detached, so
// closing this dialog does not stop it; reopening it shows where it got to.

import { View, div } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { exec, notify, theme, props, closeOverlay, appHome, checking } from "herdr";

// This mod's folder. mod.clone rewrites it in a copy.
const SELF = "mods/brig-remove";
const SPINNER = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"];
// The helper's name for the job of a target's session: +target@<machine>.
const refLabel = (ref) => (ref.startsWith("+target@") ? `sandbox ${ref.slice(8)}` : ref);

export default class BrigRemove extends View {
  init(_props, cx) {
    this.helper = `${appHome()}/${SELF}/brig-sandbox`;
    this.phase = "loading"; // loading | list | confirm | work
    this.list = []; // { machine, ref, label }
    this.at = 0;
    this.error = "";
    this.notice = "";
    this.job = null; // { ref, step }
    this.handle = cx.focus_handle();
    this.handle.focus();
    if (checking()) { this.phase = "list"; return; }
    cx.spawn(async (cx) => this.load(cx));
  }

  async sh(args) {
    return exec("/bin/bash", [this.helper, ...args]);
  }

  async load(cx) {
    try {
      // A remove still running, or ended while the dialog was closed.
      const p = await this.sh(["progress"]);
      const jobs = p.stdout.split("\n").filter(Boolean).map((l) => l.split("\t")).filter((l) => l[1] === "remove");
      // One that ended while the dialog was closed: say how, then show the list.
      for (const [ref, , kind, a] of jobs.filter((l) => l[2] === "removed" || l[2] === "error")) {
        await this.sh(["ack", ref]).catch(() => null);
        if (kind === "removed") this.notice = this.notice ? `${this.notice} Removed ${refLabel(ref)}.` : `Removed ${refLabel(ref)}.`;
        else this.error = a;
      }
      const job = jobs.find((l) => l[2] !== "removed" && l[2] !== "error");
      if (job) {
        this.job = { ref: job[0], step: job[2] === "step" ? job[3] : "" };
        this.phase = "work";
        cx.notify();
        this.poll(cx);
        return;
      }
      const r = await this.sh(["list"]);
      if (r.code !== 0) throw new Error(r.stderr.trim() || "hc machine ls failed.");
      this.list = r.stdout.split("\n").filter(Boolean).map((l) => { const [machine, ref, label] = l.split("\t"); return { machine, ref, label: label || ref }; });
      this.at = Math.min(this.at, Math.max(0, this.list.length - 1));
      this.phase = "list";
    } catch (e) {
      this.error = String(e.message ?? e);
      this.phase = "list";
    }
    cx.notify();
    this.handle.focus();
  }

  pick(i, cx) {
    if (!this.list[i]) return;
    this.at = i;
    this.error = "";
    this.phase = "confirm";
    cx.notify();
  }

  remove(cx) {
    const s = this.list[this.at];
    if (this.phase !== "confirm" || !s) return;
    this.phase = "work";
    this.job = { ref: s.ref, label: s.label, step: "Starting" };
    cx.notify();
    cx.spawn(async (cx) => {
      const r = await this.sh(["start", "remove", s.ref, s.machine]).catch((e) => ({ code: 1, stderr: String(e) }));
      if (r.code !== 0) {
        this.error = r.stderr.trim() || "Can't start the removal.";
        this.phase = "list";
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
      const [kind, a] = (r?.stdout ?? "").trim().split("\t");
      if (kind === "removed" || kind === "error") {
        await this.sh(["ack", this.job.ref]).catch(() => null);
        if (kind === "removed") {
          notify({ title: `Removed ${this.job.label ?? refLabel(this.job.ref)}`, body: "Brig deleted its guest home. Your project folder is unchanged.", level: "success" });
          closeOverlay(props().overlay);
          return;
        }
        this.error = a;
        await this.load(cx);
        return;
      }
      if (kind === "step") this.job.step = a;
      cx.notify();
      cx.timer.after(1000, (cx) => this.poll(cx));
    });
  }

  key(e, cx) {
    const n = this.list.length;
    if (this.phase === "list" && n) {
      if (e.key === "down" || e.key === "up") this.at = (this.at + (e.key === "down" ? 1 : n - 1)) % n;
      else if (e.key === "enter") this.pick(this.at, cx);
      else return;
    } else if (this.phase === "confirm") {
      if (e.key === "enter") this.remove(cx);
      else if (e.key === "backspace" || e.key === "left") { this.phase = "list"; }
      else return;
    } else return;
    cx.stop_propagation();
    cx.notify();
  }

  render(cx) {
    const t = theme();
    const button = (id, text, danger, click) =>
      div().id(id).px(12).py(5).rounded(6).text_size(12.5).cursor_pointer()
        .when(danger, (el) => el.bg(t.blocked).text_color(t.background))
        .when(!danger, (el) => el.border(1).border_color(t.border).text_color(t.foreground).hover((s) => s.bg(t.hover)))
        .on_click(click)
        .child(text);
    const root = v_flex().id("brig-remove").track_focus(this.handle).on_key_down((e, cx) => this.key(e, cx))
      .size_full().p(16).gap(10).bg(t.popover).text_size(13).text_color(t.foreground)
      .child(div().text_size(15).font_semibold().child("Remove Brig sandbox"));
    const err = (el) => el
      .when(Boolean(this.notice), (el) => el.child(div().p(8).rounded(6).bg(t.raised).text_color(t.done).child(this.notice)))
      .when(Boolean(this.error), (el) => el.child(div().p(8).rounded(6).bg(t.raised).text_color(t.blocked).child(this.error)));

    if (this.phase === "loading") return root.child(div().text_color(t.muted).child("…"));

    if (this.phase === "work") {
      return root
        .child(h_flex().gap(8).items_center()
          .child(div().text_color(t.accent).frames(SPINNER, 90))
          .child(div().child(this.job.step || "Working")))
        .child(div().text_size(11.5).text_color(t.dim).child(`${this.job.label ?? refLabel(this.job.ref)} · this keeps going if you close the dialog; reopen it to follow.`));
    }

    if (this.phase === "confirm") {
      const s = this.list[this.at];
      return err(root)
        .child(div().child(`Remove ${s.label}?`))
        .child(div().text_color(t.muted).child(`This deletes its guest home and removes the machine ${s.machine} from Herdr. Your project folder on this computer is unchanged.`))
        .child(h_flex().justify_end().gap(8).items_center()
          .child(div().flex_1().text_size(11).text_color(t.dim).child("↵ remove · ← back · esc close"))
          .child(button("back", "Back", false, (_e, cx) => { this.phase = "list"; cx.notify(); }))
          .child(button("remove", "Remove", true, (_e, cx) => this.remove(cx))));
    }

    return err(root)
      .when(this.list.length === 0 && !this.error, (el) => el.child(div().text_color(t.muted).child("This app has no Brig sandboxes. To create one, use New Brig sandbox.")))
      .children(this.list.map((s, i) =>
        h_flex().id(`sb-${i}`).h(36).px(10).gap(8).items_center().rounded(7).cursor_pointer()
          .when(i === this.at, (el) => el.bg(t.selected))
          .when(i !== this.at, (el) => el.hover((st) => st.bg(t.hover)))
          .on_click((_e, cx) => this.pick(i, cx))
          .child(div().flex_1().truncate().child(s.machine))
          .child(div().text_size(11.5).text_color(t.dim).truncate().child(s.label))))
      .child(h_flex().justify_end().text_size(11).text_color(t.dim).child("↑↓ choose · ↵ remove · esc close"));
  }
}
