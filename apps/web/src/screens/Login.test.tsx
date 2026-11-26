import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { afterEach, describe, expect, it, vi } from 'vitest'
import Login from './Login'

afterEach(() => vi.restoreAllMocks())

function fill() {
  fireEvent.change(screen.getByLabelText('E-mailadres'), { target: { value: 'planner@devries.example' } })
  fireEvent.change(screen.getByLabelText('Wachtwoord'), { target: { value: 'x' } })
  fireEvent.click(screen.getByRole('button', { name: 'Inloggen' }))
}

describe('Login', () => {
  it('reports the user name after a successful login', async () => {
    vi.spyOn(globalThis, 'fetch').mockResolvedValue(
      new Response(JSON.stringify({ token: 'token-1', name: 'Sanne' }), { status: 200 }),
    )
    const onLogin = vi.fn()
    render(<Login onLogin={onLogin} />)
    fill()
    await waitFor(() => expect(onLogin).toHaveBeenCalledWith('Sanne'))
  })

  it('shows an error when the login fails', async () => {
    vi.spyOn(globalThis, 'fetch').mockResolvedValue(new Response('', { status: 401 }))
    render(<Login onLogin={vi.fn()} />)
    fill()
    expect((await screen.findByRole('alert')).textContent).toContain('Inloggen mislukt')
  })
})
