"""In-memory AnkiConnect v6 subset for Mineki development and integration tests."""

import argparse
import base64
import hashlib
import json
from urllib.parse import parse_qs, unquote, urlsplit
from http.server import BaseHTTPRequestHandler, HTTPServer

DEFAULT_CATALOG = {
    "decks": {"English": 101, "Japanese": 102, "Thai": 103},
    "noteTypes": {
        "Basic": {"id": 203, "fields": ["Front", "Back"]},
        "Vocabulary": {"id": 201, "fields": ["Word", "Meaning", "Audio", "Recording", "Photo"]},
        "JP Mining": {"id": 202, "fields": ["Expression", "Reading", "Meaning", "Voice"]},
    },
}


class Collection:
    def __init__(self, catalog):
        self.catalog = catalog
        self.notes = {}
        self.media = {}
        self.actions = []
        self.audio_queries = []
        self.fault = None

    def snapshot(self):
        return dict(catalog=self.catalog, notes=self.notes, media=self.media,
                    actions=self.actions, audioQueries=self.audio_queries, fault=self.fault)

    def validate(self, note):
        model = note["modelName"]
        if note["deckName"] not in self.catalog["decks"]:
            return "deck was not found"
        if model not in self.catalog["noteTypes"]:
            return "model was not found"
        fields = self.catalog["noteTypes"][model]["fields"]
        if set(note["fields"]) - set(fields):
            return "unknown field"
        if note["options"] != {"allowDuplicate": False, "duplicateScope": "collection"}:
            return "expected collection duplicate check"
        first = fields[0]
        word = note["fields"].get(first, "").strip()
        if not word:
            return "first field is empty"
        for existing in self.notes.values():
            if existing["modelName"] == model and existing["fields"].get(first, "").strip() == word:
                return "cannot create note because it is a duplicate"
        return None

    def call(self, action, params):
        if action == "version":
            return 6
        if action == "sync":
            return None
        if action == "deckNamesAndIds":
            return self.catalog["decks"]
        if action == "modelNamesAndIds":
            return {name: model["id"] for name, model in self.catalog["noteTypes"].items()}
        if action == "modelFieldNames":
            return self.catalog["noteTypes"][params["modelName"]]["fields"]
        if action == "findNotes":
            query = params["query"]
            if not query.startswith("tag:"):
                raise ValueError("only tag queries are supported")
            return [key for key, note in self.notes.items() if query[4:] in note["tags"]]
        if action == "canAddNotesWithErrorDetail":
            return [dict(canAdd=error is None, error=error)
                    for error in map(self.validate, params["notes"])]
        if action == "storeMediaFile":
            data = base64.b64decode(params["data"], validate=True)
            name = params["filename"]
            self.media[name] = hashlib.sha256(data).hexdigest()
            return name
        if action == "addNote":
            note = params["note"]
            error = self.validate(note)
            if error:
                raise ValueError(error)
            note_id = 1700000000000 + len(self.notes)
            self.notes[note_id] = note
            return note_id
        raise ValueError("unsupported action")


class Handler(BaseHTTPRequestHandler):
    def reply(self, value, status=200):
        body = json.dumps(value, ensure_ascii=False, indent=2).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        url = urlsplit(self.path)
        if self.path == "/":
            body = (b"Other service" if self.server.collection.fault == "wrongService"
                    else b"Local Audio Server v1.0 (mock)")
            self.send_response(200)
            self.send_header("Content-Type", "text/plain; charset=UTF-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        elif url.path == "/" and url.query:
            # Local Audio Server returns desktop loopback URLs even behind a proxy.
            query = parse_qs(url.query)
            db = self.server.collection
            db.audio_queries.append(query)
            if db.fault == "lookup":
                db.fault = None
                self.reply({}, 503)
                return
            paths = {
                "แมว": ["forvo/คนหนึ่ง/แมว.mp3"],
                "食べる": ["nhk16/eat.m4a"],
                "猫 + &": ["jpod/cat.mp3", "nhk16/cat.opus", "nhk16/cat.m4a"],
                "opus": ["forvo/only.opus"],
                "bad": ["forvo/%2e%2e/cat.mp3"],
            }.get(query["term"][0], [])
            host = {"localhost": "localhost", "remote": "localhost.example"}.get(
                db.fault, "127.0.0.1")
            self.reply(dict(type="audioSourceList", audioSources=[
                dict(name="mock", url=f"http://{host}:5050/{path}") for path in paths
            ]))
        elif unquote(url.path) in ("/forvo/คนหนึ่ง/แมว.mp3", "/nhk16/cat.m4a", "/nhk16/eat.m4a"):
            body = b"abc"
            self.send_response(200)
            self.send_header("Content-Type", "audio/mpeg" if url.path.endswith(".mp3") else "audio/mp4")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        elif url.path == "/forvo/redirect.mp3":
            self.send_response(302)
            self.send_header("Location", "/nhk16/cat.m4a")
            self.end_headers()
        elif self.path == "/state":
            self.reply(self.server.collection.snapshot())
        else:
            self.send_error(404)

    def do_POST(self):
        db = self.server.collection
        try:
            request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            if self.path == "/mock":
                # Arm a single failure or simulate an edited desktop catalog.
                if "catalog" in request:
                    db.catalog = request["catalog"]
                db.fault = request.get("fault")
                self.reply({"ok": True})
                return
            if self.path != "/":
                self.send_error(404)
                return
            if request["version"] != 6:
                raise ValueError("expected AnkiConnect version 6")
            if self.server.key and request.get("key") != self.server.key:
                raise ValueError("valid api key must be provided")
            action = request["action"]
            db.actions.append(action)
            if db.fault == action:
                db.fault = None
                self.reply({}, 503)
                return
            result = db.call(action, request.get("params", {}))
            if action == "addNote":
                if db.fault == "afterAdd":
                    # Commit succeeded, but the caller never receives the ID.
                    db.fault = None
                    self.reply({}, 503)
                    return
                if db.fault == "push":
                    db.fault = "sync"
            self.reply(dict(result=result, error=None))
        except (KeyError, ValueError, TypeError) as error:
            self.reply(dict(result=None, error=str(error)))

    def log_message(self, fmt, *args):
        if not self.server.quiet:
            super().log_message(fmt, *args)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=18765, help="0 picks an unused port")
    parser.add_argument("--catalog", type=argparse.FileType("r", encoding="utf-8"))
    parser.add_argument("--key", help="optional dummy API key")
    parser.add_argument("--quiet", action="store_true")
    args = parser.parse_args()
    catalog = json.load(args.catalog) if args.catalog else DEFAULT_CATALOG
    with HTTPServer(("127.0.0.1", args.port), Handler) as server:
        server.collection = Collection(catalog)
        server.key = args.key
        server.quiet = args.quiet
        print(f"http://127.0.0.1:{server.server_port}/", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
