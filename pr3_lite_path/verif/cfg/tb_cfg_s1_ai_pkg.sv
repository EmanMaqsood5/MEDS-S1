// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// tb_cfg_s1_ai_pkg -- TEST-ONLY fabric configuration for s1_ai.
//
// This is a stand-in for what the SoC generator (R-04) will emit from
// configs/s1_ai.yaml. It is used by the testbenches only; no RTL imports it.
// Every value is transcribed from configs/s1_ai.yaml EXCEPT the two lines
// marked ASSUMED, which the YAML does not define yet (open question to the
// config owner): s1_ai has `sockets: 2` but no accel0/accel1 regions.
// The Debug ROM region is also absent from the YAML, so it is not mapped here.
//
// Replace this file with the generator's output when R-04 lands.

package tb_cfg_s1_ai_pkg;
  import meds_s1_axi4_pkg::*;

  // ---- counts (fabric port-numbering contract, see meds_s1_axi_fabric) -----
  // Masters: I$, D$, Debug DM (narrow, upsized) | MXIF, Socket0 DMA, Socket1 DMA
  parameter int unsigned N_NARROW    = 3;   // cache: icache/dcache + debug: true
  parameter int unsigned N_WIDE      = 3;   // core.mxif: true + sockets: 2
  parameter int unsigned N_MEM       = 3;   // bootrom, sram, dram (dram_uncached aliases dram)
  parameter int unsigned N_SOCK      = 2;   // sockets: 2
  parameter int unsigned NUM_PERIPH  = 3;   // clint, plic, uart0 (type: device)

  parameter int unsigned NUM_MASTERS = N_NARROW + N_WIDE;
  parameter int unsigned NUM_SLAVES  = N_MEM + N_SOCK + 1;
  parameter int unsigned AXI_SID_W   = AXI_ID_W + idx_w(NUM_MASTERS);

  // crossbar slave numbers
  parameter int unsigned SLV_BOOTROM = 0;
  parameter int unsigned SLV_SRAM    = 1;
  parameter int unsigned SLV_DRAM    = 2;
  parameter int unsigned SLV_SOCKET0 = N_MEM;
  parameter int unsigned SLV_SOCKET1 = N_MEM + 1;
  parameter int unsigned SLV_PERIPH  = N_MEM + N_SOCK;
  // peripheral port numbers
  parameter int unsigned PER_CLINT   = 0;
  parameter int unsigned PER_PLIC    = 1;
  parameter int unsigned PER_UART0   = 2;

  // ---- regions (configs/s1_ai.yaml memory_map) ------------------------------
  parameter logic [AXI_ADDR_W-1:0] BOOT_ROM_BASE = 40'h00_0000_1000, BOOT_ROM_SIZE = 40'h00_0000_8000; // 32K
  parameter logic [AXI_ADDR_W-1:0] CLINT_BASE    = 40'h00_0200_0000, CLINT_SIZE    = 40'h00_0001_0000; // 64K
  parameter logic [AXI_ADDR_W-1:0] PLIC_BASE     = 40'h00_0C00_0000, PLIC_SIZE     = 40'h00_0040_0000; // 4M
  parameter logic [AXI_ADDR_W-1:0] UART0_BASE    = 40'h00_1000_0000, UART0_SIZE    = 40'h00_0000_1000; // 4K
  parameter logic [AXI_ADDR_W-1:0] SRAM_BASE     = 40'h00_4000_0000, SRAM_SIZE     = 40'h00_0004_0000; // 256K
  parameter logic [AXI_ADDR_W-1:0] DRAM_BASE     = 40'h00_8000_0000, DRAM_SIZE     = 40'h00_4000_0000; // 1G
  parameter logic [AXI_ADDR_W-1:0] DRAM_UC_BASE  = 40'h01_0000_0000, DRAM_UC_SIZE  = 40'h00_4000_0000; // 1G, alias_of: dram
  // ASSUMED -- not in configs/s1_ai.yaml (INTERFACES.md sec9 example / SPEC Appendix B):
  parameter logic [AXI_ADDR_W-1:0] SOCKET0_BASE  = 40'h00_2000_0000, SOCKET0_SIZE  = 40'h00_0001_0000; // 64K
  parameter logic [AXI_ADDR_W-1:0] SOCKET1_BASE  = 40'h00_2001_0000, SOCKET1_SIZE  = 40'h00_0001_0000; // 64K

  function automatic addr_rule_t rule(input int unsigned idx, input logic [AXI_ADDR_W-1:0] base,
                                      input logic [AXI_ADDR_W-1:0] size, input logic [AXI_ADDR_W-1:0] remap);
    addr_rule_t r;
    r.idx = RULE_IDX_W'(idx); r.base = base; r.size = size; r.remap = remap;
    return r;
  endfunction

  // ---- crossbar rule table (rule.idx = crossbar slave) ----------------------
  parameter int unsigned XBAR_N_RULES = 9;
  parameter addr_rule_t [XBAR_N_RULES-1:0] XBAR_RULES = '{
    rule(SLV_BOOTROM, BOOT_ROM_BASE, BOOT_ROM_SIZE, BOOT_ROM_BASE),
    rule(SLV_SRAM,    SRAM_BASE,     SRAM_SIZE,     SRAM_BASE),
    rule(SLV_DRAM,    DRAM_BASE,     DRAM_SIZE,     DRAM_BASE),
    rule(SLV_DRAM,    DRAM_UC_BASE,  DRAM_UC_SIZE,  DRAM_BASE),     // alias_of: dram
    rule(SLV_SOCKET0, SOCKET0_BASE,  SOCKET0_SIZE,  SOCKET0_BASE),  // ASSUMED
    rule(SLV_SOCKET1, SOCKET1_BASE,  SOCKET1_SIZE,  SOCKET1_BASE),  // ASSUMED
    rule(SLV_PERIPH,  CLINT_BASE,    CLINT_SIZE,    CLINT_BASE),
    rule(SLV_PERIPH,  PLIC_BASE,     PLIC_SIZE,     PLIC_BASE),
    rule(SLV_PERIPH,  UART0_BASE,    UART0_SIZE,    UART0_BASE)
  };

  // ---- peripheral subtree rule table (rule.idx = peripheral port) -----------
  parameter int unsigned PERIPH_N_RULES = 3;
  parameter addr_rule_t [PERIPH_N_RULES-1:0] PERIPH_RULES = '{
    rule(PER_CLINT, CLINT_BASE, CLINT_SIZE, CLINT_BASE),
    rule(PER_PLIC,  PLIC_BASE,  PLIC_SIZE,  PLIC_BASE),
    rule(PER_UART0, UART0_BASE, UART0_SIZE, UART0_BASE)
  };

endpackage : tb_cfg_s1_ai_pkg
