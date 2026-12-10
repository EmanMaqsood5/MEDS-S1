# PR 1/5 -- AXI4 slave shell + fabric package + verification library

**Merge after:** `main` (needs `meds_s1_lite_pkg.sv`)
**Branch rule:** one PR, one reviewable unit with its own testbench (R-G2).

## Files
New:
- `rtl/common/meds_s1_axi4_pkg.sv`
- `rtl/fabric/meds_s1_axi4_aw_ch.sv`
- `rtl/fabric/meds_s1_axi4_w_ch.sv`
- `rtl/fabric/meds_s1_axi4_b_ch.sv`
- `rtl/fabric/meds_s1_axi4_ar_ch.sv`
- `rtl/fabric/meds_s1_axi4_r_ch.sv`
- `rtl/fabric/meds_s1_axi4_reg_protocol.sv`
- `verif/run.sh`
- `verif/lib/tb_lib.sv`
- `verif/tb/tb_axi4_shell.sv`

Updated:
- `rtl/files.f` (full file, replaces the previous one)
- `verif/fabric_waivers.vlt` (full file, replaces the previous one; merge into `verif/verilator.vlt`)

## Summary

**What it adds.** The AXI4 burst slave shell (`meds_s1_axi4_reg_protocol` + its five channel modules), the backbone protocol package, and the shared verification library.

**Review notes**
- `meds_s1_axi4_pkg` holds protocol constants and the `addr_rule_t` type only. It contains **no address, no region size and no master/slave count** -- those come from `configs/*.yaml` via R-04 (review blocker 3).
- The shell's beat counter is 8 bits, so any legal AXI4 length (1..256) works; errors are SLVERR (slave exists, access refused).
- `verif/lib/tb_lib.sv`: every BFM and model drives at the negedge and samples at negedge + #1, so results are simulator-independent (the old benches raced on the posedge). `tbm_lite_regif_model` behaves like a peripheral behind `meds_s1_lite_regif` and is used until T-05 lands.
- `verif/run.sh` discovers whatever `verif/tb/tb_*.sv` exist, so later PRs never edit it.
- One signal-specific waiver (`w_captured_last_i`), no file-wide waivers.
- Needs `rtl/fabric/meds_s1_lite_pkg.sv` from `main` (listed in `files.f`, not shipped here).

## How to test
```
./verif/run.sh tb_axi4_shell
```
Result on this branch state (PRs 1..1 only, Verilator 5.020):
```
tb_axi4_shell: 13457 checks, 0 errors -> PASS
```
Lint: `verilator --lint-only -Wall -Wno-DECLFILENAME -Wno-UNUSEDPARAM verif/fabric_waivers.vlt -f rtl/files.f --top-module <module>` is clean for every module in this PR.

## Checklist
- [ ] Rebased on `main`
- [ ] `make lint` and `scripts/check_structure.py` pass in the repo
- [ ] No UTF-8 BOM in any file
- [ ] Diagram sources (`.drawio`) updated; images generated, not committed
