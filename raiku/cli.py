"""Command-line interface.

    raiku employee add --code E001 --name "Ada Lovelace" --dept Engineering
    raiku enroll --code E001
    raiku run --camera gate
    raiku report --date today
    raiku export --from 2026-09-01 --to 2026-09-30 --out september.csv
    raiku selftest
"""

from __future__ import annotations

import argparse
import csv
import logging
import sys
from datetime import date, datetime, timedelta
from pathlib import Path

from raiku.attendance import Status, format_hours
from raiku.config import Settings, WebConfig, load_settings
from raiku.db import Database, DayReport
from raiku.enroll import enrol_images, rebuild_gallery
from raiku.gallery import Gallery
from raiku.recognition import build_engine

logger = logging.getLogger(__name__)


def _setup_logging(verbose: bool) -> None:
    logging.basicConfig(
        level=logging.DEBUG if verbose else logging.INFO,
        format="%(asctime)s %(levelname)-7s %(name)s: %(message)s",
        datefmt="%H:%M:%S",
    )


def parse_day(value: str) -> date:
    """Accept ``today``, ``yesterday`` or ``YYYY-MM-DD``."""
    lowered = value.strip().lower()
    if lowered == "today":
        return date.today()
    if lowered == "yesterday":
        return date.today() - timedelta(days=1)
    try:
        return date.fromisoformat(lowered)
    except ValueError:
        raise argparse.ArgumentTypeError(
            f"invalid date {value!r}: use YYYY-MM-DD, 'today' or 'yesterday'"
        ) from None


# ----- commands ------------------------------------------------------------


def cmd_employee_add(args: argparse.Namespace, settings: Settings) -> int:
    with Database(settings.storage.db_path) as db:
        try:
            emp = db.add_employee(args.code, args.name, args.dept)
        except ValueError as exc:
            print(f"error: {exc}", file=sys.stderr)
            return 1
    print(f"Added {emp.employee_code}: {emp.name} ({emp.department or 'no department'})")
    print(f"Next: put photos in {settings.storage.enroll_dir / emp.employee_code}/ "
          f"then run: raiku enroll --code {emp.employee_code}")
    return 0


def cmd_employee_list(args: argparse.Namespace, settings: Settings) -> int:
    with Database(settings.storage.db_path) as db:
        employees = db.list_employees(active_only=args.active_only)
        counts = db.template_counts()

    if not employees:
        print("No employees yet. Add one with: raiku employee add --code E001 --name ...")
        return 0

    print(f"{'CODE':<10} {'NAME':<24} {'DEPARTMENT':<16} {'FACES':>5}  STATUS")
    print("-" * 70)
    for e in employees:
        n = counts.get(e.id, 0)
        flag = "" if n else "   <- not enrolled"
        print(
            f"{e.employee_code:<10} {e.name:<24} {e.department or '-':<16} {n:>5}  "
            f"{'active' if e.active else 'inactive'}{flag}"
        )
    return 0


def cmd_employee_set_active(args: argparse.Namespace, settings: Settings) -> int:
    active = args.command != "deactivate"
    with Database(settings.storage.db_path) as db:
        if not db.set_employee_active(args.code, active):
            print(f"error: no employee with code {args.code!r}", file=sys.stderr)
            return 1
        # An inactive employee must leave the gallery, or the camera keeps
        # clocking them in after they've left the company.
        rebuild_gallery(db, settings.storage.gallery_path)
    print(f"{args.code} is now {'active' if active else 'inactive'}")
    return 0


def cmd_enroll(args: argparse.Namespace, settings: Settings) -> int:
    engine = build_engine(settings.detection)
    with Database(settings.storage.db_path) as db:
        codes = (
            [args.code]
            if args.code
            else [e.employee_code for e in db.list_employees(active_only=True)]
        )
        if not codes:
            print("No employees to enrol.", file=sys.stderr)
            return 1

        failures = 0
        for code in codes:
            image_dir = Path(args.images) if args.images else settings.storage.enroll_dir / code
            try:
                result = enrol_images(db, engine, code, image_dir, replace=not args.append)
            except ValueError as exc:
                print(f"error: {exc}", file=sys.stderr)
                failures += 1
                continue

            print(f"{code}: {result.accepted} template(s) from {image_dir}")
            for name, reason in result.skipped:
                print(f"    skipped {name}: {reason}")
            if not result.ok:
                failures += 1

        gallery = rebuild_gallery(db, settings.storage.gallery_path)

    print(
        f"Gallery rebuilt: {len(gallery)} template(s) for "
        f"{len(gallery.enrolled_employee_ids)} employee(s)"
    )
    return 1 if failures else 0


