// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// meds_s1_axil_periph_subtree -- the "AXI4-Lite bridge -> periph" crossbar
// slave of SPEC Figure 1 / Figure 10. AXI4 256-bit in; one I4 AXI4-Lite port
// per peripheral out -- lite_req_t / lite_rsp_t from meds_s1_lite_pkg, 64-bit
// data (INTERFACES.md sec3, SPEC sec24).
//
// Which peripherals exist, and where, is NOT written here: NUM_PERIPH and the
// rule table RULES (rule.idx = peripheral port) come from configs/*.yaml
// through the SoC generator (R-04). For s1_ai today that is clint, plic and
// uart0. An address in the subtree that matches no rule gets DECERR.
//
// Structure: meds_s1_axi4_to_axil (width/burst conversion) followed by
// meds_s1_axil_demux (address routing). Lite addresses are the full 40-bit
// address; each peripheral's meds_s1_lite_regif keeps the low ADDR_W bits.
// Connect a peripheral with one line per direction, e.g. for port k:
//   .lite_req_i(p_req_o[k]), .lite_rsp_o(p_rsp_i[k])

module meds_s1_axil_periph_subtree
  import meds_s1_axi4_pkg::*;
#(
  parameter int unsigned              ID_W       = AXI_ID_W + 3, // crossbar SID_W
  parameter int unsigned              NUM_PERIPH = 1,
  parameter int unsigned              N_RULES    = 1,
  parameter addr_rule_t [N_RULES-1:0] RULES      = '0
) (
  input  logic                                   clk_i,
  input  logic                                   rst_ni,

  // ---------------- AXI4 slave side (crossbar slot SLV_PERIPH) ----------------
  input  logic [ID_W-1:0]                   axi_awid_i,
  input  logic [AXI_ADDR_W-1:0]                  axi_awaddr_i,
  input  logic [7:0]                             axi_awlen_i,
  input  logic [2:0]                             axi_awsize_i,
  input  logic [1:0]                             axi_awburst_i,
  input  logic                                   axi_awvalid_i,
  output logic                                   axi_awready_o,
  input  logic [AXI_DATA_W-1:0]                  axi_wdata_i,
  input  logic [AXI_STRB_W-1:0]                  axi_wstrb_i,
  input  logic                                   axi_wlast_i,
  input  logic                                   axi_wvalid_i,
  output logic                                   axi_wready_o,
  output logic [ID_W-1:0]                   axi_bid_o,
  output logic [1:0]                             axi_bresp_o,
  output logic                                   axi_bvalid_o,
  input  logic                                   axi_bready_i,
  input  logic [ID_W-1:0]                   axi_arid_i,
  input  logic [AXI_ADDR_W-1:0]                  axi_araddr_i,
  input  logic [7:0]                             axi_arlen_i,
  input  logic [2:0]                             axi_arsize_i,
  input  logic [1:0]                             axi_arburst_i,
  input  logic                                   axi_arvalid_i,
  output logic                                   axi_arready_o,
  output logic [ID_W-1:0]                   axi_rid_o,
  output logic [AXI_DATA_W-1:0]                  axi_rdata_o,
  output logic [1:0]                             axi_rresp_o,
  output logic                                   axi_rlast_o,
  output logic                                   axi_rvalid_o,
  input  logic                                   axi_rready_i,

  // ---------------- one I4 AXI4-Lite port per peripheral (index = rule.idx) ----------------
  output meds_s1_lite_pkg::lite_req_t [NUM_PERIPH-1:0] p_req_o,
  input  meds_s1_lite_pkg::lite_rsp_t [NUM_PERIPH-1:0] p_rsp_i
);

  // Single I4 AXI4-Lite bus between the converter and the demux.
  meds_s1_lite_pkg::lite_req_t l_req;
  meds_s1_lite_pkg::lite_rsp_t l_rsp;

  meds_s1_axi4_to_axil #(.ID_W(ID_W)) u_to_axil (
    .clk_i       (clk_i),
    .rst_ni      (rst_ni),
    .awid_i      (axi_awid_i),
    .awaddr_i    (axi_awaddr_i),
    .awlen_i     (axi_awlen_i),
    .awsize_i    (axi_awsize_i),
    .awburst_i   (axi_awburst_i),
    .awvalid_i   (axi_awvalid_i),
    .awready_o   (axi_awready_o),
    .wdata_i     (axi_wdata_i),
    .wstrb_i     (axi_wstrb_i),
    .wlast_i     (axi_wlast_i),
    .wvalid_i    (axi_wvalid_i),
    .wready_o    (axi_wready_o),
    .bid_o       (axi_bid_o),
    .bresp_o     (axi_bresp_o),
    .bvalid_o    (axi_bvalid_o),
    .bready_i    (axi_bready_i),
    .arid_i      (axi_arid_i),
    .araddr_i    (axi_araddr_i),
    .arlen_i     (axi_arlen_i),
    .arsize_i    (axi_arsize_i),
    .arburst_i   (axi_arburst_i),
    .arvalid_i   (axi_arvalid_i),
    .arready_o   (axi_arready_o),
    .rid_o       (axi_rid_o),
    .rdata_o     (axi_rdata_o),
    .rresp_o     (axi_rresp_o),
    .rlast_o     (axi_rlast_o),
    .rvalid_o    (axi_rvalid_o),
    .rready_i    (axi_rready_i),
    .lite_req_o  (l_req),
    .lite_rsp_i  (l_rsp)
  );

  // Decode of the current Lite addresses, from the generated rule table.
  localparam int unsigned PIDX_W = idx_w(NUM_PERIPH);
  logic              aw_hit, ar_hit;
  logic [PIDX_W-1:0] aw_sel, ar_sel;
  logic [AXI_ADDR_W-1:0] unused_aw_addr, unused_ar_addr;   // no remap on the subtree

  meds_s1_addr_decode #(.N_RULES(N_RULES), .IDX_W(PIDX_W), .RULES(RULES)) u_aw_dec (
    .addr_i (l_req.aw.addr), .hit_o (aw_hit), .idx_o (aw_sel), .addr_o (unused_aw_addr));
  meds_s1_addr_decode #(.N_RULES(N_RULES), .IDX_W(PIDX_W), .RULES(RULES)) u_ar_dec (
    .addr_i (l_req.ar.addr), .hit_o (ar_hit), .idx_o (ar_sel), .addr_o (unused_ar_addr));

  meds_s1_axil_demux #(.N(NUM_PERIPH), .SW(PIDX_W)) u_demux (
    .clk_i    (clk_i),
    .rst_ni   (rst_ni),
    .aw_hit_i (aw_hit),
    .aw_sel_i (aw_sel),
    .ar_hit_i (ar_hit),
    .ar_sel_i (ar_sel),
    .req_i    (l_req),
    .rsp_o    (l_rsp),
    .req_o    (p_req_o),
    .rsp_i    (p_rsp_i)
  );

endmodule : meds_s1_axil_periph_subtree
