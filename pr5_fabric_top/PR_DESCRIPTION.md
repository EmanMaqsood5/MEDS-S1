# PR 5/5 -- Fabric top level (meds_s1_axi_fabric)

**Merge after:** PR 4
**Branch rule:** one PR, one reviewable unit with its own testbench (R-G2).

## Files
New:
- `rtl/fabric/meds_s1_axi_fabric.sv`
- `verif/tb/tb_fabric.sv`
- `README.md`

Updated:
- `rtl/files.f` (full file, replaces the previous one)

## Summary

**What it adds.** `meds_s1_axi_fabric`: upsizers + crossbar + per-socket bridges + peripheral subtree, configured entirely by parameters.

**Review notes**
- Every count and both rule tables are parameters; the header states the **port-numbering contract R-04 must follow** (masters: narrow then wide; slaves: memories, socket windows, peripheral subtree).
- Counts may be 0 (s1_nano: no wide masters, no sockets); the unused 1-entry port arrays are documented and lint-clean.
- Socket cfg ports are I4 (`sk_req_o` / `sk_rsp_i`), matching `meds_s1_accel_socket`'s `cfg_req_i` / `cfg_rsp_o` (INTERFACES.md sec4).
- Perf-event outputs are 8 bits (no overflow with larger configs).
- **Test depth (blocker 5): 3,798 checks**, every comparison counted: heavy backpressure on memories, peripherals and masters; 3 narrow + 3 wide masters contending for one slave; DECERR through the upsizer (I$ WRAP8 refill of a hole) and from 256-bit masters, beat by beat; SLVERR from sockets and UART reaching the master; cached/uncached DRAM views agree both ways; perf events equal the handshakes at every crossbar slave port; everything idle at the end.
- Known from `configs/s1_ai.yaml`: no Debug ROM region, so an I$ fetch from 0x800 returns DECERR (tested). Needs a config change.
- Still open: backbone width fixed at 256 (s1_base / s1_nano use 64); AXI4 backbone bundle (I3) not yet declared as structs.

## How to test
```
./verif/run.sh tb_fabric
```
Result on this branch state (PRs 1..5 only, Verilator 5.020):
```
tb_fabric: 3798 checks, 0 errors -> PASS
```
Lint: `verilator --lint-only -Wall -Wno-DECLFILENAME -Wno-UNUSEDPARAM verif/fabric_waivers.vlt -f rtl/files.f --top-module <module>` is clean for every module in this PR.

## Checklist
- [ ] Rebased on `main`
- [ ] `make lint` and `scripts/check_structure.py` pass in the repo
- [ ] No UTF-8 BOM in any file
- [ ] Diagram sources (`.drawio`) updated; images generated, not committed
