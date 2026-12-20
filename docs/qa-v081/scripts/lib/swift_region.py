#!/usr/bin/env python3
"""提取 Swift 源文件内某个 func/var/let 的函数体，用于区域级静态断言。

用法：python3 swift_region.py <file.swift> <name>
输出：从声明后的第一个 `{` 到匹配的 `}`（含首尾括号）。
说明：字符串、行/块注释内容先被空白屏蔽再匹配括号，避免 `"{` 干扰。
"""
import re
import sys


def mask(src: str) -> str:
    out = list(src)
    n = len(src)
    i = 0

    def blank(start: int, end: int) -> None:
        for k in range(start, min(end, n)):
            if out[k] != "\n":
                out[k] = " "

    while i < n:
        c = src[i]
        if c == "/" and i + 1 < n and src[i + 1] == "/":
            j = src.find("\n", i)
            j = n if j < 0 else j
            blank(i, j)
            i = j
        elif c == "/" and i + 1 < n and src[i + 1] == "*":
            depth, j = 1, i + 2
            while j < n and depth:
                if src.startswith("/*", j):
                    depth += 1
                    j += 2
                elif src.startswith("*/", j):
                    depth -= 1
                    j += 2
                else:
                    j += 1
            blank(i, j)
            i = j
        elif c == '"':
            j = i + 1
            closed = False
            while j < n:
                if src[j] == "\\":
                    j += 2
                    continue
                if src[j] == '"':
                    closed = True
                    j += 1
                    break
                if src[j] == "\n":
                    break
                j += 1
            blank(i + 1, j - 1 if closed else j)
            i = j
        else:
            i += 1
    return "".join(out)


def find_body(src: str, name: str):
    masked = mask(src)
    pattern = re.compile(r"\b(?:func|var|let)\s+" + re.escape(name) + r"\b")
    m = pattern.search(masked)
    if not m:
        return None
    lb = masked.find("{", m.end())
    if lb < 0:
        return None
    depth = 0
    i = lb
    while i < len(masked):
        if masked[i] == "{":
            depth += 1
        elif masked[i] == "}":
            depth -= 1
            if depth == 0:
                return src[lb:i + 1]
        i += 1
    return None


def main() -> None:
    if len(sys.argv) != 3:
        sys.exit("usage: swift_region.py FILE NAME")
    path, name = sys.argv[1], sys.argv[2]
    with open(path, encoding="utf-8") as fh:
        src = fh.read()
    body = find_body(src, name)
    if body is None:
        sys.exit(f"region not found: {path}:{name}")
    print(body)


main()