def cmd_run(args: argparse.Namespace, settings: Settings) -> int:
    from raiku.pipeline import AttendancePipeline
    from raiku.video import VideoSource

    try:
        camera = settings.camera(args.camera) if args.camera else settings.enabled_cameras[0]
    except (KeyError, IndexError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1

    if args.source:  # one-off override, handy for testing against a video file
        camera = camera.model_copy(update={"url": args.source})

    gallery = Gallery.load(settings.storage.gallery_path)
    if gallery.is_empty:
        print(
            "error: nobody is enrolled — run 'raiku enroll' first",
            file=sys.stderr,
        )
        return 1

    engine = build_engine(settings.detection)
    with Database(settings.storage.db_path) as db:
        pipeline = AttendancePipeline(settings, camera, engine, gallery, db)
        try:
            with VideoSource(camera.url) as source:
                pipeline.run(source)
        except ConnectionError as exc:
            print(f"error: {exc}", file=sys.stderr)
            return 1
    print(pipeline.stats.summary())
    return 0


def _print_report(day: date, rows: list[DayReport]) -> None:
    present = sum(1 for r in rows if r.status is Status.PRESENT)
    late = sum(1 for r in rows if r.status is Status.LATE)
    absent = sum(1 for r in rows if r.status is Status.ABSENT)
    incomplete = sum(1 for r in rows if r.status is Status.INCOMPLETE)

    print(f"\nAttendance for {day.strftime('%A %d %B %Y')}")
    print("=" * 72)
    if not rows:
        print("No active employees on the roster.")
        return

    print(f"{'CODE':<10} {'NAME':<24} {'STATUS':<11} {'IN':<8} {'OUT':<8} HOURS")
    print("-" * 72)
    for r in rows:
        tin = r.first_seen.strftime("%H:%M") if r.first_seen else "-"
        tout = r.last_seen.strftime("%H:%M") if r.last_seen else "-"
        hours = format_hours(r.work_seconds) if r.first_seen else "-"
        print(f"{r.employee_code:<10} {r.name:<24} {str(r.status):<11} {tin:<8} {tout:<8} {hours}")
    print("-" * 72)
    print(
        f"{len(rows)} on roster | present {present} | late {late} | "
        f"absent {absent} | incomplete {incomplete}"
    )


def cmd_report(args: argparse.Namespace, settings: Settings) -> int:
    min_session = settings.attendance.min_session_minutes
    with Database(settings.storage.db_path) as db:
        if args.start and args.end:
            if args.start > args.end:
                print("error: --from must not be after --to", file=sys.stderr)
                return 1
            for day, rows in db.attendance_between(args.start, args.end, min_session).items():
                _print_report(day, rows)
        else:
            day = args.date or date.today()
            _print_report(day, db.attendance_for_date(day, min_session))
    return 0


def cmd_export(args: argparse.Namespace, settings: Settings) -> int:
    start = args.start or args.date or date.today()
    end = args.end or start
    if start > end:
        print("error: --from must not be after --to", file=sys.stderr)
        return 1

    min_session = settings.attendance.min_session_minutes
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)

    with Database(settings.storage.db_path) as db, out.open("w", newline="") as fh:
        writer = csv.writer(fh)
        writer.writerow(
            ["date", "employee_code", "name", "department",
             "status", "clock_in", "clock_out", "hours", "work_seconds"]
        )
        total = 0
        for day, rows in db.attendance_between(start, end, min_session).items():
            for r in rows:
                writer.writerow([
                    day.isoformat(), r.employee_code, r.name, r.department, str(r.status),
                    r.first_seen.strftime("%H:%M:%S") if r.first_seen else "",
                    r.last_seen.strftime("%H:%M:%S") if r.last_seen else "",
                    format_hours(r.work_seconds) if r.first_seen else "",
                    r.work_seconds,
                ])
                total += 1
    print(f"Wrote {total} row(s) for {start} .. {end} to {out}")
    return 0


def cmd_serve(args: argparse.Namespace, settings: Settings) -> int:
    """Run the browser app for registering faces and testing recognition."""
    try:
        import uvicorn

        from raiku.web import create_app
    except ImportError:
        print(
            "error: the web app needs extra packages — pip install -r requirements.txt",
            file=sys.stderr,
        )
        return 1

    host = args.host or settings.web.host
    port = args.port or settings.web.port
    if host not in ("127.0.0.1", "localhost"):
        # Worth saying out loud: this app has no login and holds biometric data.
        print(
            f"warning: serving on {host} exposes an unauthenticated app that stores\n"
            "         face data. Use 127.0.0.1 unless it sits behind your own auth.",
            file=sys.stderr,
        )

    print(f"\n  Raiku is running at http://localhost:{port}\n")
    print(f"  Register a face   http://localhost:{port}/register")
    print(f"  Live camera       http://localhost:{port}/live")
    print(f"  Today             http://localhost:{port}/\n")
    print("  The browser only allows camera access on localhost or HTTPS,")
    print("  so open the localhost URL rather than a LAN address.\n")

    uvicorn.run(create_app(settings), host=host, port=port, log_level="info")
    return 0


