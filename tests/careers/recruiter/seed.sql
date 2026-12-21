-- FICTIONAL data for the isolated local database only (socket /tmp/careers-sql). Never run against the hosted project.
\set ON_ERROR_STOP 1
\set admin    '11111111-1111-4111-8111-111111111111'
\set editor   '22222222-2222-4222-8222-222222222222'
\set outsider '33333333-3333-4333-8333-333333333333'
\set inactive '44444444-4444-4444-8444-444444444444'
INSERT INTO auth.users(id) VALUES (:'admin'),(:'editor'),(:'outsider'),(:'inactive');
INSERT INTO public.careers_admin_users(user_id, role, active) VALUES (:'admin','admin',true),(:'editor','editor',true),(:'inactive','editor',false);
INSERT INTO public.careers_privacy_notices(version, language, effective_from, content_sha256, public_url) VALUES ('TEST-1','en',now(),repeat('a',64),'https://example.invalid/privacy') RETURNING id AS notice \gset
SET ROLE service_role;
INSERT INTO public.careers_jobs(slug,title,function,employment_type,work_model,country,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,client_visibility,public_company_description,status,application_method,reference)
 VALUES ('fictional-plant-director','Plant Director (Fictional)','Operations','Full-time','On-site','Mexico','Testville','s','a','m','r','c','o','confidential','d','draft','native','x') RETURNING id AS job1 \gset
INSERT INTO public.careers_jobs(slug,title,function,employment_type,work_model,country,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,client_visibility,public_company_description,status,application_method,reference)
 VALUES ('fictional-sales-engineer','Sales Engineer (Fictional)','Commercial','Full-time','Hybrid','Mexico','Sampleton','s','a','m','r','c','o','confidential','d','draft','native','x') RETURNING id AS job2 \gset
INSERT INTO public.careers_candidates(first_name,last_name,email,preferred_language,talent_pool,source,retention_class) VALUES ('Ana','Ejemplo','ana@example.invalid','en',false,'manual','recruitment') RETURNING id AS c1 \gset
INSERT INTO public.careers_candidates(first_name,last_name,email,preferred_language,talent_pool,source,retention_class) VALUES ('Bruno','Sample','bruno@example.invalid','en',false,'manual','recruitment') RETURNING id AS c2 \gset
INSERT INTO public.careers_candidates(first_name,last_name,email,preferred_language,talent_pool,source,retention_class) VALUES ('Diego','O''Example','diego@example.invalid','es',false,'historical_import','recruitment') RETURNING id AS c3 \gset
INSERT INTO public.careers_candidates(first_name,last_name,email,preferred_language,talent_pool,source,retention_class) VALUES ('Elena','Testfall','elena@example.invalid','en',false,'manual','recruitment') RETURNING id AS c4 \gset
\set app 'INSERT INTO public.careers_applications(job_id,candidate_id,match_status,status,language,source,submitted_first_name,submitted_last_name,submitted_email,submitted_phone,submitted_location,submitted_position,submitted_linkedin_url,comments) VALUES'
:app (:'job1',:'c1','new','new','en','manual','Ana','Ejemplo','ana@example.invalid','+52 55 5550 0001','Testville, MX','Fictional role','https://www.linkedin.com/in/fictional','Line one') RETURNING id AS a1 \gset
SELECT pg_sleep(0.02);
:app (:'job1',:'c2','new','new','en','manual','Bruno','Sample','bruno@example.invalid',NULL,'Sampleton, US',NULL,NULL,NULL) RETURNING id AS a2 \gset
SELECT pg_sleep(0.02);
:app (:'job2',:'c1','new','new','en','manual','Ana','Ejemplo','ana@example.invalid',NULL,'Testville, MX',NULL,NULL,NULL) RETURNING id AS a3 \gset
SELECT pg_sleep(0.02);
:app (:'job2',:'c3','new','new','es','historical_import','Diego','O''Example','diego@example.invalid',NULL,'Ciudad de Prueba, MX',NULL,NULL,NULL) RETURNING id AS a4 \gset
SELECT pg_sleep(0.02);
:app (:'job2',:'c4','new','new','en','manual','Elena','Testfall','elena@example.invalid',NULL,'Musterstadt, DE',NULL,NULL,NULL) RETURNING id AS a5 \gset
UPDATE public.careers_applications SET status='in_review' WHERE id=:'a2';
UPDATE public.careers_applications SET status='shortlisted' WHERE id=:'a3';
UPDATE public.careers_applications SET status='rejected' WHERE id=:'a4';
UPDATE public.careers_applications SET status='hired' WHERE id=:'a5';
INSERT INTO public.careers_erasure_log(application_id,scope,reason) VALUES (:'a5','anonymized','manual');
UPDATE public.careers_applications SET anonymized_at=now(), candidate_id=NULL, submitted_first_name=NULL, submitted_last_name=NULL, submitted_email=NULL, submitted_location=NULL WHERE id=:'a5';
\set doc 'INSERT INTO public.careers_application_documents(application_id,kind,bucket,storage_path,original_filename,detected_type,size_bytes,sha256,inspection_status,scan_status) VALUES'
:doc (:'a1','cv','careers-cv-quarantine',gen_random_uuid()||'/'||gen_random_uuid(),'ana-cv.pdf','pdf',204800,repeat('b',64),'pending','pending') RETURNING id AS d1 \gset
:doc (:'a2','cv','careers-cv-quarantine',gen_random_uuid()||'/'||gen_random_uuid(),'bruno-cv.pdf','pdf',1048576,repeat('c',64),'pending','pending') RETURNING id AS d2 \gset
:doc (:'a3','cv','careers-cv-quarantine',gen_random_uuid()||'/'||gen_random_uuid(),'ana-cv-2.pdf','pdf',5000,repeat('d',64),'pending','pending') RETURNING id AS d3 \gset
-- Results are recorded only through the database function (both checks as one pair; a negative result always).
SELECT public.careers_record_document_checks(:'d1', repeat('b',64), 'passed', 'pdf-structure-v1', 'clean', 'clamav');
UPDATE public.careers_application_documents SET bucket='careers-cv', released_at=now() WHERE id=:'d1';
SELECT public.careers_record_document_checks(:'d3', repeat('d',64), 'passed', 'pdf-structure-v1', 'infected', 'clamav');
\set consent 'INSERT INTO public.careers_consents(application_id,candidate_id,purpose,action,notice_id,language,provenance) VALUES'
:consent (:'a1',:'c1','recruitment','granted',:'notice','en','web_form');
:consent (:'a1',:'c1','talent_pool','granted',:'notice','en','web_form');
SELECT pg_sleep(0.02);
:consent (NULL,:'c1','talent_pool','withdrawn',:'notice','en','staff_recorded');
:consent (:'a2',:'c2','recruitment','granted',:'notice','en','web_form');
:consent (:'a2',:'c2','talent_pool','declined',:'notice','en','web_form');
RESET ROLE;
SELECT json_build_object('a1',:'a1','a2',:'a2','a3',:'a3','a4',:'a4','a5',:'a5','job1',:'job1','job2',:'job2') AS ids \gset
\o /tmp/careers-sql/ids.json
\pset tuples_only on
SELECT :'ids';
