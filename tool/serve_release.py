#!/usr/bin/env python3
"""Serve staged packages the way pub.dev does, to check a release before it.

Usage: tool/serve_release.py <staging-directory>

With PUB_HOSTED_URL=http://localhost:8090, pub takes the Nimvello packages from
the staging directory of tool/stage_pub_release.py and all others from pub.dev.
"""
import io
import json
import sys
import tarfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import yaml

PORT = 8090
ROOT = Path(sys.argv[1]).resolve()


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        kind, _, rest = self.path.lstrip("/").partition("/")
        name = rest.removeprefix("packages/").removesuffix(".tar.gz")
        package = ROOT / name
        if not name.isidentifier() or not (package / "pubspec.yaml").is_file():
            self.send_response(302)
            self.send_header("Location", f"https://pub.dev{self.path}")
            self.end_headers()
        elif kind == "api":
            pubspec = yaml.safe_load((package / "pubspec.yaml").read_text("utf-8"))
            version = {
                "version": pubspec["version"],
                "pubspec": pubspec,
                "archive_url": f"http://localhost:{PORT}/archives/{name}.tar.gz",
            }
            body = {"name": name, "latest": version, "versions": [version]}
            self.reply("application/vnd.pub.v2+json", json.dumps(body).encode())
        else:
            archive = io.BytesIO()
            with tarfile.open(fileobj=archive, mode="w:gz") as tar:
                for path in sorted(package.iterdir()):
                    # Left by a dry run; pub.dev doesn't get them either.
                    if path.name not in {".dart_tool", "pubspec.lock"}:
                        tar.add(path, arcname=path.name)
            self.reply("application/octet-stream", archive.getvalue())

    def reply(self, content_type, body):
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


if __name__ == "__main__":
    ThreadingHTTPServer(("localhost", PORT), Handler).serve_forever()
