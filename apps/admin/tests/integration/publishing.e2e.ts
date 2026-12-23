import { expect, test } from '@playwright/test'
import { readFileSync } from 'node:fs'
import { mkdir, writeFile } from 'node:fs/promises'
import { resolve } from 'node:path'
import { ADMIN_TOKEN, API_ORIGIN, DIAGRAM_ID } from './fixture'

const master = JSON.parse(
  readFileSync(new URL('../../../../version.json', import.meta.url), 'utf8'),
) as { version: string; androidBuild: number }

test('author, review and republish a diagram for the student catalogue', async ({
  page,
  request,
}) => {
  const version = await request.get('/version.json')
  expect(await version.json()).toMatchObject({
    version: master.version,
    apiUrl: API_ORIGIN,
  })
  const health = await request.get(API_ORIGIN + '/health')
  expect((await health.json()).version).toBe(master.version)

  await page.goto('/')
  await page.getByRole('button', { name: 'Connect admin' }).click()
  await page.getByLabel('Access token').fill('invalid-test-token')
  await page.getByRole('button', { name: 'Connect workspace' }).click()
  await expect(page.getByRole('alert')).toContainText('Invalid admin token')
  await page.getByLabel('Access token').fill(ADMIN_TOKEN)
  await page.getByRole('button', { name: 'Connect workspace' }).click()
  await expect(page.getByText('Connected to the admin service.')).toBeVisible()

  // A deterministic, original diagram at the same dimensions as the AI fixture.
  const image = await page.evaluate(() => {
    const canvas = document.createElement('canvas')
    canvas.width = 120
    canvas.height = 80
    const context = canvas.getContext('2d')!
    context.fillStyle = 'white'
    context.fillRect(0, 0, 120, 80)
    context.fillStyle = '#cc5544'
    context.fillRect(10, 10, 40, 60)
    context.fillStyle = '#3366aa'
    context.beginPath()
    context.moveTo(70, 70)
    context.lineTo(90, 10)
    context.lineTo(110, 70)
    context.closePath()
    context.fill()
    return canvas.toDataURL('image/png').split(',')[1]
  })
  await page.locator('input[type=file]').setInputFiles({
    name: 'integration-shapes.png',
    mimeType: 'image/png',
    buffer: Buffer.from(image, 'base64'),
  })
  await expect(
    page.getByRole('heading', { name: 'integration shapes', level: 1 }),
  ).toBeVisible()
  await page.getByLabel('Title', { exact: true }).fill('Integration diagram')
  await page.getByLabel('Diagram ID').fill(DIAGRAM_ID)
  await page.getByLabel('Search aliases').fill('integration shapes')

  await page.getByRole('button', { name: 'AI annotate' }).click()
  await expect(page.getByLabel('Region name')).toHaveValue('Left rectangle')
  await expect(
    page.getByRole('button', { name: /Right triangle/ }),
  ).toBeVisible()

  // Exercise the real pixel editor and undo before saving the reviewed mask.
  const pixels = page
    .getByText('Selected pixels', { exact: true })
    .locator('..')
    .locator('b')
  const before = await pixels.innerText()
  const canvas = page.locator('canvas[aria-label="Draw region mask"]')
  await canvas.click({ position: { x: 3, y: 3 } })
  await expect(pixels).not.toHaveText(before)
  await page.getByTitle('Undo last edit').click()
  await expect(pixels).toHaveText(before)
  await page
    .getByRole('textbox', { name: 'Spoken description', exact: true })
    .fill('The rectangle is on the left.')
  await page.getByRole('button', { name: 'Save draft', exact: true }).click()
  await expect(page.getByText('Draft saved successfully.')).toBeVisible()

  const unpublished = await request.get(API_ORIGIN + '/diagrams/catalog.json')
  expect((await unpublished.json()).diagrams).toEqual([])

  await page
    .getByRole('button', { name: 'Diagram library', exact: true })
    .click()
  await page.getByRole('button', { name: /Draft Integration diagram/ }).click()
  await expect(
    page.getByRole('heading', { name: 'Integration diagram', level: 1 }),
  ).toBeVisible()
  await expect(
    page.getByRole('textbox', { name: 'Spoken description', exact: true }),
  ).toHaveValue('The rectangle is on the left.')
  await page.getByRole('button', { name: 'Review & publish' }).click()
  await page.getByRole('button', { name: 'AI review masks' }).click()
  await expect(
    page.getByText('Verify both shapes are labelled correctly.'),
  ).toBeVisible()

  const publish = page.getByRole('button', {
    name: 'Publish diagram',
    exact: true,
  })
  await expect(publish).toBeDisabled()
  await page.getByRole('checkbox').check()
  await publish.click()
  await expect(
    page.getByText('Diagram published to the student catalogue.'),
  ).toBeVisible()

  const firstIndex = await request.get(API_ORIGIN + '/diagrams/catalog.json')
  expect(firstIndex.ok()).toBeTruthy()
  const firstIndexBody = await firstIndex.body()
  const first = JSON.parse(firstIndexBody.toString()).diagrams[0]
  expect(first.id).toBe(DIAGRAM_ID)
  const firstPackage = await request.get(API_ORIGIN + '/diagrams/' + first.file)
  expect(firstPackage.ok()).toBeTruthy()
  expect(firstPackage.headers()['cache-control']).toContain('immutable')
  const firstPackageBody = await firstPackage.body()
  const initialDiagram = JSON.parse(firstPackageBody.toString())
  expect(
    initialDiagram.parts.map((part: { label: string }) => part.label),
  ).toEqual(['Left rectangle', 'Right triangle'])
  expect(initialDiagram.parts[0].description).toBe(
    'The rectangle is on the left.',
  )
  expect(initialDiagram.image).toMatch(/^data:image\/jpeg;base64,/)

  // A changed description must create a new package while the old one survives.
  await page
    .getByRole('textbox', { name: 'Spoken description', exact: true })
    .fill('The left rectangle was updated.')
  await expect(publish).toBeDisabled()
  await page.getByRole('checkbox').check()
  await publish.click()
  await expect(
    page.getByText('Diagram published to the student catalogue.'),
  ).toBeVisible()
  const nextIndex = await request.get(API_ORIGIN + '/diagrams/catalog.json')
  expect(nextIndex.ok()).toBeTruthy()
  const nextIndexBody = await nextIndex.body()
  const next = JSON.parse(nextIndexBody.toString()).diagrams[0]
  expect(next.file).not.toBe(first.file)
  const nextPackage = await request.get(API_ORIGIN + '/diagrams/' + next.file)
  expect(nextPackage.ok()).toBeTruthy()
  const nextPackageBody = await nextPackage.body()
  expect(JSON.parse(nextPackageBody.toString()).parts[0].description).toBe(
    'The left rectangle was updated.',
  )
  const preserved = await request.get(API_ORIGIN + '/diagrams/' + first.file)
  expect(await preserved.body()).toEqual(firstPackageBody)

  // Pass the exact public API bytes to the Android contract test.
  const output = resolve(
    process.env.VIBROGRAPH_CONTRACT_DIR || 'test-results/catalog-contract',
  )
  await mkdir(output, { recursive: true })
  for (const filename of [first.file, next.file]) {
    expect(filename).toMatch(/^[a-z0-9][a-z0-9.-]{0,100}\.json$/)
  }
  await writeFile(resolve(output, 'catalog-before.json'), firstIndexBody)
  await writeFile(resolve(output, 'catalog.json'), nextIndexBody)
  await writeFile(resolve(output, first.file), firstPackageBody)
  await writeFile(resolve(output, next.file), nextPackageBody)
})

test('annotation tools remain usable at a narrow viewport', async ({
  page,
}) => {
  await page.setViewportSize({ width: 390, height: 844 })
  await page.goto('/')
  await expect(
    page.getByRole('heading', { name: 'Human heart', level: 1 }),
  ).toBeVisible()
  const canvas = page.locator('canvas[aria-label="Draw region mask"]')
  const initial = await canvas.boundingBox()
  expect(initial).not.toBeNull()
  await page.getByTitle('Zoom in').click()
  await expect
    .poll(async () => (await canvas.boundingBox())?.width || 0)
    .toBeGreaterThan(initial!.width)
  expect(
    await page.evaluate(
      () => document.documentElement.scrollWidth > window.innerWidth,
    ),
  ).toBe(false)
  await page.getByRole('button', { name: 'Lasso', exact: true }).click()
  await expect(
    page.getByRole('button', { name: 'Lasso', exact: true }),
  ).toHaveAttribute('aria-pressed', 'true')
})
