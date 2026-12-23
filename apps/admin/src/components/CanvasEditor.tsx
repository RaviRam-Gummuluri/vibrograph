import { useState } from 'react'
import {
  Brush,
  Eraser,
  Lasso,
  Minus,
  Plus,
  Sparkles,
  SquareDashed,
  Undo2,
} from 'lucide-react'
import { MaskCanvas, type Tool } from '../MaskCanvas'
import type { Diagram } from '../models'

const tools = [
  { id: 'brush', icon: Brush, label: 'Brush' },
  { id: 'eraser', icon: Eraser, label: 'Eraser' },
  { id: 'lasso', icon: Lasso, label: 'Lasso' },
  { id: 'marquee', icon: SquareDashed, label: 'Marquee' },
] as const

type Props = {
  diagram: Diagram
  selected: number
  busy: boolean
  canUndo: boolean
  onUndo: () => void
  onSuggest: () => void
  onSelection: (selection: number[]) => void
}

export function CanvasEditor({
  diagram,
  selected,
  busy,
  canUndo,
  onUndo,
  onSuggest,
  onSelection,
}: Props) {
  const [tool, setTool] = useState<Tool>('brush')
  const [radius, setRadius] = useState(8)
  const [opacity, setOpacity] = useState(0.32)
  const [zoom, setZoom] = useState(1)
  const part = diagram.parts[selected]
  return (
    <section className="panel workspace-panel">
      <div className="panel-heading">
        <div>
          <h2>Diagram canvas</h2>
          <small>
            {diagram.width} × {diagram.height} px · Original image
          </small>
        </div>
        <button className="button ai" disabled={busy} onClick={onSuggest}>
          <Sparkles size={17} /> AI annotate
        </button>
      </div>
      <div className="canvas-toolbar">
        <div className="tool-group">
          {tools.map(({ id, icon: Icon, label }) => (
            <button
              key={id}
              className={'tool ' + (tool === id ? 'selected' : '')}
              title={label}
              aria-label={label}
              aria-pressed={tool === id}
              onClick={() => setTool(id)}
            >
              <Icon size={19} />
              <span>{label}</span>
            </button>
          ))}
        </div>
        <div className="toolbar-right">
          <button
            className="icon-button"
            title="Undo last edit"
            disabled={!canUndo}
            onClick={onUndo}
          >
            <Undo2 size={19} />
          </button>
          <span className="divider" />
          <button
            className="icon-button"
            title="Zoom out"
            onClick={() => setZoom((z) => Math.max(0.5, z - 0.25))}
          >
            <Minus size={17} />
          </button>
          <b>{Math.round(zoom * 100)}%</b>
          <button
            className="icon-button"
            title="Zoom in"
            onClick={() => setZoom((z) => Math.min(3, z + 0.25))}
          >
            <Plus size={17} />
          </button>
        </div>
      </div>
      <div className="canvas-stage">
        <div className="canvas-caption">
          <span>
            <span className="status-dot" /> Editing region{' '}
            {part ? selected + 1 : '—'}
          </span>
          <span>MASK VIEW</span>
        </div>
        <MaskCanvas
          diagram={diagram}
          selected={selected}
          tool={tool}
          radius={radius}
          opacity={opacity}
          zoom={zoom}
          onSelection={onSelection}
        />
        <div className="canvas-hint">
          <span>
            {part
              ? 'Draw on the diagram to refine ' + part.label + '.'
              : 'Add a region to begin annotating.'}
          </span>
          <span>Raster mask editor</span>
        </div>
      </div>
      <div className="canvas-footer">
        <label>
          Brush size{' '}
          <input
            aria-label="Brush size"
            type="range"
            min="2"
            max="40"
            value={radius}
            onChange={(e) => setRadius(+e.target.value)}
          />
          <b>{radius}px</b>
        </label>
        <label>
          Overlay{' '}
          <input
            aria-label="Overlay opacity"
            type="range"
            min=".05"
            max=".85"
            step=".05"
            value={opacity}
            onChange={(e) => setOpacity(+e.target.value)}
          />
          <b>{Math.round(opacity * 100)}%</b>
        </label>
      </div>
    </section>
  )
}
