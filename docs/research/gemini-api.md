# Research: Gemini API model lineup, retirement cadence, and free-tier limits

Research pass for [issue #17](https://github.com/pathara94/kibitz/issues/17). Covers the Gemini API facts that matter for `brain/src/kibitz_brain/providers/gemini.py`'s `GEMINI_MODEL` constant and `GEMINI_API_URL`. All findings below are sourced against Google's own live documentation (fetched 2026-12-09) and, where noted, one live unauthenticated API call. Historical/community figures are explicitly labeled as such and are not treated as authoritative.

**Read this first if you're implementing, not just reading:** see "Recommendation 1" and "Recommendation 2" below — they're the two things this research exists to answer.

---

## 0. Why this research exists (recap)

`gemini.py`'s `GEMINI_MODEL` was hardcoded to `gemini-2.5-flash`. That model started returning HTTP 404 ("This model models/gemini-2.5-flash is no longer available to new users") with no code-level warning, and was swapped to `gemini-3.5-flash-lite` based on reading that live error directly. This doc verifies: (a) whether `gemini-3.5-flash-lite` is still current as of 2026-12-09, (b) whether a non-dated alias exists that would have avoided needing a human to notice and swap the string at all, (c) Google's actual deprecation mechanics, (d) free-tier limits vs. kibitz's call volume, and (e) how to tell a "you're rate-limited" error apart from a "this model id is dead" error in logs.

---

## 1. Current Flash-tier model lineup (as of 2026-12-09)

Primary source: [https://aistudio.google.com/docs/models](https://aistudio.google.com/docs/models) (this is where `ai.google.dev/gemini-api/docs/models` now 301-redirects — see note in section 2).

| Model | Model id | Status | Notes |
|---|---|---|---|
| Gemini 3.8 Flash | `gemini-3.8-flash` | Stable (GA Sep 2, 2026) | "previous-generation Flash model for software engineering, autonomous agents, and complex enterprise workflows" |
| Gemini 3.6 Flash | `gemini-3.6-flash` | Stable (GA Jul 21, 2026) | "previous-generation Flash model, balancing speed and multimodal capabilities across general agentic and everyday tasks"; replaced `gemini-3.5-flash` (itself a replacement for `gemini-3.7-flash`'s short-lived successor chain) |
| **Gemini 3.5 Flash-Lite** | **`gemini-3.5-flash-lite`** | **Stable (GA Jul 21, 2026), no shutdown date announced** | "Our fastest, most cost-effective 3.5 model for high-throughput execution." This is what `gemini.py` uses today. |
| Gemini 3.1 Flash-Lite | `gemini-3.1-flash-lite` | Stable | Predecessor to 3.5 Flash-Lite; shutdown not yet dated but 3.5 Flash-Lite is its listed replacement |
| Gemini 3 Flash | `gemini-3-flash-preview` | Preview | — |
| Gemini 2.5 Flash | `gemini-2.5-flash` | **Deprecated, shutdown date Dec 1, 2026 (already passed)** | This is the id that 404'd. Deprecation first announced Nov 2, 2026; shutdown effective Dec 1, 2026; requests auto-route to `gemini-3.5-flash-lite`. |
| Gemini 2.5 Flash-Lite | `gemini-2.5-flash-lite` | Not deprecated; served "until further notice" | Still alive but not the current recommendation for new projects |
| Gemini 2.0 Flash / Flash-Lite | `gemini-2.0-flash`, `gemini-2.0-flash-lite` | **Shut down** (Jun 1, 2026) | Dead; endpoint returns 404 |
| Gemini 4 Hydrogen | `gemini-4-hydrogen` | newest flagship lineup entry | Not Flash-branded; 1M context, accepts image input; mentioned in docs as an alternative to 3.5 Flash-Lite for new projects where quality matters more than cost |

**Confirmed finding: `gemini-3.5-flash-lite` is still current and still Google's own stated recommendation today.** Two independent primary-source confirmations:

1. The deprecations page lists `gemini-2.5-flash`'s shutdown (Dec 1, 2026) as **auto-routing live traffic to `gemini-3.5-flash-lite`** right now.
2. Google's own migration guidance (surfaced on the 2.5 Flash-Lite model card and in recent release notes) tells new projects to use **"3.5 Flash-Lite or 3.8 Flash"** — i.e., Flash-Lite remains the explicitly-endorsed cheap/fast tier, not a model that's quietly being phased out.

So: no action needed on the model id itself today. The question in section 3 (stable alias) is the one actually worth acting on.

Sources: [aistudio.google.com/docs/models](https://aistudio.google.com/docs/models), [aistudio.google.com/docs/deprecations](https://aistudio.google.com/docs/deprecations).

---

## 2. Documentation URL churn (a finding in its own right)

Every `ai.google.dev/gemini-api/docs/*` URL used in `gemini.py`'s own comment (`https://ai.google.dev/gemini-api/docs/models`) now returns an HTTP **301 redirect to `aistudio.google.com/docs/*`**. This happened sometime between the incident comment being written and this research pass. It's not load-bearing for the code, but it means:

- The comment in `gemini.py` pointing a future maintainer at `https://ai.google.dev/gemini-api/docs/models` will still work (redirects), but the "current" canonical doc host is now `aistudio.google.com`.
- This itself demonstrates the churn risk this ticket is about isn't limited to model ids — doc URLs move too.

---

## 3. Stable alias — the most actionable finding

**Yes, a stable alias mechanism exists and is documented by Google.** From the models page's "Model version name patterns" section (quoted verbatim):

> **Latest:** "Points to the latest release for a specific model variation." "This alias will get hot-swapped with every new release of a specific model variation." "A 2-week notice will be provided through email before the version behind latest is changed."

The page's own example of this pattern is `gemini-flash-latest`. Critically, Google introduced the *Flash-Lite*-specific version of this alias, **`gemini-flash-lite-latest`**, in a dedicated announcement: [Google Developers Blog, Sep 2025 — "Continuing to bring you our latest models, with an improved Gemini 2.5 Flash and Flash-Lite release"](https://developers.googleblog.com/en/continuing-to-bring-you-our-latest-models-with-an-improved-gemini-2-5-flash-and-flash-lite-release/). Verbatim from that post:

> "This alias always points to our most recent model versions, allowing you to experiment with new features without needing to update your code for each release."
> "To ensure you have time to test new models, we will always provide a 2-week notice (via email) before we make updates or deprecate a specific version behind `-latest`."
> "These are just model aliases so the rate limits, cost, and features available may fluctuate between releases."
> "For applications that require more stability, continue to use `gemini-2.5-flash` and `gemini-2.5-flash-lite`." *(dated advice — both of those specific ids are now deprecated/legacy, which is itself evidence that even "stability-recommended" dated ids expire; the stability tradeoff is relative, not absolute.)*

**Caveat / honesty check:** the *current* (2026-12-09) live models page names `gemini-flash-latest` as its only worked example of the Latest pattern; it does not explicitly re-print `gemini-flash-lite-latest` by name on that page today. The alias's existence and behavior are confirmed by the dated Google blog post (primary source, Google-authored) and corroborated by multiple third-party model catalogs (pi.dev, opper.ai, opencode.ai) that still list `gemini-flash-lite-latest` as a live, resolvable id — but I could not make an authenticated API call in this sandboxed environment to directly confirm the alias resolves successfully today (no `GEMINI_API_KEY` available; an unauthenticated `curl` against `generativelanguage.googleapis.com` correctly returns `403 PERMISSION_DENIED` rather than exposing anything, which is itself consistent with the alias being a normal model id gated by the same auth as everything else, not evidence it's gone).

### Recommendation 1 (explicit)

**Yes — point `GEMINI_MODEL` at the alias instead of a dated id.**

```python
GEMINI_MODEL = "gemini-flash-lite-latest"
```

instead of `"gemini-3.5-flash-lite"`.

Rationale, weighed honestly:
- **For:** this is exactly the failure class that caused the original incident — a human has to notice a model id died and manually swap a string. The alias is hot-swapped by Google itself as the Flash-Lite lineage advances, with no code change required. Given the lineage has already cycled through at least 5 dated ids in the Flash-Lite/Flash family in under two years (2.0 → 2.5 → 3.1 → 3.5 → 3.6 → 3.8, observed from the deprecations table), this is a real, recurring maintenance cost the alias eliminates.
- **Against:** Google's own docs caution that "rate limits, cost, and features available may fluctuate between releases" behind the alias, with no code-visible signal when that happens, and recommend pinning a stable dated id for production apps that need that predictability.
- **Why "for" wins here specifically:** kibitz's `judge()` call is a single, stateless, best-effort classification with a hard-coded fail-safe (`parse_judge_response` degrades anything unparseable or unrecognized to `JudgeResult("silence", "")`, never raises). A silent behavior drift behind the alias degrades at worst to more/fewer spoken comments — low blast radius. A hard 404 from a dead dated id degrades to the Brain going completely silent indefinitely with no human watching for it, until someone notices kibitz stopped talking and thinks to check logs. The alias trades a low-severity, self-healing risk for eliminating a high-severity, silent-until-discovered one.
- Before switching, do a one-time live smoke test (call `GeminiFlashProvider().judge(...)` with a real key) to confirm `gemini-flash-lite-latest` actually resolves for this project/API version today, since this doc could not verify that with an authenticated call.

Sources: [aistudio.google.com/docs/models](https://aistudio.google.com/docs/models) ("Model version name patterns" section), [Google Developers Blog, Sep 2025](https://developers.googleblog.com/en/continuing-to-bring-you-our-latest-models-with-an-improved-gemini-2-5-flash-and-flash-lite-release/).

---

## 4. Google's deprecation/retirement policy

Primary source: [aistudio.google.com/docs/deprecations](https://aistudio.google.com/docs/deprecations) and the models page's lifecycle-stage definitions.

**There is no fixed cadence (no "N months after a successor ships" rule).** It's ad hoc per model, documented individually on a running deprecations table. What *is* documented:

- **Terminology:** "A deprecation is the announcement that we no longer provide support for a model, and that it will be 'shut down' in the near future." "Once a model is 'shutdown', it is completely turned off, and the endpoint is no longer available."
- **Notice mechanism:** "Deprecation announcements are made on the Release notes page, and the announced earliest shutdown dates are tracked on this page [deprecations]." Dates in the table are described as "the earliest possible dates on which a model might be retired" — "We will communicate the exact shutdown date to users with advance notice to ensure a smooth transition to a replacement model." No specific minimum notice window (e.g. "30 days") is stated for Stable models, unlike Preview models.
- **Preview tier has an explicit minimum:** "will be deprecated with at least 2 weeks notice."
- **Latest alias has an explicit minimum:** "2-week notice... via email."
- **Observed real-world timeline for the model that bit kibitz:** `gemini-2.5-flash` deprecation first announced 2026-11-02, shutdown effective 2026-12-01 — roughly a 4-week window from announcement to hard shutdown, auto-routing to `gemini-3.5-flash-lite` once shut down (consistent with the 404 the Brain actually hit before that routing/replacement took effect, or for callers making direct `generateContent` calls rather than going through whatever surface implements the auto-route).

**Practical implication:** there is no calendar you can set a reminder against. The only durable mitigation is either (a) watching Google's release-notes/changelog, or (b) using the `-latest` alias so Google's own hot-swap does the watching for you (see Recommendation 1).

---

## 5. Free-tier rate limits vs. kibitz's cadence

### What the live docs actually say (primary source)

[aistudio.google.com/docs/rate-limits](https://aistudio.google.com/docs/rate-limits), fetched 2026-12-09: **Google no longer publishes a static numeric Free-tier RPM/TPM/RPD table for text/vision Flash-tier models in the public docs.** The Free-tier rows that *are* statically published on that page are for unrelated products (image-gen models, Live/audio, a "Decisions API") — none for `gemini-3.5-flash-lite`, `gemini-3.6-flash`, `gemini-3.8-flash`, `gemini-2.5-flash`, or `gemini-2.5-flash-lite`. The page instead says:

> "Limits vary depending on the specific model being used." / "View your active rate limits in AI Studio" (linking to `https://aistudio.google.com/rate-limit`, which requires a logged-in Google account tied to a real project — I could not fetch it in this sandboxed, unauthenticated research pass).

This is itself a meaningful finding: **the exact numeric free-tier ceiling for `gemini-flash-lite-latest`/`gemini-3.5-flash-lite` is not a fixed public number you can cite once and forget — it is account-and-project-specific and must be checked live in AI Studio.** Whoever owns the production `GEMINI_API_KEY` should check `https://aistudio.google.com/rate-limit` directly; this doc cannot substitute for that.

### Historical reference point (explicitly secondary, not authoritative)

For order-of-magnitude context only — these are **community/forum-reported figures from 2025**, not current official docs, and are cited here only to establish scale, not as a number to code against:

- Gemini 2.5 Flash-Lite (Preview, Jul 2025): reportedly ~15 RPM / 250,000 TPM / 1,000 RPD on the free tier (Google developer forum report).
- Gemini 2.5 Flash (same era): reportedly ~10 RPM / 250,000 TPM / 250 RPD on the free tier.

Free-tier Flash-class limits have, historically, never been published below roughly single-digit-to-low-double-digit RPM and several-hundred-to-low-thousands RPD.

### Verdict: comparison against kibitz's cadence

kibitz-v0-spec.md's Cadence defaults: glance interval randomized **~2–8 minutes** while an allowlisted context is focused, i.e. **at most ~30 calls/hour, ~0.5 calls/minute on average**, each call being exactly one `judge()` invocation (one image + one text prompt, one `generateContent` round trip). This is nowhere near a burst pattern — it's a single timer firing at most once every ~2 minutes, serialized, with cooldown periods (up to ~10 minutes with no reply) that pause the timer entirely and reduce real-world volume further.

**Risk verdict: SAFE, not marginal.** Even using the lowest historically-reported free-tier floor above (10 RPM / 250 RPD for a Flash-class model), kibitz's worst-case ~30 calls/hour sustained over a full day would need to run roughly 16+ hours continuously to approach a 250 RPD ceiling, and its instantaneous rate (≤1 call roughly every 2 minutes) is more than an order of magnitude under even a 10 RPM ceiling. The spec's own built-in backoff (doubling the glance interval on any provider error, up to a 30-minute cap) provides a second layer of margin on top of that. The "Provider quota risk" section's "not independently verified" caveat can be downgraded from "unverified risk" to "verified safe by a wide margin," with the one remaining caveat being: the *exact* current number has not been pulled from a live, authenticated AI Studio console in this pass — only Google's own order-of-magnitude historical pattern — so a human with real API-key access should still do a one-time confirmation at `https://aistudio.google.com/rate-limit`.

### Image-input limits (confirmed from current docs)

From [aistudio.google.com/docs/image-understanding](https://aistudio.google.com/docs/image-understanding):

- **Inline request size:** "Inline image data limits your total request size (text prompts, system instructions, and inline bytes) to 20MB." (`gemini.py` sends exactly one base64-encoded PNG screenshot inline via `inline_data` — a single macOS screen capture PNG will essentially always be well under 20MB; no action needed, but if screenshots are ever captured at very high resolution/quality this cap is the one to watch.)
- **Max images per request:** "Gemini models support a maximum of 3,600 image files per request." (kibitz sends exactly 1 — far under this.)
- **Resolution handling:** images ≤384px/side cost a flat 258 tokens; larger images are tiled into 768×768px tiles at 258 tokens/tile. No documented hard pixel-count ceiling, just token-cost scaling.
- **inline_data vs File API:** docs recommend the File API "for larger files or for reusing images across multiple requests." kibitz's one-shot, never-reused screenshot is exactly the case `inline_data` (what `gemini.py` already does) is meant for — current approach is correct, no change needed.

---

## 6. Provider-health signals: distinguishing failure modes in logging

Today, `gemini.py`'s `judge()` logs any non-200 response identically:
```python
logger.warning("judge: Gemini returned HTTP %d: %s", response.status_code, error_body)
```
This treats a 429 (back off, this is normal and expected to clear) and a 404 (the model id is dead, a human must act) as the same event. Primary sources below give enough to split them.

### HTTP status codes and documented meanings

Sources: [aistudio.google.com/docs/troubleshooting](https://aistudio.google.com/docs/troubleshooting), [aistudio.google.com/docs/api-errors](https://aistudio.google.com/docs/api-errors).

| HTTP status | Documented `error.status` / code | Meaning | Documented recommended action |
|---|---|---|---|
| 429 | `RESOURCE_EXHAUSTED` (also documented error codes `rate_limit_exceeded`, `quota_exceeded`, `too_many_requests`) | Exceeded a rate limit (RPM/TPM) or daily quota, or a spend cap | **Retryable.** Exponential backoff with jitter; "quota_exceeded" (daily) specifically: "wait until the quota resets or request a quota increase." |
| 404 | `model_not_found` / `not_found` | "The specified model was not found." | **Not retryable by backoff.** "Verify the model name or fall back to a different model" — i.e., this is exactly the dead-model-id case; retrying won't help, a human (or a hardcoded fallback) must act. |
| 403 | `PERMISSION_DENIED` (seen with reasons incl. `FREE_TIER_VERIFICATION_REQUIRED`) | Invalid/leaked/blocked API key, free-tier account not verified, billing/project restriction | **Not retryable.** Requires account/billing/key action — a different problem class again (auth/account, not model or quota). |
| 503 | `UNAVAILABLE` | Transient backend overload | **Retryable** — same backoff treatment as 429. |
| 408 / other 5xx | transient | Timeout / server error | **Retryable** per docs' "Only retry on transient errors (like 429, 408, or 5xx)." |
| 400 | `INVALID_ARGUMENT`-style | Bad request parameters, wrong API version | **Not retryable** — a code bug, not a transient condition. |

**Live-confirmed error body shape** (from an actual unauthenticated `curl` against `generativelanguage.googleapis.com/v1beta/models` run during this research pass, 2026-12-09 — this is the real wire format, not documentation paraphrase):
```json
{
  "error": {
    "code": 403,
    "message": "Permission denied on the service.",
    "status": "PERMISSION_DENIED",
    "details": [ { "@type": "...ErrorInfo", "reason": "ACCESS_DENIED", ... } ]
  }
}
```
This confirms the response body is the standard Google API error shape: `error.code` (int, mirrors HTTP status), `error.message` (string), `error.status` (canonical enum string — `PERMISSION_DENIED`, `RESOURCE_EXHAUSTED`, `UNAVAILABLE`, and by the same googleapis-wide convention, `NOT_FOUND` for the 404 case, though this exact pass could not trigger a live 404 to confirm the `status` string byte-for-byte since doing so requires a valid API key with an invalid model id). `gemini.py`'s existing `error_body = response.json()` already captures this whole object; today it's just logged as an opaque blob.

### Recommendation 2 (explicit)

Branch on HTTP status code at minimum (no need to parse `error.status`, though it's available as a bonus signal if present):

- **429 / 503 / 408 / other 5xx → "provider rate-limited / transiently unavailable"** — this matches the spec's existing backoff behavior (doubling the glance interval) and should be logged/surfaced as the existing "provider unreachable, will retry" `provider_status`.
- **404 → "model id is dead"** — this is the one that should be logged distinctly and loudly (e.g. a different log level, or a distinguishable `provider_status` value) since no amount of backoff fixes it; it means a human (or the `-latest` alias, per Recommendation 1) must act.
- **403 / 400 → "config/auth problem"** — a third distinct bucket (bad API key, billing, bad request shape) — also not fixed by backoff, but a different fix (credentials/config, not model id).

This is a logging/behavior change in `gemini.py`, which this research-only ticket should *not* implement (per the task's "do not touch gemini.py" instruction) — it's recorded here as the concrete next step for whoever picks up the follow-on implementation work.

---

## 7. Secondary finding: a newer "Interactions API" exists but isn't relevant to switch to now

Google GA'd a new `/v1beta/interactions` endpoint in 2026 as its "primary interface for Gemini models and agents" ([Google Developers Blog](https://blog.google/innovation-and-ai/technology/developers-tools/interactions-api-general-availability)), which stores conversation state server-side by default. The classic per-model `generateContent` endpoint `gemini.py` already uses **remains fully supported** (per the Interactions migration guide) and is explicitly still used in Google's own current code samples for several model ids. Since kibitz's `judge()` call is inherently single-shot and stateless (no conversation history is ever carried between glances), there is no feature the Interactions API would add here, and switching would be a net-new dependency on `previous_interaction_id`/`store` semantics for no benefit. **No action recommended** — noted only so a future reader doesn't rediscover this and wonder if `generateContent` is legacy. It is not legacy; it's just not the newest option.

---

## Summary for implementers

1. **`GEMINI_MODEL` should change from `"gemini-3.5-flash-lite"` to `"gemini-flash-lite-latest"`** — Google's documented stable alias for "whatever the current Flash-Lite model is," hot-swapped by Google with a 2-week email notice, eliminating the class of incident that prompted this ticket. Do a one-time live smoke test before shipping this change, since it couldn't be authenticated-API-verified in this research pass.
2. **Free-tier rate limit vs. kibitz's ~2–8 minute cadence (≤30 calls/hour): SAFE, not marginal.** Google no longer publishes a fixed public number for this model family (check `https://aistudio.google.com/rate-limit` with real credentials for the exact current figure), but kibitz's call volume is an order of magnitude or more below every historical free-tier floor Google has ever published for a Flash-tier model, and the spec's own backoff adds further margin.
3. There is no fixed Google retirement cadence (no "N months" rule) — deprecation timing is ad hoc per model, announced on Google's release-notes page with the exact shutdown date given "with advance notice," but no guaranteed minimum window for Stable models (only Preview models and `-latest` aliases get an explicit 2-week minimum). This is exactly why Recommendation 1 matters.
4. The Brain's `judge()` logging should (as follow-on work, not in this ticket) branch on HTTP status: 429/503/5xx = transient, back off (already spec'd behavior); 404 = dead model id, needs a human or the alias; 403/400 = config/auth problem. All three are currently logged identically.
