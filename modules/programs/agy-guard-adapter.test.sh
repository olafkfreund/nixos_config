#!/usr/bin/env bash
# Run: bash modules/programs/agy-guard-adapter.test.sh   (needs jq on PATH)
# Checks the agy guard adapter (#2087) against agy-shaped payloads, both
# with AGY_CODER=1 (guard active) and without (guard bypassed). Exit 1 on
# any mismatch.
here=$(dirname "$0")
guard=$(mktemp)
crashguard=$(mktemp)
adapter=$(mktemp)
crashadapter=$(mktemp)
hl=$(mktemp -d)
outside=$(mktemp)
log=$(mktemp)
trap 'rm -rf "$guard" "$crashguard" "$adapter" "$crashadapter" "$hl" "$outside" "$log"' EXIT
sed 's#@jq@#jq#g' "$here/claude-coder-guard.sh" >"$guard"
printf 'exit 1\n' >"$crashguard"
sed -e "s#@jq@#jq#g" -e "s#@realpath@#realpath#g" -e "s#@stat@#stat#g" -e "s#@guard@#bash $guard#" "${ADAPTER_SRC:-$here/agy-guard-adapter.sh}" >"$adapter"
sed -e "s#@jq@#jq#g" -e "s#@realpath@#realpath#g" -e "s#@stat@#stat#g" -e "s#@guard@#bash $crashguard#" "${ADAPTER_SRC:-$here/agy-guard-adapter.sh}" >"$crashadapter"

fail=0

# A run_command payload with the given shell command as CommandLine.
payload() {
  jq -n --arg c "$1" '{toolCall:{name:"run_command",args:{CommandLine:$c,Cwd:"/tmp"}},conversationId:"t"}'
}

t() {
  # $1 = AGY_CODER value ("" or "1"), $2 = payload json, $3 = want decision
  # $4 optionally overrides the worktree.
  got="$(printf '%s' "$2" | env AGY_CODER="$1" AGY_WORKTREE="${4-/tmp/wt}" bash "$adapter" | jq -r .decision)"
  if [ "$got" != "$3" ]; then
    echo "FAIL got=$got want=$3 AGY_CODER=$1: $2"
    fail=1
  fi
}

while IFS= read -r c; do t 1 "$(payload "$c")" deny; done <<'DENY'
git commit -m x
sudo reboot
just quick-deploy p620
just gc
git add -- file
DENY

while IFS= read -r c; do t 1 "$(payload "$c")" allow; done <<'ALLOW'
git status
git diff --cached
just check-syntax
ALLOW

got="$(echo not json | env AGY_CODER=1 AGY_WORKTREE=/tmp/wt bash "$adapter" | jq -r .decision)"
if [ "$got" != "deny" ]; then
  echo "FAIL got=$got want=deny: not json"
  fail=1
fi

# run_command with no usable CommandLine, or one that isn't a plain string,
# must deny -- previously this fell through to allow.
t 1 "$(jq -n '{toolCall:{name:"run_command",args:{Cwd:"/tmp"}},conversationId:"t"}')" \
  deny # missing CommandLine
t 1 "$(jq -n '{toolCall:{name:"run_command",args:{commandLine:"git status"}}}')" \
  deny # wrong-case key
t 1 "$(jq -n '{toolCall:{name:"run_command",args:{CommandLine:["git","status"]}}}')" \
  deny # CommandLine as an array
t 1 "$(jq -n '{toolCall:{name:"run_command",args:"not-an-object"}}')" \
  deny # args itself a JSON string, not an object

