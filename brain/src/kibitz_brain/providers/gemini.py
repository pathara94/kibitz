"""GeminiFlashProvider: the real VisionProvider adapter behind JudgeLoop's
`provider.judge(image) -> outcome` port (see orchestrator.py), sending a
screenshot and a judging prompt to Gemini Flash's free tier and parsing the
response into the four-outcome Judge taxonomy (per GLOSSARY.md /
kibitz-v0-spec.md): "silence", "acknowledgement", "advice", "question".

Prompt/response contract (ticket #7's design choice, documented here since
it's non-obvious): the prompt (JUDGE_PROMPT, below) instructs Gemini to
reply with exactly one raw JSON object of the shape
    {"outcome": "SILENCE" | "ACKNOWLEDGEMENT" | "ADVICE" | "QUESTION", "text": "<string>"}
A JSON object (rather than a bare keyword) was chosen so a later ticket can
carry the "text" field through to the Shell's `speak` message without a
second model call; as of ticket #8, both "outcome" and "text" are consumed
by `judge()`, which returns a `kibitz_brain.orchestrator.JudgeResult(outcome,
text)` - the shape `JudgeLoop.on_glance` expects (see orchestrator.py).
`parse_judge_response` tolerates a markdown code fence around the JSON
(Gemini sometimes adds one despite the prompt) and fails safely into
`JudgeResult("silence", "")` for anything else unparseable or unrecognized -
never raising - per the acceptance criteria.

HTTP: the real call (`_http_post_via_urllib`) is hand-rolled on top of the
standard library (`urllib.request`) rather than a third-party HTTP/SDK
dependency, per ADR 0002 and kibitz-v0-spec.md's "Provider interface"
Alternatives Considered entry (hand-rolled vs. a multi-provider SDK,
rejected "to avoid a dependency for what is three REST calls"). It is
injected as `http_post` precisely so `judge()` can be tested without a real
network call or API key (see brain/tests/test_gemini_provider.py); the
default argument is the real stdlib implementation, so production code can
construct `GeminiFlashProvider()` with zero extra wiring once GEMINI_API_KEY
is set in the environment.
"""

import base64
import json
import logging
import os
import re
import urllib.error
import urllib.request

from kibitz_brain.orchestrator import SILENCE, JudgeResult

logger = logging.getLogger(__name__)

# NOTE: GEMINI_MODEL is Google's documented stable "-latest" alias (see
# docs/research/gemini-api.md and the Sep 2025 Google Developers Blog post
# introducing gemini-flash-lite-latest), not a dated model id. Google itself
# hot-swaps what this alias points at as the Flash-Lite lineage advances,
# with a 2-week email notice before any change -- no human needs to notice a
# dated id has retired and manually update this constant (contrast with the
# prior dated id, gemini-3.5-flash-lite, which could silently 404 the way
# gemini-2.5-flash did with zero advance warning). Per Google's own docs,
# rate limits/cost/features "may fluctuate between releases" behind this
# alias with no code-visible signal -- accepted tradeoff, since judge()'s
# fail-safe design degrades anything unparseable/unrecognized to
# JudgeResult("silence", ""), never raising.
GEMINI_MODEL = "gemini-flash-lite-latest"
GEMINI_API_URL = f"https://generativelanguage.googleapis.com/v1beta/models/{GEMINI_MODEL}:generateContent"

# See the module docstring above for the full prompt/response contract.
JUDGE_PROMPT_TEMPLATE = """You are kibitz, a screen-watching AI mentor. You are shown one \
screenshot of the user's currently focused, allowlisted app or site (a "glance"). \
Decide whether this moment is worth a single, brief spoken comment.

Respond with exactly one raw JSON object and nothing else - no markdown, no \
explanation outside the JSON - matching this shape:

{{"outcome": "SILENCE" | "ACKNOWLEDGEMENT" | "ADVICE" | "QUESTION", "text": "<string>"}}

- SILENCE: nothing worth commenting on right now (the expected majority case). \
"text" should be an empty string.
- ACKNOWLEDGEMENT: a brief, encouraging acknowledgement with no question attached.
- ADVICE: a single piece of unprompted advice or a solution.
- QUESTION: exactly one short Socratic question to prompt the user's thinking.

Pick exactly one outcome. Never include more than one spoken thought in "text".{tally_hint}"""

