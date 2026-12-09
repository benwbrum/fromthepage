# Client-side performance notes

New Relic showed a gap between browser-measured response time and Rails
duration, plus long image-page load times. Queueing, third-party downloads,
asset caching and full-size images are candidates to investigate, not proven
causes of every slow page. This note records the app changes and operator
settings to evaluate.

## What the app does

- `<link rel="preconnect">` for `fonts.googleapis.com`, `fonts.gstatic.com`,
  `cdn.jsdelivr.net` and `cdnjs.cloudflare.com` so the TLS handshakes overlap
  with HTML parsing.
- Google Fonts are requested with `display=swap`, so text renders in a fallback
  font immediately instead of staying invisible until the webfont arrives.
- `popper.js` and `tippy.js` are loaded with `defer`; they are only called from
  `$(function () {...})` handlers, so they never need to block parsing.
- `slick` is served from the asset pipeline (`landing/slick.min.js`) and only
  on the two pages that have a carousel (landing page, owner profile).

## Operator steps

### Static asset TTL (Cloudflare Cache Rule)

The sampled asset responses had `Cache-Control: max-age=14400` (four hours).
Content-digested assets can safely have longer freshness lifetimes; files with
stable, non-digested names cannot. In Cloudflare -> **Caching -> Cache Rules**,
restrict a one-year rule to the compiled, digested assets you have verified:

- If `/assets/` contains only content-digested files, the expression is
  `(starts_with(http.request.uri.path, "/assets/"))`. Otherwise narrow the
  match to verified digested files; do not extend the lifetime of the whole
  directory.
- **Then**: Eligible for cache; Edge TTL override -> 1 year; Browser TTL
  override -> 1 year. Leave the default cache key, including query strings.
- Keep older digested files available across deployments, including during
  rollbacks.

Alternatively set equivalent headers in the existing nginx static-asset
location, scoped only to digested files:

```nginx
expires 1y;
add_header Cache-Control "public, immutable";
```

Check a compiled asset's response headers and `CF-Cache-Status` before and
after deployment. Do not apply this policy to HTML, Active Storage URLs,
private images or authenticated routes.

### Self-host the remaining third-party scripts (follow-up)

`openseadragon.min.js` (cdnjs), `popper`/`tippy` (jsdelivr), `chart.js` (jspm)
and Google Fonts add third-party connections to a cold load. A CDN outage can
break the features that depend on it. Vendoring them into
`vendor/assets/javascripts` (or via the importmap `./bin/importmap pin`) removes
~4 connections from the critical path; this was not done in this change because
the agent sandbox cannot reach those CDNs to fetch the files.

### Page images (follow-up)

The sampled `display_page` LCP p95 was about 24 s. Pages below
`TranscribeHelper::OSD_DIRECT_IMAGE_MAX_DIMENSION` (16,384 px) can be served to
OpenSeadragon as a single full-size blob via a redirect to object storage.
This is a candidate contributor; confirm with a browser waterfall before
changing delivery. Options to evaluate:

1. Evaluate an edge cache for public image derivatives. Preserve authorization
   and signed-URL semantics, exclude private material and verify CORS; do not
   put a blanket shared-cache rule on Active Storage or the object store.
2. Lower `OSD_DIRECT_IMAGE_MAX_DIMENSION` so large scans use the tiled
   `/image-service/:id/info.json` source — but only after the `riiif`
   controller (currently 2.8 s average) is fronted by a cache, otherwise the
   first uncached tile request could add origin work and increase latency.
3. Serve a pre-generated pyramidal TIFF/IIIF derivative at upload time.

Compare the same pages and image dimensions before and after each change,
including cold/warm loads, desktop/mobile, zooming and orientation. Track LCP,
CLS, bytes transferred and image-service latency/error rates. Inspect layout
shifts before adding dimensions to the viewer; preserve its existing resize
and monitor-view behavior.

