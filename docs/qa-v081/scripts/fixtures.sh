#!/usr/bin/env bash
# 生成 AU-01 / AU-05 / AU-06 的可复现夹具。幂等；不触碰仓库源码与用户真实日志。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
FIX="$ROOT/docs/qa-v081/fixtures"
mkdir -p "$FIX"

# ---------- AU-01：>4MB 中文审计日志，size-4MB 落在 3 字节字符的第 2 字节 ----------
python3 - "$FIX/audit-truncated-4mb.jsonl" <<'PY'
import json, sys, uuid

out = sys.argv[1]
LIMIT = 4 * 1024 * 1024

def entry(detail, target="com.example.agent.plist", module="D3 代理"):
    return json.dumps({
        "id": str(uuid.uuid4()),
        "timestamp": "2026-12-20T08:00:00Z",
        "module": module,
        "action": "单元夹具",
        "target": target,
        "result": "success",
        "rollbackState": "notApplicable",
        "privilegeLevel": "L1",
        "authorizationMethod": "userPreconfirmation",
        "detail": detail,
    }, ensure_ascii=False, separators=(",", ":"))

head = "\n".join(entry(f"头部合法记录 {i}") for i in range(200)) + "\n"
# 单条超长中文行：覆盖 4MB 读取窗口的起点，供「首条残行」丢弃逻辑验证。
run_chars = 1_600_000  # 约 4.8 MB（3 字节/汉字）
huge = entry("中" * run_chars)
tail = "\n".join(entry(f"尾部合法记录 {i}") for i in range(20)) + "\n"

data = (head + huge + "\n" + tail).encode("utf-8")
LIMIT = 4 * 1024 * 1024
pad = 0
while True:
    total = len(data) + pad
    boundary = total - LIMIT
    if 0 < boundary < total and data[boundary] & 0xC0 == 0x80 and data[boundary - 1] & 0xC0 != 0x80:
        break
    pad += 1
    if pad > 8:
        raise SystemExit("无法构造中文字符中间边界")
data = data + b" " * pad
total = len(data)
boundary = total - LIMIT

with open(out, "wb") as fh:
    fh.write(data)

print(f"audit_fixture={out}")
print(f"bytes={total} boundary={boundary} boundary_byte=0x{data[boundary]:02x} prev=0x{data[boundary-1]:02x}")
print(f"boundary_is_mid_char={'true' if data[boundary] & 0xC0 == 0x80 else 'false'}")
PY

# ---------- AU-05：含不可读子目录的扫描树 ----------
SCAN="$FIX/scan-tree"
chmod -R u+rwX "$SCAN" 2>/dev/null || true
rm -rf "$SCAN"
mkdir -p "$SCAN/readable" "$SCAN/no-read"
for i in $(seq 1 120); do
  dd if=/dev/zero of="$SCAN/readable/f$i.bin" bs=1024 count=64 status=none
done
dd if=/dev/zero of="$SCAN/no-read/hidden.bin" bs=1024 count=64 status=none
chmod 000 "$SCAN/no-read"
chmod 755 "$SCAN/no-read"   # 生成后立即恢复可读，避免共享工作区被 000 目录卡住
echo "scan_fixture=$SCAN"
echo "  AU-05 取证前执行：chmod 000 \"$SCAN/no-read\"；测完 chmod 755 恢复。"

# ---------- AU-06：软链根 + du -d 1 -k 形态输出 ----------
DU="$FIX/du"
rm -rf "$DU"
mkdir -p "$DU/real/DerivedData/sub" "$DU/real/Caches" "$DU/real/Logs"
dd if=/dev/zero of="$DU/real/DerivedData/sub/blob.bin" bs=1024 count=300 status=none
dd if=/dev/zero of="$DU/real/Caches/blob.bin" bs=1024 count=120 status=none
dd if=/dev/zero of="$DU/real/Logs/blob.bin" bs=1024 count=40 status=none
ln -sfn "$DU/real" "$DU/root"
{
  printf '300\t%s/root/DerivedData\n' "$DU"
  printf '120\t%s/root/Caches\n' "$DU"
  printf '40\t%s/root/Logs\n' "$DU"
} > "$DU/du-d1-k.txt"
cat > "$DU/expected.json" <<JSON
{"root": "$DU/root", "real": "$DU/real", "expected_bytes": {"DerivedData": 307200, "Caches": 122880, "Logs": 40960}}
JSON
echo "du_fixture=$DU (du-d1-k.txt 使用未解析软链路径；期望见 expected.json)"

echo
echo "提示：AU-05 夹具含 chmod 000 目录，清理需先 chmod 755 \"$SCAN/no-read\"。"