# Ticket #26: the deliberate-reply counterpart to JUDGE_PROMPT_TEMPLATE, used
# by `respond()` when the user has explicitly spoken to kibitz (double-tap/
# long-press Fn) and is waiting for an answer -- unlike a glance, where
# staying quiet is the expected majority outcome, silence here would just
# reproduce the "I said something and got nothing back" disappointment that
# motivated this feature. ACKNOWLEDGEMENT is instructed to carry a real,
# varied phrase (never empty) precisely so it can stand in for "nothing
# substantive to add" without ever leaving `text` blank -- `JudgeLoop.
# on_voice_query` relies on a genuine success never coming back as SILENCE
# (see orchestrator.py's VOICE_QUERY_ERROR_FALLBACK_TEXT doc comment).
RESPOND_PROMPT_TEMPLATE = """You are kibitz, a screen-watching AI mentor. The user just \
spoke to you directly while looking at the attached screenshot of their currently \
focused, allowlisted app or site. What they said (a speech-to-text transcript, so it \
may contain minor transcription errors):

"{transcript}"

Respond with exactly one raw JSON object and nothing else - no markdown, no \
explanation outside the JSON - matching this shape:

{{"outcome": "ACKNOWLEDGEMENT" | "ADVICE" | "QUESTION", "text": "<string>"}}

- ACKNOWLEDGEMENT: use this when there isn't anything substantive to add in response \
to what they said - but "text" must still contain a brief, varied, encouraging phrase \
(e.g. "Keep going", "You're on the right track") - never an empty string.
- ADVICE: a direct answer, solution, or concrete suggestion responding to what they said.
- QUESTION: exactly one short Socratic question in response, if that's more useful \
than a direct answer right now.

Never respond with SILENCE - the user spoke to you directly and is waiting for some \
reply, even if it's just a brief acknowledgement. Pick exactly one outcome. Never \
include more than one spoken thought in "text".{tally_hint}"""


def _tally_hint(advice_count: int, question_count: int) -> str:
    """A short steering-hint block appended to both prompts above (ticket
    #26), so the model doesn't drift toward defaulting to only one of
    ADVICE/QUESTION across a session. Empty once the two are equal (fresh
    connection, or already balanced) -- no hint is injected when there's
    nothing to correct for.
    """
    if advice_count == question_count:
        return ""
    leaning = "ADVICE" if advice_count < question_count else "QUESTION"
    return (
        f"\n\nSo far this session: {advice_count} ADVICE and {question_count} QUESTION outcomes. "
        f"If you'd otherwise pick either ADVICE or QUESTION with no strong reason to prefer one, "
        f"lean toward {leaning} to balance the proportion between them."
    )


# Ticket #19: the ambient-filler counterpart to JUDGE_PROMPT_TEMPLATE/
# RESPOND_PROMPT_TEMPLATE, used by `check_in()` for both the automatic,
# throttled ambient filler (when a glance would otherwise be true silence)
# and the on-demand double-tap/long-press-Fn-with-no-speech trigger. Unlike
# the other two prompts, there's no tally hint (this never returns ADVICE/
# QUESTION by design -- it's filler, not a real judged comment, so it
# can't unbalance the tally) and no per-call formatting at all, so it's a
# plain string constant, not a `.format()` template. Static/trigger-agnostic
# wording on purpose: the same prompt serves a passive ambient moment and a
# deliberate button press equally well, since both just want a brief,
# varied, encouraging phrase back.
CHECK_IN_PROMPT = """You are kibitz, a screen-watching AI mentor. You are shown one \
screenshot of the user's currently focused, allowlisted app or site. This is a quick \
ambient check-in, not a judged comment on anything specific - just a brief, varied, \
encouraging phrase to let the user know you're there and paying attention, loosely \
informed by what's visible on screen if anything stands out, or purely generic \
encouragement otherwise.

Respond with exactly one raw JSON object and nothing else - no markdown, no explanation \
outside the JSON - matching this shape:

{"outcome": "ACKNOWLEDGEMENT", "text": "<string>"}

"text" must be a short, varied, encouraging phrase (e.g. "Keep going", "Looking good so \
far", "Still with you") - never an empty string, and never more than one spoken thought."""


