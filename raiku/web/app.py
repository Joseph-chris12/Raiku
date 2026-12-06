"""FastAPI app: register a face in the browser, then watch it clock you in.

Runs on localhost by default. Two reasons that matters:

  * Browsers only grant camera access on ``localhost`` or HTTPS, so a webcam
    demo served from a LAN address will silently fail to get a video stream.
  * There is no authentication here, and the app stores biometric data. It is
    a local tool for enrolment and testing, not something to put on a network.
"""

# NOTE: no "from __future__ import annotations" here. It turns annotations into
# strings, and FastAPI then cannot resolve the dependency aliases defined inside
# create_app() — it treats them as query parameters and every request 422s.

import csv
import io
import logging
from datetime import date
from pathlib import Path
from typing import Annotated

from fastapi import Depends, FastAPI, HTTPException, Query, Request
from fastapi.responses import HTMLResponse, StreamingResponse
from fastapi.staticfiles import StaticFiles
from fastapi.templating import Jinja2Templates
from pydantic import BaseModel, Field

from raiku.attendance import Status, format_hours
from raiku.config import Settings, load_settings
from raiku.web.service import ImageError, RecognitionService, decode_image

logger = logging.getLogger(__name__)

HERE = Path(__file__).parent
TEMPLATES = Jinja2Templates(directory=str(HERE / "templates"))


# ----- request bodies ------------------------------------------------------


class EmployeeIn(BaseModel):
    code: str = Field(min_length=1, max_length=32)
    name: str = Field(min_length=1, max_length=128)
    department: str = Field(default="", max_length=128)


class CaptureIn(BaseModel):
    code: str
    image: str
    label: str = ""


class RecogniseIn(BaseModel):
    image: str


class ActiveIn(BaseModel):
    active: bool


# ----- app -----------------------------------------------------------------


