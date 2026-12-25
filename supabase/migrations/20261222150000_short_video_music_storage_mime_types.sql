-- Permit licensed audio source files for public Short Video sound reuse.
-- Private Shorts keep their soundtrack baked into the exported video and do not
-- publish a separate audio object.
update storage.buckets
set allowed_mime_types = (
  select array_agg(distinct mime_type order by mime_type)
  from unnest(
    coalesce(allowed_mime_types, array[]::text[])
    || array[
      'audio/mpeg',
      'audio/mp4',
      'audio/aac',
      'audio/wav',
      'audio/ogg',
      'audio/flac'
    ]::text[]
  ) as mime_type
)
where id = 'zoonl-shorts';
