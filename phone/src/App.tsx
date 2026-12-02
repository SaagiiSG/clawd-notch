import { useEffect, useState, type CSSProperties } from "react"
import { BellRing } from "lucide-react"
import { Alert, AlertAction, AlertDescription } from "@/components/ui/alert"
import { Button } from "@/components/ui/button"
import { Card } from "@/components/ui/card"
import { Progress } from "@/components/ui/progress"
import { Skeleton } from "@/components/ui/skeleton"
import { cn } from "@/lib/utils"
import { ctxColor, getState, status, usePoll, usePush, type Session } from "./api"
import { Ask, askKey } from "./Ask"
import { Clawd } from "./Clawd"
import { Offline, SessionView } from "./Session"

const currentId = () => decodeURIComponent(location.hash.slice(1))

export default function App() {
  const [id, setId] = useState(currentId)
  useEffect(() => {
    const onHash = () => {
      setId(currentId())
      scrollTo(0, 0)
    }
    addEventListener("hashchange", onHash)
    return () => removeEventListener("hashchange", onHash)
  }, [])

  const { data, failed } = usePoll(getState, 1500)
  const sessions = data?.sessions

  if (id)
    return <SessionView key={id} id={id} s={sessions?.find((s) => s.id === id)} loaded={!!data} offline={failed} />

  const waiting = sessions?.filter((s) => s.needsYou).length ?? 0
  return (
    <main className="mx-auto max-w-xl px-4 pt-[calc(env(safe-area-inset-top)+24px)] pb-[calc(env(safe-area-inset-bottom)+24px)]">
      <header className="mb-5 px-1">
        <h1 className="text-[28px] leading-tight font-semibold tracking-tight">Clawds</h1>
        {!!sessions?.length && (
          <p className="mt-0.5 text-sm text-white/38">
            {sessions.length} {sessions.length === 1 ? "session" : "sessions"}
            {waiting > 0 && <span className="text-primary"> · {waiting} {waiting === 1 ? "needs" : "need"} you</span>}
          </p>
        )}
      </header>
      {failed && <Offline />}
      <TurnOnPings />
      {!sessions ? (
        <div className="flex flex-col gap-2">
          {[0, 1, 2].map((i) => (
            <Skeleton key={i} className="h-[68px] rounded-xl" />
          ))}
        </div>
      ) : sessions.length === 0 ? (
        <div className="flex flex-col items-center gap-5 pt-28">
          <Clawd anim="movie" size={4} />
          <p className="text-[15px] text-white/62">No Claude Code sessions</p>
        </div>
      ) : (
        <div className="flex flex-col gap-2">
          {sessions.map((s) => (
            <Row key={s.id} s={s} />
          ))}
        </div>
      )}
    </main>
  )
}

function TurnOnPings() {
  const { needed, turnOn } = usePush()
  const [error, setError] = useState<string>()
  if (!needed) return null
  return (
    <Alert className="mb-4 border-0 bg-card text-white/62">
      <BellRing />
      <AlertDescription className="text-white/62">{error ?? "Get a ping here when a session needs you"}</AlertDescription>
      <AlertAction>
        <Button size="sm" onClick={async () => setError((await turnOn()).error)}>
          Turn on
        </Button>
      </AlertAction>
    </Alert>
  )
}

function Row({ s }: { s: Session }) {
  const meta = [s.folder !== s.name ? s.folder : null, s.model].filter(Boolean).join(" · ")
  return (
    <Card className={cn("gap-0 py-0 ring-0", s.needsYou ? "bg-primary/16" : "bg-card")}>
      <Button
        variant="ghost"
        className="h-auto w-full justify-start gap-3 rounded-xl px-3 py-3 text-left font-normal whitespace-normal hover:bg-white/4 dark:hover:bg-white/4"
        onClick={() => (location.hash = s.id)}
      >
        <Clawd anim={s.anim} />
        <div className="flex min-w-0 flex-1 flex-col gap-0.5">
          <div className="flex items-baseline gap-2">
            <span className="min-w-0 flex-1 truncate text-[15px] font-semibold text-white">{s.name}</span>
            {s.ctx != null && (
              <span className="shrink-0 text-xs font-medium tabular-nums" style={{ color: ctxColor(s.ctx) }}>
                {Math.round(s.ctx)}%
              </span>
            )}
          </div>
          <span className={cn("truncate text-[13px]", s.needsYou ? "text-primary" : "text-white/62")}>{status(s)}</span>
          <div className="flex min-h-4 items-center gap-2">
            <span className="min-w-0 flex-1 truncate text-xs text-white/38">{meta}</span>
            {s.ctx != null && (
              <Progress
                value={s.ctx}
                aria-label="Context used"
                className="w-14 shrink-0 **:data-[slot=progress-indicator]:bg-(--tint) **:data-[slot=progress-track]:h-[3px] **:data-[slot=progress-track]:bg-white/12"
                style={{ "--tint": ctxColor(s.ctx) } as CSSProperties}
              />
            )}
          </div>
        </div>
      </Button>
      {s.ask && (
        <div className="pr-3 pb-3 pl-[78px]">
          <Ask key={askKey(s)} id={s.id} ask={s.ask} compact />
        </div>
      )}
    </Card>
  )
}
