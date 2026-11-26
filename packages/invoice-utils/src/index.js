import { formatAmount, formatInvoiceNumber } from '@noordlijn/factuur-format'

// One printable line for an invoice overview.
export function invoiceSummary({ year, sequence, gross }) {
  return `${formatInvoiceNumber(year, sequence)}: € ${formatAmount(gross)}`
}
