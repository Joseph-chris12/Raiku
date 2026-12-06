/* Shared helpers: camera access, frame capture, and API calls. */

async function api(path, options = {}) {
  let res;
  try {
    res = await fetch(path, {
      headers: { "Content-Type": "application/json" },
      ...options,
    });
  } catch {
    throw new Error("Tidak bisa menghubungi server. Pastikan `python -m raiku serve` masih berjalan.");
  }
  let body = null;
  try { body = await res.json(); } catch { /* empty or non-JSON response */ }
  if (!res.ok) {
    // FastAPI sends a string for HTTPException but a list of objects for 422 validation.
    const detail = body?.detail;
    let message;
    if (Array.isArray(detail)) message = detail.map((d) => d?.msg).filter(Boolean).join("; ");
    else if (typeof detail === "string") message = detail;
    throw new Error(message || `${res.status} ${res.statusText}`);
  }
  return body;
}

/* Browsers only expose getUserMedia in a secure context. Served from anything
   other than localhost or HTTPS, navigator.mediaDevices is simply absent —
   which is confusing unless you say so explicitly. */
function cameraUnavailableReason() {
  if (window.isSecureContext === false) {
    return "Browser memblokir kamera di alamat yang tidak aman. " +
           "Buka halaman ini lewat http://localhost:8000 (bukan alamat IP), atau gunakan HTTPS.";
  }
  if (!navigator.mediaDevices?.getUserMedia) {
    return "Browser ini tidak mendukung akses kamera.";
  }
  return null;
}

function cameraErrorMessage(err) {
  switch (err?.name) {
    case "NotAllowedError":
    case "SecurityError":
      return "Izin kamera ditolak. Izinkan akses kamera di pengaturan situs pada browser, lalu muat ulang halaman.";
    case "NotFoundError":
    case "OverconstrainedError":
      return "Kamera tidak ditemukan. Pastikan kamera terhubung.";
    case "NotReadableError":
    case "AbortError":
      return "Kamera sedang dipakai aplikasi lain. Tutup aplikasi itu, lalu coba lagi.";
    default:
      return `Kamera tidak bisa dibuka: ${err?.message || err}`;
  }
}

async function startCamera(video) {
  const reason = cameraUnavailableReason();
  if (reason) throw new Error(reason);

  let stream;
  try {
    stream = await navigator.mediaDevices.getUserMedia({
      video: { width: { ideal: 1280 }, height: { ideal: 720 }, facingMode: "user" },
      audio: false,
    });
  } catch (err) {
    throw new Error(cameraErrorMessage(err));
  }
  video.srcObject = stream;
  await video.play();
  return stream;
}

function stopCamera(stream) {
  stream?.getTracks().forEach((t) => t.stop());
}

/* Grab the current video frame as a JPEG data URL, scaled so the long edge is
   `longEdge`. Sending a 4K frame would waste bandwidth: the server downscales
   before detection anyway. */
function captureFrame(video, longEdge = 640, quality = 0.85) {
  const w = video.videoWidth, h = video.videoHeight;
  if (!w || !h) return null;

  const scale = Math.min(1, longEdge / Math.max(w, h));
  const canvas = document.createElement("canvas");
  canvas.width = Math.round(w * scale);
  canvas.height = Math.round(h * scale);
  canvas.getContext("2d").drawImage(video, 0, 0, canvas.width, canvas.height);
  return canvas.toDataURL("image/jpeg", quality);
}

function show(el, text, kind = "ok") {
  if (!el) return;
  el.className = `msg ${kind}`;
  el.textContent = text;
}

function clearMsg(el) {
  if (el) { el.textContent = ""; el.className = "msg"; }
}

function timeNow() {
  return new Date().toLocaleTimeString("id-ID", { hour: "2-digit", minute: "2-digit", second: "2-digit", hour12: false });
}
