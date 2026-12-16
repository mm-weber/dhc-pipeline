#!/usr/bin/env bash
# Tests for scripts/days.py, the calendar-day half of the repository's time
# rule (spike of 2026-12-01): the one reader of a written day (as_day) and the
# one reader of today (today). Python run from bash, as the scripts that
# import the module run it.
#
# as_day: a calendar day is a plain ISO date, YYYY-MM-DD. A YAML date and the
#   exact string are read, the string also with blanks around it; anything
#   else is None, a datetime first of all (never cut to its day).
# today: DHC_TODAY, a plain ISO date, is the test seam; unset or empty, the
#   UTC day of the wall clock is read; anything else raises ValueError naming
#   DHC_TODAY, so a mistyped seam is never answered with the wall clock.
# expired: the one comparison of an expiry day with today (owner's decision of
#   2026-12-01, Trivy's reading product wide). expired_at is the first day
#   without coverage: expired(day, today) is true when today >= day.
#
# scripts/lint-time.sh reads this file as well, so the Python below reads no
# clock of its own: the wall clock it is compared with is read in bash.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
check() { # name, expected, actual
  if [ "$2" = "$3" ]; then pass "$1"; else fail "$1" "expected '$2', got '$3'"; fi
}

as_day_of() { # a Python expression: what as_day returns for its value, printed
  python3 -c '
import datetime, sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import days
print(days.as_day(eval(sys.argv[2])))
' "$HERE" "$1" 2>&1
}
today_of() { # today() on this process environment: the day, or "ValueError: <message>"
  python3 -c '
import os, sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import days
try:
    print(days.today(os.environ))
except ValueError as e:
    print(f"ValueError: {e}")
' "$HERE" 2>&1
}

# 1: as_day reads a date object and the exact string YYYY-MM-DD, the string
#    also with blanks around it (a quoted YAML value keeps them).
check "a date object is read"                    "2027-02-20" "$(as_day_of 'datetime.date(2027, 2, 20)')"
check "the string YYYY-MM-DD is read"            "2027-02-20" "$(as_day_of '"2027-02-20"')"
check "the string with blanks around it is read" "2027-02-20" "$(as_day_of '"  2027-02-20\t\n"')"

# 2: as_day refuses everything else with None. A datetime is refused, never
#    cut to its day; so are a value that is no day at all and every other
#    spelling of one that the standard library would read (the basic format,
#    the week date), a day without its leading zeros and a day the calendar
#    does not have.
check "a datetime is refused, not cut to its day" "None" "$(as_day_of 'datetime.datetime(2027, 2, 20, 0, 0, 0)')"
check "a datetime with a zone is refused"         "None" "$(as_day_of 'datetime.datetime(2027, 2, 20, 23, 30, tzinfo=datetime.timezone.utc)')"
check "an int is refused"                         "None" "$(as_day_of '20270220')"
check "None is refused"                           "None" "$(as_day_of 'None')"
check "'20270220' is refused"                     "None" "$(as_day_of '"20270220"')"
check "'2027-2-20' is refused"                    "None" "$(as_day_of '"2027-2-20"')"
check "'2027-02-30' is refused"                   "None" "$(as_day_of '"2027-02-30"')"
check "'2027-W08-6' is refused"                   "None" "$(as_day_of '"2027-W08-6"')"
check "'2027-02-20 00:00:00' is refused"          "None" "$(as_day_of '"2027-02-20 00:00:00"')"

# 3: today() reads DHC_TODAY.
check "DHC_TODAY=2031-03-15 is today" "2031-03-15" "$(DHC_TODAY=2031-03-15 today_of)"

# 4: unset or empty, DHC_TODAY is no seam and the UTC day of the wall clock
#    is read. The wall clock is read here before and after, so a run across
#    midnight UTC passes on either day. Once more under two time zones 26
#    hours apart (POSIX TZ strings, no zone database needed): at every moment
#    at least one of them is on another calendar day than UTC, so a reader of
#    the local day fails one of the two.
wall_clock_case() { # name, then the command that prints today
  local name="$1" before after out; shift
  before=$(date -u +%F); out=$("$@"); after=$(date -u +%F)
  if [ "$out" = "$before" ] || [ "$out" = "$after" ]; then pass "$name"
  else fail "$name" "expected the UTC day $before (or $after), got '$out'"; fi
}
unset_today() { ( unset DHC_TODAY; today_of ); }
empty_today() { DHC_TODAY="" today_of; }
east_today()  { ( unset DHC_TODAY; TZ="EAST-14" today_of ); }
west_today()  { ( unset DHC_TODAY; TZ="WEST12" today_of ); }
wall_clock_case "without DHC_TODAY today is the UTC day of the wall clock" unset_today
wall_clock_case "with an empty DHC_TODAY as well"                           empty_today
wall_clock_case "also on a machine 14 hours ahead of UTC"                   east_today
wall_clock_case "and on one 12 hours behind"                                west_today

# 5: a DHC_TODAY that is not exactly a plain ISO date raises ValueError naming
#    DHC_TODAY and the value: a word, the basic format, and the right day
#    with a blank around it (as_day reads that one, the seam does not).
refused_today() { # name, the DHC_TODAY value
  local out
  out=$(DHC_TODAY="$2" today_of)
  case "$out" in
    "ValueError: "*DHC_TODAY*"'$2'"*) pass "$1" ;;
    *) fail "$1" "expected a ValueError naming DHC_TODAY and '$2', got '$out'" ;;
  esac
}
refused_today "DHC_TODAY=tomorrow raises ValueError naming DHC_TODAY"        "tomorrow"
refused_today "DHC_TODAY=20261224 raises ValueError naming DHC_TODAY"        "20261224"
refused_today "DHC_TODAY=' 2026-12-24' raises ValueError naming DHC_TODAY"   " 2026-12-24"
refused_today "DHC_TODAY='2026-12-24 ' raises ValueError naming DHC_TODAY"   "2026-12-24 "

# 6: expired(day, today) is true when today >= day. expired_at is the first
#    day without coverage (Trivy drops the entry at midnight UTC at the start
#    of expired_at), so the day before is the last covered day, and the
#    expiry day itself is already expired.
expired_of() { # the expiry day, today (both YYYY-MM-DD): what expired returns, printed
  python3 -c '
import datetime, sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import days
try:
    print(days.expired(datetime.date.fromisoformat(sys.argv[2]), datetime.date.fromisoformat(sys.argv[3])))
except AttributeError as e:
    print(f"AttributeError: {e}")
' "$HERE" "$1" "$2" 2>&1
}
check "the day before expired_at is not expired (the last covered day)" "False" "$(expired_of 2031-03-15 2031-03-14)"
check "on expired_at itself it is expired"                               "True"  "$(expired_of 2031-03-15 2031-03-15)"
check "and the day after as well"                                        "True"  "$(expired_of 2031-03-15 2031-03-16)"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all days tests passed"
