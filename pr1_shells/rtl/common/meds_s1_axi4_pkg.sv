// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// meds_s1_axi4_pkg -- protocol constants and types for the MEDS-S1 AXI4
// backbone (SPEC sec18, INTERFACES.md sec3 I3).
//
// This package holds NOTHING that differs between configurations: no address,
// no region size, no master or slave count. Those come from configs/*.yaml
// through the SoC generator (R-04, SPEC sec26), which passes them to the
// fabric as parameters -- see addr_rule_t below and the parameter lists of
// meds_s1_axi4_crossbar, meds_s1_axil_periph_subtree and meds_s1_axi_fabric.

package meds_s1_axi4_pkg;

  // ---------------------------------------------------------------------------
  // Backbone (SPEC sec18.2, INTERFACES.md sec3): AXI4, 40-bit address, 6-bit ID
  // AXI_DATA_W is the s1_ai / s1_linux width; s1_base and s1_nano use 64
  // (backbone.data_width in configs/*.yaml) -- open item: parameterise.
  // ---------------------------------------------------------------------------
  parameter int unsigned AXI_ADDR_W = 40;
  parameter int unsigned AXI_DATA_W = 256;
  parameter int unsigned AXI_STRB_W = AXI_DATA_W / 8;
  parameter int unsigned AXI_ID_W   = 6;

  // Narrow masters (I$, D$, Debug DM) are 64-bit and go through an upsizer.
  parameter int unsigned NARROW_DATA_W = 64;
  parameter int unsigned NARROW_STRB_W = NARROW_DATA_W / 8;

  // Outstanding transactions a master may have in flight per direction.
  parameter int unsigned MAX_OUTSTANDING = 4;
  parameter int unsigned OUT_CNT_W       = 3;

  // The AXI4-Lite subtree's types and widths are NOT declared here: they come
  // from meds_s1_lite_pkg (INTERFACES.md section 3, I4, 64-bit data).

  // ---------------------------------------------------------------------------
  // AXI encodings
  // ---------------------------------------------------------------------------
  // NOTE: meds_s1_lite_pkg declares RESP_OKAY/SLVERR/DECERR too, with the same
  // values. A module that needs both packages imports this one with a wildcard
  // and refers to the Lite ones as meds_s1_lite_pkg::RESP_*.
  parameter logic [1:0] RESP_OKAY   = 2'b00;
  parameter logic [1:0] RESP_EXOKAY = 2'b01;
  parameter logic [1:0] RESP_SLVERR = 2'b10; // slave exists, access refused
  parameter logic [1:0] RESP_DECERR = 2'b11; // nothing at this address

  parameter logic [1:0] BURST_FIXED = 2'b00;
  parameter logic [1:0] BURST_INCR  = 2'b01;
  parameter logic [1:0] BURST_WRAP  = 2'b10;

  // ---------------------------------------------------------------------------
  // Address rules -- the format the generator (R-04) emits the memory map in.
  //
  // One rule per region in configs/*.yaml memory_map. An address A matches a
  // rule when base <= A < base + size; the access goes to port `idx` and the
  // address the port sees is A - base + remap. For every ordinary region
  // remap == base (address unchanged). For an `alias_of:` region, remap is the
  // base of the region it aliases, so e.g. dram_uncached (0x1_0000_0000) reaches
  // the DRAM controller as 0x8000_0000 + offset.
  // Rules must not overlap (the generator validates this before it emits).
  // An address that matches no rule gets DECERR.
  // ---------------------------------------------------------------------------
  parameter int unsigned RULE_IDX_W = 8;

  typedef struct packed {
    logic [RULE_IDX_W-1:0] idx;    // target port
    logic [AXI_ADDR_W-1:0] base;
    logic [AXI_ADDR_W-1:0] size;
    logic [AXI_ADDR_W-1:0] remap;  // == base unless the region is an alias
  } addr_rule_t;

  // log2 rounded up, at least 1 -- for index widths derived from counts.
  function automatic int unsigned idx_w(input int unsigned n);
    return (n > 1) ? $clog2(n) : 1;
  endfunction

  // ---------------------------------------------------------------------------
  // Mandatory accelerator cfg register map (SPEC sec20.2, normative). Every
  // accelerator implements these in its own cfg slave; the constants live
  // here for drivers/BSP and the socket conformance testbench (sec28.3).
  // ---------------------------------------------------------------------------
  parameter logic [15:0] ACC_REG_ID          = 16'h0000; // RO
  parameter logic [15:0] ACC_REG_VERSION     = 16'h0004; // RO {major[15:0], minor[15:0]}
  parameter logic [15:0] ACC_REG_CTRL        = 16'h0008; // RW [0]start [1]abort [2]irq_en
  parameter logic [15:0] ACC_REG_STATUS      = 16'h000C; // RO [0]busy [1]done [2]error [7:4]errcode
  parameter logic [15:0] ACC_REG_IRQ_STATUS  = 16'h0010; // W1C
  parameter logic [15:0] ACC_REG_CAPABILITY  = 16'h0014; // RO
  parameter logic [15:0] ACC_REG_PERF_CYCLES = 16'h0018; // RO
  parameter logic [15:0] ACC_REG_PERF_STALLS = 16'h001C; // RO
  parameter logic [15:0] ACC_REG_CUSTOM_BASE = 16'h0020; // accelerator-specific

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------
  // Address of the next beat of a burst (AXI4 spec A3.4.1).
  function automatic logic [AXI_ADDR_W-1:0] axi_next_addr(input logic [AXI_ADDR_W-1:0] addr,
                                                          input logic [2:0] size,
                                                          input logic [7:0] len,
                                                          input logic [1:0] burst);
    logic [AXI_ADDR_W-1:0] step, aligned, wrap_bytes, wrap_base, nxt;
    step       = AXI_ADDR_W'(1) << size;
    aligned    = addr & ~(step - 1);
    wrap_bytes = step * (AXI_ADDR_W'(len) + 1);
    wrap_base  = addr & ~(wrap_bytes - 1);
    nxt        = aligned + step;
    if (burst == BURST_FIXED) return addr;
    if (burst == BURST_WRAP && nxt == wrap_base + wrap_bytes) return wrap_base;
    return nxt;
  endfunction

  // Worst of two responses (DECERR > SLVERR > OKAY).
  function automatic logic [1:0] resp_merge(input logic [1:0] a, input logic [1:0] b);
    return (a > b) ? a : b;
  endfunction

endpackage : meds_s1_axi4_pkg
