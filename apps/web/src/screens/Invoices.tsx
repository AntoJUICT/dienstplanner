import { useEffect, useState } from 'react'
import { api, type Invoice } from '../api'
import { formatEuro } from '../format'

export default function Invoices() {
  const [invoices, setInvoices] = useState<Invoice[]>([])

  useEffect(() => {
    api<Invoice[]>('/invoices').then(setInvoices)
  }, [])

  return (
    <section>
      <h1>Facturen</h1>
      {invoices.map((invoice) => (
        <article key={invoice.id}>
          <h2>Factuur {invoice.id}</h2>
          <table>
            <thead>
              <tr>
                <th>Omschrijving</th>
                <th>Aantal</th>
                <th>Prijs</th>
              </tr>
            </thead>
            <tbody>
              {invoice.lines.map((line) => (
                <tr key={line.id}>
                  <td>{line.description}</td>
                  <td>{line.quantity}</td>
                  <td>{formatEuro(line.unitPrice)}</td>
                </tr>
              ))}
            </tbody>
          </table>
          <p>Netto: {formatEuro(invoice.net)}</p>
          <p>BTW 21%: {formatEuro(invoice.vat)}</p>
          <p>
            <strong>Totaal: {formatEuro(invoice.gross)}</strong>
          </p>
        </article>
      ))}
    </section>
  )
}
