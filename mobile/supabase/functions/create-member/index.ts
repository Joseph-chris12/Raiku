// Admin mendaftarkan karyawan baru di perusahaannya. Pemanggil diverifikasi
// dari JWT-nya sendiri: harus admin aktif. Perusahaan diambil dari profil
// admin, bukan dari body, jadi tidak bisa menambah ke perusahaan lain.
// Foto wajah (JPEG, base64) wajib: disimpan di bucket `faces` untuk
// mencocokkan selfie saat absen.
import { admin, cors, fail, isDuplicateEmail, json, validateAccount } from "../_shared/http.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return fail("Method not allowed", 405);

  const db = admin();
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const { data: caller, error: authErr } = await db.auth.getUser(token);
  if (authErr || !caller.user) return fail("Sesi habis. Silakan masuk lagi.", 401);

  const { data: me } = await db
    .from("profiles")
    .select("company_id, role, active")
    .eq("user_id", caller.user.id)
    .maybeSingle();
  if (!me || me.role !== "admin" || !me.active) {
    return fail("Hanya admin yang bisa menambah karyawan.", 403);
  }

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return fail("Body harus JSON.");
  }
  const str = (k: string) => (typeof body[k] === "string" ? (body[k] as string).trim() : "");
  const name = str("name");
  const department = str("department");
  const email = str("email").toLowerCase();
  const password = typeof body.password === "string" ? body.password : "";
  if (!name) return fail("Isi nama karyawan.");
  const photo = decodeJpeg(body.photo);
  if (typeof photo === "string") return fail(photo);
  const invalid = validateAccount(email, password);
  if (invalid) return fail(invalid);

  const { data: created, error: userErr } = await db.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
    user_metadata: { name },
  });
  if (userErr || !created.user) {
    const msg = userErr?.message ?? "";
    if (isDuplicateEmail(msg)) return fail("Email ini sudah dipakai akun lain.", 409);
    console.error("createUser", msg);
    return fail("Gagal membuat akun. Coba lagi.", 500);
  }
  const userId = created.user.id;

  const facePath = `${me.company_id}/${userId}.jpg`;
  const undo = async (message: string) => {
    await db.storage.from("faces").remove([facePath]);
    await db.auth.admin.deleteUser(userId); // profil ikut terhapus (cascade)
    return fail(message, 500);
  };

  const { error: upErr } = await db.storage
    .from("faces")
    .upload(facePath, photo, { contentType: "image/jpeg", upsert: true });
  if (upErr) {
    console.error("upload", upErr.message);
    return undo("Gagal menyimpan foto wajah. Coba lagi.");
  }

  // Kode berikutnya: E + (jumlah kode yang sudah ada + 1). Coba ulang bila
  // bentrok dengan pendaftaran lain di waktu yang sama.
  for (let attempt = 0; attempt < 5; attempt++) {
    const { count } = await db
      .from("profiles")
      .select("user_id", { count: "exact", head: true })
      .eq("company_id", me.company_id)
      .not("employee_code", "is", null);
    const code = `E${String((count ?? 0) + 1 + attempt).padStart(3, "0")}`;
    const { data: profile, error } = await db
      .from("profiles")
      .insert({
        user_id: userId,
        company_id: me.company_id,
        email,
        name,
        role: "user",
        employee_code: code,
        department,
        face_path: facePath,
      })
      .select()
      .single();
    if (!error) return json({ profile });
    if (error.code !== "23505") {
      console.error("profile", error.message);
      break;
    }
  }
  return undo("Gagal menyimpan karyawan. Coba lagi.");
});

/** Foto wajah dari body: base64 JPEG, maks 2 MB. String = pesan error. */
function decodeJpeg(v: unknown): Uint8Array | string {
  if (typeof v !== "string" || !v) return "Ambil foto wajah karyawan terlebih dahulu.";
  let bytes: Uint8Array;
  try {
    bytes = Uint8Array.from(atob(v), (c) => c.charCodeAt(0));
  } catch {
    return "Foto wajah tidak valid.";
  }
  if (bytes.length > 2 * 1024 * 1024) return "Foto wajah maksimal 2 MB.";
  if (bytes[0] !== 0xff || bytes[1] !== 0xd8) return "Foto wajah harus JPEG.";
  return bytes;
}
