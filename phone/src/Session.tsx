import { memo, useCallback, useEffect, useLayoutEffect, useRef, useState } from "react"
import Markdown, { type Components } from "react-markdown"
import remarkGfm from "remark-gfm"
import { ArrowUp, Check, ChevronLeft, LoaderCircle, WifiOff } from "lucide-react"
import { Alert, AlertDescription } from "@/components/ui/alert"
import { Button } from "@/components/ui/button"
import { Card, CardContent } from "@/components/ui/card"
import { Skeleton } from "@/components/ui/skeleton"
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table"
import { Textarea } from "@/components/ui/textarea"
import { cn } from "@/lib/utils"
import { getChat, send, status, usePoll, type ChatItem, type Session } from "./api"
import { Ask, askKey } from "./Ask"
import { Clawd } from "./Clawd"

export function SessionView({ id, s, loaded, offline }: { id: string; s?: Session; loaded: boolean; offline: boolean }) {
  const loadChat = useCallback(() => getChat(id), [id])
  const { data } = usePoll(loadChat, 2000)
  const items = data?.items

  // Follow the newest message, unless you scrolled up to read.
  const stick = useRef(true)
  useEffect(() => {
    const onScroll = () => {
      stick.current = innerHeight + scrollY >= document.documentElement.scrollHeight - 80
    }
    addEventListener("scroll", onScroll, { passive: true })
    return () => removeEventListener("scroll", onScroll)
  }, [])
  useLayoutEffect(() => {
    if (stick.current) scrollTo(0, document.documentElement.scrollHeight)
  }, [items, s?.ask])

  return (
    <div className="flex min-h-dvh flex-col">
      <header className="sticky top-0 z-10 bg-black pt-[env(safe-area-inset-top)]">
        <div className="mx-auto flex max-w-xl items-center gap-2 py-2 pr-4 pl-1.5">
          <Button
            variant="ghost"
            size="icon-lg"
            className="size-11 rounded-full"
            aria-label="Back to all sessions"
            onClick={() => (location.hash = "")}
          >
            <ChevronLeft className="size-6" />
          </Button>
          {s && <Clawd anim={s.anim} />}
          <div className="flex min-w-0 flex-1 flex-col gap-0.5 pl-1">
            <span className="truncate text-[15px] font-semibold">{s?.name ?? ""}</span>
            {s && (
              <span className={cn("truncate text-[13px]", s.needsYou ? "text-primary" : "text-white/62")}>
                {status(s)}
              </span>
            )}
          </div>
        </div>
      </header>

      <main className="mx-auto w-full max-w-xl flex-1 px-4 pt-3 pb-6">
        {offline && <Offline />}
        {loaded && !s ? (
          <p className="py-16 text-center text-sm text-white/38">This session has ended.</p>
        ) : !items ? (
          <div className="flex flex-col gap-3 pt-2">
            <Skeleton className="ml-auto h-10 w-3/5 rounded-2xl" />
            <Skeleton className="h-4 w-11/12" />
            <Skeleton className="h-4 w-4/5" />
            <Skeleton className="h-4 w-2/3" />
          </div>
        ) : items.length === 0 ? (
          <p className="py-16 text-center text-sm text-white/38">Nothing here yet.</p>
        ) : (
          items.map((it, i) => <Item key={`${it.at}-${i}`} item={it} afterTool={items[i - 1]?.role === "tool"} />)
        )}
      </main>

      {s && (
        <footer className="sticky bottom-0 z-10 bg-black pb-[calc(env(safe-area-inset-bottom)+10px)]">
          <div className="mx-auto flex max-w-xl flex-col gap-3 px-4 pt-2">
            {s.ask && (
              <Card className="bg-primary/16 py-0 ring-0">
                <CardContent className="max-h-[45dvh] overflow-y-auto py-4">
                  <Ask key={askKey(s)} id={id} ask={s.ask} />
                </CardContent>
              </Card>
            )}
            <Composer id={id} canType={s.canType} />
          </div>
        </footer>
      )}
    </div>
  )
}

