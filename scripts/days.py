"""The repository's time rule, in one place.

- An instant is written as an RFC 3339 UTC timestamp to the second
  (2026-12-01T09:30:00Z).
- A calendar day (decided_at, expired_at, review_by, a revocation date) is a
  plain ISO date, YYYY-MM-DD.
- Every clock has a test seam: DHC_TODAY, a plain ISO date, stands in for the
  UTC day of the wall clock.
- Timestamps are compared after parsing, never as text.
- expired_at is the first day without coverage (owner's decision of
  2026-12-01, Trivy's reading product wide): Trivy drops the entry at midnight
  UTC at the start of expired_at, so an exception is live while
  today < expired_at and expired when today >= expired_at.

This module holds the calendar-day half: the one reader of a written day and
the one reader of today and the one comparison of an expiry day with today.
Standard library only.
"""
import datetime
import re

_ISO_DAY = re.compile(r"\d{4}-\d{2}-\d{2}")


def as_day(value):
    """The calendar day a YAML value states, or None.

    PyYAML resolves an unquoted YYYY-MM-DD to a date, and the quoted string
    YYYY-MM-DD is read the same. Anything else is None: a datetime (PyYAML
    resolves 'YYYY-MM-DD hh:mm:ss' to one) is refused, never cut to its day.
    """
    if isinstance(value, datetime.datetime):
        return None
    if isinstance(value, datetime.date):
        return value
    text = str(value).strip()
    if not _ISO_DAY.fullmatch(text):
        return None
    try:
        return datetime.date.fromisoformat(text)
    except ValueError:
        return None


def today(environ):
    """Today as a calendar day: DHC_TODAY from environ, else the UTC wall clock.

    An unset or empty DHC_TODAY reads the wall clock. A DHC_TODAY that is not
    exactly a plain ISO date raises ValueError, so a mistyped seam is never
    answered with the wall clock instead.
    """
    raw = environ.get("DHC_TODAY")
    if not raw:
        return datetime.datetime.now(datetime.timezone.utc).date()
    day = as_day(raw) if re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", raw) else None
    if day is None:
        raise ValueError(
            f"DHC_TODAY '{raw}' is not a plain ISO date (YYYY-MM-DD), "
            "refusing rather than reading the wall clock instead"
        )
    return day


def expired(day, today):
    """Whether an expiry day has been reached: true when today >= day.

    expired_at is the first day without coverage, so the day before it is the
    last covered day and the expiry day itself is already expired.
    """
    return today >= day
