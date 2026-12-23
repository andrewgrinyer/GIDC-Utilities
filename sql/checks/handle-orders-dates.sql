-- READ ONLY. Safe to run twice: it only reads. Door dates of the open handle
-- orders, for the handle supplier tool picture (22 Dec 2026). One statement.
select jsonb_object_agg(order_no, jsonb_build_object('arrival', arrival, 'cut', cut, 'pack', pack, 'install', install, 'sent', sent, 'received', received)) as result
  from public.sup_access where order_no in ('4717','5032','5069','5106','5121','5151','5152','5156','5166','5167','5175','5176','5185','5187','5188','5189','5194','5205','5217','5233','5243','5254','5260','5294','4868','5132','5207','5208','5247');
