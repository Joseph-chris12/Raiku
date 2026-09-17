/* Shared helpers: camera access, frame capture, and API calls. */

async function api(path, options = {}) {
  const res = await fetch(path, {
    headers: { "Content-Type": "application/json" },
    ...options,
  });
  let body = null;
  try { body = await res.json(); } catch { /* empty or non-JSON response */ }
  if (!res.ok) {
    // FastAPI puts validation messages in `detail`.
    throw new Error(body?.detail || `${res.status} ${res.statusText}`);
  }
  return body;
}

/* Browsers only expose getUserMedia in a secure context. Served from anything
   other than localhost or HTTPS, navigator.mediaDevices is simply absent —
   which is confusing unless you say so explicitly. */
function cameraUnavailableReason() {
  if (window.isSecureContext === false) {
    return "The browser blocks camera access on an insecure origin. " +
           "Open this page as http://localhost:8000 (not an IP address), or serve it over HTTPS.";
  }
  if (!navigator.mediaDevices?.getUserMedia) {
    return "This browser does not support camera access.";
  }
  return null;
}

async function startCamera(video) {
  const reason = cameraUnavailableReason();
  if (reason) throw new Error(reason);

  const stream = await navigator.mediaDevices.getUserMedia({
    video: { width: { ideal: 1280 }, height: { ideal: 720 }, facingMode: "user" },
    audio: false,
  });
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
  return new Date().toLocaleTimeString([], { hour: "2-digit", minute: "2-digit", second: "2-digit" });
}
