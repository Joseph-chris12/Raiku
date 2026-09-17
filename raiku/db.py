"""SQLite storage.

Plain ``sqlite3`` rather than an ORM: the schema is four tables and the
queries are short, so an ORM would add a dependency and hide the SQL that
does the interesting work.

Absence is deliberately *not* stored. It is derived by subtracting the people
seen on a date from the active roster, which keeps historical reports correct
when somebody is hired, enrolled or deactivated later.
"""

from __future__ import annotations

import logging
import sqlite3
from dataclasses import dataclass
from datetime import date, datetime
from pathlib import Path

import numpy as np

from raiku.attendance import Status, final_status, work_seconds

logger = logging.getLogger(__name__)

SCHEMA_VERSION = 1

SCHEMA = """
CREATE TABLE IF NOT EXISTS employees (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    employee_code TEXT    NOT NULL UNIQUE,
    name          TEXT    NOT NULL,
    department    TEXT    NOT NULL DEFAULT '',
    active        INTEGER NOT NULL DEFAULT 1,
    created_at    TEXT    NOT NULL
);

CREATE TABLE IF NOT EXISTS face_templates (
    id           INTEGER PRIMARY KEY AUTOINCREMENT,
    employee_id  INTEGER NOT NULL REFERENCES employees(id) ON DELETE CASCADE,
    embedding    BLOB    NOT NULL,
    source_image TEXT    NOT NULL DEFAULT '',
    created_at   TEXT    NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_templates_employee ON face_templates(employee_id);

-- Raw confirmed sightings: the audit trail behind every attendance row.
CREATE TABLE IF NOT EXISTS sightings (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    employee_id   INTEGER NOT NULL REFERENCES employees(id) ON DELETE CASCADE,
    camera        TEXT    NOT NULL,
    location      TEXT    NOT NULL DEFAULT '',
    ts            TEXT    NOT NULL,
    similarity    REAL    NOT NULL,
    snapshot_path TEXT    NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS idx_sightings_employee_ts ON sightings(employee_id, ts);

-- One row per employee per day: clock-in, clock-out and how it was graded.
CREATE TABLE IF NOT EXISTS attendance_days (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    employee_id INTEGER NOT NULL REFERENCES employees(id) ON DELETE CASCADE,
    work_date   TEXT    NOT NULL,
    shift       TEXT    NOT NULL DEFAULT '',
    first_seen  TEXT    NOT NULL,
    last_seen   TEXT    NOT NULL,
    status      TEXT    NOT NULL,
    UNIQUE(employee_id, work_date)
);
CREATE INDEX IF NOT EXISTS idx_attendance_date ON attendance_days(work_date);

CREATE TABLE IF NOT EXISTS schema_meta (
    key   TEXT PRIMARY KEY,
    value TEXT NOT NULL
);
"""


@dataclass(frozen=True)
class Employee:
    id: int
    employee_code: str
    name: str
    department: str
    active: bool


@dataclass(frozen=True)
class DayReport:
    """One employee's day, as it appears in a report."""

    employee_code: str
    name: str
    department: str
    status: Status
    first_seen: datetime | None
    last_seen: datetime | None
    work_seconds: int


def _iso(value: datetime) -> str:
    return value.isoformat(timespec="seconds")


def _parse(value: str) -> datetime:
    return datetime.fromisoformat(value)


