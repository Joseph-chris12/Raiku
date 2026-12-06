"""The web app, driven through real HTTP requests."""

from __future__ import annotations

import base64
from datetime import date

import cv2
import numpy as np
import pytest
from fastapi.testclient import TestClient

from raiku.recognition.dummy import DummyEngine, synthetic_frame
from raiku.web.app import create_app
from raiku.web.service import ImageError, RecognitionService, decode_image

ALICE_FACE = 11
STRANGER_FACE = 5


def as_data_url(frame: np.ndarray) -> str:
    ok, buffer = cv2.imencode(".jpg", frame)
    assert ok
    return "data:image/jpeg;base64," + base64.b64encode(buffer.tobytes()).decode()


@pytest.fixture
def client(settings):
    settings.detection.backend = "dummy"
    # The browser sends modest frames already; no further resize in tests.
    settings.web.resize_long_edge = 0
    service = RecognitionService(settings, engine=DummyEngine())
    with TestClient(create_app(settings, service)) as test_client:
        yield test_client
    service.close()


def register(client, code="E001", name="Alice", shots=(ALICE_FACE,) * 3) -> dict:
    client.post("/api/employees", json={"code": code, "name": name, "department": "Eng"})
    for face in shots:
        response = client.post(
            "/api/register/capture",
            json={"code": code, "image": as_data_url(synthetic_frame(face))},
        )
        assert response.status_code == 200, response.text
    return client.post(
        "/api/register/finish", json={"code": code, "name": name}
    ).json()


# ----- image decoding ------------------------------------------------------


def test_decode_accepts_data_url_and_bare_base64():
    frame = np.full((40, 40, 3), 128, np.uint8)
    url = as_data_url(frame)
    assert decode_image(url, 10**6).shape == (40, 40, 3)
    assert decode_image(url.split(",", 1)[1], 10**6).shape == (40, 40, 3)


@pytest.mark.parametrize(
    "payload, limit, expected",
    [
        ("", 10**6, "Tidak ada gambar"),
        ("!!!not base64!!!", 10**6, "base64 yang valid"),
        (base64.b64encode(b"not an image").decode(), 10**6, "tidak bisa dibaca"),
    ],
)
def test_decode_rejects_bad_input(payload, limit, expected):
    with pytest.raises(ImageError, match=expected):
        decode_image(payload, limit)


def test_decode_rejects_oversized_image():
    """An upload limit that rejects before allocating the decoded buffer."""
    url = as_data_url(np.full((40, 40, 3), 128, np.uint8))
    with pytest.raises(ImageError, match="terlalu besar"):
        decode_image(url, max_bytes=10)


# ----- pages ---------------------------------------------------------------


@pytest.mark.parametrize("path", ["/", "/register", "/live"])
def test_pages_render(client, path):
    response = client.get(path)
    assert response.status_code == 200
    assert "Raiku" in response.text


# ----- roster --------------------------------------------------------------


def test_add_employee(client):
    response = client.post(
        "/api/employees", json={"code": "E001", "name": "Alice", "department": "Eng"}
    )
    assert response.status_code == 201
    assert response.json() == {
        "code": "E001", "name": "Alice", "created": True, "templates": 0
    }


def test_adding_the_same_person_twice_is_not_an_error(client):
    """Re-registering someone is a normal thing to do, not a failure."""
    client.post("/api/employees", json={"code": "E001", "name": "Alice"})
    again = client.post("/api/employees", json={"code": "E001", "name": "Alice"})
    assert again.status_code == 201
    assert again.json()["created"] is False


def test_employee_requires_a_name(client):
    assert client.post("/api/employees", json={"code": "E001", "name": ""}).status_code == 422


def test_roster_reports_template_counts(client):
    register(client)
    (row,) = client.get("/api/employees").json()
    assert row["code"] == "E001"
    assert row["templates"] == 3
    assert row["active"] is True


# ----- registration --------------------------------------------------------


def test_capture_stores_a_template_and_returns_the_box(client):
    client.post("/api/employees", json={"code": "E001", "name": "Alice"})
    response = client.post(
        "/api/register/capture",
        json={"code": "E001", "image": as_data_url(synthetic_frame(ALICE_FACE))},
    )
    body = response.json()
    assert response.status_code == 200
    assert body["templates"] == 1
    assert len(body["bbox"]) == 4
    assert body["width"] == 640 and body["height"] == 480


def test_capture_without_a_face_is_rejected_with_advice(client):
    client.post("/api/employees", json={"code": "E001", "name": "Alice"})
    blank = as_data_url(np.zeros((480, 640, 3), np.uint8))
    response = client.post(
        "/api/register/capture", json={"code": "E001", "image": blank}
    )
    assert response.status_code == 422
    assert "Wajah tidak ditemukan" in response.json()["detail"]


def test_capture_for_unknown_employee_is_404(client):
    response = client.post(
        "/api/register/capture",
        json={"code": "NOPE", "image": as_data_url(synthetic_frame(ALICE_FACE))},
    )
    assert response.status_code == 404