class MissingAPIKeyError(RuntimeError):
    """Raised at construction time when GEMINI_API_KEY is not set.

    Fails loudly and immediately, per ticket #7 - never silently, and never
    deferred to the first `judge()` call where it could surprise JudgeLoop.
    """


_VALID_OUTCOMES = {"silence", "acknowledgement", "advice", "question"}

# Gemini sometimes wraps its JSON reply in a markdown code fence (```json ... ```)
# even when the prompt asks for raw JSON; strip that before parsing.
_CODE_FENCE_RE = re.compile(r"^```(?:json)?\s*(.*?)\s*```$", re.DOTALL)


def parse_judge_response(body: dict) -> JudgeResult:
    """Parse a raw Gemini `generateContent` response body into a
    `JudgeResult` (outcome + spoken text), per GLOSSARY.md / kibitz-v0-spec.md's
    four-outcome Judge taxonomy.

    See the module docstring for the exact prompt/response contract. Any
    response that doesn't match the contract fails safely into
    `JudgeResult("silence", "")` rather than raising, per ticket #7's
    acceptance criteria (extended to the full result shape by ticket #8).
    """
    try:
        text = body["candidates"][0]["content"]["parts"][0]["text"]
        fence_match = _CODE_FENCE_RE.match(text.strip())
        if fence_match:
            text = fence_match.group(1)
        payload = json.loads(text)
        outcome = payload["outcome"].lower()
        spoken_text = payload.get("text", "")
    except (KeyError, IndexError, TypeError, ValueError, AttributeError):
        return JudgeResult(SILENCE, "")
    if outcome not in _VALID_OUTCOMES:
        return JudgeResult(SILENCE, "")
    if not isinstance(spoken_text, str):
        spoken_text = ""
    return JudgeResult(outcome, spoken_text)


DEFAULT_HTTP_TIMEOUT_SECONDS = 10.0


class _UrllibJSONResponse:
    """Wraps a real urllib response/error to match the `http_post` seam's
    expected response shape: `.status_code` and `.json()` (see FakeHttpResponse
    in brain/tests/test_gemini_provider.py).
    """

    def __init__(self, status_code: int, body_bytes: bytes):
        self.status_code = status_code
        self._body_bytes = body_bytes

    def json(self):
        return json.loads(self._body_bytes.decode("utf-8"))


def _http_post_via_urllib(url, json_body, headers):
    """The real HTTP call, standard-library only (see module docstring for
    why). This is the thin, untestable-without-credentials glue ticket #7
    explicitly allows to go unverified in this sandboxed environment (no
    real GEMINI_API_KEY, no outbound network access): a human with a real
    key can verify it by calling `GeminiFlashProvider().judge(image_bytes)`
    with no code changes.

    A non-2xx HTTP response (e.g. a 429 rate limit) is returned as a normal
    response object, not raised, so `judge()`'s existing status-code check
    handles it uniformly with other non-200 cases. A network-level failure
    (DNS, timeout, connection refused, etc.) propagates as an exception,
    which `judge()` catches and turns into "silence".
    """
    data = json.dumps(json_body).encode("utf-8")
    request = urllib.request.Request(url, data=data, headers=headers, method="POST")
    try:
        with urllib.request.urlopen(request, timeout=DEFAULT_HTTP_TIMEOUT_SECONDS) as http_response:
            return _UrllibJSONResponse(http_response.status, http_response.read())
    except urllib.error.HTTPError as http_error:
        return _UrllibJSONResponse(http_error.code, http_error.read())


