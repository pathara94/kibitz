import base64

import pytest

from kibitz_brain.orchestrator import JudgeResult
from kibitz_brain.providers.gemini import GeminiFlashProvider, MissingAPIKeyError, parse_judge_response


def _response_body(text):
    return {"candidates": [{"content": {"parts": [{"text": text}]}}]}


def test_parses_an_acknowledgement_response_into_that_outcome_and_its_text():
    body = _response_body('{"outcome": "ACKNOWLEDGEMENT", "text": "nice work"}')

    assert parse_judge_response(body) == JudgeResult("acknowledgement", "nice work")


def test_parses_a_silence_response_into_that_outcome():
    body = _response_body('{"outcome": "SILENCE", "text": ""}')

    assert parse_judge_response(body) == JudgeResult("silence", "")


def test_parses_an_advice_response_into_that_outcome_and_its_text():
    body = _response_body('{"outcome": "ADVICE", "text": "try memoizing this"}')

    assert parse_judge_response(body) == JudgeResult("advice", "try memoizing this")


def test_parses_a_question_response_into_that_outcome_and_its_text():
    body = _response_body('{"outcome": "QUESTION", "text": "what is the time complexity?"}')

    assert parse_judge_response(body) == JudgeResult("question", "what is the time complexity?")


def test_a_response_with_no_candidates_fails_safely_into_silence():
    body = {"candidates": []}

    assert parse_judge_response(body) == JudgeResult("silence", "")


def test_a_response_missing_the_candidates_key_fails_safely_into_silence():
    body = {}

    assert parse_judge_response(body) == JudgeResult("silence", "")


def test_a_text_part_that_is_not_json_fails_safely_into_silence():
    body = _response_body("sure, here's my take: looks good!")

    assert parse_judge_response(body) == JudgeResult("silence", "")


def test_a_json_text_part_with_an_unrecognized_outcome_value_fails_safely_into_silence():
    body = _response_body('{"outcome": "MAYBE", "text": "unsure"}')

    assert parse_judge_response(body) == JudgeResult("silence", "")


def test_a_json_text_part_missing_the_outcome_key_fails_safely_into_silence():
    body = _response_body('{"text": "no outcome field here"}')

    assert parse_judge_response(body) == JudgeResult("silence", "")


def test_a_non_dict_body_fails_safely_into_silence():
    assert parse_judge_response(None) == JudgeResult("silence", "")
    assert parse_judge_response("not a dict") == JudgeResult("silence", "")


def test_a_json_text_part_wrapped_in_a_markdown_code_fence_still_parses():
    body = _response_body('```json\n{"outcome": "ADVICE", "text": "use a hash map"}\n```')

    assert parse_judge_response(body) == JudgeResult("advice", "use a hash map")


def test_constructing_the_provider_without_an_api_key_raises_clearly(monkeypatch):
    monkeypatch.delenv("GEMINI_API_KEY", raising=False)

    with pytest.raises(MissingAPIKeyError):
        GeminiFlashProvider(http_post=lambda url, json, headers: None)


class FakeHttpResponse:
    def __init__(self, status_code, body):
        self.status_code = status_code
        self._body = body

    def json(self):
        return self._body


class FakeHttpPost:
    def __init__(self, response=None, exception=None):
        self._response = response
        self._exception = exception
        self.calls = []

    def __call__(self, url, json, headers):
        self.calls.append({"url": url, "json": json, "headers": headers})
        if self._exception is not None:
            raise self._exception
        return self._response


def test_judge_parses_a_successful_response_into_the_matching_outcome_and_its_text():
    canned_body = _response_body('{"outcome": "QUESTION", "text": "what approach are you taking?"}')
    http_post = FakeHttpPost(response=FakeHttpResponse(200, canned_body))
    provider = GeminiFlashProvider(http_post=http_post, api_key="test-key")

    result = provider.judge(image=b"fake-png-bytes")

    assert result == JudgeResult("question", "what approach are you taking?")
    assert len(http_post.calls) == 1


