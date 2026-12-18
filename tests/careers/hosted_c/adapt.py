"""Prints the earlier Migration A acceptance tests for use after Migration C. Every change is listed here:
 1. A stored security result now names the checksum of the examined file, so each fixture that writes a result directly
    also writes the checksum (two mechanical substitutions).
 2. Anonymization now needs a recorded erasure first: tests 10 and 41 record one before anonymizing.
 3. Migration C adds one restricted role that owns one function: the two lists of privileged functions (26, E12) and
    the list of roles holding column permissions (X1) name it.
 5. Revision 2: a candidate that is anonymized keeps no merge link, so test 41 no longer expects a merge to be recorded
    in the same statement as an anonymization (-> C16).
 4. Dropped, because Migration C replaces what they tested, and covered by the C tests named:
    35-39 (direct use of a download grant -> C12), 42 (note redaction order -> C10), X4 (structure -> C01),
    the three direct-use lines of test 29 (-> C12).
"""
import re, sys
harness = len(sys.argv) == 2 and 'harness' in sys.argv[1]
src = ''.join(open(p).read() for p in sys.argv[1:])
parts = re.split(r"(?m)^(?=SELECT pg_temp\.test\(')", src)
out = []
for part in parts:
    m = re.match(r"SELECT pg_temp\.test\('([^']+)'", part)
    label = m.group(1) if m else None
    if label in {'35', '36', '37', '38', '39', '42', 'X4'}:
        continue
    part = part.replace("inspection_engine='pdf-structure-v1'", "inspection_engine='pdf-structure-v1', inspection_sha256=sha256")
    part = part.replace("scan_engine='clamav'", "scan_engine='clamav', scan_sha256=sha256")
    if label in ('26', 'E12'):
        x = "careers_sync_public_and_audit:sync_careers_audit_writer'"; assert x in part
        part = part.replace(x, x[:-1] + ",careers_use_download_grant:sync_careers_grant_consumer'")
    if label == 'X1':
        x = "not in ('authenticated','service_role')"; assert x in part
        part = part.replace(x, "not in ('authenticated','service_role','sync_careers_grant_consumer')")
    if label == '10':
        part = part.replace(" PERFORM pg_temp.app('a');\n", " PERFORM pg_temp.app('a'); PERFORM pg_temp.x('s', $q$insert into public.careers_erasure_log(application_id,scope,reason) values('{a}','anonymized','retention')$q$);\n", 1)
    if label == '41':
        a = " PERFORM pg_temp.x('s', $q$update public.careers_applications set status='withdrawn', anonymized_at=now()"
        b = " PERFORM pg_temp.x('s', $q$update public.careers_candidates set anonymized_at=now(), merged_into='{tg}'"
        assert a in part and b in part
        e = "'candidate_anonymized,candidate_merged,candidate_updated'"; assert e in part; part = part.replace(e, "'candidate_anonymized,candidate_updated'")
        part = part.replace(a, " PERFORM pg_temp.x('s', $q$insert into public.careers_erasure_log(application_id,scope,reason) values('{a}','anonymized','retention')$q$);\n" + a)
        part = part.replace(b, " PERFORM pg_temp.x('s', $q$insert into public.careers_erasure_log(candidate_id,scope,reason) values('{gone}','anonymized','retention')$q$);\n" + b)
    if label == '29':
        lines = part.split('\n'); kept = [l for l in lines if 'pg_temp.use(' not in l and "cv_download_started:{E}'" not in l]
        assert len(lines) - len(kept) == 3, len(lines) - len(kept); part = '\n'.join(kept)
    assert harness or 'pg_temp.use(' not in part, label
    out.append(part)
sys.stdout.write(''.join(out))
