import { useEffect, useRef, useState, type PointerEvent } from 'react'
import { colors, decodeMask, encodeMask, type Diagram } from './models'
export type Tool = 'brush' | 'eraser' | 'lasso' | 'marquee'
type Point = { x: number; y: number }
type Props = {
  diagram: Diagram
  selected: number
  tool: Tool
  radius: number
  opacity: number
  zoom: number
  onSelection: (runs: number[]) => void
}
export function MaskCanvas({
  diagram,
  selected,
  tool,
  radius,
  opacity,
  zoom,
  onSelection,
}: Props) {
  const canvas = useRef<HTMLCanvasElement>(null)
  const overlay = useRef<HTMLCanvasElement>(null)
  const viewport = useRef<HTMLDivElement>(null)
  const rasterBuffer = useRef<{
    canvas: HTMLCanvasElement
    data: ImageData
  } | null>(null)
  const [availableWidth, setAvailableWidth] = useState(850)
  const stroke = useRef<{ points: Point[]; mask: Uint8Array } | null>(null)
  const { width, height, parts, image } = diagram
  useEffect(() => {
    if (!viewport.current) return
    const observer = new ResizeObserver(([entry]) => {
      setAvailableWidth(Math.max(1, entry.contentRect.width))
    })
    observer.observe(viewport.current)
    return () => observer.disconnect()
  }, [])
  function paint(
    ctx: CanvasRenderingContext2D,
    mask: Uint8Array,
    color: string,
    alpha: number,
  ) {
    if (
      !rasterBuffer.current ||
      rasterBuffer.current.canvas.width !== width ||
      rasterBuffer.current.canvas.height !== height
    ) {
      const buffer = document.createElement('canvas')
      buffer.width = width
      buffer.height = height
      rasterBuffer.current = {
        canvas: buffer,
        data: ctx.createImageData(width, height),
      }
    }
    const { canvas: buffer, data } = rasterBuffer.current
    data.data.fill(0)
    const rgb = [1, 3, 5].map((i) => parseInt(color.slice(i, i + 2), 16))
    const a = Math.round(alpha * 255)
    for (let i = 0; i < mask.length; i++)
      if (mask[i]) {
        const p = i * 4
        data.data[p] = rgb[0]
        data.data[p + 1] = rgb[1]
        data.data[p + 2] = rgb[2]
        data.data[p + 3] = a
      }
    buffer.getContext('2d')!.putImageData(data, 0, 0)
    ctx.drawImage(buffer, 0, 0)
  }
  useEffect(() => {
    const ctx = canvas.current?.getContext('2d')
    if (!ctx) return
    ctx.clearRect(0, 0, width, height)
    parts.forEach((part, i) => {
      if (i !== selected)
        paint(
          ctx,
          decodeMask(part.selection, width * height),
          colors[i % colors.length],
          opacity * 0.6,
        )
    })
    restoreSelected()
  }, [parts, width, height, selected, opacity])
  function restoreSelected() {
    const ctx = overlay.current?.getContext('2d')
    if (!ctx) return
    ctx.clearRect(0, 0, width, height)
    if (parts[selected])
      paint(
        ctx,
        decodeMask(parts[selected].selection, width * height),
        colors[selected % colors.length],
        opacity,
      )
  }
  function point(event: PointerEvent<HTMLCanvasElement>): Point {
    const rect = event.currentTarget.getBoundingClientRect()
    return {
      x: Math.max(
        0,
        Math.min(width - 1, ((event.clientX - rect.left) * width) / rect.width),
      ),
      y: Math.max(
        0,
        Math.min(
          height - 1,
          ((event.clientY - rect.top) * height) / rect.height,
        ),
      ),
    }
  }
  function dab(mask: Uint8Array, p: Point) {
    for (
      let y = Math.max(0, Math.floor(p.y - radius));
      y <= Math.min(height - 1, Math.ceil(p.y + radius));
      y++
    )
      for (
        let x = Math.max(0, Math.floor(p.x - radius));
        x <= Math.min(width - 1, Math.ceil(p.x + radius));
        x++
      )
        if ((x - p.x) ** 2 + (y - p.y) ** 2 <= radius ** 2)
          mask[y * width + x] = tool === 'eraser' ? 0 : 1
  }
  function preview() {
    const ctx = overlay.current!.getContext('2d')!,
      s = stroke.current!
    ctx.clearRect(0, 0, width, height)
    paint(ctx, s.mask, colors[selected % colors.length], opacity)
    if (tool === 'brush' || tool === 'eraser') return
    ctx.strokeStyle = '#152d27'
    ctx.lineWidth = 1.5
    ctx.setLineDash([4, 3])
    ctx.beginPath()
    const start = s.points[0],
      end = s.points.at(-1)!
    if (tool === 'marquee')
      ctx.rect(start.x, start.y, end.x - start.x, end.y - start.y)
    else {
      ctx.moveTo(start.x, start.y)
      s.points.slice(1).forEach((p) => ctx.lineTo(p.x, p.y))
      ctx.closePath()
    }
    ctx.stroke()
    ctx.setLineDash([])
  }
  function down(event: PointerEvent<HTMLCanvasElement>) {
    if (!parts[selected]) return
    event.currentTarget.setPointerCapture(event.pointerId)
    const p = point(event)
    stroke.current = {
      points: [p],
      mask: decodeMask(parts[selected].selection, width * height),
    }
    if (tool === 'brush' || tool === 'eraser') dab(stroke.current.mask, p)
    preview()
  }
  function move(event: PointerEvent<HTMLCanvasElement>) {
    const s = stroke.current
    if (!s) return
    const p = point(event),
      last = s.points.at(-1)!
    if (tool === 'brush' || tool === 'eraser') {
      const count = Math.max(
        1,
        Math.ceil(
          Math.hypot(p.x - last.x, p.y - last.y) / Math.max(1, radius / 2),
        ),
      )
      for (let i = 1; i <= count; i++)
        dab(s.mask, {
          x: last.x + ((p.x - last.x) * i) / count,
          y: last.y + ((p.y - last.y) * i) / count,
        })
    }
    s.points.push(p)
    preview()
  }
  function finish(event: PointerEvent<HTMLCanvasElement>) {
    const s = stroke.current
    if (!s) return
    move(event)
    if (tool === 'lasso' || tool === 'marquee') {
      const temp = document.createElement('canvas')
      temp.width = width
      temp.height = height
      const ctx = temp.getContext('2d')!,
        a = s.points[0],
        b = s.points.at(-1)!
      ctx.beginPath()
      if (tool === 'marquee') ctx.rect(a.x, a.y, b.x - a.x, b.y - a.y)
      else {
        ctx.moveTo(a.x, a.y)
        s.points.slice(1).forEach((p) => ctx.lineTo(p.x, p.y))
        ctx.closePath()
      }
      ctx.fill()
      const data = ctx.getImageData(0, 0, width, height).data
      for (let i = 0; i < s.mask.length; i++)
        if (data[i * 4 + 3] > 127) s.mask[i] = 1
    }
    onSelection(encodeMask(s.mask))
    stroke.current = null
    overlay.current!.getContext('2d')!.clearRect(0, 0, width, height)
  }
  return (
    <div className="image-scroll" ref={viewport}>
      <div
        className="diagram-layer"
        style={{
          width: Math.min(availableWidth, 850, width * 1.45) * zoom,
          aspectRatio: width / height,
        }}
      >
        <img src={image} alt={diagram.title} draggable={false} />
        <canvas
          ref={canvas}
          width={width}
          height={height}
          className="mask-layer"
        />
        <canvas
          ref={overlay}
          width={width}
          height={height}
          className="draw-layer"
          onPointerDown={down}
          onPointerMove={move}
          onPointerUp={finish}
          onPointerCancel={() => {
            stroke.current = null
            restoreSelected()
          }}
          aria-label="Draw region mask"
        />
      </div>
    </div>
  )
}