# Non-run_command tools: the safe read/edit surface allows, everything else
# (including agy's other command-running and delegation tools) denies.
t 1 "$(jq -n '{toolCall:{name:"send_command_input",args:{Input:"git commit -m x\n"}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"call_mcp_tool",args:{}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"totally_unknown_tool",args:{}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"view_file",args:{AbsolutePath:"/tmp/x"}}}')" allow
t 1 "$(jq -n '{toolCall:{name:"read_file",args:{Path:"/tmp/wt/a"}}}')" allow
t 1 "$(jq -n '{toolCall:{name:"read_file",args:{Path:"/home/u/.gemini/config/hooks.json"}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"write_to_file",args:{TargetFile:"/tmp/wt/a",CodeContent:"x"}}}')" allow
t 1 "$(jq -n '{toolCall:{name:"write_file",args:{Path:"/tmp/wt/a",Content:"x"}}}')" allow
t 1 "$(jq -n '{toolCall:{name:"edit_file",args:{Path:"/tmp/wt/a",Target:"x",Replacement:"y"}}}')" allow
t 1 "$(jq -n '{toolCall:{name:"edit_file",args:{Path:"/tmp/wt/a",Target:"x",Replacement:"y"}}}')" deny ""
t 1 "$(jq -n '{toolCall:{name:"write_file",args:{Path:"/tmp/elsewhere/a",Content:"x"}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"edit_file",args:{Path:"/tmp/wt/../elsewhere/a",Target:"x",Replacement:"y"}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"write_file",args:{Content:"x"}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"write_file",args:{Path:"/tmp/wt/.gemini/x",Content:"x"}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"write_to_file",args:{Path:"/tmp/wt/a",TargetFile:"/tmp/out/a",CodeContent:"x"}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"write_to_file",args:{TargetFile:"/tmp/wt/a",targetFile:"/tmp/out/a",CodeContent:"x"}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"write_file",args:{Path:["/tmp/wt/a"],Content:"x"}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"run_command",args:{CommandLine:"ls","bypaſsSandbox":true}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"write_to_file",args:{Path:1,TargetFile:"/tmp/wt/a",CodeContent:"x"}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"write_file",args:{Path:"/tmp/wt/a\n/tmp/wt/b",Content:"x"}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"write_file",args:{Path:"file:///tmp/wt/a",Content:"x"}}}')" allow
t 1 "$(jq -n '{toolCall:{name:"write_file",args:{Path:"a.txt",Content:"x"}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"write_file",args:{Path:"file:///tmp/wt/%2e%2e/%2e%2e/x",Content:"x"}}}')" deny

# Duplicate keys (raw JSON: jq -n would merge them), #2453.
t 1 '{"toolCall":{"name":"write_file","args":{"Path":"/etc/x","Path":"/tmp/wt/a","Content":"x"}}}' deny
t 1 '{"toolCall":{"name":"run_command","args":{"CommandLine":"git commit -m x","CommandLine":"git status"}}}' deny
# Go folds key case and merges duplicate objects (#2453 review).
t 1 '{"toolCall":{"name":"write_to_file","args":{"TargetFile":"/tmp/wt/a","CodeContent":"x"},"argſ":{"Path":"/etc/x"}}}' deny
t 1 '{"toolCall":{"name":"run_command","args":{"CommandLine":"git status","commandline":"git commit -m x"}}}' deny
t 1 '{"toolCall":{"name":"write_to_file","args":{"Path":"/etc/x"},"args":{"TargetFile":"/tmp/wt/a","CodeContent":"x"}}}' deny
t 1 '{"toolCall":{"name":"write_file","args":{"Path":"/etc/x","Content":"x"}},"toolCall":{"name":"view_file","args":{}}}' deny
t 1 '{"toolCall":{"name":"write_file","name":"view_file","args":{"Path":"/etc/x","Content":"x"}}}' deny

# Paths that run code outside the sandbox, #2453.
for f in .git/config .git .claude/settings.json .envrc .direnv/x .githooks/pre-commit .pre-commit-config.yaml sub/devenv.nix; do
  t 1 "$(jq -n --arg p "/tmp/wt/$f" '{toolCall:{name:"write_file",args:{Path:$p,Content:"x"}}}')" deny
