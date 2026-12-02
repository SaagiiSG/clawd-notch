#!/bin/sh
# Feeds fake Claude Code events to a test copy on port 47475 and checks what it makes of them.
set -e
cd "$(dirname "$0")"
./build.sh --no-install  # test what's in Sources, never an older binary
xcrun swiftc -target arm64-apple-macos14.0 -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
  Sources/ClawdNotch/Push.swift tools/push-check/main.swift -o .build/push-check && .build/push-check
port=47475
dir="$PWD/.build/test-sessions"  # stands in for ~/.claude/sessions
rm -rf "$dir" && mkdir -p "$dir"
web="$PWD/.build/test-web"  # stands in for the built phone page
rm -rf "$web" && mkdir -p "$web/assets" && echo '<p>clawds</p>' > "$web/index.html" && echo 'x()' > "$web/assets/a.js"
CLAWD_NOTCH_TEST=1 CLAWD_NOTCH_PORT=$port CLAWD_NOTCH_PHONE_PORT=47481 CLAWD_NOTCH_PHONE_DIR="$web" CLAWD_NOTCH_SESSIONS="$dir" .build/ClawdNotch > .build/test.log 2>&1 &
pid=$!
trap 'kill $pid' EXIT
for i in 1 2 3 4 5 6 7 8 9 10; do curl -s -o /dev/null "http://127.0.0.1:$port/state" && break; perl -e 'select(undef,undef,undef,0.3)'; done

send() { printf '%s' "$2" | curl -s -m 2 -o /dev/null -H 'Expect:' --data-binary @- "http://127.0.0.1:$port/$1"; }
check() {  # check <jq filter that must be true> <what it means>
  if curl -s "http://127.0.0.1:$port/state" | jq -e "$1" > /dev/null; then echo "ok   $2"; else echo "FAIL $2"; curl -s "http://127.0.0.1:$port/state"; echo; exit 1; fi
}
s='"session_id":"t1","cwd":"/tmp/Saagii21"'
one='.sessions[] | select(.id=="t1")'

send hook "{$s,\"hook_event_name\":\"SessionStart\"}"
check "$one | .anim == \"movie\"" "new session is idle"
send hook "{$s,\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"hi\"}"
check "$one | .anim == \"wizard\"" "prompt -> thinking"
send hook "{$s,\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"ls\",\"description\":\"List files\"}}"
check "$one | .anim == \"coder\" and .detail == \"List files\"" "Bash -> coder with its description"
send hook "{$s,\"hook_event_name\":\"PostToolUse\",\"tool_name\":\"Bash\"}"
check "$one | .anim == \"wizard\"" "tool done -> thinking"
send hook "{$s,\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"/a/b/App.swift\"}}"
check "$one | .anim == \"builder\" and .detail == \"Editing App.swift\"" "Edit -> builder"
send hook "{$s,\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"mcp__claude_ai_Gmail__search_threads\",\"tool_input\":{}}"
check "$one | .anim == \"skater\"" "MCP tool -> skater"
send hook "{$s,\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"AskUserQuestion\",\"tool_input\":{\"questions\":[{\"question\":\"Which one?\"}]}}"
check "$one | .needsYou and .anim == \"voice\" and .detail == \"Asking: Which one?\"" "question -> needs you"
check '.alert' "question pops the notch open"
send hook "{$s,\"hook_event_name\":\"Notification\",\"notification_type\":\"idle_prompt\",\"message\":\"waiting\"}"
check "$one | .needsYou and .detail == \"Asking: Which one?\"" "idle reminder changes nothing"
send hook "{$s,\"hook_event_name\":\"PostToolUse\",\"tool_name\":\"AskUserQuestion\"}"
check "$one | (.needsYou | not) and .anim == \"wizard\"" "answered -> back to thinking"
send hook "{$s,\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"rm x\"}}"
send hook "{$s,\"hook_event_name\":\"PermissionRequest\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"rm x\"}}"
send hook "{$s,\"hook_event_name\":\"Notification\",\"notification_type\":\"permission_prompt\",\"message\":\"Claude needs your permission\"}"
check "$one | .needsYou and .detail == \"Wants permission: \$ rm x\"" "permission box -> needs you, one alert"
send hook "{$s,\"hook_event_name\":\"PostToolUseFailure\",\"tool_name\":\"Bash\"}"
check "$one | .needsYou | not" "denied -> cleared"
send status "{$s,\"model\":{\"display_name\":\"Opus 5.5\"},\"context_window\":{\"used_percentage\":31.4,\"context_window_size\":1000000}}"
check "$one | (.ctx * 10 | round) == 314 and .model == \"Opus 5.5\"" "status line -> context %"
big=$(head -c 3000000 /dev/zero | tr '\0' 'a')
send hook "{$s,\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"Read\",\"tool_input\":{\"file_path\":\"/x/big.txt\"},\"pad\":\"$big\"}"
check "$one | .anim == \"camera\"" "3 MB event still read"
send hook "{$s,\"hook_event_name\":\"Stop\"}"
check "$one | .anim == \"champ\"" "turn over -> champ"
send hook '{"session_id":"t2","cwd":"/tmp/other","hook_event_name":"UserPromptSubmit"}'
check '[.sessions[].id] == ["t2","t1"]' "busy session listed above the finished one"
send hook "{$s,\"hook_event_name\":\"SessionEnd\"}"
check "[.sessions[].id] == [\"t2\"]" "session end -> gone"
send hook 'not json'
check '.sessions | length == 1' "garbage ignored"

