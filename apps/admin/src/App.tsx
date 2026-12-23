import { useRef, useState } from 'react'
import {
  Activity,
  ArrowUpRight,
  BookOpen,
  Check,
  ChevronDown,
  ChevronRight,
  CloudUpload,
  Database,
  FolderOpen,
  Layers3,
  LockKeyhole,
  LogOut,
  Menu,
  Plus,
  Scan,
  Search,
  Settings2,
  Upload,
  X,
} from 'lucide-react'
import heart from '../../mobile/assets/student/heart.v1.json'
import manifest from '../../../version.json'
import { StudioApi } from './api'
import { CanvasEditor } from './components/CanvasEditor'
import { RegionInspector } from './components/RegionInspector'
import { DiagramDetails } from './components/DiagramDetails'
import { ReviewPanel } from './components/ReviewPanel'
import {
  loadImage,
  slug,
  type Diagram,
  type Part,
  type CatalogEntry,
  type DraftSummary,
} from './models'

const sample: Diagram = {
  ...heart,
  id: 'heart',
  title: 'Human heart',
  subject: 'Biology',
  chapter: 'Circulatory system',
  grades: ['8', '9', '10'],
  aliases: ['heart', 'cardiac anatomy'],
  parts: heart.parts.map((p) => ({
    label: p.label,
    description: p.description || '',
    selection: p.selection,
  })),
}
type View = 'workspace' | 'library' | 'published'
export function App() {
  const [diagram, setDiagram] = useState<Diagram>(sample)
  const [selected, setSelected] = useState(0)
  const [history, setHistory] = useState<Diagram[]>([])
  const [view, setView] = useState<View>('workspace')
  const [drafts, setDrafts] = useState<DraftSummary[]>([])
  const [catalog, setCatalog] = useState<CatalogEntry[]>([])
  const [query, setQuery] = useState('')
  const [token, setToken] = useState('')
  const [tokenInput, setTokenInput] = useState('')
  const [login, setLogin] = useState(false)
  const [busy, setBusy] = useState('')
  const [message, setMessage] = useState('')
  const [reviewed, setReviewed] = useState(false)
  const [findings, setFindings] = useState<string[] | null>(null)
  const [saved, setSaved] = useState(false)
  const [published, setPublished] = useState(false)
  const [mobileNav, setMobileNav] = useState(false)
  const upload = useRef<HTMLInputElement>(null)
  const api = new StudioApi(token)
  const count = diagram.parts.filter(
    (p) => p.selection.length > 0 && p.description.trim() && p.label.trim(),
  ).length
  function change(next: Diagram) {
    setHistory((h) => [...h.slice(-19), diagram])
    setDiagram(next)
    setReviewed(false)
    setFindings(null)
    setSaved(false)
    setPublished(false)
  }
  function edit(fields: Partial<Diagram>) {
    change({ ...diagram, ...fields })
  }
  function editPart(fields: Partial<Part>) {
    edit({
      parts: diagram.parts.map((p, i) =>
        i === selected ? { ...p, ...fields } : p,
      ),
    })
  }
  function open(next: Diagram) {
    setDiagram(next)
    setSelected(0)
    setHistory([])
    setReviewed(false)
    setFindings(null)
    setSaved(false)
    setPublished(false)
    setView('workspace')
    setMessage('')
  }
  async function action(label: string, work: () => Promise<void>) {
    setBusy(label)
    setMessage('')
    try {
      await work()
    } catch (error) {
      setMessage(
        error instanceof Error ? error.message : 'Something went wrong',
      )
    } finally {
      setBusy('')
    }
  }
  async function connect() {
    await action('Connecting', async () => {
      const trial = new StudioApi(tokenInput.trim())
      const items = await trial.drafts()
      setToken(tokenInput.trim())
      setTokenInput('')
      setDrafts(items)
      setLogin(false)
      setMessage('Connected to the admin service.')
    })
  }
  function requireSession(callback: () => void) {
    if (!token) {
      setLogin(true)
      return
    }
    callback()
  }
  function navigate(next: View) {
    setView(next)
    setMobileNav(false)
    setQuery('')
    if (next === 'library' && token)
      void action('Loading drafts', async () => setDrafts(await api.drafts()))
    if (next === 'published')
      void action('Loading catalogue', async () =>
        setCatalog((await api.catalog()).diagrams),
      )
  }
  function addRegion() {
    if (diagram.parts.length >= 99) return
    edit({
      parts: [
        ...diagram.parts,
        { label: 'New region', description: '', selection: [] },
      ],
    })
    setSelected(diagram.parts.length)
  }
  function undo() {
    const previous = history.at(-1)
    if (!previous) return
    setDiagram(previous)
    setHistory((h) => h.slice(0, -1))
    setSelected((s) => Math.max(0, Math.min(s, previous.parts.length - 1)))
    setSaved(false)
    setPublished(false)
    setReviewed(false)
    setFindings(null)
  }
  async function onUpload(file: File) {
    await action('Importing', async () => {
      const image = await loadImage(file)
      const title = file.name.replace(/\.[^.]+$/, '').replace(/[-_]/g, ' ')
      open({
        ...image,
        id: slug(title).slice(0, 55) + '-' + crypto.randomUUID().slice(0, 8),
        title,
        subject: 'Biology',
        chapter: '',
        grades: ['8'],
        aliases: [],
        parts: [],
      })
    })
  }
  function removeRegion() {
    edit({ parts: diagram.parts.filter((_, i) => i !== selected) })
    setSelected((s) => Math.max(0, s - 1))
  }
  function suggestRegions() {
    requireSession(
      () =>
        void action('Generating AI regions', async () => {
          const result = await api.suggest(diagram)
          if (!result.parts.length) throw new Error('No regions found')
          edit({ parts: result.parts })
          setSelected(0)
          setMessage(
            'AI regions generated. Review every mask before publishing.',
          )
        }),
    )
  }
  function reviewMasks() {
    requireSession(
      () =>
        void action('Reviewing masks', async () => {
          const result = await api.review(diagram)
          setFindings(result.findings)
        }),
    )
  }
  function publishDiagram() {
    requireSession(
      () =>
        void action('Publishing', async () => {
          await api.publish(diagram)
          setSaved(true)
          setPublished(true)
          setMessage('Diagram published to the student catalogue.')
        }),
    )
  }
  return (
    <div className="app">
      <aside className={'sidebar ' + (mobileNav ? 'sidebar-open' : '')}>
        <div className="brand">
          <div className="brand-icon">
            <Activity size={25} strokeWidth={2.5} />
          </div>
          <div>
            <strong>
              vibrograph<span>.</span>
            </strong>
            <small>STUDIO</small>
          </div>
        </div>
        <div className="workspace-badge">
          <div className="workspace-avatar">V</div>
          <div>
            <b>VibroGraph</b>
            <small>Admin workspace</small>
          </div>
          <ChevronDown size={15} />
        </div>
        <div className="nav-label">WORKSPACE</div>
        <nav>
          <button
            className={view === 'workspace' ? 'nav active' : 'nav'}
            onClick={() => navigate('workspace')}
          >
            <Scan size={18} /> Annotation studio{' '}
            <ChevronRight size={15} className="nav-end" />
          </button>
          <button
            className={view === 'library' ? 'nav active' : 'nav'}
            onClick={() => navigate('library')}
          >
            <FolderOpen size={18} /> Diagram library
          </button>
          <button
            className={view === 'published' ? 'nav active' : 'nav'}
            onClick={() => navigate('published')}
          >
            <Database size={18} /> Published catalogue
          </button>
        </nav>
        <div className="sidebar-bottom">
          <div className="sidebar-card">
            <div className="mini-icon">
              <Layers3 size={20} />
            </div>
            <b>Publication checklist</b>
            <p>
              {count} of {diagram.parts.length} regions complete.{' '}
              {reviewed ? 'Expert review confirmed.' : 'Expert review pending.'}
            </p>
          </div>
          <button className="nav" onClick={() => setLogin(true)}>
            <Settings2 size={18} /> Connection settings
          </button>
          <div className="profile">
            <div className="avatar">AD</div>
            <div>
              <b>Administrator</b>
              <small>
                {token ? 'Connected' : 'Local workspace'} · v{manifest.version}
              </small>
            </div>
            {token && (
              <button
                className="icon-button"
                title="Sign out"
                onClick={() => {
                  setToken('')
                  setDrafts([])
                  setMessage('Signed out')
                }}
              >
                <LogOut size={16} />
              </button>
            )}
          </div>
        </div>
      </aside>
      <main className="main">
        <header className="topbar">
          <button
            className="mobile-menu icon-button"
            onClick={() => setMobileNav(!mobileNav)}
            aria-label="Open navigation"
          >
            <Menu size={22} />
          </button>
          <div className="breadcrumb">
            <span>Workspace</span>
            <ChevronRight size={14} />
            <b>
              {view === 'workspace'
                ? 'Annotation studio'
                : view === 'library'
                  ? 'Diagram library'
                  : 'Published catalogue'}
            </b>
          </div>
          <div className="top-actions">
            <span className="connection">
              <i className={token ? 'online' : ''} />
              {token ? 'Connected' : 'Local mode'}
            </span>
            <button className="button secondary" onClick={() => setLogin(true)}>
              <LockKeyhole size={16} />
              {token ? 'Admin' : 'Connect admin'}
            </button>
          </div>
        </header>
        <input
          type="file"
          accept="image/png,image/jpeg,image/webp"
          ref={upload}
          hidden
          onChange={(e) => {
            const file = e.target.files?.[0]
            if (file) void onUpload(file)
            e.target.value = ''
          }}
        />
        <div className="content" inert={!!busy}>
          {view === 'workspace' ? (
            <>
              <div className="page-heading">
                <div>
                  <div className="eyebrow">
                    <span className="status-dot" /> ANNOTATION WORKSPACE
                  </div>
                  <h1>{diagram.title}</h1>
                  <p>Create precise tactile regions for accessible learning.</p>
                </div>
                <div className="heading-actions">
                  <button
                    className="button secondary"
                    onClick={() => upload.current?.click()}
                  >
                    <Upload size={17} /> Import diagram
                  </button>
                  <button
                    className="button secondary"
                    disabled={!!busy}
                    onClick={() =>
                      requireSession(
                        () =>
                          void action('Saving draft', async () => {
                            await api.save(diagram)
                            setSaved(true)
                            setMessage('Draft saved successfully.')
                          }),
                      )
                    }
                  >
                    <CloudUpload size={17} /> {saved ? 'Saved' : 'Save draft'}
                  </button>
                  <button
                    className="button primary"
                    onClick={() =>
                      document.getElementById('review-panel')?.scrollIntoView({
                        behavior: 'smooth',
                        block: 'center',
                      })
                    }
                  >
                    Review &amp; publish <ArrowUpRight size={17} />
                  </button>
                </div>
              </div>
              <div className="progress-bar">
                <div className="progress-step completed">
                  <span>
                    <Check size={13} />
                  </span>{' '}
                  Import image
                </div>
                <ChevronRight size={15} />
                <div className="progress-step current">
                  <span>2</span> Annotate regions
                </div>
                <ChevronRight size={15} />
                <div
                  className={'progress-step ' + (reviewed ? 'completed' : '')}
                >
                  <span>{reviewed ? <Check size={13} /> : 3}</span> Expert
                  review
                </div>
                <ChevronRight size={15} />
                <div
                  className={'progress-step ' + (published ? 'completed' : '')}
                >
                  <span>{published ? <Check size={13} /> : 4}</span>{' '}
                  {published ? 'Published' : 'Publish'}
                </div>
                <span className="progress-count">
                  {count}/{diagram.parts.length} regions complete
                </span>
              </div>
              <div className="editor-grid">
                <CanvasEditor
                  diagram={diagram}
                  selected={selected}
                  busy={!!busy}
                  canUndo={history.length > 0}
                  onUndo={undo}
                  onSuggest={suggestRegions}
                  onSelection={(selection) => editPart({ selection })}
                />
                <RegionInspector
                  parts={diagram.parts}
                  selected={selected}
                  onSelect={setSelected}
                  onAdd={addRegion}
                  onRemove={removeRegion}
                  onEdit={editPart}
                />{' '}
              </div>
              <div className="bottom-grid">
                <DiagramDetails diagram={diagram} onEdit={edit} />
                <ReviewPanel
                  count={count}
                  total={diagram.parts.length}
                  reviewed={reviewed}
                  published={published}
                  findings={findings}
                  busy={!!busy}
                  onReviewed={setReviewed}
                  onReview={reviewMasks}
                  onPublish={publishDiagram}
                />
              </div>{' '}
            </>
          ) : (
            <>
              <div className="page-heading">
                <div>
                  <div className="eyebrow">CONTENT MANAGEMENT</div>
                  <h1>
                    {view === 'library'
                      ? 'Diagram library'
                      : 'Published catalogue'}
                  </h1>
                  <p>
                    {view === 'library'
                      ? 'Manage and continue your annotation drafts.'
                      : 'Browse diagrams available to the student app.'}
                  </p>
                </div>
                <button
                  className="button primary"
                  onClick={() => upload.current?.click()}
                >
                  <Plus size={18} /> New diagram
                </button>
              </div>
              <div className="library-toolbar">
                <Search size={18} />
                <input
                  placeholder="Find by title or subject"
                  value={query}
                  onChange={(e) => setQuery(e.target.value)}
                />
              </div>
              <div className="library-grid">
                {view === 'library'
                  ? [
                      {
                        ...sample,
                        regionCount: sample.parts.length,
                        isSample: true,
                      },
                      ...drafts.map((d) => ({ ...d, isSample: false })),
                    ]
                      .filter((d) =>
                        (d.title + ' ' + d.subject)
                          .toLowerCase()
                          .includes(query.toLowerCase()),
                      )
                      .map((d, i) => (
                        <button
                          className="library-card"
                          key={d.id + i}
                          onClick={() =>
                            d.isSample
                              ? open(sample)
                              : void action('Opening draft', async () =>
                                  open(await api.draft(d.id)),
                                )
                          }
                        >
                          {d.isSample ? (
                            <img src={sample.image} alt="" />
                          ) : (
                            <div className="published-art">
                              <Layers3 size={38} />
                            </div>
                          )}
                          <span className="pill">
                            {d.isSample ? 'Sample' : 'Draft'}
                          </span>
                          <h3>{d.title}</h3>
                          <p>
                            {d.subject} · {d.regionCount} regions
                          </p>
                          <span className="card-link">
                            Open editor <ArrowUpRight size={15} />
                          </span>
                        </button>
                      ))
                  : catalog
                      .filter((d) =>
                        (d.title + ' ' + d.subject)
                          .toLowerCase()
                          .includes(query.toLowerCase()),
                      )
                      .map((d) => (
                        <button
                          className="library-card"
                          key={d.id}
                          onClick={() =>
                            requireSession(
                              () =>
                                void action(
                                  'Opening published draft',
                                  async () => open(await api.draft(d.id)),
                                ),
                            )
                          }
                        >
                          <div className="published-art">
                            <BookOpen size={38} />
                          </div>
                          <span className="pill">Published</span>
                          <h3>{d.title}</h3>
                          <p>
                            {d.subject} · Grades {d.grades.join(', ')}
                          </p>
                          <small>{d.file}</small>
                          <span className="card-link">
                            Edit diagram <ArrowUpRight size={15} />
                          </span>
                        </button>
                      ))}
              </div>
              {view === 'published' && !catalog.length && (
                <div className="empty-state">
                  <Database size={36} />
                  <h2>No published diagrams yet</h2>
                  <p>
                    Complete an expert review and publish your first diagram.
                  </p>
                </div>
              )}
            </>
          )}
        </div>
        {(busy || message) && (
          <div className="toast" role="status">
            <span>{busy || message}</span>
            {!busy && (
              <button
                aria-label="Dismiss message"
                className="icon-button"
                onClick={() => setMessage('')}
              >
                <X size={18} />
              </button>
            )}
          </div>
        )}
      </main>
      {login && (
        <div className="modal-backdrop" onClick={() => setLogin(false)}>
          <div
            className="modal"
            role="dialog"
            aria-modal="true"
            aria-label="Admin connection"
            onClick={(e) => e.stopPropagation()}
          >
            <button
              className="icon-button modal-close"
              aria-label="Close"
              onClick={() => setLogin(false)}
            >
              <X size={20} />
            </button>
            <div className="brand-icon">
              <LockKeyhole size={23} />
            </div>
            <h2>Connect to your workspace</h2>
            <p>
              Enter the admin access token configured on the API. Your token
              stays in this browser session.
            </p>
            <form
              onSubmit={(e) => {
                e.preventDefault()
                void connect()
              }}
            >
              <label>
                Access token
                <input
                  autoFocus
                  type="password"
                  value={tokenInput}
                  onChange={(e) => setTokenInput(e.target.value)}
                  required
                />
              </label>
              <button className="button primary full" disabled={!!busy}>
                Connect workspace
              </button>
            </form>
            {message && <p role="alert">{message}</p>}
          </div>
        </div>
      )}
    </div>
  )
}
