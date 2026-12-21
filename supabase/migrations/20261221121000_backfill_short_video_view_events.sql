-- Seed the new view-event ledger from existing lifetime-unique viewer records
-- so historical counters and new 30-minute qualified-view events share one baseline.
insert into public.short_video_view_events(video_id, viewer_id, viewed_at)
select v.video_id, v.viewer_id, v.viewed_at
from public.short_video_views v
where not exists (
  select 1 from public.short_video_view_events e
  where e.video_id=v.video_id and e.viewer_id=v.viewer_id and e.viewed_at=v.viewed_at
);

update public.short_videos sv
set views_count = (
  select count(*) from public.short_video_view_events e where e.video_id=sv.id
);
