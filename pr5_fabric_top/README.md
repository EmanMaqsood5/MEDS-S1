# MEDS-S1 bus fabric (SPEC §18, §20, §24, Appendix B)

Complete AXI4 backbone for MEDS-S1, verified in Verilator (NFR-3).

## Layout
| Path | What |
|---|---|
| `rtl/common/meds_s1_axi4_pkg.sv` | AXI4 protocol constants and `addr_rule_t` (the format R-04 emits the memory map in). **No addresses, no counts.** |
| `rtl/fabric/meds_s1_lite_pkg.sv` | **I4 contract, architect-owned, from `main`.** `lite_req_t` / `lite_rsp_t`, 64-bit data. Not edited here. |
| `rtl/fabric/meds_s1_addr_decode.sv` | rule-table address decoder (+ alias remap); used by the crossbar and the subtree |
| `rtl/fabric/meds_s1_axi4_crossbar.sv` | 6 masters x 6 slaves + DECERR sink; with `meds_s1_rr_arbiter`, `meds_s1_axi4_decerr_sink` |
| `rtl/fabric/meds_s1_axi4_upsizer.sv` | 64 -> 256 for I$/D$/Debug DM |
| `rtl/fabric/meds_s1_axi4_to_axil.sv` | AXI4 256-bit -> one I4 port; 64-bit words, lane-correct addresses |
| `rtl/fabric/meds_s1_axil_demux.sv` | one I4 master -> N I4 slaves |
| `rtl/fabric/meds_s1_axil_periph_subtree.sv` | bridge + demux; `p_req_o` / `p_rsp_i` arrays of `lite_req_t` / `lite_rsp_t` |
| `rtl/fabric/meds_s1_axi4_reg_protocol.sv` + `_ch` | AXI4 burst slave shell (Boot ROM / SRAM front end) |
| `rtl/fabric/meds_s1_axi_fabric.sv` | top level, fully parameterised (counts + rule tables); the port-numbering contract for R-04 is in its header |
| `verif/cfg/tb_cfg_s1_ai_pkg.sv` | **test-only** s1_ai configuration transcribed from `configs/s1_ai.yaml` (socket windows ASSUMED); replaced by R-04 output later |
| `verif/lib/tb_lib.sv` | AXI4 BFMs, AXI4 memory model, `tbm_lite_regif_model` (behaves like a peripheral behind `meds_s1_lite_regif`), handshake checker |
| `verif/fabric_waivers.vlt` | signal-specific lint waivers for the fabric |

The AXI4-Lite slave side is `meds_s1_lite_regif` (T-05), instantiated inside each
peripheral. The fabric ends at the `lite_req_t` / `lite_rsp_t` ports. Connect e.g.
`.lite_req_i(p_req_o[PER_CLINT]), .lite_rsp_o(p_rsp_i[PER_CLINT])`.

## Run
```
./verif/run.sh            # all tests (Verilator >= 5.0, --timing)
./verif/run.sh tb_xbar    # one test
```
For Questa/ModelSim: `vlog -sv -f rtl/files.f verif/lib/tb_lib.sv verif/tb/<tb>.sv; vsim -c <tb> -do "run -all"`.

## Crossbar rules (why it is AXI-correct)
1. Decode only while VALID; misses go to the DECERR sink (a normal slave). Responses route by ID tag, never by the live address bus.
2. A master's outstanding transactions (≤4 per direction) all target one slave, so responses can never collide.
3. Per-slave FIFO of W owners keeps W in AW order.
4. Arbiter grant is locked while VALID && !READY (payload stays stable).

Master order: 0 I$, 1 D$, 2 MXIF, 3 Socket0 DMA, 4 Socket1 DMA, 5 Debug DM.
Slave order: 0 Boot ROM, 1 SRAM, 2 DRAM (alias folded to 0x8000_0000), 3 Socket0 cfg, 4 Socket1 cfg, 5 peripherals.
Perf events (§12): `evt_axi_read_beats`, `evt_axi_write_beats`, `evt_axi_read_outstanding` (sum = read latency sum), `evt_axi_arb_stall`.

## Fixed vs. the previous version
- Crossbar: lost B/R when a master had requests at two slaves; AW/AR payload changed before READY; W/response routing used the live address bus; DRAM window was 2 GB; Debug ROM unmapped; no perf events.
- Bridge: deadlock when a Lite slave took AW and W in different cycles; leftover burst beat corrupted the next write; 64-bit CLINT access faulted / truncated.
- AXI4 shell: 4-bit beat counter (bursts >16 broke); SLVERR instead of DECERR for in-slave errors.
- Added: 64→256 upsizers, AXI4→I4 bridges for the socket cfg ports and the peripheral subtree, top-level fabric.
- Removed: the two accelerator regmap *examples* (the spec mandates the register map for every accelerator, §20.2, but does not ask for an example module). The offsets stay in the package as `ACC_REG_*`.
- Testbenches rewritten race-free (drive and sample at negedge); the old ones gave different results in ModelSim and Verilator.

## Not in this block (by spec, lives elsewhere)
PMP/PMA enforcement is in the core's LSU (INTERFACES.md §9, rule P5), generated from `soc.yaml`. AxPROT/AxCACHE/AxLOCK and exclusive/atomic AXI transactions are not carried; add them if an AMO-capable uncached path is implemented. Socket CDC (`ASYNC=1`) belongs in `meds_s1_accel_socket` (§20.1).
