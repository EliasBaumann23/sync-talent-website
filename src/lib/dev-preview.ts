// Gate for the fictional-data preview pages under /dev. Two independent conditions must both hold.
//
// 1. Build: each /dev route file checks `import.meta.env.DEV || import.meta.env.MODE === 'development'`, true only on the
//    development server and in Lovable preview builds (`vite build --mode development`). A production build
//    (`vite build`: the published site and Netlify) turns it into `false`, so the pages answer "not found" and their
//    code is left out of the bundle. The check must stay inside the route file for the bundler to remove the code.
//
// 2. Address: even in such a build, the pages open only on the local development server or on a Lovable
//    preview address, which requires a Lovable sign-in with access to this project. Published and custom domains never match.
const PREVIEW_SUFFIXES = ['.lovable.app', '.gpt-eng.com', '.gptengineer.run'];
export function isPreviewHost(hostname: string): boolean {
  const host = hostname.toLowerCase();
  if (host === 'localhost' || host === '127.0.0.1') return true;
  if (host.endsWith('.lovableproject.com') || host.endsWith('.lovableproject-dev.com')) return true;
  const suffix = PREVIEW_SUFFIXES.find((s) => host.endsWith(s));
  if (!suffix) return false;
  const labels = host.slice(0, -suffix.length).split('.');
  const first = labels[0] ?? '';
  if (/^(?:id-preview|preview)(?:-[a-z0-9]+)?--.+$/.test(first)) return labels.length <= 2;
  if (/^live--[0-9a-f-]{36}(?:-thr[_-][a-z0-9]+)?$/.test(first)) return labels.length === 2;
  return /^project--[0-9a-f-]{36}-dev$/.test(first) && labels.length === 1;
}
