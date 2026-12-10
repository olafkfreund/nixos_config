// Toast mod: hands notifications to the desktop (notify-send). "Open" runs the
// toast's action, as the shipped toast does on click (usually agent.focus).
import { View, div } from "gpui-kit";
import { props, exec, closeOverlay, agents } from "herdr";

const SCRIPT = `r=$(notify-send -a Herdr -A open=Open -- "$1" "$2")
[ "$r" = open ] && [ -n "$3" ] && herdr-app do "$3" "$4"`;

export default class Notify extends View {
  render() {
    const p = props() ?? {};
    if (!this.sent) {
      this.sent = true;
      const action = p.action?.name ?? "";
      const args = JSON.stringify(p.action?.args ?? {});
      exec("sh", ["-c", SCRIPT, "notify", p.title ?? "", p.body ?? "", action, args]);
      // An agent waiting for the owner: raise the window, which Hyprland turns into an urgent mark (the
      // herdr-attention rule stops it taking focus). The env skips the launch-time sync (#3562).
      const terminal = p.action?.args?.terminal;
      if (action === "agent.focus" && agents().find((a) => a.address === terminal)?.status === "blocked") {
        exec("sh", ["-c", "HERDR_APP_SYNC_RUNNING=1 herdr-app >/dev/null 2>&1 &"]);
      }
      if (p.overlay) closeOverlay(p.overlay); // check runs without an overlay
    }
    return div();
  }
}
