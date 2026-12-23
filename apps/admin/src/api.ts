import type { CatalogEntry, Diagram, DraftSummary, Part } from './models'
import { normalizeApiOrigin } from './api_origin'

const base = normalizeApiOrigin(import.meta.env.VITE_API_URL)
export class StudioApi {
  constructor(private token: string) {}
  private async request<T>(
    path: string,
    method = 'GET',
    data?: unknown,
  ): Promise<T> {
    const response = await fetch(base + path, {
      method,
      headers: {
        'Content-Type': 'application/json',
        Authorization: 'Bearer ' + this.token,
      },
      body: data === undefined ? undefined : JSON.stringify(data),
    })
    if (!response.ok) {
      const error = await response.json().catch(() => ({}))
      throw new Error(
        typeof error.detail === 'string'
          ? error.detail
          : 'Request failed (' +
              response.status +
              '). Check your connection and diagram fields.',
      )
    }
    return response.json()
  }
  drafts() {
    return this.request<DraftSummary[]>('/admin/drafts')
  }
  draft(id: string) {
    return this.request<Diagram>('/admin/drafts/' + encodeURIComponent(id))
  }
  save(diagram: Diagram) {
    return this.request('/admin/drafts', 'PUT', diagram)
  }
  publish(diagram: Diagram) {
    return this.request<CatalogEntry>('/admin/publish', 'POST', {
      diagram,
      reviewed: true,
    })
  }
  suggest(diagram: Diagram) {
    const { image, width, height } = diagram
    return this.request<{ parts: Part[] }>('/admin/suggest', 'POST', {
      image,
      width,
      height,
    })
  }
  review(diagram: Diagram) {
    return this.request<{ findings: string[] }>(
      '/admin/review',
      'POST',
      diagram,
    )
  }
  catalog() {
    return this.request<{ diagrams: CatalogEntry[] }>('/diagrams/catalog.json')
  }
}
