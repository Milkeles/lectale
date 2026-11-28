# Task: spike S3, a Content Security Policy for the Flutter web app

| Intake | |
|---|---|
| **Why** | The app at `/app/` is served with no CSP (`apps/site/src/_headers`, R19 left open). The app shows untrusted course content, so a CSP is defence in depth for V4-SEC-03. The PDF and notebook security review asks for `connect-src 'self'` to confine pdfrx's worker. The app also loads CanvasKit from `www.gstatic.com` and fallback fonts from `fonts.gstatic.com` at runtime: third-party requests on every visit, which go against the no-tracking default (V4-COST-06, COOKIE-005) and give a CDN a say in what code runs. |
| **Simpler** | Self-host everything the app loads, then add one header block for `/app` and `/app/*` in `_headers` with the narrowest policy that works. **Not building:** nonces or a Worker-generated CSP (static assets invoke no Worker, V4-CACHE-04), report-uri collection, Trusted Types (only if Flutter supports it cleanly). |
| **Ready-made** | Flutter's own options: `flutter build web` flags for self-hosting CanvasKit (`--no-web-resources-cdn` or the current equivalent), and the bundled fallback fonts. Facts come from docs.flutter.dev pages fetched now, saved to `docs/research/2026-11-28-flutter-web-csp.md`. No new dependency. |
| **Security** | **Trust boundary:** what the app's page may load and execute.<br>- The policy is at most: `default-src 'none'`; `script-src 'self' 'wasm-unsafe-eval'` (add only what Flutter and pdfrx are shown to need, and never `'unsafe-eval'` or `'unsafe-inline'` for scripts unless the research proves there is no alternative); `worker-src 'self' blob:`; `connect-src 'self'`; `img-src 'self' data: blob:`; `font-src 'self'`; `style-src 'self'` (plus `'unsafe-inline'` only if Flutter's DOM requires it); `base-uri 'none'`; `object-src 'none'`; `frame-ancestors 'none'`; `form-action 'none'`.<br>- YouTube is out of scope; M2b's video task adds `frame-src` for the consent-gated player.<br>- A Claude security review and a Codex review are needed before merge. |
| **Verify** | `flutter build web --release --base-href /app/` with the self-hosting flags. `npm run build -- --with-app` in `apps/site`. `node --test apps/site/test/site.test.mjs`, with new assertions for the `/app` CSP. A Playwright run against the built site (served with the `_headers` CSP applied by a small local server, or `npx wrangler dev` if it works offline) opens `/app/#/open`, a course, a Markdown lesson, a PDF and a notebook, and asserts zero `securitypolicyviolation` events and zero requests to any host other than the origin. |

## Build

1. **Research:** fetch the Flutter web docs on CSP, renderers, CanvasKit hosting and font fallback. Record what Flutter 3.50 needs (`'wasm-unsafe-eval'`, inline styles, `blob:` and so on) and how to self-host CanvasKit and the fallback fonts. Confirm against the build output.
2. **Build flags:** put the self-hosting flags into the web build in `.github/workflows/ci.yml` and `.github/workflows/deploy-preview.yml`, and into `just run-web` if relevant. Keep both workflows zizmor-clean and the actions pinned.
3. **`_headers`:** replace the `! Content-Security-Policy` blocks for `/app` and `/app/*` with the new policy. Keep the site's policy as it is.
4. **Test:** extend `apps/site/test/site.test.mjs` and add a browser test, for example `apps/site/test/app-csp.test.mjs`, for the Verify line. Reuse the fixture course from `apps/flutter_client/browser_test/` if it helps.
5. **Docs:** the research note, plus a line in `docs/security/reviews/2026-11-21-auth-and-landing-requirements.md` closing R19.

## Boundaries

Work in your own worktree. Don't commit, push or deploy. Report the files changed, the Verify output, the final policy with a one-line reason for each directive, and anything you couldn't test.
