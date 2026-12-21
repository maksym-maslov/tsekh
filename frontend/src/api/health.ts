// Hand-written until the generated OpenAPI client arrives on day 10.
export type Health = { status: string }

export async function fetchHealth(): Promise<Health> {
  const response = await fetch('/healthz', { credentials: 'same-origin' })
  if (!response.ok) {
    throw new Error(`healthz returned ${response.status}`)
  }
  return (await response.json()) as Health
}
