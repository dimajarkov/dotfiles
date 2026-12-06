import { View, div } from "gpui-kit";
import { checking, focused, nextCommand, panes, run } from "herdr";

const ACTIONS = {
  pageup: { scroll: { pages: -1 }, key: "pageup" },
  pagedown: { scroll: { pages: 1 }, key: "pagedown" },
  lineup: { scroll: { lines: -1 }, key: "shift-pageup" },
  linedown: { scroll: { lines: 1 }, key: "shift-pagedown" },
  home: { scroll: { to: "top" }, key: "home" },
  end: { scroll: { to: "bottom" }, key: "end" },
};

export default class SmartScroll extends View {
  init(_props, cx) {
    if (checking()) return;
    cx.spawn(async () => {
      for (;;) {
        const command = await nextCommand();
        const action = ACTIONS[command];
        if (!action) continue;

        const focus = focused();
        if (!focus?.terminal) continue;

        const pane = focus.pane
          ? panes().find((p) => p.pane === focus.pane)
          : panes().find((p) => p.terminal === focus.terminal);

        if (pane?.scroll != null) {
          run("terminal.scroll", { ...action.scroll, terminal: focus.terminal });
        } else {
          run("terminal.send_key", { keys: action.key, terminal: focus.terminal });
        }
      }
    });
  }

  render() {
    return div();
  }
}
