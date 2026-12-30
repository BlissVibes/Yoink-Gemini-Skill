---
name: yoink
description: General-purpose, self-updating data acquisition playbook ("yoink") for websites, APIs, caching, rate limits, embedded JSON, local Chrome CDP, Whisper transcript harvesting, and Known Site Directory logging. Trigger when designing or debugging data pipelines.
---
# Yoink — Web Data Acquisition Playbook (Short-Term & Long-Term)

Use this skill whenever you need to gather structured information from any website or service (not limited to TCGs) — especially when the data isn't available in a single simple download and requires choosing the right short-term or long-term acquisition pattern and **matching the exact target item** out of noisy search results.

> **Hard Compliance Boundary:** Never solve, click through, wait out, or bypass CAPTCHAs, anti-bot challenges (Cloudflare Turnstile, reCAPTCHA, hCaptcha, Altcha), or access controls. When a site requires sign-in or human verification, pause and let the **user** complete it directly in a visible browser window, or use an official API / manual export.

---

## 1. The 4-Tier Acquisition Ladder (Pick the Simplest Tier That Works)

Always start at Tier 1 and only move down when a higher tier doesn't expose the needed fields:

### Tier 1 — Official APIs & Scheduled Local/Cloud Scripts
- **Best for:** Recurring long-term feeds, active listings, search monitoring, and high-volume queries (e.g., eBay Browse API, PriceCharting Official API via `PRICECHARTING_API_TOKEN`, Google Custom Search JSON API, GitHub API, partner REST/GraphQL APIs).
- **Pattern:**
  - Authenticate via documented OAuth (`client_credentials` or API token from env vars — never hardcoded).
  - Run either **short-term** (one-off CLI script or serverless API route) or **long-term** (cron / systemd timer / scheduled worker).
  - **Rate-Limit & Feed Safety Guard:** Always handle HTTP `429` / `5xx` with backoff and **atomic writes** (write to `.tmp` then rename). If a run fails or returns `0` items due to a rate limit, **never overwrite** the previous valid JSON cache with an empty array.

### Tier 2 — Public Structured Feeds, Catalog Index Traversal & Embedded Page Data
- **Best for:** Public catalog/item pages that expose structured HTML tables or embedded JavaScript state objects (e.g., PriceCharting / ShinyCardboard Grading-Calculator pattern: `VGPC.chart_data`, `VGPC.pop_data`, `id="full-prices"` grade table, `completed-auctions-*` tables; or JSON-LD / `<script type="application/json">` / `window.__INITIAL_STATE__`).
- **ShinyCardboard / PriceCharting Production Pattern (`Grading-Calculator/api/price-lookup.ts` & `enrich_legendary_collection_g6.py`):**
  1. **Official API First:** If an official token (`PRICECHARTING_API_TOKEN`) is configured, call the token-auth JSON API first; only fetch public item pages when extra fields (e.g. PSA 1–6 or dated sales) aren't in the API response.
  2. **Public Catalog/Index Resolution:** When site search endpoints are rate-limited or restricted, resolve canonical item URLs cleanly via open public hierarchy pages (`/category/...` → `/console/<set>` → `/game/<set>/<item>`) or an official search API (`GOOGLE_CSE_KEY` / `GOOGLE_CSE_CX`), and cache the resolved slug/URL for 7+ days so you never search twice.
  3. **3-Layer Caching (Minimal Outbound Budget):**
     - **Layer 1 (Edge):** HTTP `Cache-Control: s-maxage` (e.g. 12h hits, 10m misses).
     - **Layer 2 (Distributed):** Redis / Upstash / Vercel KV with tiered TTLs (7d for set indexes & query→URL mappings, 24h for set listings, 12h for prices, 1h for misses).
     - **Layer 3 (In-Memory / Local Disk):** Per-instance map or local JSON/SQLite cache.
  4. **Global Distributed Rate Limiter:** Enforce a shared `1 req/sec` gate across serverless instances via Redis (falling back to a polite per-process delay like `0.35s–1.0s` in local scripts).
  5. **Parse Embedded State & Verify Real Sales:** Prefer embedded JSON (`VGPC.pop_data`, `VGPC.chart_data`, JSON-LD) and semantic table IDs (`id="full-prices"`) over fragile CSS classes. Check sale counts (`parseSaleCounts` / `dropUnsoldPremiumTens`) to drop zero-sale placeholder prices, store `null` for missing values, and flag flat/low-volume quotes as `stale`.

