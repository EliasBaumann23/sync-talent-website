-- ===== SWITCH BACK OFF; EXISTING RECORDS STILL UNTOUCHED =====
SELECT pg_temp.sw(false);
SELECT pg_temp.test('C14', $t$
 PERFORM pg_temp.eq('p', 'select public.careers_native_applications_enabled()::text', 'false');
 PERFORM pg_temp.eq('s', $q$select public.careers_upload_intent_open('rehearsal-open-role','{TH}','15 minutes',500,2000)->>'code'$q$, 'disabled');
 PERFORM pg_temp.c(pg_temp.fp() = (SELECT v FROM ids WHERE k='fp1'), 'structure changed during the tests: '||pg_temp.fp());
 PERFORM pg_temp.c((SELECT md5(coalesce(string_agg(to_jsonb(j)::text, '|' ORDER BY j.id), '')) FROM (SELECT id, reference, slug, title, status, application_url, published_at, expires_at, created_at, updated_at, updated_by FROM public.careers_jobs WHERE slug NOT LIKE 'rehearsal-%') j) = (SELECT v FROM ids WHERE k='vac0'), 'the existing vacancy changed');
 PERFORM pg_temp.eq('p', $q$select count(*) from public.careers_applications a join public.careers_jobs j on j.id=a.job_id where j.slug not like 'rehearsal-%'$q$, '0');
$t$);
