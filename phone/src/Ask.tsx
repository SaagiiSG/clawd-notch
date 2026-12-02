import { useLayoutEffect, useRef, useState } from "react"
import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import { cn } from "@/lib/utils"
import { answer, type Ask as AskData, type Session } from "./api"

/** A new ask gets a fresh component, so a finished click never disables the next question. */
export const askKey = (s: Session) => `${s.id}|${s.ask?.kind}|${s.ask?.text}|${s.ask?.step}`

/** The buttons for whatever a session is asking. The box stays open on the Mac too; whichever answers first wins. */
export function Ask({ id, ask, compact = false }: { id: string; ask: AskData; compact?: boolean }) {
  const [busy, setBusy] = useState(false)
  const [done, setDone] = useState(false)
  const [error, setError] = useState("")
  const off = busy || done
  const options = ask.options ?? []
  const plan = ask.kind === "plan"

  const reply = async (body: { choice: string } | { pick: string }) => {
    setBusy(true)
    setError("")
    const r = await answer(id, body)
    setBusy(false)
    if (r.ok) setDone(true)
    else setError(r.error || "That didn't go through")
  }

  const btn = cn(
    "h-auto rounded-xl font-semibold whitespace-normal",
    compact ? "min-h-10 py-2 text-sm" : "min-h-11 py-2.5 text-[15px]"
  )

  return (
    <div className="flex flex-col gap-3">
      {ask.step && (
        <Badge variant="secondary" className="text-white/62">
          {ask.step}
        </Badge>
      )}
      <AskText
        text={ask.text}
        command={ask.kind === "permission" && ask.text.startsWith("$ ")}
        clamp={ask.kind === "permission"}
        compact={compact}
      />
      {ask.kind === "question" ? (
        ask.multiSelect || options.length === 0 ? (
          <Button variant="secondary" disabled className={btn}>
            Answer on the Mac
          </Button>
        ) : (
          <div className="flex flex-col gap-2">
            {options.map((o, i) => (
              <Button
                key={i}
                variant={i === 0 ? "default" : "secondary"}
                disabled={off}
                className={btn}
                onClick={() => reply({ pick: o })}
              >
                {o}
              </Button>
            ))}
          </div>
        )
      ) : (
        <div className="grid grid-cols-2 gap-2">
          <Button disabled={off} className={btn} onClick={() => reply({ choice: plan ? "approve" : "allow" })}>
            {plan ? "Approve plan" : "Allow"}
          </Button>
          <Button
            variant="secondary"
            disabled={off}
            className={btn}
            onClick={() => reply({ choice: plan ? "keep" : "deny" })}
          >
            {plan ? "Keep planning" : "Deny"}
          </Button>
        </div>
      )}
      {error && <p className="text-sm text-destructive">{error}</p>}
    </div>
  )
}

function AskText({ text, command, clamp, compact }: { text: string; command: boolean; clamp: boolean; compact: boolean }) {
  const ref = useRef<HTMLParagraphElement>(null)
  const [open, setOpen] = useState(false)
  const [long, setLong] = useState(false)

  useLayoutEffect(() => {
    const el = ref.current
    if (el && clamp) setLong(el.scrollHeight > el.clientHeight + 1)
  }, [text, clamp])

  return (
    <div>
      <p
        ref={ref}
        className={cn(
          "whitespace-pre-wrap text-white/88 wrap-anywhere",
          command
            ? "font-mono text-[13px] leading-relaxed"
            : compact
              ? "text-sm leading-snug font-medium"
              : "text-[15px] leading-snug font-medium",
          clamp && !open && "line-clamp-8"
        )}
      >
        {text}
      </p>
      {long && (
        <Button variant="link" size="sm" className="mt-1 h-auto px-0 text-white/62" onClick={() => setOpen(!open)}>
          {open ? "Show less" : "Show more"}
        </Button>
      )}
    </div>
  )
}
