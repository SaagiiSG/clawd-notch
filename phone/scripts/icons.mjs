// Draws the plain Clawd ("icon" frame) onto black PNGs for the home screen and the tab. No dependencies.
import { readFileSync, writeFileSync, mkdirSync } from "node:fs"
import { deflateSync, crc32 } from "node:zlib"

const { palette, anims } = JSON.parse(readFileSync(new URL("../src/frames.json", import.meta.url)))
const frame = anims.icon.frames[0]

function png(size, cell) {
  const w = frame[0].length * cell, h = frame.length * cell
  const x0 = Math.floor((size - w) / 2), y0 = Math.floor((size - h) / 2)
  const rows = Buffer.alloc(size * (size * 3 + 1)) // black RGB, filter byte 0 per row
  frame.forEach((line, y) => [...line].forEach((ch, x) => {
    if (ch === ".") return
    const [r, g, b] = [1, 3, 5].map((i) => parseInt(palette[ch].slice(i, i + 2), 16))
    for (let dy = 0; dy < cell; dy++) for (let dx = 0; dx < cell; dx++) {
      const o = (y0 + y * cell + dy) * (size * 3 + 1) + 1 + (x0 + x * cell + dx) * 3
      rows[o] = r; rows[o + 1] = g; rows[o + 2] = b
    }
  }))
  const chunk = (type, data) => {
    const len = Buffer.alloc(4); len.writeUInt32BE(data.length)
    const crc = Buffer.alloc(4); crc.writeUInt32BE(crc32(Buffer.concat([Buffer.from(type), data])))
    return Buffer.concat([len, Buffer.from(type), data, crc])
  }
  const ihdr = Buffer.alloc(13)
  ihdr.writeUInt32BE(size, 0); ihdr.writeUInt32BE(size, 4)
  ihdr[8] = 8; ihdr[9] = 2 // 8-bit RGB
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk("IHDR", ihdr), chunk("IDAT", deflateSync(rows)), chunk("IEND", Buffer.alloc(0)),
  ])
}

const out = new URL("../public/", import.meta.url)
mkdirSync(out, { recursive: true })
writeFileSync(new URL("apple-touch-icon.png", out), png(180, 7))
writeFileSync(new URL("favicon.png", out), png(32, 2))
