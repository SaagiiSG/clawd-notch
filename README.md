# Clawd Notch

A Clawd for every Claude Code session, living in the MacBook notch. Each one acts out what its session is doing,
and the notch drops open with a sound when a session is waiting on you.

| Clawd | Means |
|---|---|
| Wizard | thinking |
| Coder | running a shell command |
| Builder | editing or writing a file |
| Camera | reading or searching files |
| Skater | on the web, or using an MCP tool |
| DJ | running a subagent |
| Voice, with a "!" | **needs you**: a question, a plan to approve, or a real permission box |
| Champ | just finished (8 seconds) |
| Cutter | compacting the context |
| Movie night | idle, waiting for your next prompt |

Hover the notch to see every session: its name, what it is doing, and how full its context is.
When a session asks you something, its row grows buttons, so you can answer without leaving what you're doing:
Allow / Deny for a permission box, Approve plan / Keep planning for a plan, or the options of a question
(pick-several questions say "Answer in terminal"). The box stays in the terminal too, and whichever you answer first wins.

Click a Clawd or a row to jump to that session's terminal. In VS Code it opens the exact terminal tab
(through the small extension in `vscode/`); in any other terminal app it brings that app forward.

## On your phone

Open `https://<this Mac's Tailscale name>:47480` in Safari on the iPhone, then Share → Add to Home Screen.
Every session with its Clawd; tap one to read it, answer it, or type a prompt into its VS Code terminal.
When a session needs you and you've been away from the Mac for 90 s, the phone gets a ping: the Home Screen app's own
notification once you tap **Turn on** in it (tapping the ping opens the app on that session), or ntfy with the Voice
Clawd until then.

- **Only your phone can connect.** The page listens on the Mac's Tailscale address only (never Wi-Fi or the
  internet), and hangs up on every caller except the phone's Tailscale IP in `~/.config/clawd-notch.json`
  (`{"phone": "100.x.y.z", "ntfy": "<topic>"}`, read live). Requests must also be addressed to the Mac by its
  Tailscale IP or name (stops DNS rebinding), and answers/prompts need an `X-Clawd: 1` header that another website
  can't send (stops cross-site form posts).
- **Typing** goes through the VS Code extension: it waits on `/vscode/inbox` and types each prompt into the terminal
  that holds the session, as a paste followed by Enter. Refused while the session shows a question or permission box.
- **https** uses the Let's Encrypt certificate Tailscale issues for the Mac's name, fetched from the Tailscale app at
  launch and daily after. iOS gives web apps notifications only over https.
- **Pings** say only which session needs you, never the question or command. The app's own pings are Web Push,
  encrypted for the phone (Apple's push service can't read them); the signing key and the phone's subscription are in
  `~/.config/clawd-notch-push.json`. ntfy pings pass through ntfy.sh.
- The page is a Vite + React + shadcn (Base UI) app in `phone/`; `build.sh` builds it into the app bundle.
  `npm run dev` in `phone/` with `?mock` in the URL shows fixture data.

## How it knows

- **Hooks** in `~/.claude/settings.json` send each Claude Code event to `http://127.0.0.1:47474/hook` with curl.
  Real events, no guessing. With bypass permissions on, "needs you" fires only for AskUserQuestion,
  ExitPlanMode, and permission boxes that actually appear.
- **The PermissionRequest hook** goes to `/permission` instead, and its curl waits (up to 1 hour) for your click;
  the app's reply is Claude Code's answer. Answer in the terminal, press Esc, or let the turn end, and the app lets
  the hook go with no answer. Only a click in the notch approves anything; nothing else on the Mac can.
- **`~/.claude/sessions/`**: Claude Code keeps a file per running session with its pid and whether it is busy.
  The app reads them every second, so every open session is listed at once, a session only counts as working
  while Claude Code says it is busy (pressing Esc included), and closed sessions drop off.
- **One line** in `~/.claude/statusline-command.sh` sends the status line data (context %) to `/status`.
- If the app is not running, curl fails quietly and Claude Code carries on.

## Build

    ./build.sh            # build, install to /Applications, restart
    ./test.sh             # feed fake events to a test copy on port 47475
    python3 tools/frames.py   # redraw the frames after changing the Clawds
    cd vscode && npx @vscode/vsce package --allow-missing-repository --skip-license -o clawd-notch.vsix
    code --install-extension vscode/clawd-notch.vsix   # the VS Code side of click-to-jump

The frames come from `make_clawds.py` in `Saagii21/goatagency/goat academy/caude code avatar/clawds/`.

## Remove

Quit from the menu bar Clawd, delete `/Applications/ClawdNotch.app`, run `code --uninstall-extension saagii.clawd-notch`,
then take the hooks back out:

    jq '.hooks |= with_entries(.value |= map(select(tostring | contains("47474") | not)))' ~/.claude/settings.json > /tmp/s && mv /tmp/s ~/.claude/settings.json
    sed -i '' '/Clawd Notch/d' ~/.claude/statusline-command.sh
