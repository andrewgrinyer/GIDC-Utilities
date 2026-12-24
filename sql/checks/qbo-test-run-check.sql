-- READ ONLY check (safe to run twice, changes nothing): the newest sample
-- invoice made in the QuickBooks TEST company, with what was sent and the PDF.
select json_build_object('at', ran_at, 'kind', kind, 'error', error, 'sent', sent, 'result', result, 'pdf', pdf_b64) as run
  from qbo_test_runs order by ran_at desc limit 1;
