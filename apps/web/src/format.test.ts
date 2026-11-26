import { describe, expect, it } from 'vitest'
import { formatEuro, toLocalInput, weekStart } from './format'

describe('formatEuro', () => {
  it('formats with comma decimals', () => {
    expect(formatEuro(1249.99).replace(/\s/g, ' ')).toBe('€ 1.249,99')
  })
})

describe('weekStart', () => {
  it('returns the Monday of the week', () => {
    expect(weekStart(new Date(2026, 11, 9))).toBe('2026-12-07')
  })

  it('returns the same day for a Monday', () => {
    expect(weekStart(new Date(2026, 11, 7))).toBe('2026-12-07')
  })

  it('treats Sunday as the end of the week', () => {
    expect(weekStart(new Date(2026, 11, 13))).toBe('2026-12-07')
  })
})

describe('toLocalInput', () => {
  it('shows Amsterdam time for a UTC instant', () => {
    expect(toLocalInput('2026-12-07T07:00:00Z')).toBe('2026-12-07T08:00')
  })
})
