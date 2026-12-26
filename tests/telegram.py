"""A pretend Telegram, so the bot can be tested without internet."""

import http.server, json, threading, time, urllib.parse

TOKEN = "GOOD:token"


class Telegram:
    def __init__(s):
        s.queue, s.sent, s.n, s.message = [], [], 100, 900
        me = s

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(h):
                path, _, query = h.path.partition("?")
                f = dict(urllib.parse.parse_qsl(query, keep_blank_values=True))
                out = me.answer(path.split("/")[-1], f) if f"/bot{TOKEN}/" in path else None
                h.send_response(200 if out else 400)
                h.end_headers()
                h.wfile.write(json.dumps(out).encode() if out else b"")

            def log_message(h, *a):
                pass

        s.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        s.url = "http://127.0.0.1:%d" % s.server.server_port
        threading.Thread(target=s.server.serve_forever, daemon=True).start()

    def answer(s, method, f):
        if method == "getUpdates":
            end = time.time() + min(2, int(f["timeout"]))
            s.queue = [u for u in s.queue if u["update_id"] >= int(f.get("offset") or 0)]
            while not s.queue and time.time() < end:
                time.sleep(0.03)
            return {"ok": True, "result": s.queue[:1]}
        if method == "answerCallbackQuery":
            return None if f["callback_query_id"] == "old" else {"ok": True, "result": True}
        s.message += 1
        if method != "setMyCommands":
            s.sent.append(
                (
                    method,
                    int(f.get("message_id", s.message)),
                    f["text"],
                    [
                        [(b["text"], b["callback_data"]) for b in row]
                        for row in json.loads(f.get("reply_markup", '{"inline_keyboard":[]}'))[
                            "inline_keyboard"
                        ]
                    ],
                )
            )
        return {"ok": True, "result": {"message_id": s.message}}

    def push(s, **update):
        s.n += 1
        s.queue.append({"update_id": s.n, **update})

    def stop(s):
        s.server.shutdown()
        s.server.server_close()
