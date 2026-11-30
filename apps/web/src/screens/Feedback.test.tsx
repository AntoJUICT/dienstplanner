import { fireEvent, render, screen } from '@testing-library/react'
import { afterEach, describe, expect, it, vi } from 'vitest'
import Feedback from './Feedback'

afterEach(() => vi.restoreAllMocks())

function fill() {
  fireEvent.change(screen.getByLabelText('Onderwerp'), { target: { value: 'Factuur klopt niet' } })
  fireEvent.change(screen.getByLabelText('Wat gaat er mis?'), { target: { value: 'Het totaal wijkt af.' } })
  fireEvent.click(screen.getByRole('button', { name: 'Versturen' }))
}

describe('Feedback', () => {
  it('sends the subject and the text and shows the number', async () => {
    const fetchMock = vi
      .spyOn(globalThis, 'fetch')
      .mockResolvedValue(new Response(JSON.stringify({ id: 4711 }), { status: 201 }))
    render(<Feedback />)
    fill()
    expect((await screen.findByRole('status')).textContent).toContain('4711')
    const [url, init] = fetchMock.mock.calls[0]
    expect(url).toBe('/api/feedback')
    expect(JSON.parse(String(init?.body))).toEqual({ subject: 'Factuur klopt niet', text: 'Het totaal wijkt af.' })
  })

  it('explains the other route when the app cannot create the item itself', async () => {
    vi.spyOn(globalThis, 'fetch').mockResolvedValue(new Response(JSON.stringify({ mode: 'pipeline' }), { status: 503 }))
    render(<Feedback />)
    fill()
    expect((await screen.findByRole('alert')).textContent).toContain('noordlijn-feedback')
  })

  it('says so when the hourly limit is reached', async () => {
    vi.spyOn(globalThis, 'fetch').mockResolvedValue(new Response('', { status: 429 }))
    render(<Feedback />)
    fill()
    expect((await screen.findByRole('alert')).textContent).toContain('tien meldingen per uur')
  })
})