def cmd_selftest(args: argparse.Namespace, settings: Settings) -> int:
    """Exercise the whole pipeline on synthetic frames — no camera, no models."""
    import tempfile

    from raiku.config import CameraConfig, DetectionConfig
    from raiku.pipeline import AttendancePipeline
    from raiku.recognition.dummy import DummyEngine, synthetic_frame
    from raiku.video import SyntheticSource

    tmp = Path(tempfile.mkdtemp(prefix="raiku-selftest-"))
    print(f"Running self-test in {tmp}")

    test_settings = Settings(detection=DetectionConfig(backend="dummy"))
    test_settings.attendance.snapshot_dir = tmp / "snapshots"

    engine = DummyEngine()
    with Database(tmp / "selftest.sqlite3") as db:
        alice = db.add_employee("T001", "Test Alice", "QA")
        db.add_employee("T002", "Test Bob", "QA")  # never seen -> must be absent

        for face_id in (11, 12):  # two angles of the same person
            db.add_template(alice.id, engine.detect(synthetic_frame(face_id))[0].embedding)

        gallery = rebuild_gallery(db, tmp / "gallery.npz")
        print(f"  enrolled {len(gallery)} template(s)")

        camera = CameraConfig(name="selftest", frame_stride=1, resize_long_edge=0)
        pipeline = AttendancePipeline(test_settings, camera, engine, gallery, db)

        arrival = datetime.combine(date.today(), datetime.now().time().replace(
            hour=8, minute=30, second=0, microsecond=0))
        source = SyntheticSource([synthetic_frame(11) for _ in range(8)])
        for frame in source.frames():
            pipeline.process_frame(frame, now=arrival)

        print(f"  {pipeline.stats.summary()}")
        rows = db.attendance_for_date(date.today(), 0)
        _print_report(date.today(), rows)

        by_status = {r.employee_code: r.status for r in rows}
        problems = []
        if pipeline.stats.recorded != 1:
            problems.append(f"expected 1 attendance row, wrote {pipeline.stats.recorded}")
        if by_status.get("T001") is not Status.PRESENT:
            problems.append(f"T001 should be present, got {by_status.get('T001')}")
        if by_status.get("T002") is not Status.ABSENT:
            problems.append(f"T002 should be absent, got {by_status.get('T002')}")

    if problems:
        print("\nSELF-TEST FAILED:")
        for p in problems:
            print(f"  - {p}")
        return 1
    print("\nSelf-test passed: detection, matching, voting, clock-in and absence all work.")
    return 0


# ----- parser --------------------------------------------------------------


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="raiku",
        description="CCTV face-recognition attendance system.",
    )
    parser.add_argument("-c", "--config", type=Path, help="path to config.yaml")
    parser.add_argument("-v", "--verbose", action="store_true", help="debug logging")
    sub = parser.add_subparsers(dest="command", required=True)

    emp = sub.add_parser("employee", help="manage the roster").add_subparsers(
        dest="command", required=True
    )

    add = emp.add_parser("add", help="add an employee")
    add.add_argument("--code", required=True, help="unique staff code, e.g. E001")
    add.add_argument("--name", required=True)
    add.add_argument("--dept", default="", help="department")
    add.set_defaults(func=cmd_employee_add)

    lst = emp.add_parser("list", help="list employees and enrolment status")
    lst.add_argument("--active-only", action="store_true")
    lst.set_defaults(func=cmd_employee_list)

    for name, help_text in (("deactivate", "remove from the gallery"), ("activate", "restore")):
        p = emp.add_parser(name, help=help_text)
        p.add_argument("--code", required=True)
        p.set_defaults(func=cmd_employee_set_active)

    enr = sub.add_parser("enroll", help="build face templates from photos")
    enr.add_argument("--code", help="employee code (default: every active employee)")
    enr.add_argument("--images", help="image directory (default: <enroll_dir>/<code>)")
    enr.add_argument("--append", action="store_true", help="keep existing templates")
    enr.set_defaults(func=cmd_enroll)

    run = sub.add_parser("run", help="watch a camera and record attendance")
    run.add_argument("--camera", help="camera name from config (default: the first enabled)")
    run.add_argument("--source", help="override the camera URL — a file, index or rtsp:// URL")
    run.set_defaults(func=cmd_run)

    rep = sub.add_parser("report", help="show attendance")
    rep.add_argument("--date", type=parse_day, help="YYYY-MM-DD, 'today' or 'yesterday'")
    rep.add_argument("--from", dest="start", type=parse_day, help="range start")
    rep.add_argument("--to", dest="end", type=parse_day, help="range end")
    rep.set_defaults(func=cmd_report)

    exp = sub.add_parser("export", help="write attendance to CSV")
    exp.add_argument("--date", type=parse_day)
    exp.add_argument("--from", dest="start", type=parse_day)
    exp.add_argument("--to", dest="end", type=parse_day)
    exp.add_argument("--out", default="attendance.csv")
    exp.set_defaults(func=cmd_export)

    srv = sub.add_parser("serve", help="run the browser app (register faces, test live)")
    srv.add_argument("--host", help=f"bind address (default: {WebConfig().host})")
    srv.add_argument("--port", type=int, help=f"port (default: {WebConfig().port})")
    srv.set_defaults(func=cmd_serve)

    st = sub.add_parser("selftest", help="verify the install with no camera or models")
    st.set_defaults(func=cmd_selftest)

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    _setup_logging(args.verbose)
    settings = load_settings(args.config)
    return int(args.func(args, settings))


if __name__ == "__main__":  # pragma: no cover
    sys.exit(main())
