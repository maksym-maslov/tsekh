"""Production settings. Nginx in front terminates TLS and proxies to Gunicorn."""

from config.sentry import init_sentry

from .base import *  # noqa: F403
from .base import MIDDLEWARE as BASE_MIDDLEWARE
from .base import env

DEBUG = False
SESSION_COOKIE_SECURE = True
CSRF_COOKIE_SECURE = True

# Safe only because Nginx always overwrites X-Forwarded-Proto and api publishes no port.
SECURE_PROXY_SSL_HEADER = ("HTTP_X_FORWARDED_PROTO", "https")
# The HTTPS redirect and HSTS belong to Nginx, so container health checks can use plain HTTP.

# WhiteNoise serves the collected files under /static/ (mostly Django admin).
# It must come right after SecurityMiddleware, which is first in the base list.
MIDDLEWARE = [
    BASE_MIDDLEWARE[0],
    "whitenoise.middleware.WhiteNoiseMiddleware",
    *BASE_MIDDLEWARE[1:],
]
STORAGES = {
    "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
    "staticfiles": {"BACKEND": "whitenoise.storage.CompressedManifestStaticFilesStorage"},
}

init_sentry(
    dsn=env.str("SENTRY_DSN", default=""),
    release=env.str("SENTRY_RELEASE", default=""),
)