def test_finish_requires_at_least_one_photo(client):
    client.post("/api/employees", json={"code": "E001", "name": "Alice"})
    response = client.post(
        "/api/register/finish", json={"code": "E001", "name": "Alice"}
    )
    assert response.status_code == 400
    assert "minimal satu foto" in response.json()["detail"]


def test_finish_builds_the_gallery(client):
    result = register(client)
    assert result["templates"] == 3
    assert result["gallery_templates"] == 3
    assert client.get("/api/status").json()["gallery_templates"] == 3


def test_clearing_templates_starts_over(client):
    register(client)
    response = client.delete("/api/register/E001")
    assert response.json()["removed"] == 3
    assert client.get("/api/status").json()["gallery_templates"] == 0


# ----- live recognition ----------------------------------------------------


def test_recognises_a_registered_face_after_enough_votes(client):
    register(client)
    frame = as_data_url(synthetic_frame(ALICE_FACE))

    seen = []
    for _ in range(4):
        seen.append(client.post("/api/recognize", json={"image": frame}).json())

    # Voting means the first frames report progress, not a result.
    assert seen[0]["faces"][0]["votes"] == 1
    assert seen[0]["faces"][0]["confirmed"] is False
    assert any(f["recorded"] for r in seen for f in r["faces"])

    final = seen[-1]["faces"][0]
    assert final["name"] == "Alice"
    assert final["known"] is True
    assert final["votes_required"] == 3


def test_unregistered_face_is_reported_as_unknown(client):
    register(client)
    stranger = as_data_url(synthetic_frame(STRANGER_FACE))
    for _ in range(5):
        result = client.post("/api/recognize", json={"image": stranger}).json()

    (face,) = result["faces"]
    assert face["known"] is False
    assert face["name"] is None
    assert face["recorded"] is False


def test_recognition_writes_exactly_one_attendance_row(client):
    register(client)
    frame = as_data_url(synthetic_frame(ALICE_FACE))
    recorded = sum(
        client.post("/api/recognize", json={"image": frame}).json()["recorded"]
        for _ in range(15)
    )
    assert recorded == 1


def test_recognize_reports_frame_size_for_overlay_scaling(client):
    register(client)
    result = client.post(
        "/api/recognize", json={"image": as_data_url(synthetic_frame(ALICE_FACE))}
    ).json()
    assert (result["width"], result["height"]) == (640, 480)


def test_recognize_rejects_a_bad_image(client):
    assert client.post("/api/recognize", json={"image": "!!!"}).status_code == 422


def test_blank_frame_returns_no_faces(client):
    register(client)
    blank = as_data_url(np.zeros((480, 640, 3), np.uint8))
    result = client.post("/api/recognize", json={"image": blank}).json()
    assert result["faces"] == []


# ----- attendance ----------------------------------------------------------


def test_attendance_separates_those_seen_from_those_not(client):
    """Registering someone does not clock them in — only being seen does."""
    register(client)
    client.post("/api/employees", json={"code": "E002", "name": "Bob"})

    # Only Alice walks past the camera.
    frame = as_data_url(synthetic_frame(ALICE_FACE))
    for _ in range(4):
        client.post("/api/recognize", json={"image": frame})

    data = client.get("/api/attendance").json()
    statuses = {r["code"]: r["status"] for r in data["rows"]}
    assert statuses["E001"] != "absent"
    assert statuses["E002"] == "absent"
    assert data["summary"]["absent"] == 1
    assert data["date"] == date.today().isoformat()


def test_registering_alone_leaves_everyone_absent(client):
    """The roster is not attendance: enrolment must not imply presence."""
    register(client)
    data = client.get("/api/attendance").json()
    assert data["summary"]["absent"] == 1
    assert data["rows"][0]["clock_in"] is None


def test_attendance_rejects_a_bad_date(client):
    assert client.get("/api/attendance?date=last-tuesday").status_code == 400


def test_csv_export(client):
    register(client)
    response = client.get("/api/attendance.csv")
    assert response.status_code == 200
    assert "attachment" in response.headers["content-disposition"]

    lines = response.text.strip().splitlines()
    assert lines[0].startswith("date,employee_code,name")
    assert "E001" in lines[1]


# ----- deactivation --------------------------------------------------------


def test_deactivating_stops_recognition_immediately(client):
    """A leaver must drop out of the gallery without a restart."""
    register(client)
    frame = as_data_url(synthetic_frame(ALICE_FACE))
    assert client.post("/api/recognize", json={"image": frame}).json()["faces"][0]["known"]

    client.post("/api/employees/E001/active", json={"active": False})
    assert client.get("/api/status").json()["gallery_templates"] == 0

    after = client.post("/api/recognize", json={"image": frame}).json()
    assert after["faces"][0]["known"] is False


def test_deactivating_an_unknown_employee_is_404(client):
    assert client.post("/api/employees/NOPE/active", json={"active": False}).status_code == 404


def test_status_reports_configuration(client):
    status = client.get("/api/status").json()
    assert status["backend"] == "dummy"
    assert status["votes_required"] == 3
    assert status["match_threshold"] == 0.38
