import { expect, test } from 'vitest'
import { decodeMask, encodeMask, slug } from './models'
test('raster mask round trips including final pixel', () => {
  const pixels = new Uint8Array([0, 1, 1, 0, 1, 0, 1])
  expect(encodeMask(pixels)).toEqual([1, 2, 4, 1, 6, 1])
  expect(decodeMask(encodeMask(pixels), pixels.length)).toEqual(pixels)
})
test('slug matches mobile catalogue identifier', () =>
  expect(slug('Human Heart!')).toBe('human-heart'))
