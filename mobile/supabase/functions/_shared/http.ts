import { createClient } from "npm:@supabase/supabase-js@2";

export const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

/** Pesan untuk ditampilkan apa adanya di aplikasi. */
export const fail = (message: string, status = 400) =>
  json({ error: message }, status);

/** Klien dengan service role: melewati RLS, hanya dipakai di server. */
export const admin = () =>
  createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false, autoRefreshToken: false } },
  );

export function validateAccount(email: string, password: string): string | null {
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return "Format email tidak valid.";
  if (password.length < 8) return "Kata sandi minimal 8 karakter.";
  return null;
}

export const isDuplicateEmail = (msg: string) =>
  /already (been )?registered|already exists|duplicate/i.test(msg);
