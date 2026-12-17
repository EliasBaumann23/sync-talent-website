"""Candidate applications, Migration A proposal tests. Isolated local PostgreSQL ONLY (socket /tmp/careers-sql, port 5499).
Bootstrap: tests/careers/bootstrap_local_db.sh docs/careers/proposed-applications-migration-a.sql
Run:       python3 -m unittest tests.careers.test_applications_schema -v
All data is fictional."""
import re, subprocess, unittest
from concurrent.futures import ThreadPoolExecutor

ADMIN = '00000000-0000-0000-0000-0000000000a1'; EDITOR = '00000000-0000-0000-0000-0000000000a2'; OUTSIDER = '00000000-0000-0000-0000-0000000000a3'
NEW_TABLES = ['careers_privacy_notices', 'careers_retention_settings', 'careers_candidates', 'careers_applications', 'careers_application_documents',
              'careers_consents', 'careers_application_notes', 'careers_application_events', 'careers_data_requests', 'careers_erasure_log',
              'careers_email_outbox', 'careers_apply_limits', 'careers_upload_intents', 'careers_download_grants', 'careers_job_runs']
H = 'a' * 64


def sql(query, role='postgres', uid=''):
    return subprocess.run(['psql', '-h', '/tmp/careers-sql', '-p', '5499', '-U', 'postgres', '-v', 'ON_ERROR_STOP=1', '-Atq'],
                          input=f"set role {role}; set request.jwt.claim.sub='{uid}';\n" + query, text=True, capture_output=True)


def ok(query, role='postgres', uid=''):
    r = sql(query, role, uid)
    if r.returncode: raise AssertionError(r.stderr)
    return r.stdout.strip()


def svc(query): return ok(query, 'service_role')


