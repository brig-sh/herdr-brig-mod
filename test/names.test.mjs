// Pure functions behind the brig-new dialog. Run by test/names_test.sh.
import assert from "node:assert/strict";
import { defaultName, validName, defaultFolder } from "../mods/brig-new/names.js";

const cases = [];
const t = (name, fn) => cases.push([name, fn]);

t("name from a folder with spaces and capitals", () => assert.equal(defaultName("/x/My App"), "my-app"));
t("scratch when there is no folder", () => assert.equal(defaultName(null), "scratch"));
t("cut to 31 characters", () => assert.equal(defaultName("/x/" + "a".repeat(40)).length, 31));
t("leading dashes dropped", () => assert.equal(defaultName("/x/--Api"), "api"));
t("trailing slash ignored", () => assert.equal(defaultName("/x/api/"), "api"));
t("a name made only of symbols falls back", () => assert.equal(defaultName("/x/@@@"), "scratch"));
t("valid names", () => {
  assert.ok(validName("api"));
  assert.ok(validName("a1-b"));
  assert.ok(validName("tools"));
  assert.ok(validName("t"));
  assert.ok(validName("a".repeat(31)));
});
t("invalid names", () => {
  for (const n of ["Api", "-a", "a".repeat(32), "", "a_b", "a b", "a@b", "t7", "t720x"]) assert.ok(!validName(n), n);
});
const sp = [
  { id: "s1", machine: null },
  { id: "s2", machine: "api" },
];
t("default folder: a local space's cwd", () => assert.equal(defaultFolder({ space: "s1", cwd: "/Users/you/code" }, sp), "/Users/you/code"));
t("default folder: none on a remote machine", () => assert.equal(defaultFolder({ space: "s2", cwd: "/work/api" }, sp), null));
t("default folder: none without focus", () => assert.equal(defaultFolder(null, sp), null));
t("default folder: none for an unknown space", () => assert.equal(defaultFolder({ space: "zz", cwd: "/x" }, sp), null));
t("default folder: a local terminal's cwd even when the space id is stale", () =>
  assert.equal(defaultFolder({ space: "review/sp1", terminal: "t16", cwd: "/Users/you/code" }, sp), "/Users/you/code"));
t("default folder: none for a terminal on another machine", () =>
  assert.equal(defaultFolder({ space: "s1", terminal: "review/t1", cwd: "/work/api" }, sp), null));
t("default folder: none for a remote space without a terminal", () =>
  assert.equal(defaultFolder({ space: "api/sp9", terminal: null, cwd: "/work/api" }, sp), null));

let failed = 0;
for (const [name, fn] of cases) {
  try { fn(); } catch (e) { failed++; console.log(`FAIL ${name}: ${e.message}`); }
}
console.log(`${cases.length - failed}/${cases.length} name checks passed`);
process.exit(failed ? 1 : 0);
