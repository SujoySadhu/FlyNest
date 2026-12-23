"""Print the newest database backup run that has all five dumps, or fail if there is none.

Usage: python3 scripts/newest-backup.py ~/flynest-backup/pg
Each dump is <folder>/<database>/<run>.dump; the run is its UTC time, so the last name is the newest.
"""

import sys
from pathlib import Path

DATABASES = ("auth", "flights", "bookings", "payments", "notifications")

folder = Path(sys.argv[1])
runs = [
    {dump.stem for dump in (folder / database).glob("*.dump") if dump.stat().st_size > 0}
    for database in DATABASES
]
complete = set.intersection(*runs)
if not complete:
    sys.exit(1)
print(max(complete))