def test_judge_sends_the_image_base64_encoded_and_the_api_key_in_headers():
    canned_body = _response_body('{"outcome": "SILENCE", "text": ""}')
    http_post = FakeHttpPost(response=FakeHttpResponse(200, canned_body))
    provider = GeminiFlashProvider(http_post=http_post, api_key="test-key")

    provider.judge(image=b"fake-png-bytes")

    call = http_post.calls[0]
    assert call["headers"]["x-goog-api-key"] == "test-key"
    parts = call["json"]["contents"][0]["parts"]
    image_part = next(p for p in parts if "inline_data" in p)
    assert base64.b64decode(image_part["inline_data"]["data"]) == b"fake-png-bytes"


def test_a_network_error_fails_safely_into_silence_without_raising():
    http_post = FakeHttpPost(exception=ConnectionError("network unreachable"))
    provider = GeminiFlashProvider(http_post=http_post, api_key="test-key")

    result = provider.judge(image=b"fake-png-bytes")

    assert result == JudgeResult("silence", "")


def test_a_rate_limit_429_response_fails_safely_into_silence_without_raising():
    http_post = FakeHttpPost(response=FakeHttpResponse(429, {"error": "rate limited"}))
    provider = GeminiFlashProvider(http_post=http_post, api_key="test-key")

    result = provider.judge(image=b"fake-png-bytes")

    assert result == JudgeResult("silence", "")


def test_a_server_error_response_fails_safely_into_silence_without_raising():
    http_post = FakeHttpPost(response=FakeHttpResponse(500, {"error": "internal"}))
    provider = GeminiFlashProvider(http_post=http_post, api_key="test-key")

    result = provider.judge(image=b"fake-png-bytes")

    assert result == JudgeResult("silence", "")


def _prompt_text(call):
    parts = call["json"]["contents"][0]["parts"]
    return next(p["text"] for p in parts if "text" in p)


def test_judge_includes_a_tally_hint_when_advice_and_question_counts_differ():
    canned_body = _response_body('{"outcome": "SILENCE", "text": ""}')
    http_post = FakeHttpPost(response=FakeHttpResponse(200, canned_body))
    provider = GeminiFlashProvider(http_post=http_post, api_key="test-key")

    provider.judge(image=b"fake-png-bytes", advice_count=1, question_count=5)

    prompt = _prompt_text(http_post.calls[0])
    assert "1 ADVICE and 5 QUESTION" in prompt
    assert "lean toward ADVICE" in prompt


def test_judge_omits_the_tally_hint_when_counts_are_equal():
    canned_body = _response_body('{"outcome": "SILENCE", "text": ""}')
    http_post = FakeHttpPost(response=FakeHttpResponse(200, canned_body))
    provider = GeminiFlashProvider(http_post=http_post, api_key="test-key")

    provider.judge(image=b"fake-png-bytes", advice_count=3, question_count=3)

    prompt = _prompt_text(http_post.calls[0])
    assert "lean toward" not in prompt


# --- Ticket #26: respond() ---


def test_respond_parses_a_successful_response_into_the_matching_outcome_and_its_text():
    canned_body = _response_body('{"outcome": "ADVICE", "text": "try a two-pointer approach"}')
    http_post = FakeHttpPost(response=FakeHttpResponse(200, canned_body))
    provider = GeminiFlashProvider(http_post=http_post, api_key="test-key")

    result = provider.respond(image=b"fake-png-bytes", transcript="what should I do here?")

    assert result == JudgeResult("advice", "try a two-pointer approach")


def test_respond_includes_the_transcript_in_the_prompt_sent_to_gemini():
    canned_body = _response_body('{"outcome": "ACKNOWLEDGEMENT", "text": "nice work so far"}')
    http_post = FakeHttpPost(response=FakeHttpResponse(200, canned_body))
    provider = GeminiFlashProvider(http_post=http_post, api_key="test-key")

    provider.respond(image=b"fake-png-bytes", transcript="am I on the right track?")

    prompt = _prompt_text(http_post.calls[0])
    assert "am I on the right track?" in prompt
    assert "SILENCE" in prompt  # the prompt explicitly forbids it, not that it's absent as a word


