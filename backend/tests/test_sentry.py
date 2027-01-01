import json
from collections.abc import Iterator
from typing import Any

import pytest
import sentry_sdk
from django.http import HttpRequest, HttpResponse
from django.test import Client
from django.urls import path
from sentry_sdk.envelope import Envelope
from sentry_sdk.transport import Transport

from config.sentry import init_sentry

RELEASE = "0123456789abcdef0123456789abcdef01234567"


def broken_view(request: HttpRequest) -> HttpResponse:
    # Joined at run time, because Sentry also sends the source lines around an error.
    customer = "-".join(["local", "variable", "secret"])
    raise RuntimeError(f"test error, {len(customer)}")


urlpatterns = [path("broken/", broken_view)]


class MemoryTransport(Transport):
    """Keeps events in memory instead of sending them."""

    def __init__(self) -> None:
        super().__init__()
        self.events: list[dict[str, Any]] = []

    def capture_envelope(self, envelope: Envelope) -> None:
        event = envelope.get_event()
        if event is not None:
            self.events.append(dict(event))


@pytest.fixture
def transport() -> Iterator[MemoryTransport]:
    init_sentry(dsn="https://key@sentry.invalid/1", release=RELEASE)
    client = sentry_sdk.get_client()
    memory = MemoryTransport()
    client.transport = memory
    yield memory
    sentry_sdk.init()  # no DSN: switches reporting off for the other tests


def test_no_dsn_means_no_reporting() -> None:
    init_sentry(dsn="", release=RELEASE)
    assert not sentry_sdk.get_client().dsn


@pytest.mark.urls(__name__)
def test_error_is_reported_with_release_and_without_personal_data(
    transport: MemoryTransport,
) -> None:
    client = Client(
        raise_request_exception=False,
        headers={"user-agent": "header-secret"},
        REMOTE_ADDR="203.0.113.7",
    )
    client.cookies["sessionid"] = "cookie-secret"
    response = client.post(
        "/broken/?email=query-secret",
        data={"password": "body-secret"},
        content_type="application/json",
    )

    assert response.status_code == 500
    assert len(transport.events) == 1
    event = transport.events[0]
    assert event["release"] == RELEASE
    assert event["environment"] == "production"
    assert event["exception"]["values"][-1]["type"] == "RuntimeError"

    sent = json.dumps(event, default=str)
    for secret in (
        "header-secret",
        "cookie-secret",
        "query-secret",
        "body-secret",
        "local-variable-secret",
        "203.0.113.7",
    ):
        assert secret not in sent
