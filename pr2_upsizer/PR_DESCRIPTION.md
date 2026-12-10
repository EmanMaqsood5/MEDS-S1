# PR 2/5 -- 64->256 AXI4 upsizer

**Merge after:** PR 1
**Branch rule:** one PR, one reviewable unit with its own testbench (R-G2).

## Files
New:
- `rtl/fabric/meds_s1_axi4_upsizer.sv`
- `verif/tb/tb_upsizer.sv`

Updated:
- `rtl/files.f` (full file, replaces the previous one)

## Summary

**What it adds.** `meds_s1_axi4_upsizer`: connects a 64-bit master (I$, D$, Debug DM) to the 256-bit backbone.

**Review notes**
- AW/AR pass through unchanged (narrow transfers are legal AXI4 on a wide bus); only data lanes are steered, by beat address bits [4:3], tracked with `axi_next_addr()` so INCR, WRAP and FIXED all work.
- One write and one read burst tracked at a time -- matches the blocking caches (SPEC sec15).
- Open item (separate PR): at a 64-bit backbone (s1_base, s1_nano) this becomes a pass-through.

## How to test
```
./verif/run.sh tb_upsizer
```
Result on this branch state (PRs 1..2 only, Verilator 5.020):
```
tb_upsizer: 3297 checks, 0 errors -> PASS
```
Lint: `verilator --lint-only -Wall -Wno-DECLFILENAME -Wno-UNUSEDPARAM verif/fabric_waivers.vlt -f rtl/files.f --top-module <module>` is clean for every module in this PR.

## Checklist
- [ ] Rebased on `main`
- [ ] `make lint` and `scripts/check_structure.py` pass in the repo
- [ ] No UTF-8 BOM in any file
- [ ] Diagram sources (`.drawio`) updated; images generated, not committed
