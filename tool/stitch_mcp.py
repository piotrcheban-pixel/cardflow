#!/usr/bin/env python3
"""Minimal Google Stitch MCP client for bulk screen updates.

Reads the API key from ~/.dsh/.credentials.yaml at runtime; never prints it.
Used only to upload the locally designed REDESIGN-07 HTML/screenshots into the
existing Stitch project (the MCP server is the same endpoint DSH exposes).
"""
from __future__ import annotations

import json
import os
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

URL = "https://stitch.googleapis.com/mcp"


def api_key() -> str:
    text = (Path(os.path.expanduser("~")) / ".dsh" / ".credentials.yaml").read_text(
        encoding="utf-8"
    )
    match = re.search(r'STITCH_API_KEY:\s*"([^"]+)"', text)
    if not match:
        raise SystemExit("STITCH_API_KEY not found")
    return match.group(1)


class Mcp:
    def __init__(self) -> None:
        self.key = api_key()
        self.session = None
        self.next_id = 0

    def _post(self, payload: dict) -> tuple[dict | None, dict]:
        data = json.dumps(payload).encode("utf-8")
        headers = {
            "Content-Type": "application/json",
            "Accept": "application/json, text/event-stream",
            "X-Goog-Api-Key": self.key,
        }
        if self.session:
            headers["Mcp-Session-Id"] = self.session
        req = urllib.request.Request(URL, data=data, headers=headers, method="POST")
        try:
            response = urllib.request.urlopen(req, timeout=1800)
        except urllib.error.HTTPError as exc:
            detail = exc.read().decode("utf-8", "replace")[:1000]
            raise RuntimeError(f"HTTP {exc.code}: {detail}") from exc
        with response:
            headers_out = {k.lower(): v for k, v in response.headers.items()}
            if "mcp-session-id" in headers_out:
                self.session = headers_out["mcp-session-id"]
            ctype = headers_out.get("content-type", "")
            if "text/event-stream" in ctype:
                for _ in range(5000):
                    raw = response.readline()
                    if not raw:
                        raise RuntimeError("SSE closed without a data event")
                    line = raw.decode("utf-8", "replace").strip()
                    if line.startswith("data:"):
                        return json.loads(line[5:].strip()), headers_out
                raise RuntimeError("SSE without data")
            body = response.read().decode("utf-8")
            if not body.strip():
                return None, headers_out
            return json.loads(body), headers_out

    def initialize(self) -> None:
        self.next_id += 1
        result, _ = self._post(
            {
                "jsonrpc": "2.0",
                "id": self.next_id,
                "method": "initialize",
                "params": {
                    "protocolVersion": "2024-11-05",
                    "capabilities": {},
                    "clientInfo": {"name": "tezo-redesign", "version": "1.0"},
                },
            }
        )
        if result is None or "error" in result:
            raise RuntimeError(f"initialize failed: {result}")
        self._post(
            {
                "jsonrpc": "2.0",
                "method": "notifications/initialized",
                "params": {},
            }
        )

    def tools(self) -> list[dict]:
        self.next_id += 1
        result, _ = self._post(
            {
                "jsonrpc": "2.0",
                "id": self.next_id,
                "method": "tools/list",
                "params": {},
            }
        )
        if result is None or "error" in result:
            raise RuntimeError(f"tools/list failed: {result}")
        return result["result"]["tools"]

    def call(self, name: str, arguments: dict) -> dict:
        self.next_id += 1
        result, _ = self._post(
            {
                "jsonrpc": "2.0",
                "id": self.next_id,
                "method": "tools/call",
                "params": {"name": name, "arguments": arguments},
            }
        )
        if result is None:
            raise RuntimeError("empty MCP response")
        if "error" in result:
            raise RuntimeError(f"{name} failed: {result['error']}")
        return result["result"]


if __name__ == "__main__":
    mcp = Mcp()
    mcp.initialize()
    tools = mcp.tools()
    print("tools:", len(tools))
    for tool in tools:
        print(tool["name"])
