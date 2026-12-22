#!/usr/bin/env python3
# Stand-in for "npx supabase" (tests only). The "deployed project" is the folder $STANDIN_STORE.
import json, os, re, shutil, sys
TYPE_ONLY = r'''(?m)^[ \t]*(?:import|export)\s+type\s+(?:\{[^}]*\}|\*(?:\s+as\s+\w+)?|\w+)\s*from\s*['"][^'"]+['"]'''
def closure(root, name):
    seen, queue = set(), [os.path.join(dp, f) for dp, _, fs in os.walk(os.path.join(root, name)) for f in fs]
    while queue:
        f = os.path.normpath(queue.pop())
        if f in seen or not os.path.isfile(f): continue
        seen.add(f)
        for m in re.finditer(r'''(?:\bfrom\s*|\bimport\s*\(?\s*)['"](\.{1,2}/[^'"]+)['"]''', open(f, errors='ignore').read() if os.environ.get('STANDIN_KEEP_TYPES') else re.sub(TYPE_ONLY, '', open(f, errors='ignore').read())): queue.append(os.path.join(os.path.dirname(f), m.group(1)))
    return sorted(os.path.relpath(f, root) for f in seen)
E = os.environ.get
a = sys.argv[1:]; i = a.index('supabase'); s = a[i + 1:]; store = os.environ['STANDIN_STORE']; cwd = os.path.join(os.getcwd(), 'supabase', 'functions')
log = open(os.path.join(store, '..', 'calls.log'), 'a'); log.write(' '.join(s) + '\n')
mut = s[:2] in (['functions', 'deploy'], ['functions', 'delete'], ['secrets', 'set'], ['secrets', 'unset'])
if mut and '--yes' not in s: print("Confirmation required. This run can't ask because stdout is not a terminal. Re-run with --yes to confirm."); sys.exit(1)
sec = os.path.join(store, '..', 'secrets.json'); secrets = json.load(open(sec)) if os.path.exists(sec) else {}
if s[:2] == ['functions', 'download']:
    src = os.path.join(store, s[2])
    if E('STANDIN_FAIL_DOWNLOAD') == s[2] or not os.path.isdir(src): print('not found'); sys.exit(1)
    if E('STANDIN_EMPTY_DOWNLOAD') == s[2]: sys.exit(0)
    for dp, _, fs in os.walk(src):
        for f in fs:
            rel = os.path.relpath(os.path.join(dp, f), src)
            if E('STANDIN_PARTIAL_DOWNLOAD') == s[2] and rel != os.path.join(s[2], 'index.ts'): continue
            os.makedirs(os.path.dirname(os.path.join(cwd, rel)), exist_ok=True); shutil.copyfile(os.path.join(dp, f), os.path.join(cwd, rel))
elif s[:2] == ['functions', 'deploy']:
    if E('STANDIN_FAIL_DEPLOY') == s[2]: print('deploy failed (simulated)'); sys.exit(1)
    shutil.rmtree(os.path.join(store, s[2]), ignore_errors=True)
    for rel in closure(cwd, s[2]):
        if E('STANDIN_DROP') == s[2] + ':' + rel.replace(os.sep, '/'): continue
        os.makedirs(os.path.dirname(os.path.join(store, s[2], rel)), exist_ok=True); shutil.copyfile(os.path.join(cwd, rel), os.path.join(store, s[2], rel))
    if E('STANDIN_TAMPER') == s[2]: open(os.path.join(store, s[2], s[2], 'index.ts'), 'a').write('\n// changed after deployment\n')
    if E('STANDIN_TAMPER_SHARED') == s[2]: open(os.path.join(store, s[2], '_shared', 'careers', 'ports.ts'), 'a').write('\n// changed after deployment\n')
    if E('STANDIN_TAMPER_TYPE') == s[2]: open(os.path.join(store, s[2], '_shared', 'careers', 'retention.ts'), 'a').write('\n// changed after deployment\n')
    if E('STANDIN_EXTRA') == s[2]: open(os.path.join(store, s[2], '_shared', 'careers', 'not-reviewed.ts'), 'w').write('// extra\n')
elif s[:2] == ['functions', 'delete']:
    if E('STANDIN_FAIL_DELETE') or not os.path.isdir(os.path.join(store, s[2])): sys.exit(1)
    shutil.rmtree(os.path.join(store, s[2]), ignore_errors=True)
elif s[:2] == ['functions', 'list']:
    if E('STANDIN_FAIL_LIST'): sys.exit(1)
    print('functions: ' + ', '.join(sorted(d for d in os.listdir(store) if '@' not in d)))
elif s[:2] == ['secrets', 'set']:
    for kv in s[2:]:
        if '=' in kv and not kv.startswith('--'): k, v = kv.split('=', 1); secrets[k] = v
    json.dump(secrets, open(sec, 'w'))
elif s[:2] == ['secrets', 'list']: print('secrets: ' + ', '.join(sorted(secrets)))
