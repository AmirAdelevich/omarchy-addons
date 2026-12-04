#!/usr/bin/env python3
"""Локальный прокси к веб-интерфейсу принтера HP.

Принтер закрывает часть страниц EWS Basic-авторизацией: пользователь admin и
PIN с наклейки. Браузеры такую пару в адресе либо вырезают, либо спрашивают
заново, поэтому прокси слушает 127.0.0.1 и добавляет заголовок Authorization
сам: браузер открывает обычный адрес и ничего не спрашивает.

Использование: ews-proxy.py <host> <port>; PIN читается из PRINTER_PIN.
"""

import base64
import http.server
import os
import sys
import urllib.error
import urllib.request

HOST = sys.argv[1]
PORT = int(sys.argv[2])
PIN = os.environ["PRINTER_PIN"]
AUTH = "Basic " + base64.b64encode(f"admin:{PIN}".encode()).decode()

SKIP_REQUEST = {"host", "authorization", "content-length", "connection",
                "accept-encoding", "proxy-connection", "upgrade"}
SKIP_RESPONSE = {"transfer-encoding", "connection", "content-length",
                 "content-encoding", "keep-alive"}


def page(status, title, text):
    body = (f"<!doctype html><meta charset=utf-8><title>{title}</title>"
            f"<body style='font:16px system-ui;padding:2rem;max-width:40rem'>"
            f"<h1>{title}</h1><p>{text}</p></body>").encode()
    return status, {"Content-Type": "text/html; charset=utf-8"}, body


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0"

    def log_message(self, format, *args):
        pass

    def reply(self, status, headers, body):
        self.send_response(status)
        for key, value in headers.items():
            if key.lower() in SKIP_RESPONSE:
                continue
            self.send_header(key, value)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def forward(self, body=None):
        request = urllib.request.Request(f"http://{HOST}{self.path}", data=body,
                                         method=self.command)
        request.add_header("Authorization", AUTH)
        for key, value in self.headers.items():
            if key.lower() not in SKIP_REQUEST:
                request.add_header(key, value)
        try:
            with urllib.request.urlopen(request, timeout=20) as response:
                self.reply(response.status, dict(response.headers), response.read())
        except urllib.error.HTTPError as error:
            if error.code == 401:
                self.reply(*page(401, "Принтер не принял PIN",
                                 "PIN сохранён, но веб-интерфейс ответил 401: "
                                 "возможно, пароль меняли или нужен вход через "
                                 "форму. Открой страницу принтера напрямую и "
                                 "введи PIN из <code>bash printer/pin.sh show</code>."))
            else:
                self.reply(error.code, dict(error.headers), error.read())
        except OSError as error:
            self.reply(*page(502, "Принтер не отвечает",
                             f"http://{HOST}{self.path}: {error}. Проверь, что "
                             "принтер включён и в той же сети."))

    def do_GET(self):
        self.forward()

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        self.forward(self.rfile.read(length) if length else None)


if __name__ == "__main__":
    http.server.HTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
