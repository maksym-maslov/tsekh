import pytest
import redis
from django.test import Client

from config import health


def _down() -> None:
    raise ConnectionError("simulated outage")


def _up() -> None:
    return None


def test_healthz_answers_ok(client: Client) -> None:
    response = client.get("/healthz")
    assert response.status_code == 200
    assert response.json() == {"status": "ok"}


def test_healthz_ignores_dependencies(client: Client, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(health, "check_database", _down)
    monkeypatch.setattr(health, "check_redis", _down)
    assert client.get("/healthz").status_code == 200


@pytest.mark.django_db
def test_readyz_ok_when_dependencies_answer(
    client: Client, monkeypatch: pytest.MonkeyPatch
) -> None:
    # The database is real; CI has no Redis service, so that check is simulated.
    monkeypatch.setattr(health, "check_redis", _up)
    response = client.get("/readyz")
    assert response.status_code == 200
    assert response.json() == {"status": "ok", "database": "ok", "redis": "ok"}


@pytest.mark.parametrize("down", ["database", "redis"])
def test_readyz_names_the_failed_dependency(
    client: Client, monkeypatch: pytest.MonkeyPatch, down: str
) -> None:
    for name in ("database", "redis"):
        monkeypatch.setattr(health, f"check_{name}", _down if name == down else _up)
    response = client.get("/readyz")
    assert response.status_code == 503
    expected = {"status": "unavailable", "database": "ok", "redis": "ok"} | {down: "down"}
    assert response.json() == expected


def test_check_redis_raises_when_unreachable(settings) -> None:  # type: ignore[no-untyped-def]
    settings.CELERY_BROKER_URL = "redis://127.0.0.1:1/0"
    with pytest.raises(redis.ConnectionError):
        health.check_redis()


def test_default_language_is_ukrainian(settings) -> None:  # type: ignore[no-untyped-def]
    assert settings.LANGUAGE_CODE == "uk"
    assert settings.TIME_ZONE == "Europe/Kyiv"
