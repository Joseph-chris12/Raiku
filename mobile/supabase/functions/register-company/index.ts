// Buat perusahaan baru beserta akun admin-nya. Dipanggil sebelum login,
// jadi tidak butuh JWT. Akun langsung aktif (tanpa email konfirmasi);
// setelah ini aplikasi login dengan email + kata sandi yang sama.
import { admin, cors, fail, isDuplicateEmail, json, validateAccount } from "../_shared/http.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return fail("Method not allowed", 405);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return fail("Body harus JSON.");
  }
  const str = (k: string) => (typeof body[k] === "string" ? (body[k] as string).trim() : "");
  const companyName = str("company_name");
  const adminName = str("admin_name");
  const email = str("email").toLowerCase();
  const password = typeof body.password === "string" ? body.password : "";

  if (!companyName) return fail("Isi nama perusahaan.");
  if (!adminName) return fail("Isi nama admin.");
  const invalid = validateAccount(email, password);
  if (invalid) return fail(invalid);

  const db = admin();
  const { data: created, error: userErr } = await db.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
    user_metadata: { name: adminName },
  });
  if (userErr || !created.user) {
    const msg = userErr?.message ?? "";
    if (isDuplicateEmail(msg)) return fail("Email ini sudah terdaftar. Silakan masuk.", 409);
    console.error("createUser", msg);
    return fail("Gagal membuat akun. Coba lagi.", 500);
  }
  const userId = created.user.id;

  const { data: company, error: companyErr } = await db
    .from("companies")
    .insert({ name: companyName })
    .select("id")
    .single();
  if (companyErr) {
    await db.auth.admin.deleteUser(userId);
    console.error("company", companyErr.message);
    return fail("Gagal membuat perusahaan. Coba lagi.", 500);
  }

  const { error: profileErr } = await db.from("profiles").insert({
    user_id: userId,
    company_id: company.id,
    email,
    name: adminName,
    role: "admin",
  });
  if (profileErr) {
    await db.from("companies").delete().eq("id", company.id);
    await db.auth.admin.deleteUser(userId);
    console.error("profile", profileErr.message);
    return fail("Gagal membuat akun admin. Coba lagi.", 500);
  }

  return json({ company_id: company.id });
});
