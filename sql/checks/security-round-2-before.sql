-- Read only, safe to run twice: live text of the helpers round 2 changes.
select jsonb_object_agg(p.proname, regexp_replace(p.prosrc, '\s+', ' ', 'g')) as helpers
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.proname in ('can_final_measure','can_decide_change_orders','can_see_change_orders','is_measure_tech','can_use_installer');
