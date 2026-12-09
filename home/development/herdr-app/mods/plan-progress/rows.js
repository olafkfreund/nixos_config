// Pure: what `plan-status` printed (or how it failed) → display rows { kind, text, tone }.
const MARK = { done: "✓", "in-progress": "●" };
const clip = (s, n = 60) => (s.length > n ? `${s.slice(0, n - 1)}…` : s);
const slugOf = (plan) => String(plan ?? "").split("/").pop().replace(/\.md$/, "");

export function rowsOf(r) {
  // r is the exec result: { code, stdout, stderr }, or { error } when the command did not start.
  if (r.error) return [{ kind: "msg", text: clip(String(r.error)), tone: "error" }];
  let s;
  try { s = JSON.parse(r.stdout); } catch { return [{ kind: "msg", text: clip(r.stderr || "plan-status printed no JSON"), tone: "error" }]; }
  if (s.error) return [{ kind: "msg", text: clip(String(s.error)), tone: "error" }];
  const rows = [{ kind: "head", text: slugOf(s.plan), tone: "fg" }];
  for (const st of s.steps ?? []) rows.push({ kind: "step", text: `${MARK[st.state] ?? "○"} ${st.n} ${clip(st.text)}`, tone: st.state === "done" ? "dim" : "fg" });
  for (const o of s.outcomes ?? []) {
    // An early Evidence line never closes a post-merge outcome (check_plan_evidence.py does the same).
    const post = o.when === "post-merge";
    const state = post ? "after merge" : o.evidence?.length ? "✓" : "○";
    rows.push({ kind: "outcome", text: `${state} ${o.id} ${clip(o.text, 48)}`, tone: !post && o.evidence?.length ? "dim" : "fg" });
  }
  return rows;
}
