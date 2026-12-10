# PR 3/5 -- AXI4 -> I4 AXI4-Lite path: decoder, bridge, demux, peripheral subtree

**Merge after:** PR 2
**Branch rule:** one PR, one reviewable unit with its own testbench (R-G2).

## Files
New:
- `rtl/fabric/meds_s1_addr_decode.sv`
- `rtl/fabric/meds_s1_axi4_to_axil.sv`
- `rtl/fabric/meds_s1_axil_demux.sv`
- `rtl/fabric/meds_s1_axil_periph_subtree.sv`
- `verif/cfg/tb_cfg_s1_ai_pkg.sv`
- `verif/tb/tb_periph.sv`

Updated:
- `rtl/files.f` (full file, replaces the previous one)
- `verif/fabric_waivers.vlt` (full file, replaces the previous one; merge into `verif/verilator.vlt`)

## Summary

**What it adds.** The AXI4 -> I4 AXI4-Lite path: `meds_s1_addr_decode` (rule-table decoder), `meds_s1_axi4_to_axil` (bridge), `meds_s1_axil_demux`, `meds_s1_axil_periph_subtree`.

**Resolves review blocker 2 (I4 bypassed).** Every peripheral port is `meds_s1_lite_pkg::lite_req_t` / `lite_rsp_t`, 64-bit data. CLINT, PLIC and `meds_s1_lite_regif` connect with one line each.

**Review notes**
- 256-bit beats are split into 64-bit Lite transactions. A 64-bit `sd`/`ld` to CLINT `mtimecmp` is ONE Lite access; a 32-bit access to the upper half carries addr[2] = 1 and strobes 0xF0, so regif picks the right lane. A 64-bit write to a 32-bit peripheral returns SLVERR from regif (rule P3) -- the bridge never splits a word to hide it.
- Demux: AW and W are driven together (a master must not wait for AWREADY before WVALID); no READY depends on its own VALID; unselected ports see no VALID.
- The peripheral map is a parameter (rule table, `rule.idx` = port): **no address in the RTL** (blocker 3).
- `verif/cfg/tb_cfg_s1_ai_pkg.sv` is a **test-only** transcription of `configs/s1_ai.yaml`, used until R-04 generates it. The two socket windows are marked ASSUMED (the YAML has `sockets: 2` but no `accel0`/`accel1` regions).
- `prot` is driven 3'b000 until the backbone carries AxPROT (open question).
- Tests use the regif-contract model (all three AW/W orders, random stalls); integration with the real CLINT/PLIC waits for T-05.

## How to test
```
./verif/run.sh tb_periph
```
Result on this branch state (PRs 1..3 only, Verilator 5.020):
```
tb_periph: 4326 checks, 0 errors -> PASS
```
Lint: `verilator --lint-only -Wall -Wno-DECLFILENAME -Wno-UNUSEDPARAM verif/fabric_waivers.vlt -f rtl/files.f --top-module <module>` is clean for every module in this PR.

## Checklist
- [ ] Rebased on `main`
- [ ] `make lint` and `scripts/check_structure.py` pass in the repo
- [ ] No UTF-8 BOM in any file
- [ ] Diagram sources (`.drawio`) updated; images generated, not committed
