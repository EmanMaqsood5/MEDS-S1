# PR 4/5 -- AXI4 crossbar: arbiter, DECERR sink, crossbar

**Merge after:** PR 3
**Branch rule:** one PR, one reviewable unit with its own testbench (R-G2).

## Files
New:
- `rtl/fabric/meds_s1_rr_arbiter.sv`
- `rtl/fabric/meds_s1_axi4_decerr_sink.sv`
- `rtl/fabric/meds_s1_axi4_crossbar.sv`
- `verif/tb/tb_xbar.sv`

Updated:
- `rtl/files.f` (full file, replaces the previous one)
- `verif/fabric_waivers.vlt` (full file, replaces the previous one; merge into `verif/verilator.vlt`)

## Summary

**What it adds.** `meds_s1_axi4_crossbar` with `meds_s1_rr_arbiter` and `meds_s1_axi4_decerr_sink`.

**Depends on review blocker 1 (reuse policy).** SCOPE_CONTRACT sec5 / INTERFACES.md sec3 name `pulp-platform/axi`; the written justification for this in-house crossbar and arbiter must be approved before this PR is reviewed.

**Review notes**
- Counts and the address map are parameters (`NUM_MASTERS`, `NUM_SLAVES`, `RULES`); `remap` folds alias regions (dram_uncached -> DRAM).
- Correctness rules: decode only while VALID, responses routed by ID tag; a master's outstanding transactions all target one slave (no response collisions); W follows AW order via a per-slave W-owner FIFO; arbiter grant locked while VALID && !READY.
- **Test depth (blocker 5): 14,735 checks**, every comparison counted. Backpressure matrix (slave stalls / master B-R backpressure / both); interleaving -- 6 masters on one slave with 16-beat bursts and a monitor proving no W interleaving (2,313 beats); DECERR read and write bursts of 1..256 beats checked beat by beat, all masters to a hole at once, good-then-hole from one master; round-robin fairness (worst wait = NUM_MASTERS-1); 256-beat / WRAP / FIXED pass-through; all 64 IDs round-trip; nothing left in flight at the end.
- Waivers are per signal (the DECERR-sink slot of the x_* arrays), replacing the file-wide waiver.
- Open: if CODING_STANDARD's R-C10 ("no ready depends on its own valid") applies outside regif, AW/AR need a holding register per master.

## How to test
```
./verif/run.sh tb_xbar
```
Result on this branch state (PRs 1..4 only, Verilator 5.020):
```
tb_xbar: 14735 checks, 0 errors -> PASS
```
Lint: `verilator --lint-only -Wall -Wno-DECLFILENAME -Wno-UNUSEDPARAM verif/fabric_waivers.vlt -f rtl/files.f --top-module <module>` is clean for every module in this PR.

## Checklist
- [ ] Rebased on `main`
- [ ] `make lint` and `scripts/check_structure.py` pass in the repo
- [ ] No UTF-8 BOM in any file
- [ ] Diagram sources (`.drawio`) updated; images generated, not committed
