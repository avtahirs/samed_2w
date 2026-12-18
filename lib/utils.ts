export function money(value: number | string | null | undefined) {
  const n = Number(value || 0)
  return new Intl.NumberFormat('tr-TR', { style: 'currency', currency: 'TRY', minimumFractionDigits: 2, maximumFractionDigits: 2 }).format(n)
}
export function shortId(id: string) { return id.slice(0, 8).toUpperCase() }
export function fmtDate(value?: string | null) { return value ? new Intl.DateTimeFormat('tr-TR', { dateStyle:'medium', timeStyle:'short' }).format(new Date(value)) : '—' }
