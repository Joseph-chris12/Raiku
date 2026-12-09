-- Jam kerja per perusahaan, diatur admin, dicek dengan jam server.
-- Sama dengan lib/features/company/domain/work_schedule.dart.

alter table public.companies
  -- Absen masuk paling cepat.
  add column clock_in_from time not null default '05:00',
  -- Masuk setelah jam ini dihitung telat.
  add column late_after time not null default '09:15',
  -- Absen pulang paling cepat.
  add column clock_out_from time not null default '17:00',
  -- Zona waktu kantor (WIB/WITA/WIT); jam di atas dibaca dalam zona ini.
  add column timezone text not null default 'Asia/Jakarta'
    check (timezone in ('Asia/Jakarta', 'Asia/Makassar', 'Asia/Jayapura')),
  add constraint companies_schedule_order
    check (clock_in_from <= late_after and late_after < clock_out_from);

grant update (clock_in_from, late_after, clock_out_from, timezone)
  on public.companies to authenticated;

-- Jam server untuk ditampilkan aplikasi (jam HP bisa diubah).
create function public.server_time() returns timestamptz
language sql stable set search_path = '' as $$ select now() $$;
revoke execute on function public.server_time() from public, anon;
grant execute on function public.server_time() to authenticated;

-- Tolak absen sebelum jamnya. Berjalan setelah attendance_events_fill dan
-- sebelum attendance_events_verify_face (urutan nama trigger).
create function private.check_attendance_time() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  c public.companies;
  local_now time;
  allowed time;
  zone text;
begin
  select * into c from public.companies where id = new.company_id;
  local_now := (now() at time zone c.timezone)::time;
  allowed := case new.type when 'clockIn' then c.clock_in_from else c.clock_out_from end;
  if local_now < allowed then
    zone := case c.timezone when 'Asia/Makassar' then 'WITA' when 'Asia/Jayapura' then 'WIT' else 'WIB' end;
    raise exception using message = format(
      '%s baru bisa mulai pukul %s %s (sekarang %s %s).',
      case new.type when 'clockIn' then 'Absen masuk' else 'Absen pulang' end,
      to_char(allowed, 'HH24.MI'), zone, to_char(local_now, 'HH24.MI'), zone);
  end if;
  return new;
end
$$;

create trigger attendance_events_time
before insert on public.attendance_events
for each row execute function private.check_attendance_time();
