#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Serve a built documentation site below /Swift-JSON/, as GitHub Pages does.

A folder answers with its index.html, and a missing file with the site's 404.html and
status 404. Adapted from Scripts/Docs/serve.py of Swift Math Engine (Apache-2.0).
"""
import argparse
import functools
import http.server
import pathlib
import shutil

from documentation_pages import BASE_PATH


class Handler(http.server.SimpleHTTPRequestHandler):
    def translate_path(self, path):
        clean = path.split('?', 1)[0].split('#', 1)[0]
        if not clean.startswith(BASE_PATH + '/'):
            return str(pathlib.Path(self.directory) / 'outside-the-site')
        return super().translate_path(clean[len(BASE_PATH):])

    def send_error(self, code, message=None, explain=None):
        page = pathlib.Path(self.directory) / '404.html'
        if code != 404 or not page.is_file():
            return super().send_error(code, message, explain)
        self.send_response(404)
        self.send_header('Content-Type', 'text/html; charset=utf-8')
        self.send_header('Content-Length', str(page.stat().st_size))
        self.end_headers()
        if self.command != 'HEAD':
            with page.open('rb') as stream:
                shutil.copyfileobj(stream, self.wfile)

    def log_message(self, *args):
        pass


def server(site, port):
    handler = functools.partial(Handler, directory=str(site))
    return http.server.ThreadingHTTPServer(('127.0.0.1', port), handler)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('site', nargs='?', default='.build/handoff/pages/stable/site')
    parser.add_argument('--port', type=int, default=8771)
    args = parser.parse_args()
    site = pathlib.Path(args.site).resolve()
    if not (site / 'build-info.json').is_file():
        parser.error('Not a built documentation site: ' + args.site)
    print(f'http://localhost:{args.port}{BASE_PATH}/', flush=True)
    server(site, args.port).serve_forever()


if __name__ == '__main__':
    main()
