"""Package 6: one fictional application through the REAL form in a real browser, as a signed-in Admin, on the
acceptance page (/admin/acceptance/<slug>). Prints one JSON line: {"ok": true, "reference": "..."} or {"ok": false, ...}.
Settings come from the environment (the password never appears on a command line or in the output):
  ACC_SITE  ACC_EMAIL  ACC_PASSWORD  ACC_SLUG  ACC_PDF  ACC_FIRST  ACC_LAST  ACC_CANDIDATE_EMAIL  ACC_FUTURE(0|1)
  ACC_HOST_MAP                    local simulation only, e.g. "host.example=127.0.0.1:3997": the browser reaches that host at the local stand-in
  ACC_STUB_VERIFICATION=1         local simulation only: the verification widget is replaced by a stand-in
  ACC_HEADED=1                    show the browser (a person can then complete the verification by hand)
  ACC_SCREENSHOT                  optional path for a screenshot of the confirmation
Only fictional values may be passed."""
import asyncio, json, os, re, sys
from playwright.async_api import async_playwright, expect

E = os.environ
STUB = "window.turnstile={render:function(el,o){el.setAttribute('data-stub','1');setTimeout(function(){o.callback('local-stand-in-token')},50);return 'w'},remove:function(){}};"


async def main():
    async with async_playwright() as p:
        local = [f"--host-resolver-rules=MAP {E['ACC_HOST_MAP'].split('=')[0]} {E['ACC_HOST_MAP'].split('=')[1]}", '--ignore-certificate-errors'] if E.get('ACC_HOST_MAP') else []
        browser = await p.chromium.launch(headless=E.get('ACC_HEADED') != '1', args=local)
        page = await browser.new_page(viewport={'width': 1280, 'height': 1800})
        if E.get('ACC_STUB_VERIFICATION') == '1':
            await page.route('https://challenges.cloudflare.com/**', lambda route: route.fulfill(status=200, content_type='application/javascript', body=STUB))
        try:
            await page.goto(E['ACC_SITE'] + '/admin/login')
            await page.get_by_label('Email').fill(E['ACC_EMAIL'])
            await page.get_by_label('Password').fill(E['ACC_PASSWORD'])
            await page.get_by_role('button', name='Sign in', exact=True).click()
            await expect(page.get_by_role('heading', name='Administrator sign in')).to_have_count(0, timeout=30000)
            await page.goto(E['ACC_SITE'] + '/admin/acceptance/' + E['ACC_SLUG'])
            form = page.get_by_test_id('application-form')
            await expect(form).to_be_visible(timeout=30000)
            await expect(page.get_by_test_id('apply-notice-version')).to_contain_text('ACCEPTANCE-TEST-1')
            for key, value in (('firstName', E['ACC_FIRST']), ('lastName', E['ACC_LAST']), ('email', E['ACC_CANDIDATE_EMAIL']), ('phone', '+52 55 0000 0000'),
                               ('location', 'Testville, Mexico (fictional)'), ('position', 'Fictional Quality Lead')):
                await form.locator(f'#apply-{key}').fill(value)
            await form.locator('#apply-comments').fill('FICTIONAL acceptance-test application. Not a real person.')
            await form.locator('input[type=file]').set_input_files(E['ACC_PDF'])
            await form.get_by_label(re.compile('^I have read the Privacy Notice')).check()
            if E.get('ACC_FUTURE') == '1':
                await form.get_by_label(re.compile('^I voluntarily consent')).check()
            widget = page.get_by_test_id('apply-verification')
            await expect(widget).to_be_visible()
            # The verification result arrives by itself, or after a person completes it in a headed browser.
            await page.wait_for_function("() => { const f = document.querySelector('[data-testid=apply-verification]'); return !!f && (f.getAttribute('data-stub') === '1' || !!document.querySelector('[name=cf-turnstile-response]')?.value); }", timeout=180000)
            await form.get_by_role('button', name='Submit application').click()
            done = page.get_by_test_id('apply-confirmation')
            failure = page.get_by_test_id('apply-failure')
            await expect(done.or_(failure)).to_be_visible(timeout=240000)
            if await failure.count():
                print(json.dumps({'ok': False, 'stage': 'submit', 'message': (await failure.inner_text())[:200]})); return 1
            text = await done.inner_text()
            ref = re.search(r'APP-\d{4}-[A-Z0-9]+', text)
            if E.get('ACC_SCREENSHOT'): await page.screenshot(path=E['ACC_SCREENSHOT'])
            print(json.dumps({'ok': bool(ref), 'reference': ref.group(0) if ref else None})); return 0 if ref else 1
        except Exception as e:  # the page text helps to see what the browser showed; it holds fictional data only
            snap = ''
            try: snap = (await page.locator('body').aria_snapshot())[:1500]
            except Exception: pass
            print(json.dumps({'ok': False, 'stage': 'browser', 'message': str(e)[:300], 'page': snap})); return 1
        finally:
            await browser.close()

sys.exit(asyncio.run(main()))
