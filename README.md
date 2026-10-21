# Raiku

A CCTV face-recognition attendance system for staff clock-in and clock-out.

A camera watches an entrance. When an enrolled employee walks past, Raiku
recognises them, records the time, and grades the day — on time, late, or
absent. No badges, no fingerprint reader, no queue at the door.

```
 camera ──▶ detect + embed ──▶ match gallery ──▶ track & vote ──▶ attendance
 (RTSP,       SCRFD +            cosine over       N frames of      SQLite
  webcam,     ArcFace            enrolled          agreement        + CSV
  or file)    (buffalo_l)        templates         required
```

## Why it is built this way

Two decisions do most of the work:

**Nothing is written from a single frame.** A face that is turned, badly lit or
motion-blurred can match the wrong person. The same face over several
consecutive frames almost never does. Every tracked face collects votes, and an
identity is only recorded once it wins `votes_required` frames in a row. This is
the difference between a system you can trust for payroll and one that quietly
clocks in the wrong person.

**A match must also be unambiguous.** Clearing the similarity threshold is not
enough — the winner must also beat the best *other* employee by a margin.
Without this, lookalikes and siblings become a coin flip.

## Try it in a browser

No CCTV camera needed — register your face with a laptop webcam and watch it
clock you in.

```bash
python -m raiku serve
```

Then open **http://localhost:8000**:

| Page | What it does |
|---|---|
| **Register a face** | Add someone, then capture four guided angles from the webcam. Each shot is checked immediately — a photo with no face, or with two people in it, is rejected with a reason rather than silently stored. |
| **Live camera** | Streams frames to the recogniser a few times a second and draws a box per face: green for a confirmed match, amber while it is still gathering votes, red for someone not enrolled. |
| **Today** | The attendance table, the roster, and a CSV download. |

The live view is the clearest way to see the voting rule at work: a box reads
`confirming 1/3`, then `2/3`, and only on the third consecutive match does
anyone get clocked in.

Testing it on yourself will show **incomplete** rather than **present** — you
were in front of the camera for a second, not a working day. That is
`min_session_minutes` doing its job; lower it in `config.yaml` if you want a
quick wave to count.

### Two things to know

**Open `localhost`, not a LAN address.** Browsers only grant camera access in a
secure context, so `http://192.168.1.x:8000` will load the page and then fail to
get a video stream. Use `http://localhost:8000` or put it behind HTTPS.

**There is no login.** The app stores biometric data and is bound to `127.0.0.1`
for that reason. Do not expose it to a network without putting your own
authentication in front of it.

## Understanding the model

`notebooks/01_face_scanner_model.ipynb` opens up the recognition model and calibrates it
with evidence instead of guesswork:

```bash
pip install -r requirements-dev.txt
jupyter notebook notebooks/01_face_scanner_model.ipynb
```

It measures the things you actually need to set up a camera — **how large a face has to
be** before recognition is reliable, **which conditions break it** (blur and sensor noise
are far worse than low light), and **what threshold your own photos support**. Point
`DATASET_DIR` at folders of your own staff photos and every number recalculates for your
install.

The notebook is committed without outputs: run it to generate them. Strip them again
before committing, since the figures embed photographs of whoever you calibrated on.

## Quick start

```bash
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt

# Check the install: runs the whole pipeline on synthetic frames.
# No camera, no GPU, no model download.
python -m raiku selftest

cp config.example.yaml config.yaml     # then edit it
```

Add people, give it photos, point it at a camera:

```bash
# 1. Put someone on the roster
python -m raiku employee add --code E001 --name "Ada Lovelace" --dept Engineering

# 2. Drop 3-5 photos into data/enroll/E001/ and build their face templates
python -m raiku enroll --code E001

# 3. Watch the camera (Ctrl-C to stop)
python -m raiku run --camera gate

# 4. See who came in
python -m raiku report --date today
python -m raiku export --from 2026-09-01 --to 2026-09-30 --out september.csv
```

```
Attendance for Monday 14 September 2026
========================================================================
CODE       NAME                     STATUS      IN       OUT      HOURS
------------------------------------------------------------------------
E001       Ada Lovelace             present     08:32    17:15    8:43
E002       Alan Turing              late        09:41    18:02    8:21
E003       Grace Hopper             absent      -        -        -
------------------------------------------------------------------------
3 on roster | present 1 | late 1 | absent 1 | incomplete 0
```

## No camera yet?

The whole system runs against a video file, so you can build and tune it before
any hardware arrives:

```bash
python -m raiku run --source /path/to/clip.mp4
```

`--source` accepts a file path, a webcam index, or an `rtsp://` URL, so moving
from a test clip to the real camera is a config change, not a code change.

## Enrolment photos

This is where accuracy is won or lost.

- **3-5 photos per person**, not one. Straight on, slightly left, slightly
  right, and one in the lighting the camera actually has.
- **Leave margin around the face.** A tight passport-style crop with no
  background often fails to detect at all — the detector needs context. Head and
  shoulders is right.
- **One person per photo.** An image with two faces is rejected rather than
  guessed at, because enrolling the wrong face poisons every future match.
- **Match the conditions.** A studio portrait generalises poorly to a camera
  mounted above a doorway. If recognition is weak, re-enrol from frames the
  camera itself captured.

Check who still needs photos:

```bash
python -m raiku employee list
```

## Running on a GPU

The default `requirements.txt` installs the CPU runtime. On an NVIDIA box:

```bash
pip uninstall -y onnxruntime
pip install onnxruntime-gpu
```