class GeminiFlashProvider:
    """A VisionProvider adapter: judges a screenshot via Gemini Flash's free
    tier `generateContent` endpoint, satisfying JudgeLoop's expected
    `provider.judge(image) -> outcome` interface exactly (see orchestrator.py).
    """

    def __init__(self, http_post=_http_post_via_urllib, api_key: str | None = None):
        self._http_post = http_post
        self._api_key = api_key if api_key is not None else os.environ.get("GEMINI_API_KEY")
        if not self._api_key:
            raise MissingAPIKeyError(
                "GEMINI_API_KEY is not set; GeminiFlashProvider cannot be constructed "
                "without an API key. Set the GEMINI_API_KEY environment variable."
            )

    def judge(self, image: bytes, advice_count: int = 0, question_count: int = 0) -> JudgeResult:
        """Judge a screenshot via Gemini Flash, returning the `JudgeResult`
        (outcome + spoken text) JudgeLoop expects (ticket #8). Never raises:
        a network error, a non-200 response (including a 429 rate limit), or
        an unparseable body all fail safely into `JudgeResult("silence", "")`
        rather than crashing the Brain process, per ticket #7's acceptance
        criteria. `advice_count`/`question_count` (ticket #26) are this
        connection's running tally, shared with `respond()`, folded into the
        prompt as a steering hint so neither outcome dominates over a session.
        """
        prompt = JUDGE_PROMPT_TEMPLATE.format(tally_hint=_tally_hint(advice_count, question_count))
        return self._call_gemini(prompt, image, log_prefix="judge")

    def respond(
        self, image: bytes, transcript: str, advice_count: int = 0, question_count: int = 0
    ) -> JudgeResult:
        """Responds to a deliberate voice reply via Gemini Flash (ticket
        #26): unlike `judge()`, this call carries what the user actually
        said, and its prompt (`RESPOND_PROMPT_TEMPLATE`) never asks for
        SILENCE on a real success. Shares `judge()`'s exact fail-safe
        behavior on any provider error -- `JudgeLoop.on_voice_query` is what
        interprets a `SILENCE` result here as "the call itself failed," not
        "nothing to say" (see orchestrator.py).
        """
        prompt = RESPOND_PROMPT_TEMPLATE.format(
            transcript=transcript, tally_hint=_tally_hint(advice_count, question_count)
        )
        return self._call_gemini(prompt, image, log_prefix="respond")

    def check_in(self, image: bytes) -> JudgeResult:
        """A brief ambient check-in via Gemini Flash (ticket #19): used for
        both the automatic, throttled filler (`JudgeLoop.
        _maybe_send_ambient_filler`) and the on-demand double-tap/long-press-
        Fn-with-no-speech trigger (`JudgeLoop.on_check_in_request`). No
        `advice_count`/`question_count` -- `CHECK_IN_PROMPT` only ever asks
        for `ACKNOWLEDGEMENT`, so there's nothing here that could unbalance
        that tally. Shares `judge()`/`respond()`'s exact fail-safe behavior
        on any provider error.
        """
        return self._call_gemini(CHECK_IN_PROMPT, image, log_prefix="check_in")

    def _call_gemini(self, prompt_text: str, image: bytes, log_prefix: str) -> JudgeResult:
        """Shared HTTP-call/parse plumbing behind both `judge()` and
        `respond()` (ticket #26) -- the only difference between the two is
        which prompt text is sent; the request shape, error handling, and
        response parsing are identical.
        """
        body = {
            "contents": [
                {
                    "parts": [
                        {"text": prompt_text},
                        {
                            "inline_data": {
                                "mime_type": "image/png",
                                "data": base64.b64encode(image).decode("ascii"),
                            }
                        },
                    ]
                }
            ]
        }
        headers = {"Content-Type": "application/json", "x-goog-api-key": self._api_key}
        try:
            response = self._http_post(GEMINI_API_URL, body, headers)
        except Exception as exc:
            # Logged distinctly from a genuine model-judged silence (per
            # kibitz-v0-spec.md's Provider quota risk mitigation: "a
            # provider error is tracked distinctly from a judged
            # silence") -- without this, a network failure and "Gemini
            # found nothing worth saying" were indistinguishable from the
            # Brain's log output, which made ticket #7/#8's "never raises"
            # guarantee indistinguishable from a silently broken provider.
            logger.warning("%s: request to Gemini failed: %r", log_prefix, exc)
            return JudgeResult(SILENCE, "")
        if response.status_code != 200:
            try:
                error_body = response.json()
            except Exception:
                error_body = "<unparseable body>"
            logger.warning("%s: Gemini returned HTTP %d: %s", log_prefix, response.status_code, error_body)
            return JudgeResult(SILENCE, "")
        try:
            response_body = response.json()
        except Exception as exc:
            logger.warning("%s: could not parse Gemini response body as JSON: %r", log_prefix, exc)
            return JudgeResult(SILENCE, "")
        return parse_judge_response(response_body)
