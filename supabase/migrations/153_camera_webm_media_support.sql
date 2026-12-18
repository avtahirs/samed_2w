begin;

update storage.buckets
set allowed_mime_types=array[
  'image/jpeg','image/png','image/webp','video/mp4','video/webm','application/pdf'
]::text[]
where id in ('content-media','opportunity-media');

update storage.buckets
set allowed_mime_types=array['video/mp4','video/webm']::text[],
    file_size_limit=52428800
where id in ('work-job-media','work-application-media');

commit;