No config change is needed — `providers` already lists `CUDAExecutionProvider`
first and falls back to CPU, so the same `config.yaml` works on both machines.
`onnxruntime-gpu` is particular about CUDA and cuDNN versions; check the
[compatibility matrix](https://onnxruntime.ai/docs/execution-providers/CUDA-ExecutionProvider.html#requirements)
if CUDA is silently skipped.

Rough throughput for one 1080p stream, `det_size: 640`:

| Setup                    | FPS      |
|--------------------------|----------|
| CPU (4 cores)            | ~3-5     |
| Modern NVIDIA GPU        | ~30-60   |

With `frame_stride: 3` even the CPU figure is enough for a doorway — people do
not walk past that fast. Raise the stride before you lower the resolution.

## Tuning

| Symptom | Fix |
|---|---|
| Strangers get matched to staff | Raise `match_threshold` toward 0.45; raise `margin` |
| Staff are not recognised | Enrol more angles first, then lower `match_threshold` toward 0.32 |
| The same person logged repeatedly | Raise `cooldown_seconds` |
| Distant passers-by trigger matches | Raise `min_face_px` |
| Faces missed at the far end of a corridor | Raise `det_size` to 800-1024, lower `min_face_px` |
| Too slow | Raise `frame_stride`, lower `resize_long_edge`, or use `buffalo_s` |

For calibration: on the bundled sample faces, the same person scores **~0.99**
and different people score **~0.14**. The default threshold of 0.38 sits in the
middle of that gap. Your own numbers will be tighter — real CCTV is harder than
sample photos — so measure before trusting a threshold.

## How a day is graded

| Status | Meaning |
|---|---|
| `present` | Arrived before the shift's `late_after` time |
| `late` | Arrived after `late_after` but within the shift |
| `absent` | Active employee with no sighting that day |
| `incomplete` | Seen, but clock-out came less than `min_session_minutes` after clock-in — a walk-past rather than a workday. Flagged for a human. |

Two details worth knowing:

- **Lateness is fixed at arrival.** Later sightings extend clock-out but never
  rewrite the status, so an afternoon appearance cannot launder a late arrival.
- **Absence is derived, not stored.** It is the active roster minus the people
  seen that day, computed at report time. Hiring or enrolling someone today
  therefore does not retroactively mark them absent for last week.

## Commands

| Command | Purpose |
|---|---|
| `employee add --code --name [--dept]` | Add someone to the roster |
| `employee list [--active-only]` | Show the roster and who still needs photos |
| `employee deactivate --code` | Remove from the gallery; keeps their history |
| `enroll [--code] [--images] [--append]` | Build face templates from photos |
| `run [--camera] [--source]` | Watch a feed and record attendance |
| `report [--date \| --from --to]` | Print attendance |
| `export [--date \| --from --to] --out` | Write attendance to CSV |
| `serve [--host] [--port]` | Run the browser app: register faces, test live |
| `selftest` | Verify the install without a camera or models |

Deactivating someone rebuilds the gallery immediately, so a departed employee
stops being recognised at once while their past attendance stays intact.

## Development

```bash
pip install -r requirements-dev.txt
pytest                              # 139 tests, no GPU/camera/downloads needed
RAIKU_REAL_MODEL=1 pytest tests/test_real_model.py   # opt-in, downloads weights
ruff check .
```

The suite runs against `DummyEngine`, a deterministic stand-in that encodes an
identity into a synthetic frame, so detection, matching, voting, shift rules and
storage are all testable in seconds. The opt-in `test_real_model.py` covers what
the dummy cannot: whether the real embeddings and the configured threshold
actually separate people.

Layout:

| Module | Responsibility |
|---|---|
| `config.py` | Settings: YAML + env vars, with validation |
| `video.py` | Frame sources; RTSP reconnect and frame-dropping |
| `recognition/` | Detection and embedding backends behind one protocol |
| `gallery.py` | Enrolled templates and the matching decision |
| `tracker.py` | IoU tracking and vote aggregation |
| `attendance.py` | Shift, lateness and work-hour rules (pure functions) |
| `db.py` | SQLite schema and queries |
| `pipeline.py` | Wires it together into the camera loop |
| `web/` | FastAPI app: registration, live view, dashboard |
| `notebooks/` | Model analysis and threshold calibration |
| `cli.py` | Command-line interface |

On a live RTSP stream a background thread drains the camera and keeps only the
newest frame. Without it OpenCV's buffer backs up and you end up recognising
faces from a minute ago. Video files use the opposite policy — no frame is
dropped, because a recording has no real-time to fall behind.

## Limitations

- **No liveness detection.** A printed photo or a phone screen held up to the
  camera will be accepted. If staff have a reason to game it, add an
  anti-spoofing model or pair the camera with a badge tap. This is the most
  important gap to close before using it for payroll.
- **One camera per process.** Run one process per camera for now; they share
  the database safely via SQLite's WAL mode.
- **The web app has no authentication** and is intended for enrolment and
  testing on a local machine, not as a production kiosk.
- **Overnight shifts are not supported** — a shift must start and end on the
  same day.
- Accuracy degrades with masks, heavy backlighting, and faces more than a few
  metres from the camera.

## Privacy

Face embeddings are biometric data, and in most jurisdictions (GDPR, BIPA, and
similar) that means specific legal obligations: tell staff before you deploy it,
document a lawful basis, keep the data only as long as you need it, and let
people ask for theirs to be deleted (`employee deactivate` stops recognition;
delete their rows to go further).

`.gitignore` excludes `data/` — the database, the enrolment photos and the
snapshots — so none of it is committed by accident. Keep backups encrypted, and
put the camera where people can see it.