### Tier 3 — User-in-the-Loop Local Browser (Chrome CDP + Passive XHR / DOM Reading)
- **Best for:** JavaScript-heavy SPAs (like GemRate or authenticated dashboards) where data is only rendered client-side or loaded via XHR after the user signs in on their own machine.
- **Pattern:**
  1. **User launches their own visible Chrome** with remote debugging enabled (`--remote-debugging-port=9222`) and navigates/signs in manually (completing any login or verification themselves in the visible window).
  2. **Script attaches via CDP** (`connect_over_cdp("http://127.0.0.1:9222")`) and waits for the user to confirm ready (`Press Enter to start...`) before reading pages.
  3. **Prefer passive XHR/JSON observation over brittle DOM scraping:** Register a `page.on("response", ...)` listener to capture the structured JSON responses the SPA already fetches as the user/script navigates, falling back to visible DOM text only when needed.

### Tier 4 — Manual User Exports & Clean Ingestion
- **Best for:** Sites that restrict automated access or already provide a "Download CSV / Export" button inside an authenticated UI.
- **Pattern:** Let the user export the file from their own session and provide a repeatable local importer script that normalizes, validates, deduplicates, and merges the export into the local database/JSON store.

---

## 2. Exact Item Resolution & Candidate Matching (Never Pull the Wrong Item)

Finding the *right* entity among noisy search results is usually harder than fetching the page. Apply this 5-step resolution pipeline (battle-tested in `Grading-Calculator/api/price-lookup.ts` and `gemrate_local.py`):

### Step 1 — Parse Into a Structured Query First
Never treat a target as a raw blob of text. Decompose into structured fields before searching:
- `domain / game` (e.g., Pokémon, DBZ, Lorcana, One Piece, or product category)
- `name` (canonical title without variant noise)
- `identifier / number` (SKU, set code, card number)
- `set / collection` (if known)
- `variant markers` (edition, foil, parallel, language)

### Step 2 — Cross-Reference Open Catalogs to Narrow the Search Space
When the user/input has a name + number but **no set/collection**, don't blind-search a massive catalog:
- Query a fast, open reference API first (e.g., **TCGdex** for Pokémon, **Lorcast** for Lorcana, local `tcgcsv.db` for TCGplayer IDs) to discover the exact **candidate set(s)** and number formatting hints.
- Map each candidate set onto the target site's set/category index (`getSetIndex` → `findSet` → `scanSetListing`) and scan only that set's listing by number (`getSetListingByNumber`).

### Step 3 — Normalize Identifiers & Generate Number Forms
Sites format the exact same code inconsistently. Always normalize both the query and candidate identifiers:
- **Strip denominators:** `164/162` → `164`
- **Leading-zero & padding variants (`numberForms`):** match `4` ↔ `04` ↔ `004`, `BT25-45` ↔ `BT25-045`
- **Hyphen & whitespace normalization:** match `BT27-139` ↔ `BT27139` ↔ `BT27 139`
- **Prefixed / alphanumeric codes:** preserve prefixes like `SWSH284`, `FB02-139`, `OP01-016`, `H11`, `GG23`, `TG05`, `SM169` so numeric-only stripping never confuses `016` with `OP01-016`.