Use signed-in user telemetry where possible. `request_kind = 'human'` in
`doc/new_relic_instrumentation.md` is a heuristic label, not proof of a person.
Image-delivery and CLS code changes remain follow-up work; this PR does not
change the tiling threshold or shared-cache policy.

## HTML edge caching

Rails decides which HTML pages a CDN may cache; the Cloudflare rule follows
the origin `Cache-Control` header. The policy lives in
`app/controllers/concerns/edge_cacheable.rb`.

### Which responses are cacheable

An action opts in by calling `edge_cache_public` (currently the page Overview
`DisplayController#display_page`, work contents `DisplayController#list_pages`
and transcription help `TranscribeController#help`). After rendering, the
response is marked cacheable only when all of these hold:

- `GET`/`HEAD` with a `200 text/html` response;
- not an XHR request, which renders without the layout;
- not an iOS browser, which gets a different image source in the viewer
  (`TranscribeHelper#single_osd_source`);
- the request carries no cookies and nobody is signed in, so no session,
  guest user, flash, consent choice or layout preference shaped the render;
- the collection or document set is visible to anonymous users
  (`show_to?(nil)`);
- the default locale was used (the cache key doesn't include
  `Accept-Language`);
- the page has no form carrying a per-session CSRF token (such forms would
  fail for everyone served the shared copy).

The cookie-consent banner is the one form on these pages for anonymous
visitors. It renders without a token for them, and `CookiesController`
accepts an anonymous submission when its `Origin` header is our own site;
signed-in and guest users still need a valid token.

A cacheable response gets:

- `Cache-Control: max-age=0, public, s-maxage=<edge_cache.ttl>`: browsers
  always revalidate, only the edge keeps a copy;
- `Cache-Tag: c-<collection>,w-<work>,p-<page>` (plus `d-<document set>` on
  document-set URLs), for targeted purges;
- no `Set-Cookie`, so a shared copy never carries a session.

Every other response keeps the Rails default
`Cache-Control: max-age=0, private, must-revalidate`.

`edge_cache.ttl` in `config/settings.yml` (600 seconds) sets how long a
changed page may stay stale at the edge. Keep it short until purge-by-tag on
content changes is in place.

### Cloudflare rule settings

Caching → Cache Rules → the HTML rule for work/page paths:

- **Expression:** the checks above only decide what gets *stored*. A cache hit
  never reaches Rails, so the rule must also skip requests that need a
  different render:

  ```text
  (http.request.uri.path wildcard r"/*/*/*"
   and http.cookie eq ""
   and not http.user_agent contains "iPhone"
   and not http.user_agent contains "iPad"
   and not http.user_agent contains "iPod"
   and (not any(http.request.headers["accept-language"][*] wildcard "*")
        or any(http.request.headers["accept-language"][*] wildcard "en*"))
   and not any(http.request.headers["accept-language"][*] wildcard "*en-GB*"))
  ```

  - Any cookie skips the cache: sessions, but also layout and consent choices.
  - Only visitors with no `Accept-Language` or with English first read from the
    cache. `en-GB` is a separate locale in the app, so it skips the cache too.
- **Edge TTL:** "Use cache-control header if present, bypass cache if not".
- **Browser TTL:** "Respect origin".

Switch the Edge TTL only after the app sends these headers; before then
nothing would be cached.

Check a public page:

```sh
curl -sI <public display URL> | grep -iE 'cache-control|cache-tag|set-cookie|cf-cache-status'
# expect: public, s-maxage=600, a Cache-Tag, no Set-Cookie; MISS then HIT

# With the copy above still cached, none of these may be a HIT:
curl -sI -H 'Cookie: _fromthepage_session=x' <public display URL> | grep -i cf-cache-status
curl -sI -H 'Cookie: overview_layout_mode=ttb' <public display URL> | grep -i cf-cache-status
curl -sI -H 'Accept-Language: es' <public display URL> | grep -i cf-cache-status
curl -sI -H 'Accept-Language: en-GB,en;q=0.9' <public display URL> | grep -i cf-cache-status
curl -sI -A 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15' <public display URL> | grep -i cf-cache-status
```
