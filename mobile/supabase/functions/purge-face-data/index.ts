// Hapus data wajah yang sudah lewat masa simpan (30 hari): embedding dan
// path selfie di attendance_events dikosongkan oleh fungsi database
// purge_expired_face_data, lalu filenya dihapus dari Storage di sini (file
// tidak bisa dihapus lewat SQL). Juga menghapus foto wajah lama di bucket
// `faces`, yang tidak dipakai lagi.
//
// Dijalankan pg_cron setiap malam. Tanpa autentikasi: fungsi ini hanya
// menghapus data yang memang sudah wajib dihapus, jadi aman dipanggil siapa
// saja.
import { admin, cors, fail, json } from "../_shared/http.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return fail("Method not allowed", 405);

  const db = admin();
  const { data, error } = await db.rpc("purge_expired_face_data");
  if (error) {
    console.error("purge_expired_face_data", error.message);
    return fail("Gagal menghapus data wajah lama.", 500);
  }

  const byBucket = new Map<string, string[]>();
  for (const r of (data ?? []) as { object_bucket: string; object_name: string }[]) {
    byBucket.set(r.object_bucket, [...(byBucket.get(r.object_bucket) ?? []), r.object_name]);
  }

  const removed: Record<string, number> = {};
  for (const [bucket, names] of byBucket) {
    removed[bucket] = 0;
    for (let i = 0; i < names.length; i += 100) {
      const { data: gone, error: rmErr } = await db.storage
        .from(bucket)
        .remove(names.slice(i, i + 100));
      if (rmErr) console.error("remove", bucket, rmErr.message);
      removed[bucket] += gone?.length ?? 0;
    }
  }

  // Bucket foto wajah lama dihapus setelah kosong.
  if (byBucket.has("faces") && removed.faces === byBucket.get("faces")!.length) {
    const { error: bucketErr } = await db.storage.deleteBucket("faces");
    if (bucketErr) console.error("deleteBucket faces", bucketErr.message);
  }

  return json({ removed });
});