nap() { perl -e 'select(undef,undef,undef,1.4)'; }  # the app reads session files once a second
three='.sessions[] | select(.id=="t3")'
printf '{"pid":%s,"sessionId":"t3","cwd":"/tmp/live","kind":"interactive","status":"busy"}' $$ > "$dir/1.json"
printf '{"pid":999999,"sessionId":"t4","cwd":"/tmp/dead","kind":"interactive","status":"busy"}' > "$dir/2.json"
printf '{"pid":%s,"sessionId":"t5","cwd":"/tmp/print","kind":"sdk","status":"busy"}' $$ > "$dir/3.json"
nap
check "$three | .shown == \"wizard\"" "busy per Claude Code, no hook yet -> thinking"
check '[.sessions[].id] | index("t4") == null' "dead process -> not listed"
check '[.sessions[].id] | index("t5") == null' "claude -p run -> not listed"
send hook '{"session_id":"t3","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"description":"Run tests"}}'
check "$three | .shown == \"coder\"" "hook says what it is doing"
printf '{"pid":%s,"sessionId":"t3","cwd":"/tmp/live","kind":"interactive","status":"idle"}' $$ > "$dir/1.json"
nap
check "$three | .shown == \"movie\"" "Claude Code says idle (Esc) -> chilling, whatever the last hook said"
rm "$dir/1.json"
nap
check '[.sessions[].id] | index("t3") == null' "session file gone -> removed"
send vscode '{"link":"vscode://saagii.clawd-notch/focus?windowId=1","pids":[1,2]}'
check '.sessions | length >= 1' "VS Code window report accepted"

# Answering from the notch. A PermissionRequest hook waits on /permission; /decide stands in for the buttons (test copy only).
ask() { printf '%s' "$2" | curl -s -m 10 -H 'Expect:' --data-binary @- "http://127.0.0.1:$port/permission" > "$1" & apid=$!; perl -e 'select(undef,undef,undef,0.4)'; }
six='.sessions[] | select(.id=="t6")'
out=.build/answer.json
ask $out '{"session_id":"t6","cwd":"/tmp/p","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"rm x"}}'
check "$six | .pending == \"Bash\" and .needsYou" "permission box -> buttons in the notch"
send decide '{"session_id":"t6","decision":{"behavior":"allow"}}'
wait $apid  # just the hook's curl: a bare wait also waits on the app, forever
[ "$(jq -cS .hookSpecificOutput $out)" = '{"decision":{"behavior":"allow"},"hookEventName":"PermissionRequest"}' ] && echo "ok   Allow -> hook answers allow" || { echo "FAIL Allow"; cat $out; exit 1; }
check "$six | (.pending == null) and (.needsYou | not)" "answered -> buttons gone"

ask $out '{"session_id":"t6","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"rm y"}}'
send hook '{"session_id":"t6","hook_event_name":"PostToolUse","tool_name":"Read"}'
check "$six | .pending == \"Bash\" and .needsYou" "another tool finishing leaves the box alone"
send hook '{"session_id":"t6","hook_event_name":"PostToolUse","tool_name":"Bash"}'
wait $apid
[ ! -s $out ] && echo "ok   answered in the terminal -> hook let go with no answer" || { echo "FAIL release"; cat $out; exit 1; }
check "$six | .pending == null" "terminal answer -> buttons gone"

