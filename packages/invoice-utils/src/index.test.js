import { describe, expect, it } from 'vitest'
import { invoiceSummary } from './index.js'

describe('invoiceSummary', () => {
  it('combines the number and the amount', () => {
    expect(invoiceSummary({ year: 2026, sequence: 7, gross: 1249.99 })).toBe('F2026-0007: € 1.249,99')
  })
})
