"""Liveness and readiness endpoints, outside /api/v1/."""

import logging
from collections.abc import Callable

import redis
from django.conf import settings
from django.db import connection
from django.http import HttpRequest, JsonResponse

logger = logging.getLogger(__name__)

# Limits connect and read time. DNS is not covered: when the Redis container is stopped,
# its name is gone and the lookup alone can take several seconds before the 503.
REDIS_TIMEOUT_SECONDS = 1


def healthz(request: HttpRequest) -> JsonResponse:
    """The process is up. Does not touch dependencies."""
    return JsonResponse({"status": "ok"})


def check_database() -> None:
    """Raise if the database does not answer."""
    with connection.cursor() as cursor:
        cursor.execute("SELECT 1")


def check_redis() -> None:
    """Raise if the Celery broker does not answer."""
    with redis.Redis.from_url(
        settings.CELERY_BROKER_URL,
        socket_connect_timeout=REDIS_TIMEOUT_SECONDS,
        socket_timeout=REDIS_TIMEOUT_SECONDS,
    ) as client:
        client.ping()


def _is_up(name: str, check: Callable[[], None]) -> bool:
    try:
        check()
    except Exception:
        # The response only says "down"; the reason goes to the log.
        logger.exception("Readiness check failed: %s", name)
        return False
    return True


def readyz(request: HttpRequest) -> JsonResponse:
    """The app can serve traffic: the database and Redis answer."""
    results = {
        "database": _is_up("database", check_database),
        "redis": _is_up("redis", check_redis),
    }
    ready = all(results.values())
    body = {"status": "ok" if ready else "unavailable"}
    body |= {name: "ok" if up else "down" for name, up in results.items()}
    return JsonResponse(body, status=200 if ready else 503)
