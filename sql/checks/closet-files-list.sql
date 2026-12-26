-- read only, safe to run twice: closet PDFs copied for the apps
select order_id, name, bytes, saved_at from public.install_closet_files order by order_id, name;
