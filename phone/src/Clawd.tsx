import { useEffect, useRef } from "react"
import data from "./frames.json"

type Anim = { frames: string[][]; order: number[] }
const anims: Record<string, Anim> = data.anims
const palette: Record<string, string> = data.palette
const all = Object.values(anims).flatMap((a) => a.frames)
// One fixed box for every pose, like the notch: poses are centred and stand on its floor.
const COLS = Math.max(...all.map((f) => f[0].length))
const ROWS = Math.max(...all.map((f) => f.length))
const still = matchMedia("(prefers-reduced-motion: reduce)").matches

/** A pixel-art Clawd; `size` is CSS pixels per cell. */
export function Clawd({ anim, size = 2 }: { anim: string; size?: number }) {
  const ref = useRef<HTMLCanvasElement>(null)
  const dpr = window.devicePixelRatio || 1
  const px = Math.max(1, Math.round(size * dpr)) // whole device pixels per cell keep the edges crisp

  useEffect(() => {
    const a = anims[anim] ?? anims.icon
    const canvas = ref.current!
    const ctx = canvas.getContext("2d")!
    ctx.imageSmoothingEnabled = false
    let shown = -1
    const draw = () => {
      // Same clock as the notch: every Clawd steps together, once per 150 ms.
      const f = a.order[Math.floor(Date.now() / 150) % a.order.length]
      if (f === shown) return
      shown = f
      const frame = a.frames[f]
      const x0 = Math.floor((COLS - frame[0].length) / 2)
      const y0 = ROWS - frame.length
      ctx.clearRect(0, 0, canvas.width, canvas.height)
      frame.forEach((row, y) => {
        for (let x = 0; x < row.length; x++) {
          if (row[x] === ".") continue
          ctx.fillStyle = palette[row[x]] ?? "#fff"
          ctx.fillRect((x0 + x) * px, (y0 + y) * px, px, px)
        }
      })
    }
    draw()
    if (still) return
    const timer = setInterval(draw, 150)
    return () => clearInterval(timer)
  }, [anim, px])

  return (
    <canvas
      ref={ref}
      aria-hidden
      width={COLS * px}
      height={ROWS * px}
      className="shrink-0 [image-rendering:pixelated]"
      style={{ width: (COLS * px) / dpr, height: (ROWS * px) / dpr }}
    />
  )
}
