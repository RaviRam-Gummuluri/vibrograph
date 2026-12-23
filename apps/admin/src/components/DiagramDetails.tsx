import { BookOpen } from 'lucide-react'
import type { Diagram } from '../models'

export function DiagramDetails({
  diagram,
  onEdit,
}: {
  diagram: Diagram
  onEdit: (fields: Partial<Diagram>) => void
}) {
  return (
    <section className="panel metadata">
      <div className="panel-heading">
        <div>
          <h2>Diagram details</h2>
          <small>Help students discover this diagram</small>
        </div>
        <BookOpen size={20} />
      </div>
      <div className="form-grid">
        <label>
          Title
          <input
            value={diagram.title}
            maxLength={200}
            onChange={(e) => onEdit({ title: e.target.value })}
          />
        </label>
        <label>
          Diagram ID
          <input
            value={diagram.id}
            maxLength={64}
            onChange={(e) => onEdit({ id: e.target.value })}
          />
        </label>
        <label>
          Subject
          <input
            value={diagram.subject}
            maxLength={100}
            onChange={(e) => onEdit({ subject: e.target.value })}
          />
        </label>
        <label>
          Chapter
          <input
            value={diagram.chapter}
            maxLength={200}
            onChange={(e) => onEdit({ chapter: e.target.value })}
          />
        </label>
        <label>
          Grades (comma separated)
          <input
            value={diagram.grades.join(',')}
            onChange={(e) =>
              onEdit({ grades: e.target.value.split(',').map((s) => s.trim()) })
            }
          />
        </label>
        <label>
          Search aliases
          <input
            value={diagram.aliases.join(', ')}
            onChange={(e) =>
              onEdit({
                aliases: e.target.value.split(',').map((s) => s.trim()),
              })
            }
          />
        </label>
      </div>
    </section>
  )
}