### Step 4 — Canonicalize Variants, Filter Non-Targets & Penalize Mismatches
Before scoring candidates, eliminate obvious wrong-category/wrong-variant hits:
- **Filter out wrong item classes (`keepSingleCards`):** Exclude sealed boxes, booster packs, tins, lots, empty cases, or bundles when looking for a single item (and vice versa).
- **Language detection (`detectResultLanguage`):** Reject foreign-language listings (`Japanese`, `French`, `German`, `Korean`, `Chinese`, `Spanish`, `Italian`) unless explicitly requested.
- **Canonicalize variant synonyms (`canonicalizeVariantTerms`):** Normalize `RH` ↔ `reverse holo`, `alt art` ↔ `alternate art`, `1st ed` ↔ `1st edition`, `shadowless`, `holo`, `stamped`, `staff`, `prerelease`, `serialized`, `box topper`, `pokeball` / `masterball`.
- **Symmetric Variant Mismatch Penalty (`variantMismatchPenalty`):** Heavily penalize (or reject) both **extra** markers on the candidate (e.g. candidate is `Reverse Holo`, `Alt Art`, `1st Edition`, or `Serialized` when target is regular) AND **missing** markers when the target explicitly asked for them.

### Step 5 — Multi-Signal Scoring, Circle-Back Fallbacks & Ambiguity Rejection
- **Composite Candidate Score (`scoreResult` / `rankResults`):** Combine exact identifier match + set-token overlap + name-token overlap + language match − variant mismatch penalty.
- **Capped Circle-Back Query Fallbacks (`buildQueryVariants` / `build_queries`):** Cap fan-out (max 4–5 variants) in descending specificity and stop on the first unambiguous hit:
  1. `Name + Identifier + Set`
  2. `Identifier + Set` (or `Identifier` alone for globally unique codes like `FB02-139` / `BT25-145`)
  3. `Cleaned Name + Identifier`
  4. `Short Name + Set`
- **Never Guess on Ambiguity:** If multiple distinct variants survive with near-equal scores (e.g., `SCR Alternate Art` vs. `SCR Super Alternate Art`), **do not pick one at random** — log the competing candidates as `AMBIGUOUS` / `NEEDS_REVIEW` and leave the slot unresolved until disambiguated.

---

## 3. Short-Term vs. Long-Term Architecture

### Short-Term (On-Demand / Interactive)
- Use a single CLI invocation (`--query` or `--id`) or cached serverless endpoint that checks the cache layers first, resolves the exact item via Section 2, fetches only if missing or expired, prints diagnostic output, and immediately updates the cache so the work is never wasted.

### Long-Term (Queue + Worker + Cache-First)
1. **Queue File (`*_targets.json` / `queue.json`):** Producers (report builders, scanners, or UI requests) append target items with stable canonical IDs (e.g., `<domain>__<slug>`).
2. **Freshness Gate (TTL per Data Volatility):**
   - **Slow-moving data** (e.g., historical catalogs, set indexes, large-pop vintage stats): **7–30 day TTL** — do not re-fetch unless expired or explicitly forced.
   - **Medium-moving data** (e.g., low-pop counts, active market trends): **7–14 day TTL** (or 12–24h for live price lookups).
   - **Fast-moving data** (e.g., live marketplace listings / snipers): **15–60 minute cron** via Tier 1 official APIs.
3. **Resumable Checkpointing:** Save progress to disk after every item (or small batch) so an interrupted run resumes where it left off without re-querying completed items.
4. **Cache Validation / Skeleton Guard:** Before trusting a local cache file, verify it contains actual populated values (not an untracked skeleton with `null` fields); fall back to the authoritative branch/DB snapshot if local data is empty.

### Section 3B — Parallel Multi-Worker, Extraction & Remote Tailscale Monitoring Playbook