def create_app(
    settings: Settings | None = None, service: RecognitionService | None = None
) -> FastAPI:
    settings = settings or load_settings()
    app = FastAPI(title="Raiku", docs_url="/api/docs")
    app.state.service = service or RecognitionService(settings)
    app.state.settings = settings

    static_dir = HERE / "static"
    static_dir.mkdir(exist_ok=True)
    app.mount("/static", StaticFiles(directory=str(static_dir)), name="static")

    def get_service() -> RecognitionService:
        return app.state.service

    Svc = Annotated[RecognitionService, Depends(get_service)]

    @app.on_event("shutdown")
    def _shutdown() -> None:
        app.state.service.close()

    # ----- pages -----------------------------------------------------------

    @app.get("/", response_class=HTMLResponse)
    def page_dashboard(request: Request, svc: Svc) -> HTMLResponse:
        return TEMPLATES.TemplateResponse(
            request,
            "dashboard.html",
            {
                "today": date.today().isoformat(),
                "min_session_minutes": settings.attendance.min_session_minutes,
            },
        )

    @app.get("/register", response_class=HTMLResponse)
    def page_register(request: Request, svc: Svc) -> HTMLResponse:
        return TEMPLATES.TemplateResponse(
            request, "register.html", {"poses": settings.web.capture_poses}
        )

    @app.get("/live", response_class=HTMLResponse)
    def page_live(request: Request, svc: Svc) -> HTMLResponse:
        return TEMPLATES.TemplateResponse(
            request,
            "live.html",
            {
                "votes_required": settings.recognition.votes_required,
                "threshold": settings.recognition.match_threshold,
            },
        )

    # ----- status ----------------------------------------------------------

    @app.get("/api/status")
    def api_status(svc: Svc) -> dict:
        with svc.lock:
            employees = svc.db.list_employees(active_only=True)
            counts = svc.db.template_counts()
        enrolled = sum(1 for e in employees if counts.get(e.id))
        return {
            "backend": settings.detection.backend,
            "providers": settings.detection.providers,
            "match_threshold": settings.recognition.match_threshold,
            "votes_required": settings.recognition.votes_required,
            "cooldown_seconds": settings.attendance.cooldown_seconds,
            "active_employees": len(employees),
            "enrolled_employees": enrolled,
            "gallery_templates": len(svc.gallery),
        }

    # ----- roster ----------------------------------------------------------

    @app.get("/api/employees")
    def api_employees(svc: Svc) -> list[dict]:
        with svc.lock:
            employees = svc.db.list_employees()
            counts = svc.db.template_counts()
        return [
            {
                "code": e.employee_code,
                "name": e.name,
                "department": e.department,
                "active": e.active,
                "templates": counts.get(e.id, 0),
            }
            for e in employees
        ]

    @app.post("/api/employees", status_code=201)
    def api_add_employee(payload: EmployeeIn, svc: Svc) -> dict:
        with svc.lock:
            existing = svc.db.get_employee(payload.code)
            if existing is not None:
                # Re-registering an existing person is a normal thing to want,
                # so say so plainly instead of failing the whole flow.
                return {
                    "code": existing.employee_code,
                    "name": existing.name,
                    "created": False,
                    "templates": svc.db.template_counts().get(existing.id, 0),
                }
            employee = svc.db.add_employee(
                payload.code.strip(), payload.name.strip(), payload.department.strip()
            )
        return {
            "code": employee.employee_code,
            "name": employee.name,
            "created": True,
            "templates": 0,
        }

    @app.post("/api/employees/{code}/active")
    def api_set_active(code: str, payload: ActiveIn, svc: Svc) -> dict:
        with svc.lock:
            if not svc.db.set_employee_active(code, payload.active):
                raise HTTPException(404, f"Tidak ada karyawan dengan kode {code!r}.")
        # A deactivated employee must stop being recognised immediately.
        svc.reload_gallery()
        return {"code": code, "active": payload.active}

    # ----- registration ----------------------------------------------------

    @app.post("/api/register/capture")
    def api_capture(payload: CaptureIn, svc: Svc) -> dict:
        with svc.lock:
            employee = svc.db.get_employee(payload.code)
        if employee is None:
            raise HTTPException(404, f"Tidak ada karyawan dengan kode {payload.code!r}.")

        try:
            frame = decode_image(payload.image, settings.web.max_upload_bytes)
            result = svc.capture_template(employee.id, frame, payload.label)
        except ImageError as exc:
            # A rejected shot is ordinary user feedback, not a server error.
            raise HTTPException(422, str(exc)) from exc
        return {"ok": True, **result}

    @app.post("/api/register/finish")
    def api_finish(payload: EmployeeIn, svc: Svc) -> dict:
        with svc.lock:
            employee = svc.db.get_employee(payload.code)
            if employee is None:
                raise HTTPException(404, f"Tidak ada karyawan dengan kode {payload.code!r}.")
            templates = svc.db.template_counts().get(employee.id, 0)
        if templates == 0:
            raise HTTPException(400, "Ambil minimal satu foto sebelum menyelesaikan.")

        gallery = svc.reload_gallery()
        return {
            "code": employee.employee_code,
            "name": employee.name,
            "templates": templates,
            "gallery_templates": len(gallery),
        }

    @app.delete("/api/register/{code}")
    def api_clear_templates(code: str, svc: Svc) -> dict:
        """Discard someone's face templates so they can start over."""
        with svc.lock:
            employee = svc.db.get_employee(code)
            if employee is None:
                raise HTTPException(404, f"Tidak ada karyawan dengan kode {code!r}.")
            removed = svc.db.clear_templates(employee.id)
        svc.reload_gallery()
        return {"code": code, "removed": removed}

    # ----- live recognition ------------------------------------------------

    @app.post("/api/recognize")
    def api_recognize(payload: RecogniseIn, svc: Svc) -> dict:
        try:
            frame = decode_image(payload.image, settings.web.max_upload_bytes)
        except ImageError as exc:
            raise HTTPException(422, str(exc)) from exc

        result = svc.recognise(frame)
        return {
            "width": result.width,
            "height": result.height,
            "recorded": result.recorded,
            "faces": [
                {
                    "bbox": list(f.bbox),
                    "similarity": round(f.similarity, 3),
                    "name": f.employee_name,
                    "code": f.employee_code,
                    "known": f.known,
                    "votes": f.votes,
                    "votes_required": f.votes_required,
                    "confirmed": f.confirmed,
                    "recorded": f.recorded,
                }
                for f in result.faces
            ],
        }

    # ----- attendance ------------------------------------------------------

    def _rows(svc: RecognitionService, day: date) -> list[dict]:
        with svc.lock:
            reports = svc.db.attendance_for_date(
                day, settings.attendance.min_session_minutes
            )
        return [
            {
                "code": r.employee_code,
                "name": r.name,
                "department": r.department,
                "status": str(r.status),
                "clock_in": r.first_seen.strftime("%H:%M:%S") if r.first_seen else None,
                "clock_out": r.last_seen.strftime("%H:%M:%S") if r.last_seen else None,
                "hours": format_hours(r.work_seconds) if r.first_seen else None,
                "work_seconds": r.work_seconds,
            }
            for r in reports
        ]

    def _parse_date(value: str | None) -> date:
        if not value:
            return date.today()
        try:
            return date.fromisoformat(value)
        except ValueError as exc:
            raise HTTPException(
                400, f"Tanggal {value!r} tidak valid, gunakan format YYYY-MM-DD."
            ) from exc

    @app.get("/api/attendance")
    def api_attendance(svc: Svc, day: Annotated[str | None, Query(alias="date")] = None) -> dict:
        target = _parse_date(day)
        rows = _rows(svc, target)
        tally = {s: sum(1 for r in rows if r["status"] == s) for s in
                 (Status.PRESENT, Status.LATE, Status.ABSENT, Status.INCOMPLETE)}
        return {
            "date": target.isoformat(),
            "rows": rows,
            "summary": {str(k): v for k, v in tally.items()},
        }

    @app.get("/api/attendance.csv")
    def api_attendance_csv(
        svc: Svc, day: Annotated[str | None, Query(alias="date")] = None
    ) -> StreamingResponse:
        target = _parse_date(day)
        buffer = io.StringIO()
        writer = csv.writer(buffer)
        writer.writerow(
            ["date", "employee_code", "name", "department",
             "status", "clock_in", "clock_out", "hours", "work_seconds"]
        )
        for r in _rows(svc, target):
            writer.writerow([
                target.isoformat(), r["code"], r["name"], r["department"], r["status"],
                r["clock_in"] or "", r["clock_out"] or "", r["hours"] or "", r["work_seconds"],
            ])
        buffer.seek(0)
        return StreamingResponse(
            iter([buffer.getvalue()]),
            media_type="text/csv",
            headers={
                "Content-Disposition": f'attachment; filename="attendance-{target}.csv"'
            },
        )

    return app