export function Offline() {
  return (
    <Alert className="mb-4 border-0 bg-card text-white/62">
      <WifiOff />
      <AlertDescription className="text-white/62">Can't reach your Mac — is Tailscale on?</AlertDescription>
    </Alert>
  )
}

const Item = memo(function Item({ item, afterTool }: { item: ChatItem; afterTool: boolean }) {
  if (item.role === "tool")
    return <p className={cn("truncate text-xs text-white/38", afterTool ? "mt-1.5" : "mt-5 first:mt-0")}>{item.text}</p>
  if (item.role === "user")
    return (
      <div className="mt-5 flex justify-end first:mt-0">
        <p className="max-w-[85%] rounded-2xl rounded-br-md bg-white/12 px-3.5 py-2 text-[15px] leading-snug whitespace-pre-wrap wrap-anywhere">
          {item.text}
        </p>
      </div>
    )
  return (
    <div className="md mt-4 text-[15px] leading-[1.55] text-white/90 first:mt-0">
      <Markdown remarkPlugins={[remarkGfm]} components={md} disallowedElements={["img"]}>
        {item.text}
      </Markdown>
    </div>
  )
})

// No rehype-raw: HTML inside transcript text shows as text, never as markup. Images are dropped so the page loads nothing remote.
const md: Components = {
  a: ({ node, ...p }) => <a {...p} target="_blank" rel="noreferrer" />,
  table: ({ node, ...p }) => <Table {...p} />,
  thead: ({ node, ...p }) => <TableHeader {...p} />,
  tbody: ({ node, ...p }) => <TableBody {...p} />,
  tr: ({ node, ...p }) => <TableRow className="hover:bg-transparent" {...p} />,
  th: ({ node, ...p }) => <TableHead className="px-3 text-white/62" {...p} />,
  td: ({ node, ...p }) => <TableCell className="px-3" {...p} />,
}

function Composer({ id, canType }: { id: string; canType: boolean }) {
  const [text, setText] = useState("")
  const [phase, setPhase] = useState<"idle" | "sending" | "sent">("idle")
  const [error, setError] = useState("")

  const submit = async () => {
    const t = text.trim()
    if (!t || phase === "sending") return
    setPhase("sending")
    setError("")
    const r = await send(id, t)
    if (r.ok) {
      setText("") // only cleared once the Mac has it, so a failed send keeps your words
      setPhase("sent")
      setTimeout(() => setPhase((p) => (p === "sent" ? "idle" : p)), 2000)
    } else {
      setPhase("idle")
      setError(r.error || "That didn't go through")
    }
  }

  const hint = !canType ? "Open this session's VS Code window to type from here" : error || (phase === "sent" ? "Sent" : "")

  return (
    <div>
      <form
        className="flex items-end gap-2"
        onSubmit={(e) => {
          e.preventDefault()
          submit()
        }}
      >
        <Textarea
          rows={1}
          value={text}
          onChange={(e) => setText(e.target.value)}
          disabled={!canType}
          placeholder="Message Claude"
          aria-label="Message"
          className="max-h-40 min-h-11 resize-none rounded-[22px] bg-card px-4 py-2.5 text-base md:text-base dark:bg-card"
        />
        <Button
          type="submit"
          size="icon-lg"
          className="size-11 rounded-full"
          disabled={!canType || !text.trim() || phase === "sending"}
          aria-label="Send"
        >
          {phase === "sending" ? (
            <LoaderCircle className="size-5 animate-spin" />
          ) : phase === "sent" ? (
            <Check className="size-5" />
          ) : (
            <ArrowUp className="size-5" />
          )}
        </Button>
      </form>
      {hint && (
        <p role="status" className={cn("px-4 pt-1.5 text-xs", error ? "text-destructive" : "text-white/38")}>
          {hint}
        </p>
      )}
    </div>
  )
}