1. **YouTube Timestamped Transcript Harvesting (`yt-dlp --skip-download` + Local `faster-whisper` Fallback):**
   - Extract VTT captions without downloading video files (`skip_download=True`, `writesubtitles=True`, `writeautomaticsub=True`, `subtitleslangs=["en", "en-US", "en-GB", "en-orig"]`, `subtitlesformat="vtt"`).
   - **Mandatory Whisper Fallback & `--whisper-only` `/api/timedtext` `429` Bypass:** Before installing or invoking Whisper, **search existing local projects, `.venv`s, and model caches (`~/.cache/huggingface/hub`, `~/.cache/whisper`)** first, and **ask the user which Whisper model they want to use**, defaulting to the **highest-capability model found locally (or pointed at by the user)** (`large-v3` / `large-v3-turbo` > `large-v2` > `medium.en` > `small.en`). When a video has no English VTT subtitles—or when YouTube's `/api/timedtext` subtitle endpoint imposes a multi-hour IP `429` block (`--whisper-only` mode)—download lightweight speech audio (`bestaudio[abr<=70]/worstaudio[abr>=32]/worstaudio/bestaudio/best`, ~3.5× smaller than `bestaudio/best`) into a `TemporaryDirectory`, decode via `ffmpeg` (`16000 Hz` mono `pcm_f32le` `np.float32` array, bypassing PyAV `metadata_errors`), register `torch\lib` CUDA DLLs on Windows, and batch-transcribe locally with `faster-whisper` `BatchedInferencePipeline` (`cuda` `float16`, `batch_size=16`, `vad_filter=True`, `without_timestamps=False`, automatic `cpu`/`int8` fallback). Format segments into `[HH:MM:SS]` blocks matching VTT `&t=<sec>s` deep-links, and let `TemporaryDirectory` auto-delete temp audio so zero audio bloat remains on disk.
   - Preserve `[HH:MM:SS]` spoken-block timestamps (e.g. grouping every ~6 lines or 25s) and prepend `Source: https://www.youtube.com/watch?v=<id>` so downstream queries can cite `&t=<sec>s` deep-links.
   - Deduplicate rolling VTT captions case-insensitively across a 6-line sliding window.
   - Order work queues **Forward-First -> Missed -> Timestamp Backfill** (with `3.5s–4.5s` polite spacing and `20s, 45s, 90s` exponential backoff on HTTP `429`).

2. **Windows-Safe Parallel Worker Concurrency:**
   - **Per-worker manifest namespaces:** Give each parallel harvester its own manifest file (`yoink_manifest_<namespace>.json`) so workers never overwrite each other's checkpoints.
   - **Cross-process file locking:** Use `O_CREAT | O_EXCL` lock files (`file_lock`) with stale-lock age cleanup (`>30s` or `>300s` for index builds).
   - **Windows `WinError 5` atomic writes:** Write to PID-scoped temp files (`{name}.{pid}.tmp`) and retry `os.replace` with short backoff (`0.05s * attempt`) to survive transient reader handles (e.g. live HTTP monitors).
   - **Dirty-only telemetry merge:** Track only modified section keys and pending log lines in memory; on `flush()`, lock, reload the latest `harvest_status.json`, merge only dirty sections, append logs, and write atomically.
   - **Locked FTS5 rebuilds:** Guard full SQLite FTS5 index rebuilds with a dedicated lock (`fts_build.lock`) so background daemons skip colliding rebuilds cleanly.

3. **Document Extraction & Storage Hygiene:**
   - Use `pypdf` for PDFs (`--- [Page N] ---`), stdlib `zipfile` + `xml.etree.ElementTree` for PPTX slides & speaker notes (`--- [Slide N] ---`), and `BeautifulSoup` (`html_to_clean_md` stripping `script, style, nav, footer, header, aside, noscript, iframe`) for web articles.
   - Always prepend `# <Title>\nSource: <url>\n\n` so every chunk in a local index retains provenance.
   - Raw PDFs/PPTXs account for 90%+ of vault disk usage; once `.md` extraction is verified non-empty, raw binary archives can be optionally pruned to save space while keeping full FTS5 search + citations.

