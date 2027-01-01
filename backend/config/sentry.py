"""Error reporting to Sentry. Does nothing without a DSN."""

import sentry_sdk


def init_sentry(dsn: str, release: str) -> None:
    """Send unhandled errors from Django and Celery, without personal data."""
    if not dsn:
        return
    sentry_sdk.init(
        dsn=dsn,
        release=release or None,
        environment="production",
        # Errors only: no tracing (off by default) and no session tracking.
        auto_session_tracking=False,
        # The SDK collects all of this by default.
        data_collection={
            "user_info": False,
            "cookies": {"mode": "off"},
            "http_headers": {"request": {"mode": "off"}},
            "http_bodies": [],
            "url_query_params": {"mode": "off"},
            "database_query_data": False,
            "queues": False,
            "stack_frame_variables": False,
        },
    )
