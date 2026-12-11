# Power Tools keys (#3626): upstream keys.windows.json at 5053881, minus alt-q (quick-actions, left out) and
# ctrl-shift-h (hide-names; ours opens herdr-github). Written out so evaluation never reads the store.
{
  global = {
    alt-e = "tabs-names.toggle-editor";
    alt-g = "tabs-names.toggle-git";
    alt-o = "mod.open:go-to-file";
    alt-shift-1 = "agent.select:1";
    alt-shift-2 = "agent.select:2";
    alt-shift-3 = "agent.select:3";
    alt-shift-4 = "agent.select:4";
    alt-shift-5 = "agent.select:5";
    alt-shift-6 = "agent.select:6";
    alt-shift-7 = "agent.select:7";
    alt-shift-8 = "agent.select:8";
    alt-shift-9 = "agent.select:9";
    alt-shift-f = "project-search.toggle";
    alt-shift-left = "back-and-forward.back";
    alt-shift-right = "back-and-forward.forward";
    alt-shift-u = "mod.open:agent-usage";
    alt-shift-z = "file-explorer.undo";
    f4 = "project-search.next";
    shift-f4 = "project-search.prev";
  };
  "mod:file-editor" = {
    alt-down = "file-editor.line-down";
    alt-f3 = "file-editor.next-change";
    alt-shift-f3 = "file-editor.prev-change";
    alt-up = "file-editor.line-up";
    "ctrl-/" = "file-editor.comment";
    "ctrl-\\" = "file-editor.split-right";
    ctrl-b = "file-editor.bold";
    ctrl-d = "file-editor.next-same";
    ctrl-e = "file-editor.code";
    ctrl-f = "file-editor.find";
    ctrl-h = "file-editor.replace";
    ctrl-i = "file-editor.italic";
    ctrl-k = "file-editor.link";
    ctrl-s = "file-editor.save";
    ctrl-shift-7 = "file-editor.numbers";
    ctrl-shift-8 = "file-editor.bullets";
    ctrl-shift-9 = "file-editor.tasks";
    "ctrl-shift-\\" = "file-editor.other-side";
    ctrl-shift-d = "file-editor.duplicate";
    ctrl-shift-f = "file-editor.search-project";
    ctrl-shift-v = "file-editor.preview";
    ctrl-shift-x = "file-editor.strike";
    ctrl-w = "file-editor.close";
    escape = "file-editor.escape";
    f3 = "file-editor.find-next";
    shift-f3 = "file-editor.find-prev";
  };
  "mod:file-editor > Input" = {
    "ctrl-\\" = "file-editor.split-right";
    ctrl-f = "file-editor.find";
    "ctrl-shift-\\" = "file-editor.other-side";
    ctrl-shift-f = "file-editor.search-project";
    ctrl-shift-v = "file-editor.preview";
    ctrl-w = "file-editor.close";
  };
  "mod:file-explorer" = {
    alt-shift-c = "file-explorer.copy-path";
    alt-shift-r = "file-explorer.copy-relative-path";
    delete = "file-explorer.delete";
  };
  "mod:go-to-file > Input" = {
    down = "go-to-file.down";
    up = "go-to-file.up";
  };
  "mod:project-search" = {
    alt-down = "project-search.newer";
    alt-up = "project-search.older";
  };
  "mod:project-search > Input" = {
    alt-shift-f = "project-search.toggle";
    down = "project-search.list";
    shift-tab = "project-search.back-tab";
    tab = "project-search.tab";
  };
}
