export function normalizeApiOrigin(value?: string) {
  return (value || 'http://localhost:8000').replace(/\/$/, '')
}