def test_respond_sends_the_image_base64_encoded_and_the_api_key_in_headers():
    canned_body = _response_body('{"outcome": "ACKNOWLEDGEMENT", "text": "nice"}')
    http_post = FakeHttpPost(response=FakeHttpResponse(200, canned_body))
    provider = GeminiFlashProvider(http_post=http_post, api_key="test-key")

    provider.respond(image=b"fake-png-bytes", transcript="hello?")

    call = http_post.calls[0]
    assert call["headers"]["x-goog-api-key"] == "test-key"
    parts = call["json"]["contents"][0]["parts"]
    image_part = next(p for p in parts if "inline_data" in p)
    assert base64.b64decode(image_part["inline_data"]["data"]) == b"fake-png-bytes"


def test_respond_includes_a_tally_hint_when_counts_differ():
    canned_body = _response_body('{"outcome": "ACKNOWLEDGEMENT", "text": "nice"}')
    http_post = FakeHttpPost(response=FakeHttpResponse(200, canned_body))
    provider = GeminiFlashProvider(http_post=http_post, api_key="test-key")

    provider.respond(image=b"fake-png-bytes", transcript="hello?", advice_count=4, question_count=1)

    prompt = _prompt_text(http_post.calls[0])
    assert "lean toward QUESTION" in prompt


def test_a_network_error_during_respond_fails_safely_into_silence_without_raising():
    http_post = FakeHttpPost(exception=ConnectionError("network unreachable"))
    provider = GeminiFlashProvider(http_post=http_post, api_key="test-key")

    result = provider.respond(image=b"fake-png-bytes", transcript="hello?")

    assert result == JudgeResult("silence", "")


def test_a_rate_limit_429_response_during_respond_fails_safely_into_silence_without_raising():
    http_post = FakeHttpPost(response=FakeHttpResponse(429, {"error": "rate limited"}))
    provider = GeminiFlashProvider(http_post=http_post, api_key="test-key")

    result = provider.respond(image=b"fake-png-bytes", transcript="hello?")

    assert result == JudgeResult("silence", "")


# --- Ticket #19: check_in() ---


def test_check_in_parses_a_successful_response_into_acknowledgement_and_its_text():
    canned_body = _response_body('{"outcome": "ACKNOWLEDGEMENT", "text": "keep going"}')
    http_post = FakeHttpPost(response=FakeHttpResponse(200, canned_body))
    provider = GeminiFlashProvider(http_post=http_post, api_key="test-key")

    result = provider.check_in(image=b"fake-png-bytes")

    assert result == JudgeResult("acknowledgement", "keep going")


def test_check_in_sends_the_image_base64_encoded_and_the_api_key_in_headers():
    canned_body = _response_body('{"outcome": "ACKNOWLEDGEMENT", "text": "keep going"}')
    http_post = FakeHttpPost(response=FakeHttpResponse(200, canned_body))
    provider = GeminiFlashProvider(http_post=http_post, api_key="test-key")

    provider.check_in(image=b"fake-png-bytes")

    call = http_post.calls[0]
    assert call["headers"]["x-goog-api-key"] == "test-key"
    parts = call["json"]["contents"][0]["parts"]
    image_part = next(p for p in parts if "inline_data" in p)
    assert base64.b64decode(image_part["inline_data"]["data"]) == b"fake-png-bytes"


def test_a_network_error_during_check_in_fails_safely_into_silence_without_raising():
    http_post = FakeHttpPost(exception=ConnectionError("network unreachable"))
    provider = GeminiFlashProvider(http_post=http_post, api_key="test-key")

    result = provider.check_in(image=b"fake-png-bytes")

    assert result == JudgeResult("silence", "")


def test_a_rate_limit_429_response_during_check_in_fails_safely_into_silence_without_raising():
    http_post = FakeHttpPost(response=FakeHttpResponse(429, {"error": "rate limited"}))
    provider = GeminiFlashProvider(http_post=http_post, api_key="test-key")

    result = provider.check_in(image=b"fake-png-bytes")

    assert result == JudgeResult("silence", "")
