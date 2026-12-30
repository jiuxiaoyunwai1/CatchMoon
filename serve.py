"""Serve the compiled website. No form submissions or study records reach Python."""

import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import subprocess
import webbrowser


class StaticSite(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header('Cache-Control', 'no-cache')
        super().end_headers()

    def list_directory(self, path):
        self.send_error(404)


def main():
    parser = argparse.ArgumentParser(description='启动 CatchMoon_Study')
    parser.add_argument('--lan', action='store_true', help='允许可信局域网内的设备打开页面')
    parser.add_argument('--open', action='store_true', help='自动打开浏览器')
    parser.add_argument('--port', type=int, default=5180, help='本地端口，默认 5180')
    args = parser.parse_args()
    root = Path(__file__).resolve().parent / 'dist'
    if not (root / 'index.html').exists():
        raise SystemExit('未找到 dist/index.html，请先运行 npm run build。')
    address = '0.0.0.0' if args.lan else '127.0.0.1'
    port = args.port
    url = f'http://127.0.0.1:{port}/'
    try:
        server = ThreadingHTTPServer((address, port), partial(StaticSite, directory=str(root)))
    except OSError as exc:
        raise SystemExit(f'无法启动：{exc}。如已启动，请打开 {url} 或先停止已有服务。') from exc
    print(f'CatchMoon_Study 已启动：{url}  （按 Control+C 停止）', flush=True)
    if args.lan:
        print('局域网共享已启用，仅提供网站静态资源。每台设备分别保存自己的学习记录。')
        for device in ('en0', 'en1'):
            try:
                ip = subprocess.check_output(['/usr/sbin/ipconfig', 'getifaddr', device], text=True).strip()
                if ip:
                    print(f'iPad 地址（{device}）：http://{ip}:{port}/', flush=True)
            except (OSError, subprocess.CalledProcessError):
                pass
    if args.open:
        webbrowser.open(url)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == '__main__':
    main()
