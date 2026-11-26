export type Job = {
  id: number
  title: string
  startsAt: string
  agreedEnd: string
  notes: string
}

export type InvoiceLine = { id: number; description: string; quantity: number; unitPrice: number }
export type Invoice = { id: number; jobId: number; lines: InvoiceLine[]; net: number; vat: number; gross: number }
export type PlanningDay = { date: string; jobs: Pick<Job, 'id' | 'title' | 'startsAt' | 'agreedEnd'>[] }

let token: string | null = null

export function setToken(value: string | null) {
  token = value
}

export async function api<T>(path: string, init: RequestInit = {}): Promise<T> {
  const response = await fetch(`/api${path}`, {
    ...init,
    headers: {
      'Content-Type': 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...init.headers,
    },
  })
  if (!response.ok) throw new Error(`Verzoek mislukt (${response.status})`)
  return response.json() as Promise<T>
}
