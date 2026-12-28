// node --test gpu-on-battery.test.mjs, with MOD pointing at the patched machine-stats folder (#3982).
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const { SH } = await import(`${process.env.MOD}/parse.js`);
const POWER = "/sys/class/power_supply";

const AC = (online) => ({ type: "Mains", online });
const BATTERY = (status) => ({ type: "Battery", status });
const MOUSE = { type: "Battery", scope: "Device", status: "Discharging" };

// Runs the real script with its own home, power directory and nvidia-smi; true when the GPU was read.
function readsGpu(supplies, mode) {
  const dir = mkdtempSync(join(tmpdir(), "herdr-gpu-"));
  const put = (path, text) => {
    mkdirSync(join(dir, path, ".."), { recursive: true });
    writeFileSync(join(dir, path), text + "\n");
  };
  mkdirSync(join(dir, "power"));
  for (const [name, files] of Object.entries(supplies)) {
    for (const [file, value] of Object.entries(files)) put(`power/${name}/${file}`, String(value));
  }
  if (mode) put("home/.local/state/herdr-gpu", mode);
  put("bin/nvidia-smi", `#!${process.env.SHELL_PATH}\ntouch "${dir}/called"\necho "9, 42, 26.89"`);
  chmodSync(join(dir, "bin/nvidia-smi"), 0o755);

  assert.equal(SH.split(POWER).length, 2, "the script names the power directory once");
  const out = execFileSync(process.env.SHELL_PATH, ["-c", SH.replace(POWER, join(dir, "power"))], {
    env: { PATH: `${join(dir, "bin")}:${process.env.PATH}`, HOME: join(dir, "home") },
    encoding: "utf8",
  });
  assert.match(out, /^os=linux$/m);
  assert.match(out, /^ram=/m, "the other stats stay");
  const called = execFileSync("ls", [dir], { encoding: "utf8" }).includes("called");
  assert.equal(/^gpu=9$/m.test(out), called);
  return called;
}

const cases = [
  ["on battery the GPU is left alone", { AC0: AC(0), BAT0: BATTERY("Discharging") }, null, false],
  ["on the charger it is read", { AC0: AC(1), BAT0: BATTERY("Charging") }, null, true],
  ["a full battery on the charger counts as charger", { AC0: AC(1), BAT0: BATTERY("Full") }, null, true],
  ["charging over USB-C counts as charger", { AC0: AC(0), BAT0: BATTERY("Charging") }, null, true],
  ["a charger too weak to stop the drain counts as battery", { AC0: AC(1), BAT0: BATTERY("Discharging") }, null, false],
  ["an unknown battery status reads it, as before", { AC0: AC(0), BAT0: BATTERY("Unknown") }, null, true],
  ["no battery: read", {}, null, true],
  ["a wireless mouse is not the machine's battery", { mouse: MOUSE }, null, true],
  ["auto behaves like no file", { BAT0: BATTERY("Discharging") }, "auto", false],
  ["an unknown mode behaves like auto", { BAT0: BATTERY("Discharging") }, "maybe", false],
  ["on reads it on battery", { BAT0: BATTERY("Discharging") }, "on", true],
  ["off never reads it", { AC0: AC(1), BAT0: BATTERY("Charging") }, "off", false],
];
for (const [name, supplies, mode, expected] of cases) {
  test(name, () => assert.equal(readsGpu(supplies, mode), expected));
}
