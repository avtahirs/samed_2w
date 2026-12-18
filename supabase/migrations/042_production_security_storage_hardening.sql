-- WEONDU production security hardening: public RPC allowlist cleanup + Storage limits
begin;

-- Legacy Work detail RPC was superseded by public_work_job_detail_v2.
-- Remove the redundant anonymous SECURITY DEFINER surface completely.
drop function if exists public.public_work_job_detail(uuid);

-- Public media buckets are intentionally public-read because they feed Keşfet/Akış.
-- Upload remains authenticated and owner-scoped by storage.objects policies.
update storage.buckets
set
  file_size_limit = 26214400,
  allowed_mime_types = array[
    'image/jpeg',
    'image/png',
    'image/webp',
    'video/mp4',
    'application/pdf'
  ]::text[]
where id in ('content-media','opportunity-media');

-- Transaction-room documents are private; enforce the same server-side content envelope
-- as the application upload validator and its 20 MB per-file limit.
update storage.buckets
set
  file_size_limit = 20971520,
  allowed_mime_types = array[
    'image/jpeg',
    'image/png',
    'image/webp',
    'video/mp4',
    'application/pdf'
  ]::text[]
where id='transaction-room-docs';

commit;