ask $out '{"session_id":"t6","hook_event_name":"PermissionRequest","tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"A?","options":[{"label":"x"},{"label":"y"}]},{"question":"B?","options":[{"label":"z"}]}]}}'
send decide '{"session_id":"t6","pick":"x"}'
check "$six | .pending == \"AskUserQuestion\" and .detail == \"Asking: B?\"" "first answer -> on to the next question"
send decide '{"session_id":"t6","pick":"z"}'
wait $apid
[ "$(jq -cS '.hookSpecificOutput.decision | [.behavior, .updatedInput.answers, (.updatedInput.questions | length)]' $out)" = '["allow",{"A?":"x","B?":"z"},2]' ] \
  && echo "ok   last answer -> all answers sent with the questions" || { echo "FAIL answers"; cat $out; exit 1; }

ask $out '{"session_id":"t6","hook_event_name":"PermissionRequest","tool_name":"ExitPlanMode","tool_input":{"plan":"do it"}}'
send decide '{"session_id":"t6","decision":{"behavior":"allow","updatedInput":{"plan":"do it"}}}'
wait $apid
[ "$(jq -c .hookSpecificOutput.decision.updatedInput $out)" = '{"plan":"do it"}' ] && echo "ok   plan approved with its input" || { echo "FAIL plan"; cat $out; exit 1; }

ask $out '{"session_id":"t6","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"ls"}}'
send hook '{"session_id":"t6","hook_event_name":"Stop"}'
wait $apid
[ ! -s $out ] && echo "ok   turn over -> hook let go" || { echo "FAIL stop release"; exit 1; }
printf '{"pid":%s,"sessionId":"t7","cwd":"/tmp/esc","kind":"interactive","status":"waiting"}' $$ > "$dir/4.json"
ask $out '{"session_id":"t7","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"ls"}}'
nap
check '.sessions[] | select(.id=="t7") | .pending == "Bash" and .needsYou' "box stays while Claude Code says waiting"
printf '{"pid":%s,"sessionId":"t7","cwd":"/tmp/esc","kind":"interactive","status":"idle"}' $$ > "$dir/4.json"
nap
wait $apid
[ ! -s $out ] && echo "ok   Esc in the terminal (session goes idle) -> hook let go" || { echo "FAIL esc release"; exit 1; }
check '.sessions[] | select(.id=="t7") | (.pending == null) and (.needsYou | not) and .shown == "movie"' "Esc -> buttons gone, chilling"

# The phone page (test copy: on 127.0.0.1:47481, no Tailscale, no caller check).
ph=http://127.0.0.1:47481
api() { curl -s -m 5 -H 'Expect:' -H 'Content-Type: application/json' "$@"; }
is() { if [ "$1" = "$2" ]; then echo "ok   $3"; else echo "FAIL $3: got [$1] want [$2]"; exit 1; fi; }
is "$(curl -s $ph/)" "<p>clawds</p>" "phone: / serves the page"
is "$(curl -s -D - $ph/assets/a.js | grep -i '^content-type' | tr -d '\r')" "Content-Type: text/javascript" "phone: scripts served as JavaScript"
is "$(curl -s --path-as-is $ph/../test.sh | head -c 20)" "" "phone: can't climb out of the page folder"
is "$(curl -s -H 'Host: evil.example:47481' $ph/api/state)" "" "phone: a request addressed to another site's name is refused (DNS rebinding)"

ask $out '{"session_id":"t6","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"rm -rf build"}}'
is "$(api $ph/api/state | jq -cS '.sessions[] | select(.id=="t6") | .ask')" '{"kind":"permission","multiSelect":false,"options":[],"step":null,"text":"$ rm -rf build"}' "phone: sees the whole command it would allow"
is "$(api -d '{"id":"t6","choice":"allow"}' $ph/api/answer | jq -r .ok)" "false" "phone: a write without X-Clawd is refused (cross-site forms)"
is "$(api -H 'X-Clawd: 1' -d '{"id":"t6","choice":"approve"}' $ph/api/answer | jq -r .error)" "That answer doesn't fit what's being asked" "phone: 'approve' doesn't answer a permission box"
is "$(api -H 'X-Clawd: 1' -d '{"id":"t6","choice":"allow"}' $ph/api/answer | jq -r .ok)" "true" "phone: Allow"
wait $apid
is "$(jq -cS .hookSpecificOutput.decision $out)" '{"behavior":"allow"}' "phone: Allow reaches Claude Code"
is "$(api -H 'X-Clawd: 1' -d '{"id":"t6","choice":"allow"}' $ph/api/answer | jq -r .error)" "Already answered" "phone: a second tap does nothing"

