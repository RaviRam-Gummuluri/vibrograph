import { ArrowUpRight, Check, Sparkles } from 'lucide-react'

type Props = {
  count: number
  total: number
  reviewed: boolean
  published: boolean
  findings: string[] | null
  busy: boolean
  onReviewed: (reviewed: boolean) => void
  onReview: () => void
  onPublish: () => void
}

export function ReviewPanel({
  count,
  total,
  reviewed,
  published,
  findings,
  busy,
  onReviewed,
  onReview,
  onPublish,
}: Props) {
  return (
    <section className="panel publish-panel" id="review-panel">
      <div className="panel-heading">
        <div>
          <h2>Review &amp; publish</h2>
          <small>Quality check before release</small>
        </div>
        <div className="review-icon">
          <Check size={21} />
        </div>
      </div>
      <div className="review-body">
        <div className="review-progress">
          <span>Completed regions</span>
          <b>
            {count}/{total}
          </b>
        </div>
        <div className="meter">
          <div style={{ width: total ? (count / total) * 100 + '%' : '0%' }} />
        </div>
        <button
          className="button ai full review-ai"
          disabled={!total || busy}
          onClick={onReview}
        >
          <Sparkles size={16} /> AI review masks
        </button>
        {findings !== null && (
          <div className="findings" role="status">
            {findings.length ? (
              <>
                <b>AI findings</b>
                <ul>
                  {findings.map((finding, i) => (
                    <li key={i}>{finding}</li>
                  ))}
                </ul>
              </>
            ) : (
              <p>
                No obvious issues detected. Expert review is still required.
              </p>
            )}
          </div>
        )}
        <label className="review-check">
          <input
            type="checkbox"
            checked={reviewed}
            onChange={(e) => onReviewed(e.target.checked)}
          />{' '}
          I have verified the masks, region labels and spoken descriptions.
        </label>
        <button
          className="button primary full"
          disabled={published || !reviewed || count !== total || !count || busy}
          onClick={onPublish}
        >
          {published ? 'Published' : 'Publish diagram'}{' '}
          {published ? <Check size={18} /> : <ArrowUpRight size={18} />}
        </button>
      </div>
    </section>
  )
}
