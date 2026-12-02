// Fixture data for ?mock (development and screenshots only).
import type { ChatItem, Result, Session } from "./api"

const now = Math.floor(Date.now() / 1000)
const opus = "Opus 5.5 (1M context)"

const sessions: Session[] = [
  {
    id: "q1", name: "Clawd phone page", folder: "clawd-notch", anim: "voice", detail: "Asking you",
    needsYou: true, busy: true, since: now - 40, ctx: 19.4, model: opus, canType: true,
    ask: {
      kind: "question", text: "Should the list show sessions that need you at the top, or keep them in the order they started?",
      options: ["Put them at the top", "Keep the start order"], multiSelect: false, step: "1 of 2",
    },
  },
  {
    id: "p1", name: "Clear old build caches", folder: "Developer", anim: "voice", detail: "Wants to run a command",
    needsYou: true, busy: true, since: now - 90, ctx: 63.2, model: "Sonnet 5.5", canType: false,
    ask: {
      kind: "permission",
      text: "$ find ~/Developer/tsetsegs ~/Developer/tsetsegs-solo -type d \\( -name node_modules -o -name .vite -o -name dist -o -name .turbo \\) -prune -mtime +14 -print0 | xargs -0 rm -rf && find ~/Developer -name '*.log' -size +5M -delete && rm -rf ~/Library/Caches/ms-playwright/chromium-* ~/.npm/_cacache && echo done",
    },
  },
  {
    id: "l1", name: "Live game offline mode", folder: "tsetsegs", anim: "voice", detail: "Plan ready",
    needsYou: true, busy: true, since: now - 300, ctx: 86.5, model: opus, canType: true,
    ask: { kind: "plan", text: "Keep the live game running when a student's phone drops off Wi-Fi for a few seconds" },
  },
  {
    id: "c1", name: "Run the notch tests", folder: "clawd-notch", anim: "coder", detail: "Running ./test.sh",
    needsYou: false, busy: true, since: now - 20, ctx: 41, model: opus, canType: true, ask: null,
  },
  {
    id: "w1", name: "Saagii21", folder: "Saagii21", anim: "wizard", detail: "Thinking",
    needsYou: false, busy: true, since: now - 8, ctx: null, model: null, canType: true, ask: null,
  },
  {
    id: "m1", name: "Profile page polish", folder: "tsetsegs-solo", anim: "movie", detail: "Done",
    needsYou: false, busy: false, since: now - 14 * 60, ctx: 27.8, model: opus, canType: true, ask: null,
  },
  {
    id: "m2", name: "Rotaract timeline tab", folder: "rotaract-hub", anim: "movie", detail: "Done",
    needsYou: false, busy: false, since: now - 3 * 3600 - 600, ctx: 52.1, model: "Sonnet 5.5", canType: true, ask: null,
  },
]

const t = now - 600
const items: ChatItem[] = [
  { role: "user", text: "the list feels cramped on my phone, can you fix the spacing and run the tests", at: t },
  { role: "tool", text: "Read · src/App.tsx", at: t + 5 },
  { role: "tool", text: "Grep · gap-1", at: t + 7 },
  {
    role: "assistant",
    text: "Found it. The rows use `gap-1`, so the cards touch on a 390 px screen. I changed it to `gap-2` and gave each card **12 px** of padding.",
    at: t + 20,
  },
  { role: "tool", text: "Edit · src/App.tsx", at: t + 25 },
  { role: "tool", text: "Bash · Run tests", at: t + 30 },
  {
    role: "assistant",
    text: [
      "All **25** tests pass.",
      "",
      "| Suite | Tests | Passed | Failed | Time | Slowest test |",
      "|---|---:|---:|---:|---:|---|",
      "| hooks | 9 | 9 | 0 | 0.4 s | permission box waits for a click |",
      "| server | 11 | 11 | 0 | 1.2 s | test copy listens on port 47475 |",
      "| frames | 5 | 5 | 0 | 0.1 s | every pose fits the 27 x 21 box |",
      "",
      "The slowest suite is `server`, because it starts a real listener.",
    ].join("\n"),
    at: t + 60,
  },
  { role: "user", text: "nice. how does the page know when to ask the Mac again?", at: t + 120 },
  { role: "tool", text: "Read · src/api.ts", at: t + 125 },
  {
    role: "assistant",
    text: [
      "It waits between requests and skips them while the page is hidden:",
      "",
      "```ts",
      "const tick = async () => {",
      "  if (!document.hidden) setData(await load())",
      "  timer = setTimeout(tick, 1500)",
      "}",
      "```",
      "",
      "When you come back to the page it asks right away, so you never look at old data.",
    ].join("\n"),
    at: t + 140,
  },
  { role: "user", text: "and if I'm on the bus and a session asks me something?", at: t + 200 },
  {
    role: "assistant",
    text: [
      "You can answer from the list without opening the session:",
      "",
      "1. Sessions that need you sit at the top",
      "2. Each one shows its question and buttons",
      "3. Your tap wins if you answer before the terminal does",
    ].join("\n"),
    at: t + 215,
  },
  { role: "tool", text: "Bash · npm run build", at: t + 230 },
]

const wait = <T>(value: T, ms = 300) => new Promise<T>((r) => setTimeout(() => r(value), ms))

export const state = () => wait({ sessions: structuredClone(sessions) }, 0)

export const chat = (_id: string) => wait({ items: structuredClone(items) }, 0)

export function answer(id: string, _body: object): Promise<Result> {
  const s = sessions.find((x) => x.id === id)
  if (s) Object.assign(s, { ask: null, needsYou: false, anim: "wizard", detail: "Thinking", since: Math.floor(Date.now() / 1000) })
  return wait({ ok: true })
}

export function send(_id: string, text: string): Promise<Result> {
  items.push({ role: "user", text, at: Math.floor(Date.now() / 1000) })
  return wait({ ok: true })
}