ask $out '{"session_id":"t6","hook_event_name":"PermissionRequest","tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"Which?","options":[{"label":"Red"},{"label":"Blue"}]}]}}'
is "$(api $ph/api/state | jq -c '.sessions[] | select(.id=="t6") | [.detail, .ask.text, .ask.options]')" '["Asking you","Which?",["Red","Blue"]]' "phone: question with its options"
is "$(api -H 'X-Clawd: 1' -d '{"id":"t6","pick":"Green"}' $ph/api/answer | jq -r .ok)" "false" "phone: an option that isn't offered is refused"
api -H 'X-Clawd: 1' -d '{"id":"t6","pick":"Blue"}' $ph/api/answer > /dev/null
wait $apid
is "$(jq -c .hookSpecificOutput.decision.updatedInput.answers $out)" '{"Which?":"Blue"}' "phone: picked option reaches Claude Code"

tx="$PWD/.build/t8.jsonl"
{ echo '{"type":"user","message":{"role":"user","content":"run the tests"},"timestamp":"2026-11-20T10:00:00.000Z"}'
  echo '{"type":"user","isMeta":true,"message":{"role":"user","content":"hidden"}}'
  echo '{"type":"user","message":{"role":"user","content":"<task-notification>x</task-notification>"}}'
  echo '{"type":"user","message":{"role":"user","content":"<command-name>/compact</command-name>"}}'
  echo '{"type":"assistant","message":{"content":[{"type":"text","text":"Running them."},{"type":"tool_use","name":"Bash","input":{"command":"npm test","description":"Run tests"}}]}}'
  echo '{"type":"user","message":{"content":[{"type":"tool_result","content":"secret output"}]}}'
  echo '{"type":"assistant","message":{"content":[{"type":"text","text":"All **25** pass."}]}}'; } > "$tx"
printf '{"pid":%s,"sessionId":"t8","cwd":"/tmp/type","kind":"interactive","status":"busy"}' $$ > "$dir/5.json"
send hook "{\"session_id\":\"t8\",\"hook_event_name\":\"UserPromptSubmit\",\"transcript_path\":\"$tx\"}"
nap
is "$(api "$ph/api/chat?id=t8" | jq -c '[.items[] | [.role, .text]]')" '[["user","run the tests"],["user","/compact"],["assistant","Running them."],["tool","Run tests"],["assistant","All **25** pass."]]' "phone: chat shows prompts, words and tools, not tags or tool output"
is "$(api $ph/api/state | jq -r '.sessions[] | select(.id=="t8") | .canType')" "false" "phone: no VS Code window known -> can't type"
is "$(api -H 'X-Clawd: 1' -d '{"id":"t8","text":"hi"}' $ph/api/send | jq -r .error)" "Open this session's VS Code window to type from your phone" "phone: typing without a terminal explains why"
inbox=.build/inbox.json
printf '{"link":"vscode://w1","pids":[%s]}' $$ | curl -s -m 10 -H 'Expect:' --data-binary @- "http://127.0.0.1:$port/vscode/inbox" > $inbox & ipid=$!
perl -e 'select(undef,undef,undef,0.4)'
is "$(api $ph/api/state | jq -r '.sessions[] | select(.id=="t8") | .canType')" "true" "phone: VS Code window waiting -> can type"
is "$(api -H 'X-Clawd: 1' -d '{"id":"t8","text":"  add a test\n"}' $ph/api/send | jq -r .ok)" "true" "phone: send"
wait $ipid
is "$(jq -cS . $inbox)" "{\"messages\":[{\"pid\":$$,\"text\":\"add a test\"}]}" "phone: prompt handed to VS Code for that terminal, trimmed"
ask $out '{"session_id":"t8","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"ls"}}'
is "$(api -H 'X-Clawd: 1' -d '{"id":"t8","text":"1"}' $ph/api/send | jq -r .error)" "Answer what it's asking first" "phone: no typing into a question box"
send hook '{"session_id":"t8","hook_event_name":"Stop"}'
wait $apid
echo "all passed"