class Database:
    """All persistence for the system."""

    def __init__(self, path: Path, check_same_thread: bool = True) -> None:
        """Open the database.

        ``check_same_thread=False`` lets one connection serve a web server's
        threadpool. Callers that do this must serialise their own writes; the
        web app holds a lock around every request that touches the pipeline.
        """
        self.path = path
        path.parent.mkdir(parents=True, exist_ok=True)
        self.conn = sqlite3.connect(
            path,
            detect_types=sqlite3.PARSE_DECLTYPES,
            check_same_thread=check_same_thread,
        )
        self.conn.row_factory = sqlite3.Row
        self.conn.execute("PRAGMA foreign_keys = ON")
        # WAL lets a report run while the camera loop is writing.
        self.conn.execute("PRAGMA journal_mode = WAL")
        self._migrate()

    def _migrate(self) -> None:
        self.conn.executescript(SCHEMA)
        self.conn.execute(
            "INSERT OR REPLACE INTO schema_meta(key, value) VALUES ('version', ?)",
            (str(SCHEMA_VERSION),),
        )
        self.conn.commit()

    def close(self) -> None:
        self.conn.close()

    def __enter__(self) -> Database:
        return self

    def __exit__(self, *exc: object) -> None:
        self.close()

    # ----- employees -------------------------------------------------------

    def add_employee(
        self, employee_code: str, name: str, department: str = ""
    ) -> Employee:
        try:
            cur = self.conn.execute(
                "INSERT INTO employees(employee_code, name, department, created_at) "
                "VALUES (?, ?, ?, ?)",
                (employee_code, name, department, _iso(datetime.now())),
            )
        except sqlite3.IntegrityError as exc:
            raise ValueError(f"employee code {employee_code!r} already exists") from exc
        self.conn.commit()
        return Employee(int(cur.lastrowid), employee_code, name, department, True)

    def get_employee(self, employee_code: str) -> Employee | None:
        row = self.conn.execute(
            "SELECT * FROM employees WHERE employee_code = ?", (employee_code,)
        ).fetchone()
        return self._row_to_employee(row) if row else None

    def get_employee_by_id(self, employee_id: int) -> Employee | None:
        row = self.conn.execute(
            "SELECT * FROM employees WHERE id = ?", (employee_id,)
        ).fetchone()
        return self._row_to_employee(row) if row else None

    def list_employees(self, active_only: bool = False) -> list[Employee]:
        sql = "SELECT * FROM employees"
        if active_only:
            sql += " WHERE active = 1"
        sql += " ORDER BY employee_code"
        return [self._row_to_employee(r) for r in self.conn.execute(sql)]

    def set_employee_active(self, employee_code: str, active: bool) -> bool:
        cur = self.conn.execute(
            "UPDATE employees SET active = ? WHERE employee_code = ?",
            (1 if active else 0, employee_code),
        )
        self.conn.commit()
        return cur.rowcount > 0

    @staticmethod
    def _row_to_employee(row: sqlite3.Row) -> Employee:
        return Employee(
            id=row["id"],
            employee_code=row["employee_code"],
            name=row["name"],
            department=row["department"],
            active=bool(row["active"]),
        )

    # ----- face templates --------------------------------------------------

    def add_template(
        self, employee_id: int, embedding: np.ndarray, source_image: str = ""
    ) -> int:
        blob = np.asarray(embedding, dtype=np.float32).tobytes()
        cur = self.conn.execute(
            "INSERT INTO face_templates(employee_id, embedding, source_image, created_at) "
            "VALUES (?, ?, ?, ?)",
            (employee_id, blob, source_image, _iso(datetime.now())),
        )
        self.conn.commit()
        return int(cur.lastrowid)

    def clear_templates(self, employee_id: int) -> int:
        """Drop an employee's templates so they can be re-enrolled cleanly."""
        cur = self.conn.execute(
            "DELETE FROM face_templates WHERE employee_id = ?", (employee_id,)
        )
        self.conn.commit()
        return cur.rowcount

    def load_templates(self, active_only: bool = True) -> list[tuple[int, np.ndarray]]:
        """Every enrolled template, as ``(employee_id, embedding)`` pairs."""
        sql = (
            "SELECT t.employee_id, t.embedding FROM face_templates t "
            "JOIN employees e ON e.id = t.employee_id"
        )
        if active_only:
            sql += " WHERE e.active = 1"
        return [
            (int(r["employee_id"]), np.frombuffer(r["embedding"], dtype=np.float32))
            for r in self.conn.execute(sql)
        ]

    def template_counts(self) -> dict[int, int]:
        return {
            int(r["employee_id"]): int(r["n"])
            for r in self.conn.execute(
                "SELECT employee_id, COUNT(*) AS n FROM face_templates GROUP BY employee_id"
            )
        }

    # ----- sightings -------------------------------------------------------

    def last_sighting_at(self, employee_id: int) -> datetime | None:
        row = self.conn.execute(
            "SELECT MAX(ts) AS ts FROM sightings WHERE employee_id = ?", (employee_id,)
        ).fetchone()
        return _parse(row["ts"]) if row and row["ts"] else None

    def add_sighting(
        self,
        employee_id: int,
        camera: str,
        location: str,
        ts: datetime,
        similarity: float,
        snapshot_path: str = "",
    ) -> int:
        cur = self.conn.execute(
            "INSERT INTO sightings(employee_id, camera, location, ts, similarity, snapshot_path) "
            "VALUES (?, ?, ?, ?, ?, ?)",
            (employee_id, camera, location, _iso(ts), similarity, snapshot_path),
        )
        self.conn.commit()
        return int(cur.lastrowid)

    # ----- attendance ------------------------------------------------------

    def upsert_attendance_day(
        self, employee_id: int, ts: datetime, shift: str, status: Status
    ) -> None:
        """Record a clock-in, or extend the clock-out of an existing day.

        The first sighting of a date creates the row and fixes ``status``;
        every later one only pushes ``last_seen`` forward. Lateness is decided
        by arrival and never rewritten by an afternoon sighting.
        """
        work_date = ts.date().isoformat()
        self.conn.execute(
            """
            INSERT INTO attendance_days
                (employee_id, work_date, shift, first_seen, last_seen, status)
            VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(employee_id, work_date) DO UPDATE SET
                last_seen = MAX(excluded.last_seen, attendance_days.last_seen)
            """,
            (employee_id, work_date, shift, _iso(ts), _iso(ts), str(status)),
        )
        self.conn.commit()

    def attendance_for_date(
        self, day: date, min_session_minutes: int = 0
    ) -> list[DayReport]:
        """Every active employee's standing for ``day``, absentees included."""
        rows = self.conn.execute(
            """
            SELECT e.employee_code, e.name, e.department,
                   a.first_seen, a.last_seen, a.status
            FROM employees e
            LEFT JOIN attendance_days a
                   ON a.employee_id = e.id AND a.work_date = ?
            WHERE e.active = 1
            ORDER BY e.employee_code
            """,
            (day.isoformat(),),
        ).fetchall()

        reports: list[DayReport] = []
        for r in rows:
            if r["first_seen"] is None:
                reports.append(
                    DayReport(
                        r["employee_code"], r["name"], r["department"],
                        Status.ABSENT, None, None, 0,
                    )
                )
                continue
            first, last = _parse(r["first_seen"]), _parse(r["last_seen"])
            reports.append(
                DayReport(
                    r["employee_code"],
                    r["name"],
                    r["department"],
                    final_status(r["status"], first, last, min_session_minutes),
                    first,
                    last,
                    work_seconds(first, last),
                )
            )
        return reports

    def attendance_between(
        self, start: date, end: date, min_session_minutes: int = 0
    ) -> dict[date, list[DayReport]]:
        """``attendance_for_date`` across an inclusive date range."""
        out: dict[date, list[DayReport]] = {}
        day = start
        while day <= end:
            out[day] = self.attendance_for_date(day, min_session_minutes)
            day = date.fromordinal(day.toordinal() + 1)
        return out