class Applications(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        ok(f"insert into auth.users values ('{ADMIN}'),('{EDITOR}'),('{OUTSIDER}');"
           f"insert into public.careers_admin_users(user_id,role) values ('{ADMIN}','admin'),('{EDITOR}','editor');")
        for slug in ['open-role', 'closed-role', 'expiring-role', 'draft-role']:
            ok(f"""insert into public.careers_jobs(slug,title,location_display,summary,about_opportunity,mandate,responsibilities,candidate_profile,opportunity_offers,public_company_description,application_url)
               values('{slug}','Fictional Role','Mexico','S','A','M','R','P','O','D','https://example.com/apply');""", 'authenticated', ADMIN)
        for slug in ['open-role', 'closed-role', 'expiring-role']:
            ok(f"update public.careers_jobs set status='active' where slug='{slug}'", 'authenticated', ADMIN)
        ok("update public.careers_jobs set status='closed' where slug='closed-role'", 'authenticated', ADMIN)
        # Expiry in the past can only be produced by time passing; simulate it as the table owner with triggers off.
        ok("alter table public.careers_jobs disable trigger user; update public.careers_jobs set expires_at=now()-interval '1 hour' where slug='expiring-role'; alter table public.careers_jobs enable trigger user;")
        cls.job = {s: ok(f"select id from public.careers_jobs where slug='{s}'") for s in ['open-role', 'closed-role', 'expiring-role', 'draft-role']}
        cls.notice = svc("insert into public.careers_privacy_notices(version,language,effective_from,content_sha256,public_url) values('test-1','en',now(),repeat('b',64),'https://example.com/privacy') returning id")

    # helpers ------------------------------------------------------------------------------------
    def fails(self, query, role, uid, contains):
        r = sql(query, role, uid)
        self.assertNotEqual(r.returncode, 0, f'unexpectedly succeeded: {query}')
        self.assertIn(contains, r.stderr, f'failed for an unexpected reason: {r.stderr}')

    def candidate(self, email='ana.fictional@example.invalid'):
        return svc(f"insert into public.careers_candidates(first_name,last_name,email,phone) values('Ana','Ficticia','{email}','+52 (55) 0000-0000') returning id")

    def application(self, job='open-role', email='Ana.Fictional@Example.invalid ', extra_cols='', extra_vals='', cand=None):
        cand = cand or self.candidate()
        return svc(f"insert into public.careers_applications(job_id,candidate_id,submitted_first_name,submitted_last_name,submitted_email{extra_cols}) values('{self.job[job]}','{cand}','Ana','Ficticia','{email}'{extra_vals}) returning id"), cand

    # anonymous and outsider boundary ------------------------------------------------------------
    def test_01_anonymous_has_no_access_to_any_new_table(self):
        for t in NEW_TABLES:
            with self.subTest(t=t):
                self.fails(f'select * from public.{t}', 'anon', '', 'permission denied')
                self.fails(f'delete from public.{t}', 'anon', '', 'permission denied')
        self.fails(f"insert into public.careers_applications(job_id) values('{self.job['open-role']}')", 'anon', '', 'permission denied')

    def test_02_anonymous_and_staff_cannot_call_service_functions(self):
        for role, uid in [('anon', ''), ('authenticated', ADMIN)]:
            self.fails(f"select public.careers_apply_limit_hit('ip:{H}','1 hour',5)", role, uid, 'permission denied')
            self.fails('select public.careers_apply_limits_purge()', role, uid, 'permission denied')
        self.fails('select public.careers_actor()', 'anon', '', 'permission denied')

    def test_03_signed_in_outsider_sees_nothing_and_cannot_write(self):
        app, _ = self.application()
        for t in ['careers_candidates', 'careers_applications', 'careers_consents', 'careers_application_notes', 'careers_application_events',
                  'careers_data_requests', 'careers_erasure_log', 'careers_privacy_notices', 'careers_retention_settings']:
            with self.subTest(t=t): self.assertEqual(ok(f'select count(*) from public.{t}', 'authenticated', OUTSIDER), '0')
        self.assertEqual(ok('select count(*) from (select id from public.careers_application_documents) d', 'authenticated', OUTSIDER), '0')
        for t in ['careers_apply_limits', 'careers_upload_intents']:
            self.fails(f'select * from public.{t}', 'authenticated', OUTSIDER, 'permission denied')
        for t in ['careers_download_grants', 'careers_job_runs']:
            self.assertEqual(ok(f'select count(*) from (select id from public.{t}) q', 'authenticated', OUTSIDER), '0')
        self.fails(f"insert into public.careers_application_notes(application_id,body) values('{app}','x')", 'authenticated', OUTSIDER, 'row-level security')
        self.assertEqual(ok(f"update public.careers_applications set status='hired' where id='{app}' returning id", 'authenticated', OUTSIDER), '')
        self.assertEqual(svc(f"select status from public.careers_applications where id='{app}'"), 'new')

    def test_04_staff_cannot_create_applications_or_candidates(self):
        for uid in (ADMIN, EDITOR):
            self.fails(f"insert into public.careers_applications(job_id) values('{self.job['open-role']}')", 'authenticated', uid, 'permission denied')
            self.fails("insert into public.careers_candidates(first_name) values('X')", 'authenticated', uid, 'permission denied')

    # submission rules ---------------------------------------------------------------------------
    def test_05_service_submission_gets_server_reference_status_and_event(self):
        app, _ = self.application(extra_cols=',status,reference', extra_vals=",'hired','FORGED'")
        ref, status, norm = svc(f"select reference, status, submitted_email_normalized from public.careers_applications where id='{app}'").split('|')
        self.assertRegex(ref, r'^APP-\d{4}-[0-9A-F]{10}$'); self.assertEqual(status, 'new'); self.assertEqual(norm, 'ana.fictional@example.invalid')
        self.assertEqual(svc(f"select event_type from public.careers_application_events where application_id='{app}'"), 'submitted')

    def test_06_only_active_unexpired_vacancies_accept_applications(self):
        cand = self.candidate()
        for job in ['closed-role', 'expiring-role', 'draft-role']:
            with self.subTest(job=job):
                self.fails(f"insert into public.careers_applications(job_id,candidate_id) values('{self.job[job]}','{cand}')", 'service_role', '', 'not accepting applications')

    def test_07_duplicate_submission_key_is_rejected(self):
        key = '11111111-1111-4111-8111-111111111111'
        self.application(extra_cols=',idempotency_key', extra_vals=f",'{key}'")
        self.fails(f"insert into public.careers_applications(job_id,candidate_id,idempotency_key) values('{self.job['open-role']}','{self.candidate()}','{key}')", 'service_role', '', 'duplicate key')

    # status permissions -------------------------------------------------------------------------
    def test_08_editor_and_admin_status_rules(self):
        app, _ = self.application()
        upd = lambda s: f"update public.careers_applications set status='{s}' where id='{app}'"
        for s in ['in_review', 'shortlisted', 'interview', 'new']: ok(upd(s), 'authenticated', EDITOR)
        for s in ['rejected', 'hired', 'withdrawn']: self.fails(upd(s), 'authenticated', EDITOR, 'Only Admin may set or reopen')
        ok(upd('rejected'), 'authenticated', ADMIN)
        self.fails(upd('in_review'), 'authenticated', EDITOR, 'Only Admin may set or reopen')
        ok(upd('in_review'), 'authenticated', ADMIN); ok(upd('hired'), 'authenticated', ADMIN); ok(upd('withdrawn'), 'authenticated', ADMIN)
        self.fails(upd('archived'), 'authenticated', ADMIN, 'violates check constraint')
        self.assertEqual(svc(f"select count(*) from public.careers_application_events where application_id='{app}' and event_type='status_changed'"), '8')
        self.assertEqual(svc(f"select count(distinct actor_user_id) from public.careers_application_events where application_id='{app}' and event_type='status_changed'"), '2')

    def test_09_submitted_details_and_reference_are_immutable_for_staff(self):
        app, _ = self.application()
        for col, val in [('submitted_email', "'x@example.invalid'"), ('reference', "'APP-X'"), ('job_id', f"'{self.job['closed-role']}'"), ('comments', "'x'"), ('retention_until', 'now()'), ('anonymized_at', 'now()')]:
            with self.subTest(col=col): self.fails(f"update public.careers_applications set {col}={val} where id='{app}'", 'authenticated', ADMIN, 'permission denied')
        self.fails(f"update public.careers_applications set reference='APP-X' where id='{app}'", 'service_role', '', 'permanent')

    def test_10_anonymized_application_is_frozen_for_staff(self):
        app, _ = self.application()
        svc(f"update public.careers_applications set anonymized_at=now(), submitted_email=null, submitted_first_name=null, submitted_last_name=null where id='{app}'")
        self.fails(f"update public.careers_applications set status='in_review' where id='{app}'", 'authenticated', ADMIN, 'Anonymized applications cannot be changed')
        self.assertEqual(svc(f"select count(*) from public.careers_application_events where application_id='{app}' and event_type='anonymized'"), '1')

    # identity and duplicates --------------------------------------------------------------------
    def test_11_email_match_is_only_a_suggestion_and_admin_decides(self):
        existing = self.candidate('existing@example.invalid'); other = self.candidate('other@example.invalid')
        before = svc(f"select row_to_json(c) from public.careers_candidates c where id='{existing}'")
        app = svc(f"insert into public.careers_applications(job_id,matched_candidate_id,match_status,submitted_first_name,submitted_email) values('{self.job['open-role']}','{existing}','suggested','Impostor','existing@example.invalid') returning id")
        self.assertEqual(svc(f"select row_to_json(c) from public.careers_candidates c where id='{existing}'"), before)
        self.fails(f"insert into public.careers_applications(job_id,candidate_id,matched_candidate_id,match_status) values('{self.job['open-role']}','{existing}','{existing}','suggested')", 'service_role', '', 'violates check constraint')
        self.fails(f"update public.careers_applications set candidate_id='{existing}', match_status='confirmed' where id='{app}'", 'authenticated', EDITOR, 'Only Admin may confirm or reject')
        self.fails(f"update public.careers_applications set candidate_id='{other}', match_status='confirmed' where id='{app}'", 'authenticated', ADMIN, 'must use the suggested candidate')
        ok(f"update public.careers_applications set candidate_id='{existing}', match_status='confirmed' where id='{app}'", 'authenticated', ADMIN)
        self.assertEqual(svc(f"select row_to_json(c) from public.careers_candidates c where id='{existing}'"), before)
        self.assertEqual(svc(f"select count(*) from public.careers_application_events where application_id='{app}' and event_type='match_confirmed'"), '1')
        self.fails(f"update public.careers_applications set candidate_id='{other}', match_status='confirmed' where id='{app}'", 'authenticated', ADMIN, 'Only a suggested match can be decided')

    def test_12_only_admin_changes_candidates_and_history_holds_no_values(self):
        cand = self.candidate('before@example.invalid')
        self.assertEqual(ok(f"update public.careers_candidates set first_name='Hacked' where id='{cand}' returning id", 'authenticated', EDITOR), '')
        self.assertEqual(svc(f"select first_name||'|'||identity_verified from public.careers_candidates where id='{cand}'"), 'Ana|false')
        ok(f"update public.careers_candidates set email=' After@Example.invalid', identity_verified=true where id='{cand}'", 'authenticated', ADMIN)
        self.assertEqual(svc(f"select email_normalized||'|'||phone_normalized from public.careers_candidates where id='{cand}'"), 'after@example.invalid|525500000000')
        detail = svc(f"select detail::text from public.careers_application_events where candidate_id='{cand}' and event_type='candidate_updated'")
        self.assertIn('"email"', detail); self.assertIn('identity_verified', detail); self.assertNotIn('example.invalid', detail.lower())
        self.fails(f"update public.careers_candidates set source='manual' where id='{cand}'", 'authenticated', ADMIN, 'permission denied')
        self.fails(f"delete from public.careers_candidates where id='{cand}'", 'authenticated', ADMIN, 'permission denied')

    def test_13_new_candidates_start_unverified_and_outside_talent_pool(self):
        cand = svc("insert into public.careers_candidates(first_name,identity_verified) values('Ana',true) returning id")
        self.assertEqual(svc(f"select identity_verified||'|'||talent_pool||'|'||retention_class from public.careers_candidates where id='{cand}'"), 'false|false|recruitment')

    # notes, events, consents --------------------------------------------------------------------
    def test_14_notes_are_attributed_and_append_only(self):
        app, _ = self.application()
        note = ok(f"insert into public.careers_application_notes(application_id,body) values('{app}','Fictional note') returning id", 'authenticated', EDITOR)
        self.assertEqual(svc(f"select author_user_id from public.careers_application_notes where id='{note}'"), EDITOR)
        self.fails(f"insert into public.careers_application_notes(application_id,body,author_user_id) values('{app}','x','{ADMIN}')", 'authenticated', EDITOR, 'permission denied')
        self.fails(f"insert into public.careers_application_notes(application_id,body) values('{app}','   ')", 'authenticated', EDITOR, 'violates check constraint')
        for uid in (ADMIN, EDITOR):
            self.fails(f"update public.careers_application_notes set body='x' where id='{note}'", 'authenticated', uid, 'permission denied')
            self.fails(f"delete from public.careers_application_notes where id='{note}'", 'authenticated', uid, 'permission denied')
        self.fails(f"delete from public.careers_application_notes where id='{note}'", 'service_role', '', 'append-only')
        self.fails(f"update public.careers_application_notes set author_user_id='{ADMIN}' where id='{note}'", 'service_role', '', 'append-only')
        svc(f"update public.careers_application_notes set body='[erased]' where id='{note}'")  # erasure redaction only
        self.assertEqual(svc(f"select count(*) from public.careers_application_events where application_id='{app}' and event_type='note_added'"), '1')

    def test_15_activity_history_is_append_only_for_everyone(self):
        app, _ = self.application()
        for uid in (ADMIN, EDITOR):
            self.fails(f"insert into public.careers_application_events(application_id,event_type) values('{app}','forged')", 'authenticated', uid, 'permission denied')
            self.fails('update public.careers_application_events set event_type=\'x\'', 'authenticated', uid, 'permission denied')
            self.fails('delete from public.careers_application_events', 'authenticated', uid, 'permission denied')
        self.fails(f"update public.careers_application_events set event_type='x' where application_id='{app}'", 'service_role', '', 'append-only')
        self.fails(f"delete from public.careers_application_events where application_id='{app}'", 'service_role', '', 'append-only')
        self.fails(f"delete from public.careers_application_events where application_id='{app}'", 'postgres', '', 'append-only')

    def test_16_consent_ledger(self):
        app, cand = self.application()
        svc(f"insert into public.careers_consents(application_id,candidate_id,purpose,action,notice_id,language) values('{app}','{cand}','recruitment','granted','{self.notice}','en'),('{app}','{cand}','talent_pool','declined','{self.notice}','en')")
        self.assertEqual(svc(f"select talent_pool from public.careers_candidates where id='{cand}'"), 'f')
        row = f"(application_id,candidate_id,purpose,action,notice_id,language,provenance) values('{app}','{cand}','talent_pool',"
        self.fails(f"insert into public.careers_consents{row}'granted','{self.notice}','en','staff_recorded')", 'authenticated', ADMIN, 'row-level security')
        self.fails(f"insert into public.careers_consents{row}'withdrawn','{self.notice}','en','staff_recorded')", 'authenticated', EDITOR, 'row-level security')
        cid = ok(f"insert into public.careers_consents{row}'withdrawn','{self.notice}','en','staff_recorded') returning id", 'authenticated', ADMIN)
        self.assertEqual(svc(f"select recorded_by from public.careers_consents where id='{cid}'"), ADMIN)
        self.fails(f"update public.careers_consents set action='granted' where id='{cid}'", 'service_role', '', 'append-only')
        self.fails(f"delete from public.careers_consents where id='{cid}'", 'service_role', '', 'append-only')
        self.fails(f"insert into public.careers_consents(application_id,purpose,action,notice_id,language) values('{app}','recruitment','granted','{'0'*8}-0000-0000-0000-{'0'*12}','en')", 'service_role', '', 'foreign key')
        self.assertEqual(svc(f"select count(*) from public.careers_application_events where application_id='{app}' and event_type like 'consent_%'"), '3')

    def test_17_privacy_notice_versions(self):
        ins = "insert into public.careers_privacy_notices(version,language,effective_from,content_sha256,public_url) values('%s','es',now(),repeat('c',64),'https://example.com/aviso')"
        self.fails(ins % 'v-ed', 'authenticated', EDITOR, 'row-level security')
        ok(ins % 'v-ad', 'authenticated', ADMIN)
        self.fails(ins % 'v-ad', 'authenticated', ADMIN, 'duplicate key')
        self.fails("update public.careers_privacy_notices set version='x'", 'authenticated', ADMIN, 'permission denied')
        self.fails("update public.careers_privacy_notices set version='x'", 'service_role', '', 'append-only')

    # documents and quarantine -------------------------------------------------------------------
    def test_18_documents_quarantine_rules(self):
        app, _ = self.application()
        path = '22222222-2222-4222-8222-222222222222/33333333-3333-4333-8333-333333333333'
        doc = svc(f"insert into public.careers_application_documents(application_id,storage_path,original_filename,detected_type,size_bytes,sha256) values('{app}','{path}','cv.pdf','pdf',1024,repeat('d',64)) returning id")
        self.assertEqual(svc(f"select bucket||'|'||scan_status from public.careers_application_documents where id='{doc}'"), 'careers-cv-quarantine|pending')
        self.assertEqual(ok(f"select scan_status from public.careers_application_documents where id='{doc}'", 'authenticated', EDITOR), 'pending')
        for col in ['storage_path', 'sha256', 'bucket', '*']:
            with self.subTest(col=col): self.fails(f"select {col} from public.careers_application_documents", 'authenticated', ADMIN, 'permission denied')
        self.fails(f"update public.careers_application_documents set scan_status='clean' where id='{doc}'", 'authenticated', ADMIN, 'permission denied')
        for st in ['pending', 'infected', 'failed']:
            self.fails(f"update public.careers_application_documents set bucket='careers-cv', scan_status='{st}', released_at=now() where id='{doc}'", 'service_role', '', 'violates check constraint')
        self.fails(f"update public.careers_application_documents set bucket='careers-cv', scan_status='clean' where id='{doc}'", 'service_role', '', 'violates check constraint')
        self.fails(f"update public.careers_application_documents set scan_status='clean', scanned_at=now() where id='{doc}'", 'service_role', '', 'violates check constraint')  # a release must name its check
        svc(f"update public.careers_application_documents set scan_status='clean', scan_engine='pdf-structure-v1', scanned_at=now() where id='{doc}'")
        svc(f"update public.careers_application_documents set bucket='careers-cv', released_at=now() where id='{doc}'")
        self.fails(f"insert into public.careers_application_documents(application_id,storage_path,original_filename,detected_type,size_bytes,sha256) values('{app}','{path[:-1]}4','big.pdf','pdf',10485761,repeat('d',64))", 'service_role', '', 'violates check constraint')
        self.fails(f"insert into public.careers_application_documents(application_id,storage_path,original_filename,detected_type,size_bytes,sha256) values('{app}','cv/ana-ficticia.pdf','cv.pdf','pdf',10,repeat('d',64))", 'service_role', '', 'violates check constraint')
        self.fails(f"insert into public.careers_application_documents(application_id,storage_path,original_filename,detected_type,size_bytes,sha256) values('{app}','{path[:-1]}5','cv.exe','exe',10,repeat('d',64))", 'service_role', '', 'violates check constraint')
        self.fails(f"insert into public.careers_application_documents(application_id,storage_path,original_filename,detected_type,size_bytes,sha256) values('{app}','{path[:-1]}6','cv.docx','docx',10,repeat('d',64))", 'service_role', '', 'violates check constraint')  # PDF only
        self.fails(f"update public.careers_application_documents set scan_engine='other' where id='{doc}'", 'service_role', '', 'A scan verdict is final')
        self.assertEqual(svc(f"select string_agg(event_type, ',' order by created_at, event_type) from public.careers_application_events where application_id='{app}' and event_type like 'document_%'"), 'document_received,document_scan_clean,document_released')

    # request limiting ---------------------------------------------------------------------------
    def test_19_request_limit_counts_and_blocks(self):
        b = 'email:' + 'e' * 64
        self.assertEqual([svc(f"select public.careers_apply_limit_hit('{b}','1 hour',2)") for _ in range(3)], ['t', 't', 'f'])
        self.fails("select public.careers_apply_limit_hit('203.0.113.9','1 hour',2)", 'service_role', '', 'violates check constraint')
        self.fails("select public.careers_apply_limit_hit('ana@example.invalid','1 hour',2)", 'service_role', '', 'violates check constraint')
        self.fails(f"select public.careers_apply_limit_hit('{b}','1 second',2)", 'service_role', '', 'Invalid limit window')

    def test_20_request_limit_is_concurrency_safe(self):
        b = 'ip:' + 'f' * 64
        with ThreadPoolExecutor(16) as ex: results = list(ex.map(lambda _: svc(f"select public.careers_apply_limit_hit('{b}','1 day',25)"), range(40)))
        self.assertEqual(results.count('t'), 25); self.assertEqual(results.count('f'), 15)
        self.assertEqual(svc(f"select sum(hits) from public.careers_apply_limits where bucket='{b}'"), '40')

    def test_21_expired_limit_records_are_purged(self):
        b = 'ip:' + '9' * 64
        svc(f"insert into public.careers_apply_limits(bucket,window_start,hits,expires_at) values('{b}',now()-interval '3 days',4,now()-interval '1 day'),('{b}',now(),1,now()+interval '1 day')")
        self.assertGreaterEqual(int(svc('select public.careers_apply_limits_purge()')), 1)
        self.assertEqual(svc(f"select count(*) from public.careers_apply_limits where bucket='{b}'"), '1')

    # email queue, requests, retention, erasure --------------------------------------------------
    def test_22_email_queue_prevents_duplicates_and_hides_internals(self):
        app, _ = self.application()
        svc(f"insert into public.careers_email_outbox(application_id,kind) values('{app}','candidate_confirmation'),('{app}','team_notification')")
        self.fails(f"insert into public.careers_email_outbox(application_id,kind) values('{app}','candidate_confirmation')", 'service_role', '', 'duplicate key')
        self.assertEqual(ok(f"select count(*) from (select status from public.careers_email_outbox where application_id='{app}') q", 'authenticated', EDITOR), '2')
        self.fails('select provider_message_id from public.careers_email_outbox', 'authenticated', ADMIN, 'permission denied')
        self.fails("update public.careers_email_outbox set status='sent'", 'authenticated', ADMIN, 'permission denied')
        cols = svc("select string_agg(column_name, ',') from information_schema.columns where table_name='careers_email_outbox'")
        for forbidden in ['email', 'recipient', 'body', 'subject', 'attachment']: self.assertNotIn(forbidden, cols)

    def test_23_data_requests_are_admin_only(self):
        _, cand = self.application()
        ins = f"insert into public.careers_data_requests(candidate_id,request_type) values('{cand}','deletion') returning id"
        self.fails(ins, 'authenticated', EDITOR, 'row-level security')
        rid = ok(ins, 'authenticated', ADMIN)
        self.assertEqual(ok('select count(*) from public.careers_data_requests', 'authenticated', EDITOR), '0')
        ok(f"update public.careers_data_requests set status='completed', outcome_note='Fictional outcome' where id='{rid}'", 'authenticated', ADMIN)
        self.assertEqual(svc(f"select (completed_at is not null)||'|'||handled_by||'|'||created_by from public.careers_data_requests where id='{rid}'"), f'true|{ADMIN}|{ADMIN}')
        self.fails(f"update public.careers_data_requests set request_type='access' where id='{rid}'", 'authenticated', ADMIN, 'permission denied')
        self.assertEqual(svc(f"select string_agg(event_type, ',' order by event_type) from public.careers_application_events where candidate_id='{cand}' and event_type like 'data_request%'"), 'data_request_completed,data_request_opened')

    def test_24_retention_settings(self):
        self.assertEqual(svc('select recruitment_months||\'|\'||talent_pool_months from public.careers_retention_settings'), '12|24')
        self.assertEqual(ok('update public.careers_retention_settings set recruitment_months=1 returning id', 'authenticated', EDITOR), '')
        self.fails('update public.careers_retention_settings set recruitment_months=0', 'authenticated', ADMIN, 'violates check constraint')
        ok('update public.careers_retention_settings set recruitment_months=18', 'authenticated', ADMIN)
        self.assertEqual(svc('select recruitment_months||\'|\'||updated_by from public.careers_retention_settings'), f'18|{ADMIN}')
        ok('update public.careers_retention_settings set recruitment_months=12', 'authenticated', ADMIN)
        self.fails('insert into public.careers_retention_settings(id) values(true)', 'service_role', '', 'duplicate key')
        self.fails('delete from public.careers_retention_settings', 'service_role', '', 'append-only')

    def test_25_erasure_log(self):
        _, cand = self.application()
        svc(f"insert into public.careers_erasure_log(candidate_id,scope,reason) values('{cand}','full','data_request')")
        self.assertEqual(ok('select count(*) from public.careers_erasure_log', 'authenticated', EDITOR), '0')
        self.assertGreaterEqual(int(ok('select count(*) from public.careers_erasure_log', 'authenticated', ADMIN)), 1)
        self.fails(f"insert into public.careers_erasure_log(candidate_id,scope,reason) values('{cand}','full','manual')", 'authenticated', ADMIN, 'permission denied')
        self.fails('delete from public.careers_erasure_log', 'service_role', '', 'append-only')

    # revision 2: scan rules, download grants, scheduled-process lock, hosted conditions ----------------
    def document(self, app, n):
        path = f'44444444-4444-4444-8444-4444444444{n:02d}/55555555-5555-4555-8555-5555555555{n:02d}'
        return svc(f"insert into public.careers_application_documents(application_id,storage_path,original_filename,detected_type,size_bytes,sha256) values('{app}','{path}','cv.pdf','pdf',2048,repeat('d',64)) returning id")

    def released(self, n):
        app, _ = self.application(); doc = self.document(app, n)
        svc(f"update public.careers_application_documents set scan_status='clean', scan_engine='pdf-structure-v1', scanned_at=now() where id='{doc}'")
        svc(f"update public.careers_application_documents set bucket='careers-cv', released_at=now() where id='{doc}'")
        return app, doc

    def test_27_scan_verdicts_are_final_and_retries_are_bounded(self):
        app, _ = self.application(); doc = self.document(app, 1); upd = "update public.careers_application_documents set "
        svc(upd + f"scan_status='failed', scan_attempts=6 where id='{doc}'")
        # A failed scan can never be turned into a release, by anyone.
        self.fails(upd + f"scan_status='clean' where id='{doc}'", 'service_role', '', 'A scan verdict is final')
        self.fails(upd + f"bucket='careers-cv', released_at=now() where id='{doc}'", 'service_role', '', 'violates check constraint')
        self.fails(upd + f"backed_up_at=now() where id='{doc}'", 'service_role', '', 'violates check constraint')
        svc(upd + f"scan_status='pending' where id='{doc}'")                       # queued again on Admin request
        self.fails(upd + f"scan_attempts=0 where id='{doc}'", 'service_role', '', 'Scan attempts cannot be reset')
        self.fails(upd + f"scan_attempts=13 where id='{doc}'", 'service_role', '', 'violates check constraint')
        svc(upd + f"scan_status='infected' where id='{doc}'")
        for st in ['clean', 'pending', 'failed']:
            self.fails(upd + f"scan_status='{st}' where id='{doc}'", 'service_role', '', 'A scan verdict is final')
        self.fails(upd + f"sha256=repeat('e',64) where id='{doc}'", 'service_role', '', 'Document identity is permanent')
        app2, doc2 = self.released(2)
        self.fails(upd + f"bucket='careers-cv-quarantine' where id='{doc2}'", 'service_role', '', 'cannot return to quarantine')
        self.fails(upd + f"scan_status='pending' where id='{doc2}'", 'service_role', '', 'A scan verdict is final')
        for uid in (ADMIN, EDITOR):
            self.fails(upd + f"scan_status='clean' where id='{doc}'", 'authenticated', uid, 'permission denied')
            self.fails('select scan_last_error_code, backed_up_at from public.careers_application_documents', 'authenticated', uid, 'permission denied')

    def test_28_one_live_cv_per_application(self):
        app, _ = self.application(); self.document(app, 3)
        self.fails(f"insert into public.careers_application_documents(application_id,storage_path,original_filename,detected_type,size_bytes,sha256) values('{app}','44444444-4444-4444-8444-444444444499/55555555-5555-4555-8555-555555555599','cv2.pdf','pdf',10,repeat('d',64))", 'service_role', '', 'duplicate key')

    def test_29_download_grants_respect_quarantine_and_are_logged_twice(self):
        app, _ = self.application(); doc = self.document(app, 4)
        grant = lambda d, a, uid, tok, life='60 seconds': f"insert into public.careers_download_grants(document_id,application_id,actor_user_id,token_sha256,expires_at) values('{d}','{a}','{uid}',repeat('{tok}',64),now()+interval '{life}') returning id"
        # Not scanned, failed, clean-but-not-released and infected files can never be granted, even by the service.
        self.fails(grant(doc, app, ADMIN, '1'), 'service_role', '', 'Only a clean, released document')
        svc(f"update public.careers_application_documents set scan_status='failed' where id='{doc}'")
        self.fails(grant(doc, app, ADMIN, '1'), 'service_role', '', 'Only a clean, released document')
        svc(f"update public.careers_application_documents set scan_status='pending' where id='{doc}'")
        svc(f"update public.careers_application_documents set scan_status='clean', scan_engine='pdf-structure-v1' where id='{doc}'")
        self.fails(grant(doc, app, ADMIN, '1'), 'service_role', '', 'Only a clean, released document')
        app2, doc2 = self.released(5)
        self.fails(grant(doc2, app, EDITOR, '2'), 'service_role', '', 'Only a clean, released document')       # wrong application
        self.fails(grant(doc2, app2, OUTSIDER, '2'), 'service_role', '', 'active Careers staff only')
        self.fails(grant(doc2, app2, EDITOR, '2', '10 minutes'), 'service_role', '', 'Invalid download grant lifetime')
        for uid in (ADMIN, EDITOR):
            self.fails(grant(doc2, app2, uid, '3'), 'authenticated', uid, 'permission denied')
        self.fails('select * from public.careers_download_grants', 'anon', '', 'permission denied')
        g = svc(grant(doc2, app2, EDITOR, '2'))
        self.fails('select token_sha256 from public.careers_download_grants', 'authenticated', ADMIN, 'permission denied')
        self.assertEqual(ok('select count(*) from (select id from public.careers_download_grants) q', 'authenticated', EDITOR), '0')
        self.assertEqual(ok(f"select count(*) from (select id from public.careers_download_grants where id='{g}') q", 'authenticated', ADMIN), '1')
        self.fails(f"update public.careers_download_grants set used_at=now() where id='{g}'", 'authenticated', ADMIN, 'permission denied')
        self.fails(f"update public.careers_download_grants set expires_at=now()+interval '1 day' where id='{g}'", 'service_role', '', 'cannot be altered')
        ev = lambda: svc(f"select string_agg(event_type||':'||actor_user_id, ',' order by created_at, event_type) from public.careers_application_events where application_id='{app2}' and event_type like 'cv_download_%'")
        self.assertEqual(ev(), f'cv_download_authorized:{EDITOR}')
        svc(f"update public.careers_download_grants set used_at=now() where id='{g}'")
        self.assertEqual(ev(), f'cv_download_authorized:{EDITOR},cv_download_started:{EDITOR}')
        self.fails(f"update public.careers_download_grants set used_at=now() where id='{g}'", 'service_role', '', 'can be used once')
        g2 = svc(grant(doc2, app2, ADMIN, '4'))
        ok(f"alter table public.careers_download_grants disable trigger user; update public.careers_download_grants set expires_at=now()-interval '1 second' where id='{g2}'; alter table public.careers_download_grants enable trigger user;")
        self.fails(f"update public.careers_download_grants set used_at=now() where id='{g2}'", 'service_role', '', 'has expired')
        svc(f"update public.careers_application_documents set deleted_at=now() where id='{doc2}'")
        self.fails(grant(doc2, app2, ADMIN, '5'), 'service_role', '', 'Only a clean, released document')

    def test_30_scheduled_process_lock_is_single_instance_and_recovers(self):
        start = lambda job='email_retry': svc(f"select public.careers_job_start('{job}','5 minutes')")
        run = start(); self.assertRegex(run, r'^[0-9a-f-]{36}$'); self.assertEqual(start(), '')
        self.assertRegex(start('scan_retry'), r'^[0-9a-f-]{36}$')                 # other processes are independent
        self.assertEqual(svc(f"select public.careers_job_finish('{run}',true,3,0,null)"), 't')
        self.assertEqual(svc(f"select public.careers_job_finish('{run}',false,0,9,'late')"), 'f')    # finishing twice changes nothing
        self.assertEqual(svc(f"select status||processed from public.careers_job_runs where id='{run}'"), 'succeeded3')
        crashed = start(); ok(f"update public.careers_job_runs set lock_expires_at=now()-interval '1 second' where id='{crashed}'")
        self.assertRegex(start(), r'^[0-9a-f-]{36}$')
        self.assertEqual(svc(f"select status||':'||error_code from public.careers_job_runs where id='{crashed}'"), 'abandoned:lock_expired')
        with ThreadPoolExecutor(20) as ex: got = list(ex.map(lambda _: start('cv_backup'), range(20)))
        self.assertEqual(len([g for g in got if g]), 1)
        self.fails("select public.careers_job_start('anything_else','5 minutes')", 'service_role', '', 'violates check constraint')
        self.fails("select public.careers_job_start('email_retry','2 hours')", 'service_role', '', 'Invalid maximum runtime')
        for role, uid in [('anon', ''), ('authenticated', ADMIN)]:
            self.fails("select public.careers_job_start('email_retry','5 minutes')", role, uid, 'permission denied')
            self.fails(f"select public.careers_job_finish('{run}',true,0,0,null)", role, uid, 'permission denied')
        self.assertNotEqual(ok('select count(*) from public.careers_job_runs', 'authenticated', ADMIN), '0')
        self.assertEqual(ok('select count(*) from public.careers_job_runs', 'authenticated', EDITOR), '0')
        self.fails("update public.careers_job_runs set status='succeeded'", 'authenticated', ADMIN, 'permission denied')

    def test_31_email_retries_are_bounded(self):
        app, _ = self.application(); svc(f"insert into public.careers_email_outbox(application_id,kind) values('{app}','team_notification')")
        svc(f"update public.careers_email_outbox set attempts=12, status='dead' where application_id='{app}'")
        self.fails(f"update public.careers_email_outbox set attempts=13 where application_id='{app}'", 'service_role', '', 'violates check constraint')

    def test_32_hosted_conditions_are_reproduced_and_neutralised(self):
        # The test database mirrors the two hosted properties that differ from a plain PostgreSQL install.
        self.assertEqual(ok("select rolsuper::text from pg_roles where rolname='postgres'"), 'false')
        self.assertEqual(ok("select count(*) from pg_default_acl d join pg_namespace n on n.oid=d.defaclnamespace where n.nspname='public' and defaclacl::text like '%anon=%'"), '3')
        # Despite those defaults, nothing created by Migration A is reachable anonymously.
        self.assertEqual(ok("select count(*) from pg_class c where c.relnamespace='public'::regnamespace and c.relname = any(array['" + "','".join(NEW_TABLES) + "']) and has_any_column_privilege('anon', c.oid, 'SELECT,INSERT,UPDATE,REFERENCES')"), '0')
        self.assertEqual(ok("select count(*) from pg_class c where c.relnamespace='public'::regnamespace and c.relname = any(array['" + "','".join(NEW_TABLES) + "']) and has_table_privilege('anon', c.oid, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')"), '0')
        self.assertEqual(ok("select count(*) from pg_class c where c.relnamespace='public'::regnamespace and c.relname in ('careers_apply_limits','careers_upload_intents') and has_table_privilege('authenticated', c.oid, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE')"), '0')
        self.assertEqual(ok("select count(*) from pg_class c where c.relnamespace='public'::regnamespace and c.relname = any(array['" + "','".join(NEW_TABLES) + "']) and has_table_privilege('authenticated', c.oid, 'DELETE,TRUNCATE')"), '0')


    # end state ----------------------------------------------------------------------------------
    def test_26_end_state_of_privileges(self):
        self.assertEqual(ok("select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and relname = any(array['" + "','".join(NEW_TABLES) + "']) and relrowsecurity and relforcerowsecurity"), '15')
        self.assertEqual(ok("select count(*) from information_schema.role_table_grants where grantee in ('anon','PUBLIC') and table_name like 'careers_%'"), '0')
        self.assertEqual(ok("select count(*) from information_schema.column_privileges where grantee in ('anon','PUBLIC') and table_name like 'careers_%'"), '0')
        self.assertEqual(ok("select count(*) from pg_auth_members m join pg_roles r on r.oid=m.roleid where r.rolname like 'sync_careers%' and (m.set_option or m.inherit_option)"), '0')
        self.assertEqual(ok("select rolcanlogin::text||rolbypassrls::text||rolsuper::text from pg_roles where rolname='sync_careers_app_audit_writer'"), 'falsefalsefalse')
        self.assertEqual(ok("select has_schema_privilege('sync_careers_app_audit_writer','public','CREATE')"), 'f')
        # Complete inventory of elevated (security definer) functions: the three existing ones plus exactly one new one.
        self.assertEqual(ok("select string_agg(p.proname||':'||r.rolname,',' order by p.proname) from pg_proc p join pg_roles r on r.oid=p.proowner where p.prosecdef and p.pronamespace='public'::regnamespace"), 'careers_app_audit:sync_careers_app_audit_writer,careers_public_jobs:sync_careers_public_reader,careers_role:sync_careers_role_reader,careers_sync_public_and_audit:sync_careers_audit_writer')
        for t in ['careers_candidates', 'careers_applications', 'careers_application_documents', 'careers_consents', 'careers_application_notes']:
            self.assertEqual(ok(f"select has_table_privilege('sync_careers_app_audit_writer','public.{t}','SELECT')"), 'f')
        self.assertEqual(ok("select string_agg(table_name||':'||privilege_type, ',') from information_schema.role_table_grants where grantee='sync_careers_app_audit_writer'"), 'careers_application_events:INSERT')
        self.assertEqual(ok("select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and proname like 'careers_%' and (proconfig is null or not 'search_path=pg_catalog' = any(proconfig))"), '0')
        self.assertEqual(ok("select count(*) from pg_proc p where proname in ('careers_validate_application','careers_validate_candidate','careers_stamp_staff_row','careers_block_change','careers_guard_note','careers_app_audit','careers_apply_limit_hit','careers_apply_limits_purge','careers_actor','careers_guard_document','careers_guard_download_grant','careers_job_start','careers_job_finish') and (has_function_privilege('anon', p.oid, 'EXECUTE') or has_function_privilege('public', p.oid, 'EXECUTE'))"), '0')


if __name__ == '__main__':
    unittest.main()
