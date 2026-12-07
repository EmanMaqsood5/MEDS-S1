// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// meds_s1_addr_decode -- the fabric's address decoder, driven entirely by a
// rule table (meds_s1_axi4_pkg::addr_rule_t). The table comes from
// configs/*.yaml through the SoC generator (R-04, SPEC sec26); this module
// contains no address of its own.
//
//   hit_o   1 when addr_i falls in exactly one rule (rules never overlap)
//   idx_o   that rule's port index (0 when no rule matches)
//   addr_o  addr_i - base + remap of the matching rule (addr_i when no match),
//           which folds alias regions such as dram_uncached onto their target
//
// Purely combinational.

module meds_s1_addr_decode
  import meds_s1_axi4_pkg::*;
#(
  parameter int unsigned                   N_RULES = 1,
  parameter int unsigned                   IDX_W   = 1,
  parameter addr_rule_t [N_RULES-1:0]      RULES   = '0
) (
  input  logic [AXI_ADDR_W-1:0] addr_i,
  output logic                  hit_o,
  output logic [IDX_W-1:0]      idx_o,
  output logic [AXI_ADDR_W-1:0] addr_o
);

  always_comb begin
    hit_o  = 1'b0;
    idx_o  = '0;
    addr_o = addr_i;
    for (int r = 0; r < int'(N_RULES); r++) begin
      if (addr_i >= RULES[r].base && addr_i < RULES[r].base + RULES[r].size) begin
        hit_o  = 1'b1;
        idx_o  = IDX_W'(RULES[r].idx);
        addr_o = addr_i - RULES[r].base + RULES[r].remap;
      end
    end
  end

endmodule : meds_s1_addr_decode