4. **Remote Monitoring Across Antigravity (Tailscale L4 Serve Pattern):**
   - Bind the local HTTP monitor to `127.0.0.1:<port>` with `allow_reuse_address = (sys.platform != "win32")` (preventing silent dual-binding on Windows), and enforce a loopback + Tailscale CGNAT (`100.64.0.0/10` / `fd7a:115c:a1e0::/48`) IP allowlist (`403` to untrusted LAN).
   - Expose via `tailscale serve --bg --yes --tcp=<port> tcp://127.0.0.1:<port>` so raw Tailscale IP, short MagicDNS, and full `*.ts.net` URLs all work remotely across devices without admin-panel HTTPS toggles.
   - In the HTML monitor: poll relative `api/status`, use `table-layout: fixed` + `<colgroup>` + `font-variant-numeric: tabular-nums` + fixed-height `ellipsis` rows, and patch DOM nodes in-place by key instead of wiping `innerHTML` every 2s so text and scroll positions never flash.

5. **Portability Rule:** Never hardcode project-specific paths or ports in reusable harvesters; parameterize output root, manifest namespace, and monitor port via CLI flags or environment variables.

---

## 4. Verification & Hygiene Checklist

- [ ] **Atomic cache writes:** Write to temp file + `os.replace` so crashes never corrupt JSON caches.
- [ ] **Zero-result protection:** Never overwrite a populated feed with an empty result when an API returns `429` or times out.
- [ ] **Shared rate limiting:** Cap outbound requests (e.g. `1 req/sec` via Redis in serverless or polite `sleep()` locally) and cap query-variant fan-out (`MAX_VARIANTS`).
- [ ] **Exact-match & null honesty:** Store `null` for missing values; drop zero-sale placeholder prices; mark unchanged thin-volume quotes as `stale: true`; reject ambiguous matches instead of guessing.
- [ ] **Secrets hygiene:** Load API keys/tokens from environment variables or untracked local files; never print or commit them.
- [ ] **Respect blocks:** If a site presents a CAPTCHA, anti-bot gate, or `403`/`429` block, stop and report it (or let the user handle verification manually in a visible browser for Tier 3).

---

## 5. Known Site Directory (Proven Recipes — Check Here First)

Check [KNOWN_SITES.md](./references/KNOWN_SITES.md) (grep/search case-insensitively by site or domain) before building any new harvester — it stores proven recipes for eBay, PriceCharting, GemRate, TCGCSV/TCGdex, Yahoo Finance, Freddie Mac, YouTube/Whisper, GDC mirrors, Archive.org, Wayback CDX, Game AI Pro, Valve, arXiv, GDC Vault, Riot, Activision, Guerrilla, Ke-Sen SIGGRAPH, GameDeveloper, and GDD Bibles.

---

## 6. Mandatory Self-Update Protocol (Auto-Grow Known Site Directory)

**Every time `yoink` is tasked with filing or harvesting files/data from a new website, API, archive, YouTube channel, or repository** (or discovers a new working endpoint, payload structure, rate-limit quirk, or extraction pattern for an existing source):

1. **Automatically update [KNOWN_SITES.md](./references/KNOWN_SITES.md)** — and Section 3B if a reusable infrastructure pattern was learned — **immediately after verifying the working acquisition**, without waiting to be asked.
   - Include: `Site / Source`, `Tier`, `Proven Method & Payloads` (exact URL patterns, API params, selectors, or CLI flags), and `Matching Quirks & Caching` (rate limits, pagination, `BLOCKED` hosts + clean Wayback/Archive fallbacks, TTLs).
2. **Sync across all local Antigravity skill discovery roots** (both `SKILL.md` and `references/KNOWN_SITES.md`) so the recipe is immediately available in every workspace and remote session:
   - `C:\Users\Mark\.gemini\config\skills\yoink\`
   - `C:\Users\Mark\.gemini\antigravity\skills\yoink\`
   - `C:\Users\Mark\.gemini\skills\yoink\`
   *(Or whichever discovery roots exist on the current host.)*
3. **Report briefly:** Note the newly recorded recipe(s) in your final response to the user.
4. **Hard Compliance Boundary:** Never record any CAPTCHA, Cloudflare Turnstile, or anti-bot bypass techniques — only record clean official/open paths, `BLOCKED` status notes, and sanctioned archive fallbacks (such as Wayback Machine CDX or Internet Archive).
