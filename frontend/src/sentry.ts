import * as Sentry from '@sentry/react'
import type { RootOptions } from 'react-dom/client'

// Both values are baked in by the image build. Without a DSN nothing is sent.
const dsn = import.meta.env.VITE_SENTRY_DSN
const release = import.meta.env.VITE_SENTRY_RELEASE

export function initSentry() {
  if (!dsn) return
  Sentry.init({
    dsn,
    release: release || undefined,
    environment: 'production',
    // Errors only: no tracing (off by default) and no session tracking.
    integrations: (defaults) => defaults.filter(({ name }) => name !== 'BrowserSession'),
    // The SDK collects all of this by default.
    dataCollection: {
      userInfo: false,
      cookies: false,
      httpHeaders: false,
      httpBodies: [],
      urlQueryParams: false,
      stackFrameVariables: false,
    },
  })
}

const report = Sentry.reactErrorHandler((error) => console.error(error))

// Errors that React catches while rendering do not reach window.onerror.
export const rootErrorHandlers: RootOptions = dsn
  ? { onUncaughtError: report, onCaughtError: report, onRecoverableError: report }
  : {}
