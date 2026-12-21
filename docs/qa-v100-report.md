# v1.0.0 Batch 1 QA 报告（索引指针）

- 完整报告：**[docs/qa-v100-batch1.md](qa-v100-batch1.md)**（判据矩阵、门禁、缺陷、证据索引）
- **结论（HEAD `25470fe`，v0.9.1 / Build 8）：有条件通过。** QA 范围 41 条 = 40 PASS + 1 PARTIAL（AU2-03.7 DNS 取消缺运行中截图，代码与 Ping 同构）；P0 全部通过（F1 scoped IPv6 已修复并复验）。
- 条件项：① AU2-03.7 补一张 DNS 取消截图或 §8.3 裁决；② AU2-04.3（captain）仍有 80 个 `docs/qa-v090/data/compare-*` 在索引。AU2-04 其余项（.1/.2/.4/.5/.6/.7/.8）已达成。
- 门禁：G1 四构建 0 warning + DMG VALID；G2 **289/289**；G5 静态 43/43；NR-01 探针 45/45；AU2-01 探针 16/16；AU2-02 稳定性 20 轮。
- 复现：`bash docs/qa-v100/scripts/gates-batch1.sh`；门禁日志本地留存于 `docs/qa-v100/logs/20261221-063822/`（不入库）。

## Batch 2（ND-01~04 / NR-02~03）

- 完整报告：**[docs/qa-v100-batch2.md](qa-v100-batch2.md)**（HEAD `a47a550`，v0.9.1 / Build 8）
- **结论：不通过。** 64 条 = 58 PASS / 3 FAIL / 3 PARTIAL。P0 阻塞：NR-02.1 冲突提醒未进入预确认 Sheet（只在折叠卡片预览里）；P1：ND-03.4/.5 公网 IP 双栏 UI 缺失。门禁全绿（347/347、0 warning、DMG VALID、静态 66/66）。
