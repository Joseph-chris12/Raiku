"""The CLI, driven exactly as a user would from a terminal."""

from __future__ import annotations

import csv
from datetime import date

import cv2
import pytest

from raiku.cli import main, parse_day
from raiku.recognition.dummy import synthetic_frame


@pytest.fixture
def cli(settings, tmp_path, monkeypatch):
    """Run CLI commands against the temp-dir settings from the fixtures."""
    monkeypatch.setattr("raiku.cli.load_settings", lambda _path: settings)

    def run(*argv: str) -> int:
        return main(list(argv))

    run.settings = settings
    return run


def test_parse_day_accepts_keywords_and_iso():
    assert parse_day("today") == date.today()
    assert parse_day("2026-09-14") == date(2026, 9, 14)


def test_parse_day_rejects_nonsense():
    with pytest.raises(Exception, match="invalid date"):
        parse_day("last tuesday")


def test_add_and_list_employee(cli, capsys):
    assert cli("employee", "add", "--code", "E001", "--name", "Ada", "--dept", "Eng") == 0
    assert cli("employee", "list") == 0

    out = capsys.readouterr().out
    assert "E001" in out and "Ada" in out
    assert "not enrolled" in out  # flags that photos are still needed


def test_duplicate_employee_fails_cleanly(cli, capsys):
    cli("employee", "add", "--code", "E001", "--name", "Ada")
    assert cli("employee", "add", "--code", "E001", "--name", "Ada") == 1
    assert "already exists" in capsys.readouterr().err


def test_list_with_no_employees_is_helpful(cli, capsys):
    assert cli("employee", "list") == 0
    assert "No employees yet" in capsys.readouterr().out


def test_deactivate_unknown_employee_fails(cli, capsys):
    assert cli("employee", "deactivate", "--code", "NOPE") == 1
    assert "no employee with code" in capsys.readouterr().err


def test_full_workflow_enrol_run_report(cli, settings, tmp_path, capsys):
    """Add someone, enrol a photo, run a clip, and see them in the report."""
    settings.detection.backend = "dummy"

    photos = tmp_path / "photos"
    photos.mkdir()
    cv2.imwrite(str(photos / "face.jpg"), synthetic_frame(11))

    assert cli("employee", "add", "--code", "E001", "--name", "Ada") == 0
    assert cli("enroll", "--code", "E001", "--images", str(photos)) == 0
    assert "1 template(s)" in capsys.readouterr().out

    # A short clip of that same person walking up to the camera.
    clip = tmp_path / "clip.mp4"
    writer = cv2.VideoWriter(str(clip), cv2.VideoWriter_fourcc(*"mp4v"), 10, (640, 480))
    for _ in range(15):
        writer.write(synthetic_frame(11))
    writer.release()

    settings.cameras[0].frame_stride = 1
    settings.cameras[0].resize_long_edge = 0
    assert cli("run", "--source", str(clip)) == 0
    assert "recorded=1" in capsys.readouterr().out

    assert cli("report", "--date", "today") == 0
    report = capsys.readouterr().out
    assert "E001" in report and "Ada" in report


def test_run_without_enrolment_refuses(cli, capsys):
    cli("employee", "add", "--code", "E001", "--name", "Ada")
    assert cli("run") == 1
    assert "nobody is enrolled" in capsys.readouterr().err


def test_run_with_unknown_camera_fails(cli, settings, capsys):
    settings.storage.gallery_path.parent.mkdir(parents=True, exist_ok=True)
    from raiku.gallery import Gallery
    from raiku.recognition.dummy import _embedding_for_identity as emb

    Gallery.from_templates([(1, emb(1))]).save(settings.storage.gallery_path)
    assert cli("run", "--camera", "does-not-exist") == 1
    assert "no camera named" in capsys.readouterr().err


def test_enroll_unknown_employee_fails(cli, tmp_path, capsys):
    photos = tmp_path / "p"
    photos.mkdir()
    assert cli("enroll", "--code", "NOPE", "--images", str(photos)) == 1
    assert "no employee with code" in capsys.readouterr().err


def test_report_on_empty_roster(cli, capsys):
    assert cli("report", "--date", "today") == 0
    assert "No active employees" in capsys.readouterr().out


def test_report_rejects_backwards_range(cli, capsys):
    assert cli("report", "--from", "2026-09-20", "--to", "2026-09-01") == 1
    assert "must not be after" in capsys.readouterr().err


def test_export_writes_csv(cli, tmp_path, capsys):
    cli("employee", "add", "--code", "E001", "--name", "Ada", "--dept", "Eng")
    out = tmp_path / "export" / "attendance.csv"

    assert cli("export", "--date", "today", "--out", str(out)) == 0
    rows = list(csv.DictReader(out.open()))
    assert len(rows) == 1
    assert rows[0]["employee_code"] == "E001"
    assert rows[0]["status"] == "absent"


def test_deactivated_employee_leaves_reports(cli, capsys):
    cli("employee", "add", "--code", "E001", "--name", "Ada")
    cli("employee", "deactivate", "--code", "E001")
    capsys.readouterr()

    cli("report", "--date", "today")
    assert "No active employees" in capsys.readouterr().out


def test_selftest_passes(cli, capsys):
    assert cli("selftest") == 0
    assert "Self-test passed" in capsys.readouterr().out
