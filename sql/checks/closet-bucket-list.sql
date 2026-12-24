-- read only, safe to run twice: what is in the install-closets bucket and the closet tables
select 'object' as kind, name, created_at::text as at from storage.objects where bucket_id = 'install-closets'
union all select 'row', path, saved_at::text from public.install_closet_files
union all select 'checks', count(*)::text, max(checked_at)::text from public.install_closet_checks;
