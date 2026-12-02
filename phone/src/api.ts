import { useEffect, useState } from "react"
import * as mock from "./mock"

export type Ask = {
  kind: "question" | "permission" | "plan"
  text: string
  options?: string[]
  multiSelect?: boolean
  step?: string | null
}

export type Session = {
  id: string
  name: string
  folder: string
  anim: string
  detail: string
  needsYou: boolean
  busy: boolean
  since: number
  ctx: number | null
  model: string | null
  canType: boolean
  ask: Ask | null
}

export type ChatItem = { role: "user" | "assistant" | "tool"; text: string; at: number }
export type Result = { ok: boolean; error?: string }

// Mock is opt-in only (?mock); a failing real API shows the offline banner, never fake data.
const useMock = new URLSearchParams(location.search).has("mock")

async function get<T>(path: string): Promise<T> {
  const res = await fetch(path, { cache: "no-store" })
  if (!res.ok) throw new Error(`HTTP ${res.status}`)
  return res.json()
}

async function post(path: string, body: object): Promise<Result> {
  try {
    const res = await fetch(path, {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-Clawd": "1" }, // the Mac refuses POSTs without X-Clawd
      body: JSON.stringify(body),
    })
    const data = await res.json().catch(() => null)
    if (data && typeof data.ok === "boolean") return data
    return { ok: false, error: `The Mac answered with HTTP ${res.status}` }
  } catch {
    return { ok: false, error: "Can't reach your Mac" }
  }
}

export const getState = (): Promise<{ sessions: Session[] }> =>
  useMock ? mock.state() : get("api/state")

export const getChat = (id: string): Promise<{ items: ChatItem[] }> =>
  useMock ? mock.chat(id) : get(`api/chat?id=${encodeURIComponent(id)}`)

export const answer = (id: string, body: { choice: string } | { pick: string }) =>
  useMock ? mock.answer(id, body) : post("api/answer", { id, ...body })

export const send = (id: string, text: string) =>
  useMock ? mock.send(id, text) : post("api/send", { id, text })

const savePush = (sub: PushSubscription) => post("api/push", sub.toJSON())
const fromB64url = (s: string) => Uint8Array.from(atob(s.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0))

/**
 * The app's own notifications. iOS offers them only to a Home Screen app on https, so `needed` stays false in Safari.
 * Once on, every launch re-sends the subscription so the Mac always has the current one.
 */
export function usePush() {
  const [needed, setNeeded] = useState(false)
  useEffect(() => {
    if (useMock || !("serviceWorker" in navigator) || !("PushManager" in window)) return
    navigator.serviceWorker
      .register("/sw.js")
      .then((reg) => reg.pushManager.getSubscription())
      .then((sub) => {
        if (sub) savePush(sub)
        else setNeeded(true)
      })
      .catch(() => {})
  }, [])

  const turnOn = async (): Promise<Result> => {
    try {
      if ((await Notification.requestPermission()) !== "granted")
        return { ok: false, error: "Notifications are off for Clawds. Turn them on in iPhone Settings → Notifications." }
      const { key } = await get<{ key: string }>("api/push")
      const reg = await navigator.serviceWorker.ready
      const result = await savePush(await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: fromB64url(key) }))
      if (result.ok) setNeeded(false)
      return result
    } catch (e) {
      return { ok: false, error: `Couldn't turn on notifications${e instanceof Error ? `: ${e.message}` : ""}` }
    }
  }

  return { needed, turnOn }
}

/** Calls `load` every `ms` while the page is visible, and right away when it comes back. */
export function usePoll<T>(load: () => Promise<T>, ms: number) {
  const [data, setData] = useState<T | null>(null)
  const [failed, setFailed] = useState(false)

  useEffect(() => {
    let alive = true
    let busy = false
    let timer = 0
    let last = ""
    const tick = async () => {
      if (busy) return
      clearTimeout(timer)
      if (!document.hidden) {
        busy = true
        try {
          const next = await load()
          const json = JSON.stringify(next)
          if (alive && json !== last) {
            last = json
            setData(next)
          }
          if (alive) setFailed(false)
        } catch {
          if (alive) setFailed(true)
        }
        busy = false
      }
      if (alive) timer = setTimeout(tick, ms)
    }
    const wake = () => !document.hidden && tick()
    document.addEventListener("visibilitychange", wake)
    tick()
    return () => {
      alive = false
      clearTimeout(timer)
      document.removeEventListener("visibilitychange", wake)
    }
  }, [load, ms])

  return { data, failed }
}

export function ago(since: number) {
  const mins = Math.floor((Date.now() / 1000 - since) / 60)
  return mins < 1 ? "just now" : mins < 60 ? `${mins}m ago` : `${Math.floor(mins / 60)}h ago`
}

export const status = (s: Session) => (s.busy ? s.detail : `${s.detail} · ${ago(s.since)}`)

export const ctxColor = (p: number) =>
  p < 50 ? "rgb(255 255 255 / 0.7)" : p < 80 ? "var(--warn)" : "var(--destructive)"
