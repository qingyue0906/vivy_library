#!/usr/bin/env python3
"""Vivy Library 脚本启动引导。

由应用复制到数据目录后调用，不属于用户脚本。负责：
- 读取 stdin（或 --context-file）里的 UTF-8 JSON 上下文，并把同一份文本
  重新挂到 sys.stdin，脚本读到的 stdin 始终是上下文 JSON；
- 准备 sys.path（脚本包目录、按脚本安装的依赖目录）与工作目录；
- 以 __main__ 方式执行入口脚本，并保留退出码 / 异常堆栈。

调试：python bootstrap.py --entry main.py --package . --deps deps --context-file ctx.json
"""
import argparse
import io
import os
import runpy
import sys
import traceback


def _read_context(context_file):
    if context_file:
        path = context_file
        with open(path, "rb") as f:
            data = f.read()
        try:
            os.unlink(path)
        except OSError:
            pass
    else:
        stream = getattr(sys.stdin, "buffer", sys.stdin)
        data = stream.read()
        if isinstance(data, str):
            data = data.encode("utf-8")
    text = data.decode("utf-8-sig", errors="replace")
    if not text.strip():
        text = "{}"
    return text


def _configure_streams():
    for name in ("stdout", "stderr"):
        stream = getattr(sys, name, None)
        reconfigure = getattr(stream, "reconfigure", None)
        if reconfigure is not None:
            try:
                reconfigure(encoding="utf-8", errors="replace", line_buffering=True)
            except Exception:
                pass


def main():
    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument("--entry", required=True)
    parser.add_argument("--package", required=True)
    parser.add_argument("--deps", default="")
    parser.add_argument("--context-file", default="")
    args, _unknown = parser.parse_known_args()

    context_text = _read_context(args.context_file)
    _configure_streams()
    sys.stdin = io.StringIO(context_text)

    package_dir = os.path.abspath(args.package)
    entry = args.entry
    if not os.path.isabs(entry):
        entry = os.path.join(package_dir, entry)

    # 脚本包目录优先，其次依赖目录，然后才是解释器自带的标准库 / site-packages。
    bootstrap_dir = os.path.dirname(os.path.abspath(__file__))
    cleaned = []
    for item in sys.path:
        if not item:
            continue
        try:
            if os.path.abspath(item) == bootstrap_dir:
                continue
        except OSError:
            pass
        cleaned.append(item)
    prefix = [package_dir]
    if args.deps:
        os.makedirs(args.deps, exist_ok=True)
        prefix.append(os.path.abspath(args.deps))
    sys.path[:] = prefix + cleaned

    os.chdir(package_dir)
    sys.argv = [entry]

    try:
        runpy.run_path(entry, run_name="__main__")
    except SystemExit:
        raise
    except KeyboardInterrupt:
        sys.exit(130)
    except Exception:
        traceback.print_exc()
        sys.exit(1)


if __name__ == "__main__":
    main()
