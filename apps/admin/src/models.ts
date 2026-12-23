export type Part = { label: string; description: string; selection: number[] }
export type Diagram = {
  id: string
  title: string
  subject: string
  chapter: string
  grades: string[]
  aliases: string[]
  width: number
  height: number
  image: string
  parts: Part[]
}
export type CatalogEntry = Pick<
  Diagram,
  'id' | 'title' | 'subject' | 'grades' | 'chapter' | 'aliases'
> & { file: string }
export type DraftSummary = Omit<CatalogEntry, 'file'> & { regionCount: number }
export const colors = [
  '#16a085',
  '#e56867',
  '#437ce0',
  '#b47bd7',
  '#e5a43b',
  '#2ca2bd',
  '#ca648e',
  '#7da64d',
]
export function decodeMask(runs: number[], size: number) {
  const mask = new Uint8Array(size)
  for (let i = 0; i < runs.length; i += 2)
    mask.fill(1, runs[i], runs[i] + runs[i + 1])
  return mask
}
export function encodeMask(mask: Uint8Array) {
  const runs: number[] = []
  let start = -1
  for (let i = 0; i <= mask.length; i++) {
    if (mask[i] && start < 0) start = i
    if (!mask[i] && start >= 0) {
      runs.push(start, i - start)
      start = -1
    }
  }
  return runs
}
export function slug(title: string) {
  return (
    title
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, '-')
      .replace(/^-|-$/g, '')
      .slice(0, 64) || 'diagram'
  )
}
export async function loadImage(
  file: File,
): Promise<Pick<Diagram, 'image' | 'width' | 'height'>> {
  const bitmap = await createImageBitmap(file)
  const ratio = Math.min(1, 1024 / Math.max(bitmap.width, bitmap.height))
  const canvas = document.createElement('canvas')
  canvas.width = Math.max(1, Math.round(bitmap.width * ratio))
  canvas.height = Math.max(1, Math.round(bitmap.height * ratio))
  const context = canvas.getContext('2d')!
  context.fillStyle = '#fff'
  context.fillRect(0, 0, canvas.width, canvas.height)
  context.drawImage(bitmap, 0, 0, canvas.width, canvas.height)
  bitmap.close()
  return {
    image: canvas.toDataURL('image/jpeg', 0.9),
    width: canvas.width,
    height: canvas.height,
  }
}
