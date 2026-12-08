"""Локальный OpenAI-совместимый сервер для runtime-проверки Generation Harness.

Не является моделью и не претендует на генерацию: он возвращает
детерминированные карточки, чтобы проверить на РЕАЛЬНОМ Android-устройстве
транспорт, схему A8.4, цикл количества, каталог изображений и разрешение
image_id. Запуск: `python fake_llm_server.py` (порт 8787).
"""
from __future__ import annotations

import json
import os
import re
import threading
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(os.environ.get("FAKE_LLM_PORT", "8787"))
CARDS_PER_REQUEST = int(os.environ.get("FAKE_CARDS_PER_REQUEST", "10"))
LOG_PATH = os.path.join(os.path.dirname(__file__), "fake_llm_requests.log")
FIXED_EXCERPT = os.environ.get("FAKE_EXCERPT")
_lock = threading.Lock()
_sequence = 0


def _message_text(body: dict) -> str:
    texts: list[str] = []
    for message in body.get("messages", []):
        content = message.get("content")
        if isinstance(content, str):
            texts.append(content)
        elif isinstance(content, list):
            for part in content:
                if isinstance(part, dict) and isinstance(part.get("text"), str):
                    texts.append(part["text"])
    return "\n".join(texts)


def _requested_cards(body: dict) -> int:
    joined = _message_text(body)
    match = re.search(r"<cards>\s*(\d+)", joined)
    if not match:
        match = re.search(r"<cards>\s*(\d+)", json.dumps(body, ensure_ascii=False))
    if not match:
        return 1
    return max(1, min(int(match.group(1)), 200))


def _materials_excerpt(body: dict) -> str | None:
    texts: list[str] = []
    for message in body.get("messages", []):
        content = message.get("content")
        if isinstance(content, str):
            texts.append(content)
    joined = "\n".join(texts)
    match = re.search(r"<materials>([\s\S]*?)</materials>", joined)
    if not match or not match.group(1).strip():
        return None
    if FIXED_EXCERPT:
        return FIXED_EXCERPT
    candidates: list[str] = []
    for line in match.group(1).splitlines():
        candidate = line.strip()
        if candidate.startswith("#") or candidate.startswith("Файл:"):
            continue
        if len(candidate) >= 40:
            candidates.append(candidate)
    # Самая длинная строка — тело юнита; заголовок «Лабораторная работа»
    # может не входить в unit.text, и provenance отклонит такую цитату.
    return max(candidates, key=len) if candidates else None


def _make_cards(
    count: int, include_image: bool, excerpt: str | None = None
) -> list[dict]:
    global _sequence
    cards: list[dict] = []
    with _lock:
        for _ in range(count):
            _sequence += 1
            seq = _sequence
            card: dict = {
                "front": (
                    "Какое физическое явление описывает электромагнитная "
                    f"индукция? Вариант {seq}."
                ),
                "back": (
                    "Электромагнитная индукция — возникновение электрического "
                    "тока при изменении магнитного потока. "
                    f"Вариант {seq}."
                ),
                "card_type": "basic",
            }
            if excerpt:
                card["source_excerpt"] = excerpt
            if include_image:
                card["question_image_ids"] = ["img1"]
            cards.append(card)
    return cards


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def _send(self, code: int, payload: dict) -> None:
        data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self) -> None:  # noqa: N802
        if self.path.endswith("/models"):
            self._send(
                200,
                {
                    "object": "list",
                    "data": [
                        {"id": "fake-model", "object": "model", "owned_by": "tezo"}
                    ],
                },
            )
            return
        self._send(404, {"error": {"message": "not found"}})

    def do_POST(self) -> None:  # noqa: N802
        length = int(self.headers.get("Content-Length", "0"))
        raw = self.rfile.read(length) if length else b"{}"
        try:
            body = json.loads(raw.decode("utf-8"))
        except Exception:
            body = {}
        if not self.path.endswith("/chat/completions"):
            self._send(404, {"error": {"message": "not found"}})
            return
        try:
            with open(os.path.join(os.path.dirname(__file__), "last_request.json"), "w", encoding="utf-8") as dump:
                json.dump(body, dump, ensure_ascii=False)
        except Exception:
            pass
        requested = _requested_cards(body)
        served = min(requested, CARDS_PER_REQUEST)
        joined = _message_text(body)
        # img1 есть в примере системного промпта; настоящий каталог — строка
        # "img1 | файл | подпись | контекст" внутри <images>.
        # В системном промпте есть пустой пример <images></images>; нужен
        # ЛЮБОЙ блок каталога, где есть строка img1.
        image_blocks = re.findall(r"<images>([\s\S]*?)</images>", joined)
        include_image = any(
            re.search(r"(?m)^\s*img1\s*\|", block) for block in image_blocks
        )
        excerpt = _materials_excerpt(body)
        cards = _make_cards(served, include_image, excerpt)
        content = json.dumps({"cards": cards}, ensure_ascii=False)
        with _lock:
            with open(LOG_PATH, "a", encoding="utf-8") as log:
                log.write(
                    f"{datetime.now().isoformat()} requested={requested} "
                    f"served={served} image={include_image} "
                    f"excerpt={excerpt!r} model={body.get('model')}\n"
                )
        print(
            f"requested={requested} served={served} image={include_image}",
            flush=True,
        )
        self._send(
            200,
            {
                "id": "chatcmpl-fake",
                "object": "chat.completion",
                "created": 0,
                "model": body.get("model", "fake-model"),
                "choices": [
                    {
                        "index": 0,
                        "message": {"role": "assistant", "content": content},
                        "finish_reason": "stop",
                    }
                ],
                "usage": {
                    "prompt_tokens": 100,
                    "completion_tokens": 100,
                    "total_tokens": 200,
                },
            },
        )

    def log_message(self, *args: object) -> None:
        return


if __name__ == "__main__":
    with open(LOG_PATH, "w", encoding="utf-8") as log:
        log.write(f"# fake llm server started {datetime.now().isoformat()}\n")
    server = ThreadingHTTPServer(("0.0.0.0", PORT), Handler)
    print(f"fake OpenAI-compatible server on 0.0.0.0:{PORT}", flush=True)
    server.serve_forever()
