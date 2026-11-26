import { render } from '@testing-library/react'
import { describe, expect, it } from 'vitest'
import NotesView from './NotesView'

describe('NotesView', () => {
  it('keeps simple formatting', () => {
    const { container } = render(<NotesView notes="<b>Sleutel</b> bij de buren" />)
    expect(container.querySelector('b')?.textContent).toBe('Sleutel')
  })

  it('removes script tags', () => {
    const { container } = render(<NotesView notes={'Hallo<script>window.x = 1</script>'} />)
    expect(container.querySelector('script')).toBeNull()
  })
})