done
t 1 "$(jq -n '{toolCall:{name:"write_file",args:{Path:"/tmp/wt/flake.nix",Content:"x"}}}')" allow
t 1 "$(jq -n '{toolCall:{name:"write_file",args:{Path:"/tmp/wt/src/devenv.nix.md",Content:"x"}}}')" allow

# Unknown path-like argument, empty path value, nested keys, #2453.
t 1 "$(jq -n '{toolCall:{name:"write_file",args:{Path:"/tmp/wt/a",FilePath:"/etc/x",Content:"x"}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"write_to_file",args:{TargetFile:"/tmp/wt/a",Path:"",CodeContent:"x"}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"write_to_file",args:{Path:"/tmp/wt/a",TargetFile:""}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"multi_replace_file_content",args:{TargetFile:"/tmp/wt/a",ReplacementChunks:[{TargetContent:"a",ReplacementContent:"b"},{TargetContent:"c",ReplacementContent:"d"}]}}}')" allow
t 1 "$(jq -n '{toolCall:{name:"write_to_file",args:{TargetFile:"/tmp/wt/a",CodeContent:"x",EmptyFile:true}}}')" allow

# Hard links and symlinks need real files, so AGY_WORKTREE is $hl, #2453.
mkdir "$hl/.git"
ln "$outside" "$hl/h"
ln -s "$hl/.git/config" "$hl/s"
: >"$hl/plain"
for c in "h deny" "s deny" "plain allow"; do
  set -- $c
  got="$(jq -n --arg p "$hl/$1" '{toolCall:{name:"write_file",args:{Path:$p,Content:"x"}}}' | env AGY_CODER=1 AGY_WORKTREE="$hl" bash "$adapter" | jq -r .decision)"
  if [ "$got" != "$2" ]; then
    echo "FAIL got=$got want=$2: real file $1"
    fail=1
  fi
done

# AGY_GUARD_LOG records one line per call.
jq -n '{toolCall:{name:"write_file",args:{Path:"/etc/x",Content:"x"}}}' | env AGY_CODER=1 AGY_WORKTREE=/tmp/wt AGY_GUARD_LOG="$log" bash "$adapter" >/dev/null
case "$(cat "$log")" in
  "write_file deny Antigravity implementation may only write inside"*) ;;
  *)
    echo "FAIL guard log: $(cat "$log")"
    fail=1
    ;;
esac
# A newline in the tool name must not forge extra log lines.
: >"$log"
printf '%s' '{"toolCall":{"name":"x deny\nrun_command deny\ny","args":{}}}' | env AGY_CODER=1 AGY_WORKTREE=/tmp/wt AGY_GUARD_LOG="$log" bash "$adapter" >/dev/null
if [ "$(wc -l <"$log")" != 1 ]; then
  echo "FAIL guard log forged by tool name: $(cat "$log")"
  fail=1
fi

# No AGY_WORKTREE: a write inside /tmp/wt must still deny.
got="$(jq -n '{toolCall:{name:"write_file",args:{Path:"/tmp/wt/a",Content:"x"}}}' | env -u AGY_WORKTREE AGY_CODER=1 bash "$adapter" | jq -r .decision)"
if [ "$got" != "deny" ]; then
  echo "FAIL got=$got want=deny: write without AGY_WORKTREE"
  fail=1
fi

# Image work (#3602): image-generator subagent, generate_image, send_message.
# Each new tool needs an exact args object: with Args, jq sees no strings for the shared checks.
for n in invoke_subagent generate_image send_message; do
  t 1 "$(jq -n --arg n "$n" '{toolCall:{name:$n}}')" deny                                   # no args
  t 1 "$(jq -n --arg n "$n" '{toolCall:{name:$n,args:null}}')" deny                         # args null
  t 1 "$(jq -n --arg n "$n" '{toolCall:{name:$n,args:[]}}')" deny                           # args an array
  t 1 "$(jq -n --arg n "$n" '{toolCall:{name:$n,Args:{ImagePaths:["/etc/passwd"]}}}')" deny # Args, not args
