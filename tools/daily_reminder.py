"""One-shot CatchMoon reminder for Linux cron. No network access by default."""
import argparse
from datetime import datetime, timedelta, timezone
import fcntl
import json
from pathlib import Path
import subprocess
import sys

BEIJING = timezone(timedelta(hours=8))


def event(day):
    return {
        "version": 1, "kind": "daily", "id": "daily-" + day, "date": day,
        "page": "plans", "title": "每日学习提醒", "message": "到学习时间了，看看今天的计划吧。",
    }


def send_once(payload, adapter, state_dir):
    state_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    last = state_dir / "last-id"
    # Hold the lock until the adapter acknowledges receipt and the marker is replaced.
    with (state_dir / "daily.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if last.exists() and last.read_text(encoding="ascii").strip() == payload["id"]:
            return
        subprocess.run([str(adapter)], input=json.dumps(payload, ensure_ascii=False) + "\n",
                       encoding="utf-8", timeout=20, check=True)
        tmp = state_dir / "last-id.tmp"
        tmp.write_text(payload["id"] + "\n", encoding="ascii")
        tmp.replace(last)


def main():
    parser = argparse.ArgumentParser(description="生成当日学习提醒。默认只向标准输出写入 JSON。")
    parser.add_argument("--adapter", type=Path, help="可执行的发送适配器绝对路径，从标准输入接收 JSON")
    parser.add_argument("--state-dir", type=Path, default=Path.home() / ".local/state/catchmoon")
    args = parser.parse_args()
    payload = event(datetime.now(BEIJING).date().isoformat())
    if args.adapter is None:
        sys.stdout.buffer.write((json.dumps(payload, ensure_ascii=False) + "\n").encode("utf-8"))
        return 0
    if not args.adapter.is_absolute():
        parser.error("--adapter 需使用绝对路径")
    try:
        send_once(payload, args.adapter, args.state_dir)
    except (OSError, subprocess.SubprocessError) as exc:
        print(f"提醒发送失败，可重试：{exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
