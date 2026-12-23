import { Check, Plus, X } from 'lucide-react'
import { colors, type Part } from '../models'

type Props = {
  parts: Part[]
  selected: number
  onSelect: (index: number) => void
  onAdd: () => void
  onRemove: () => void
  onEdit: (fields: Partial<Part>) => void
}

export function RegionInspector({
  parts,
  selected,
  onSelect,
  onAdd,
  onRemove,
  onEdit,
}: Props) {
  const part = parts[selected]
  return (
    <section className="panel inspector">
      <div className="panel-heading">
        <div>
          <h2>
            Regions <span className="pill">{parts.length}</span>
          </h2>
          <small>Label and refine each part</small>
        </div>
        <button
          className="icon-button add"
          aria-label="Add region"
          title="Add region"
          disabled={parts.length >= 99}
          onClick={onAdd}
        >
          <Plus size={19} />
        </button>
      </div>
      <div className="region-list">
        {parts.map((p, i) => (
          <button
            key={i}
            onClick={() => onSelect(i)}
            aria-pressed={selected === i}
            className={'region ' + (selected === i ? 'selected' : '')}
          >
            <span
              className="swatch"
              style={{ background: colors[i % colors.length] }}
            />
            <span className="region-number">
              {String(i + 1).padStart(2, '0')}
            </span>
            <span className="region-label">{p.label}</span>
            {p.selection.length && p.description.trim() && p.label.trim() ? (
              <Check size={15} className="region-check" />
            ) : (
              <span className="incomplete" />
            )}
          </button>
        ))}
        {!parts.length && (
          <p className="empty">Add a region or generate AI suggestions.</p>
        )}
      </div>
      {part && (
        <div className="region-edit">
          <div className="section-title">
            <span style={{ background: colors[selected % colors.length] }} />{' '}
            REGION {String(selected + 1).padStart(2, '0')}
            <button
              className="icon-button"
              title="Remove region"
              onClick={onRemove}
            >
              <X size={15} />
            </button>
          </div>
          <label>
            Region name
            <input
              value={part.label}
              maxLength={120}
              onChange={(e) => onEdit({ label: e.target.value })}
            />
          </label>
          <label>
            Spoken description
            <textarea
              value={part.description}
              maxLength={4000}
              onChange={(e) => onEdit({ description: e.target.value })}
              rows={4}
              placeholder="Explain what this part does…"
            />
          </label>
          <div className="region-stats">
            <span>Selected pixels</span>
            <b>
              {part.selection
                .filter((_, i) => i % 2)
                .reduce((a, b) => a + b, 0)
                .toLocaleString()}
            </b>
          </div>
        </div>
      )}
    </section>
  )
}