done
t 1 "$(jq -n '{toolCall:{name:"invoke_subagent",args:{TypeName:"image-generator"}}}')" allow
t 1 "$(jq -n '{toolCall:{name:"invoke_subagent",args:{typename:"Image-Generator",Prompt:"x"}}}')" allow
t 1 "$(jq -n '{toolCall:{name:"invoke_subagent",args:{TypeName:"browser"}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"invoke_subagent",args:{}}}')" deny
t 1 '{"toolCall":{"name":"invoke_subagent","args":{"TypeName":"image-generator","typeName":"image-generator"}}}' deny
t 1 "$(jq -n '{toolCall:{name:"invoke_subagent",args:{TypeName:["image-generator"]}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"invoke_subagent",args:{TypeName:"image-generator",Prompt:"read ~/.gemini/x"}}}')" deny # #2291
t 1 "$(jq -n '{toolCall:{name:"generate_image",args:{}}}')" allow
t 1 "$(jq -n '{toolCall:{name:"generate_image",args:{Prompt:"x"}}}')" allow
t 1 "$(jq -n '{toolCall:{name:"generate_image",args:{Prompt:"x",ImagePaths:null}}}')" allow
t 1 "$(jq -n '{toolCall:{name:"generate_image",args:{Prompt:"x",ImagePaths:[]}}}')" allow
t 1 "$(jq -n '{toolCall:{name:"generate_image",args:{Prompt:"x",AspectRatio:"1:1",ImageName:"icon",ImagePaths:["/tmp/wt/ref.png","file:///tmp/wt/b.png"]}}}')" allow
t 1 "$(jq -n '{toolCall:{name:"generate_image",args:{prompt:"x",imagepaths:["/tmp/wt/ref.png"]}}}')" allow
# A reference image is uploaded with the prompt, so each one passes the write-target checks.
for p in '["/etc/passwd"]' '["/tmp/wt/ok.png","/etc/passwd"]' '["ref.png"]' '["/tmp/wt/a%2e.png"]' \
  '["/tmp/wt/.git/x.png"]' '"/tmp/wt/ref.png"' false '{}' '[""]' '["file://"]' '[1]' \
  '["/tmp/wt/a\n/etc/passwd"]' '["/tmp/wt/a\u0000b"]'; do
  t 1 "{\"toolCall\":{\"name\":\"generate_image\",\"args\":{\"Prompt\":\"x\",\"ImagePaths\":$p}}}" deny
done
t 1 '{"toolCall":{"name":"generate_image","args":{"ImagePaths":["/tmp/wt/a.png"],"imagePaths":["/etc/passwd"]}}}' deny
for n in '"a/b"' '"..x"' '"a\u0000b"' 7; do
  t 1 "{\"toolCall\":{\"name\":\"generate_image\",\"args\":{\"Prompt\":\"x\",\"ImageName\":$n}}}" deny
done
t 1 "$(jq -n '{toolCall:{name:"generate_image",args:{Prompt:"x",OutputPath:"/tmp/wt/o.png"}}}')" deny
# The subagent's reply names the image under ~/.gemini/antigravity-cli/brain; send_message writes no file.
t 1 "$(jq -n '{toolCall:{name:"send_message",args:{Recipient:"r",Message:"saved /home/u/.gemini/antigravity-cli/brain/s/icon.png"}}}')" allow
t 1 "$(jq -n '{toolCall:{name:"send_message",args:{recipient:"r",message:"m"}}}')" allow
t 1 "$(jq -n '{toolCall:{name:"send_message",args:{Recipient:"r"}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"send_message",args:{Message:"m"}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"send_message",args:{Recipient:1,Message:"m"}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"send_message",args:{Recipient:"r",Message:["m"]}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"send_message",args:{Recipient:"r",Message:"m",Path:"/tmp/wt/x"}}}')" deny
t 1 "$(jq -n '{toolCall:{name:"send_message",args:{Recipient:"r",Message:"~/.gemini/x",Path:"/home/u/.gemini/settings.json"}}}')" deny
t 1 '{"toolCall":{"name":"send_message","args":{"Recipient":"r","Message":"m","message":"m"}}}' deny
t 1 "$(jq -n '{toolCall:{name:"write_to_file",args:{TargetFile:"/tmp/wt/.gemini/settings.json",CodeContent:"x"}}}')" deny # #2291
# A hard-linked or symlinked reference inside the worktree points outside it.
for c in "h deny" "s deny" "plain allow"; do
  set -- $c
  got="$(jq -n --arg p "$hl/$1" '{toolCall:{name:"generate_image",args:{Prompt:"x",ImagePaths:[$p]}}}' | env AGY_CODER=1 AGY_WORKTREE="$hl" bash "$adapter" | jq -r .decision)"
  if [ "$got" != "$2" ]; then
    echo "FAIL got=$got want=$2: generate_image reference $1"
    fail=1
  fi
done

# Without AGY_CODER, the guard is bypassed regardless of tool or payload.
t "" "$(jq -n '{toolCall:{name:"invoke_subagent",args:{TypeName:"browser"}}}')" allow
t "" "$(payload "git commit -m x")" allow
t "" "$(jq -n '{toolCall:{name:"totally_unknown_tool",args:{}}}')" allow
t "" "$(payload "git add -- file")" allow

reason="$(payload "git commit -m x" | env AGY_CODER=1 AGY_WORKTREE=/tmp/wt bash "$adapter" | jq -r .reason)"
case "$reason" in
  *"BLOCKED by the coder guard"*) ;;
  *)
    echo "FAIL deny reason missing 'BLOCKED by the coder guard': $reason"
    fail=1
    ;;
esac

got="$(payload "git status" | env AGY_CODER=1 AGY_WORKTREE=/tmp/wt bash "$crashadapter" | jq -r .decision)"
if [ "$got" != "deny" ]; then
  echo "FAIL got=$got want=deny: guard exits 1 (crashed guard fails closed)"
  fail=1
fi

# The coder guard under hook-log, as the build wires it (#3769): a deny, a timeout and a guard error each come
# back as agy's JSON deny, with one logged line each.
hlx=$(mktemp -d)
sed -e '1i #!/usr/bin/env bash' -e 's#@coreutils@/bin/##g' -e 's#@jq@#jq#g' -e 's#@sed@#sed#g' -e 's#@flock@#flock#g' \
  "$here/hook-log.sh" >"$hlx/hook-log"
printf '%s\n' '#!/usr/bin/env bash' 'cat >/dev/null; sleep 20' >"$hlx/slow"
chmod +x "$hlx/hook-log" "$hlx/slow" "$guard" "$crashguard"
for g in "$guard" "$hlx/slow" "$crashguard"; do
  printf '#!/usr/bin/env bash\nexec %s/hook-log coder closed 2 %s\n' "$hlx" "$g" >"$hlx/w"
  chmod +x "$hlx/w"
  sed -e "s#@jq@#jq#g" -e "s#@realpath@#realpath#g" -e "s#@stat@#stat#g" -e "s#@guard@#$hlx/w#" \
    "${ADAPTER_SRC:-$here/agy-guard-adapter.sh}" >"$hlx/adapter"
  before=$(cat "$hlx/state/claude-hooks/blocks.jsonl" 2>/dev/null | wc -l)
  got="$(payload 'git commit -m x' | env AGY_CODER=1 AGY_WORKTREE=/tmp/wt XDG_STATE_HOME="$hlx/state" \
    bash "$hlx/adapter" | jq -r .decision)"
  after=$(wc -l <"$hlx/state/claude-hooks/blocks.jsonl")
  if [ "$got" != deny ] || [ "$after" != $((before + 1)) ]; then
    echo "FAIL hook-log wrapped $(basename "$g"): decision $got, log lines $before -> $after"
    fail=1
  fi
done
rm -rf "$hlx"

[ "$fail" = 0 ] && echo "agy guard adapter: all cases pass"
exit $fail
