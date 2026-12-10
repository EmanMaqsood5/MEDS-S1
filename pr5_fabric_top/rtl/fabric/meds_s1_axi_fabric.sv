// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// meds_s1_axi_fabric -- the MEDS-S1 bus fabric (SPEC sec18, Figure 10),
// configured entirely by parameters. Every count and every address comes from
// configs/*.yaml through the SoC generator (R-04, SPEC sec26); this file
// contains no address and no configuration-specific number.
//
//   narrow masters n[0..N_NARROW-1] (64-bit) --[upsizer]--+
//   wide masters   w[0..N_WIDE-1]  (256-bit) -------------+--> AXI4 crossbar
//                                                               |
//        +------------------------------------------------------+
//        +--> mem[0..N_MEM-1]   AXI4 memory slaves (bootrom, sram, dram, ...)
//        +--> sk[0..N_SOCK-1]   [to_axil] --> socket cfg port (I4)
//        +--> p[0..NUM_PERIPH-1] [periph subtree] --> peripheral ports (I4)
//
// PORT NUMBERING CONTRACT (what the generator must follow):
//   crossbar masters : 0 .. N_NARROW-1            = n[0..]
//                      N_NARROW .. +N_WIDE-1      = w[0..]
//   crossbar slaves  : 0 .. N_MEM-1               = mem[0..]
//                      N_MEM .. +N_SOCK-1         = sk[0..] (socket cfg windows)
//                      N_MEM + N_SOCK             = the peripheral subtree
//   XBAR_RULES[*].idx  uses the crossbar slave numbers above.
//   PERIPH_RULES[*].idx uses the peripheral port numbers p[0..NUM_PERIPH-1].
//   An alias region (alias_of: in the YAML) is a rule with remap = the base of
//   the region it aliases; the memory slave then only ever sees the target's
//   addresses (e.g. dram_uncached reaches the DRAM port as 0x8000_0000 + off).
//
// A count may be 0 (s1_nano has no wide masters and no sockets). The port
// arrays are then 1 entry wide and unused: drive their inputs to 0 (or
// LITE_RSP_IDLE for sk_rsp_i) and leave the outputs open.
//
// Memory slaves see SID_W-wide IDs and must echo them back unchanged.
// Socket cfg and peripheral ports are I4 AXI4-Lite (meds_s1_lite_pkg:
// lite_req_t / lite_rsp_t, 64-bit data) with the full 40-bit address.

module meds_s1_axi_fabric
  import meds_s1_axi4_pkg::*;
#(
  parameter int unsigned                     N_NARROW       = 1,
  parameter int unsigned                     N_WIDE         = 0,
  parameter int unsigned                     N_MEM          = 1,
  parameter int unsigned                     N_SOCK         = 0,
  parameter int unsigned                     NUM_PERIPH     = 1,
  parameter int unsigned                     XBAR_N_RULES   = 1,
  parameter addr_rule_t [XBAR_N_RULES-1:0]   XBAR_RULES     = '0,
  parameter int unsigned                     PERIPH_N_RULES = 1,
  parameter addr_rule_t [PERIPH_N_RULES-1:0] PERIPH_RULES   = '0,
  // Derived -- do not override.
  parameter int unsigned NUM_MASTERS = N_NARROW + N_WIDE,
  parameter int unsigned NUM_SLAVES  = N_MEM + N_SOCK + 1,
  parameter int unsigned SID_W       = AXI_ID_W + idx_w(N_NARROW + N_WIDE),
  parameter int unsigned NN = (N_NARROW > 0) ? N_NARROW : 1,   // port array sizes
  parameter int unsigned NW = (N_WIDE   > 0) ? N_WIDE   : 1,
  parameter int unsigned NK = (N_SOCK   > 0) ? N_SOCK   : 1
) (
  input  logic clk_i,
  input  logic rst_ni,

  // ---------------- narrow 64-bit masters (I$, D$, Debug DM, ...) ----------------
  input  logic [NN-1:0][AXI_ID_W-1:0]      n_awid_i,
  input  logic [NN-1:0][AXI_ADDR_W-1:0]    n_awaddr_i,
  input  logic [NN-1:0][7:0]               n_awlen_i,
  input  logic [NN-1:0][2:0]               n_awsize_i,
  input  logic [NN-1:0][1:0]               n_awburst_i,
  input  logic [NN-1:0]                    n_awvalid_i,
  output logic [NN-1:0]                    n_awready_o,
  input  logic [NN-1:0][NARROW_DATA_W-1:0] n_wdata_i,
  input  logic [NN-1:0][NARROW_STRB_W-1:0] n_wstrb_i,
  input  logic [NN-1:0]                    n_wlast_i,
  input  logic [NN-1:0]                    n_wvalid_i,
  output logic [NN-1:0]                    n_wready_o,
  output logic [NN-1:0][AXI_ID_W-1:0]      n_bid_o,
  output logic [NN-1:0][1:0]               n_bresp_o,
  output logic [NN-1:0]                    n_bvalid_o,
  input  logic [NN-1:0]                    n_bready_i,
  input  logic [NN-1:0][AXI_ID_W-1:0]      n_arid_i,
  input  logic [NN-1:0][AXI_ADDR_W-1:0]    n_araddr_i,
  input  logic [NN-1:0][7:0]               n_arlen_i,
  input  logic [NN-1:0][2:0]               n_arsize_i,
  input  logic [NN-1:0][1:0]               n_arburst_i,
  input  logic [NN-1:0]                    n_arvalid_i,
  output logic [NN-1:0]                    n_arready_o,
  output logic [NN-1:0][AXI_ID_W-1:0]      n_rid_o,
  output logic [NN-1:0][NARROW_DATA_W-1:0] n_rdata_o,
  output logic [NN-1:0][1:0]               n_rresp_o,
  output logic [NN-1:0]                    n_rlast_o,
  output logic [NN-1:0]                    n_rvalid_o,
  input  logic [NN-1:0]                    n_rready_i,

  // ---------------- wide 256-bit masters (MXIF, socket DMA, ...) ----------------
  input  logic [NW-1:0][AXI_ID_W-1:0]      w_awid_i,
  input  logic [NW-1:0][AXI_ADDR_W-1:0]    w_awaddr_i,
  input  logic [NW-1:0][7:0]               w_awlen_i,
  input  logic [NW-1:0][2:0]               w_awsize_i,
  input  logic [NW-1:0][1:0]               w_awburst_i,
  input  logic [NW-1:0]                    w_awvalid_i,
  output logic [NW-1:0]                    w_awready_o,
  input  logic [NW-1:0][AXI_DATA_W-1:0]    w_wdata_i,
  input  logic [NW-1:0][AXI_STRB_W-1:0]    w_wstrb_i,
  input  logic [NW-1:0]                    w_wlast_i,
  input  logic [NW-1:0]                    w_wvalid_i,
  output logic [NW-1:0]                    w_wready_o,
  output logic [NW-1:0][AXI_ID_W-1:0]      w_bid_o,
  output logic [NW-1:0][1:0]               w_bresp_o,
  output logic [NW-1:0]                    w_bvalid_o,
  input  logic [NW-1:0]                    w_bready_i,
  input  logic [NW-1:0][AXI_ID_W-1:0]      w_arid_i,
  input  logic [NW-1:0][AXI_ADDR_W-1:0]    w_araddr_i,
  input  logic [NW-1:0][7:0]               w_arlen_i,
  input  logic [NW-1:0][2:0]               w_arsize_i,
  input  logic [NW-1:0][1:0]               w_arburst_i,
  input  logic [NW-1:0]                    w_arvalid_i,
  output logic [NW-1:0]                    w_arready_o,
  output logic [NW-1:0][AXI_ID_W-1:0]      w_rid_o,
  output logic [NW-1:0][AXI_DATA_W-1:0]    w_rdata_o,
  output logic [NW-1:0][1:0]               w_rresp_o,
  output logic [NW-1:0]                    w_rlast_o,
  output logic [NW-1:0]                    w_rvalid_o,
  input  logic [NW-1:0]                    w_rready_i,

  // ---------------- AXI4 memory slaves ----------------
  output logic [N_MEM-1:0][SID_W-1:0]      mem_awid_o,
  output logic [N_MEM-1:0][AXI_ADDR_W-1:0] mem_awaddr_o,
  output logic [N_MEM-1:0][7:0]            mem_awlen_o,
  output logic [N_MEM-1:0][2:0]            mem_awsize_o,
  output logic [N_MEM-1:0][1:0]            mem_awburst_o,
  output logic [N_MEM-1:0]                 mem_awvalid_o,
  input  logic [N_MEM-1:0]                 mem_awready_i,
  output logic [N_MEM-1:0][AXI_DATA_W-1:0] mem_wdata_o,
  output logic [N_MEM-1:0][AXI_STRB_W-1:0] mem_wstrb_o,
  output logic [N_MEM-1:0]                 mem_wlast_o,
  output logic [N_MEM-1:0]                 mem_wvalid_o,
  input  logic [N_MEM-1:0]                 mem_wready_i,
  input  logic [N_MEM-1:0][SID_W-1:0]      mem_bid_i,
  input  logic [N_MEM-1:0][1:0]            mem_bresp_i,
  input  logic [N_MEM-1:0]                 mem_bvalid_i,
  output logic [N_MEM-1:0]                 mem_bready_o,
  output logic [N_MEM-1:0][SID_W-1:0]      mem_arid_o,
  output logic [N_MEM-1:0][AXI_ADDR_W-1:0] mem_araddr_o,
  output logic [N_MEM-1:0][7:0]            mem_arlen_o,
  output logic [N_MEM-1:0][2:0]            mem_arsize_o,
  output logic [N_MEM-1:0][1:0]            mem_arburst_o,
  output logic [N_MEM-1:0]                 mem_arvalid_o,
  input  logic [N_MEM-1:0]                 mem_arready_i,
  input  logic [N_MEM-1:0][SID_W-1:0]      mem_rid_i,
  input  logic [N_MEM-1:0][AXI_DATA_W-1:0] mem_rdata_i,
  input  logic [N_MEM-1:0][1:0]            mem_rresp_i,
  input  logic [N_MEM-1:0]                 mem_rlast_i,
  input  logic [N_MEM-1:0]                 mem_rvalid_i,
  output logic [N_MEM-1:0]                 mem_rready_o,

  // ---------------- socket cfg ports, I4 (INTERFACES.md sec4) ----------------
  // Connect to meds_s1_accel_socket as .cfg_req_i(sk_req_o[k]), .cfg_rsp_o(sk_rsp_i[k]).
  output meds_s1_lite_pkg::lite_req_t [NK-1:0]         sk_req_o,
  input  meds_s1_lite_pkg::lite_rsp_t [NK-1:0]         sk_rsp_i,

  // ---------------- peripheral ports, I4 ----------------
  // Connect as .lite_req_i(p_req_o[k]), .lite_rsp_o(p_rsp_i[k]).
  output meds_s1_lite_pkg::lite_req_t [NUM_PERIPH-1:0] p_req_o,
  input  meds_s1_lite_pkg::lite_rsp_t [NUM_PERIPH-1:0] p_rsp_i,

  // ---------------- performance events (SPEC sec12) ----------------
  output logic [7:0] evt_axi_read_beats_o,
  output logic [7:0] evt_axi_write_beats_o,
  output logic [7:0] evt_axi_read_outstanding_o,
  output logic [7:0] evt_axi_arb_stall_o
);

  localparam int unsigned NM      = NUM_MASTERS;
  localparam int unsigned NS      = NUM_SLAVES;
  localparam int unsigned S_SOCK0 = N_MEM;            // first socket slave
  localparam int unsigned S_PER   = N_MEM + N_SOCK;   // peripheral subtree slave

  // ===========================================================================
  // Crossbar master side
  // ===========================================================================
  logic [NM-1:0][AXI_ID_W-1:0]   xm_awid, xm_bid, xm_arid, xm_rid;
  logic [NM-1:0][AXI_ADDR_W-1:0] xm_awaddr, xm_araddr;
  logic [NM-1:0][7:0]            xm_awlen, xm_arlen;
  logic [NM-1:0][2:0]            xm_awsize, xm_arsize;
  logic [NM-1:0][1:0]            xm_awburst, xm_arburst, xm_bresp, xm_rresp;
  logic [NM-1:0]                 xm_awvalid, xm_awready, xm_wlast, xm_wvalid, xm_wready;
  logic [NM-1:0]                 xm_bvalid, xm_bready, xm_arvalid, xm_arready;
  logic [NM-1:0]                 xm_rlast, xm_rvalid, xm_rready;
  logic [NM-1:0][AXI_DATA_W-1:0] xm_wdata, xm_rdata;
  logic [NM-1:0][AXI_STRB_W-1:0] xm_wstrb;

  // Narrow masters through upsizers: crossbar master n
  for (genvar n = 0; n < int'(N_NARROW); n++) begin : g_narrow
    meds_s1_axi4_upsizer u_upsizer (
      .clk_i       (clk_i),
      .rst_ni      (rst_ni),
      .m_awid_i    (n_awid_i[n]),    .m_awaddr_i (n_awaddr_i[n]), .m_awlen_i (n_awlen_i[n]),
      .m_awsize_i  (n_awsize_i[n]),  .m_awburst_i(n_awburst_i[n]),
      .m_awvalid_i (n_awvalid_i[n]), .m_awready_o(n_awready_o[n]),
      .m_wdata_i   (n_wdata_i[n]),   .m_wstrb_i  (n_wstrb_i[n]),  .m_wlast_i (n_wlast_i[n]),
      .m_wvalid_i  (n_wvalid_i[n]),  .m_wready_o (n_wready_o[n]),
      .m_bid_o     (n_bid_o[n]),     .m_bresp_o  (n_bresp_o[n]),
      .m_bvalid_o  (n_bvalid_o[n]),  .m_bready_i (n_bready_i[n]),
      .m_arid_i    (n_arid_i[n]),    .m_araddr_i (n_araddr_i[n]), .m_arlen_i (n_arlen_i[n]),
      .m_arsize_i  (n_arsize_i[n]),  .m_arburst_i(n_arburst_i[n]),
      .m_arvalid_i (n_arvalid_i[n]), .m_arready_o(n_arready_o[n]),
      .m_rid_o     (n_rid_o[n]),     .m_rdata_o  (n_rdata_o[n]),  .m_rresp_o (n_rresp_o[n]),
      .m_rlast_o   (n_rlast_o[n]),   .m_rvalid_o (n_rvalid_o[n]), .m_rready_i(n_rready_i[n]),
      .s_awid_o    (xm_awid[n]),     .s_awaddr_o (xm_awaddr[n]),  .s_awlen_o (xm_awlen[n]),
      .s_awsize_o  (xm_awsize[n]),   .s_awburst_o(xm_awburst[n]),
      .s_awvalid_o (xm_awvalid[n]),  .s_awready_i(xm_awready[n]),
      .s_wdata_o   (xm_wdata[n]),    .s_wstrb_o  (xm_wstrb[n]),   .s_wlast_o (xm_wlast[n]),
      .s_wvalid_o  (xm_wvalid[n]),   .s_wready_i (xm_wready[n]),
      .s_bid_i     (xm_bid[n]),      .s_bresp_i  (xm_bresp[n]),
      .s_bvalid_i  (xm_bvalid[n]),   .s_bready_o (xm_bready[n]),
      .s_arid_o    (xm_arid[n]),     .s_araddr_o (xm_araddr[n]),  .s_arlen_o (xm_arlen[n]),
      .s_arsize_o  (xm_arsize[n]),   .s_arburst_o(xm_arburst[n]),
      .s_arvalid_o (xm_arvalid[n]),  .s_arready_i(xm_arready[n]),
      .s_rid_i     (xm_rid[n]),      .s_rdata_i  (xm_rdata[n]),   .s_rresp_i (xm_rresp[n]),
      .s_rlast_i   (xm_rlast[n]),    .s_rvalid_i (xm_rvalid[n]),  .s_rready_o(xm_rready[n])
    );
  end

  // Wide masters straight in: crossbar master N_NARROW + w
  for (genvar w = 0; w < int'(N_WIDE); w++) begin : g_wide
    localparam int unsigned XI = N_NARROW + w;
    assign xm_awid[XI]    = w_awid_i[w];
    assign xm_awaddr[XI]  = w_awaddr_i[w];
    assign xm_awlen[XI]   = w_awlen_i[w];
    assign xm_awsize[XI]  = w_awsize_i[w];
    assign xm_awburst[XI] = w_awburst_i[w];
    assign xm_awvalid[XI] = w_awvalid_i[w];
    assign w_awready_o[w] = xm_awready[XI];
    assign xm_wdata[XI]   = w_wdata_i[w];
    assign xm_wstrb[XI]   = w_wstrb_i[w];
    assign xm_wlast[XI]   = w_wlast_i[w];
    assign xm_wvalid[XI]  = w_wvalid_i[w];
    assign w_wready_o[w]  = xm_wready[XI];
    assign w_bid_o[w]     = xm_bid[XI];
    assign w_bresp_o[w]   = xm_bresp[XI];
    assign w_bvalid_o[w]  = xm_bvalid[XI];
    assign xm_bready[XI]  = w_bready_i[w];
    assign xm_arid[XI]    = w_arid_i[w];
    assign xm_araddr[XI]  = w_araddr_i[w];
    assign xm_arlen[XI]   = w_arlen_i[w];
    assign xm_arsize[XI]  = w_arsize_i[w];
    assign xm_arburst[XI] = w_arburst_i[w];
    assign xm_arvalid[XI] = w_arvalid_i[w];
    assign w_arready_o[w] = xm_arready[XI];
    assign w_rid_o[w]     = xm_rid[XI];
    assign w_rdata_o[w]   = xm_rdata[XI];
    assign w_rresp_o[w]   = xm_rresp[XI];
    assign w_rlast_o[w]   = xm_rlast[XI];
    assign w_rvalid_o[w]  = xm_rvalid[XI];
    assign xm_rready[XI]  = w_rready_i[w];
  end
  if (N_WIDE == 0) begin : g_no_wide
    assign w_awready_o = '0; assign w_wready_o = '0; assign w_bid_o   = '0; assign w_bresp_o = '0;
    assign w_bvalid_o  = '0; assign w_arready_o = '0; assign w_rid_o  = '0; assign w_rdata_o = '0;
    assign w_rresp_o   = '0; assign w_rlast_o  = '0; assign w_rvalid_o = '0;
    // No wide masters in this configuration: the 1-entry port array is unused.
    logic unused_ok;
    assign unused_ok = (|w_awid_i) | (|w_awaddr_i) | (|w_awlen_i) | (|w_awsize_i) | (|w_awburst_i)
                     | (|w_awvalid_i) | (|w_wdata_i) | (|w_wstrb_i) | (|w_wlast_i) | (|w_wvalid_i)
                     | (|w_bready_i) | (|w_arid_i) | (|w_araddr_i) | (|w_arlen_i) | (|w_arsize_i)
                     | (|w_arburst_i) | (|w_arvalid_i) | (|w_rready_i);
  end

  // ===========================================================================
  // Crossbar
  // ===========================================================================
  logic [NS-1:0][SID_W-1:0]      xs_awid, xs_bid, xs_arid, xs_rid;
  logic [NS-1:0][AXI_ADDR_W-1:0] xs_awaddr, xs_araddr;
  logic [NS-1:0][7:0]            xs_awlen, xs_arlen;
  logic [NS-1:0][2:0]            xs_awsize, xs_arsize;
  logic [NS-1:0][1:0]            xs_awburst, xs_arburst, xs_bresp, xs_rresp;
  logic [NS-1:0]                 xs_awvalid, xs_awready, xs_wlast, xs_wvalid, xs_wready;
  logic [NS-1:0]                 xs_bvalid, xs_bready, xs_arvalid, xs_arready;
  logic [NS-1:0]                 xs_rlast, xs_rvalid, xs_rready;
  logic [NS-1:0][AXI_DATA_W-1:0] xs_wdata, xs_rdata;
  logic [NS-1:0][AXI_STRB_W-1:0] xs_wstrb;

  meds_s1_axi4_crossbar #(
    .NUM_MASTERS (NM),
    .NUM_SLAVES  (NS),
    .N_RULES     (XBAR_N_RULES),
    .RULES       (XBAR_RULES)
  ) u_xbar (
    .clk_i (clk_i), .rst_ni (rst_ni),
    .m_awid_i (xm_awid), .m_awaddr_i (xm_awaddr), .m_awlen_i (xm_awlen), .m_awsize_i (xm_awsize),
    .m_awburst_i (xm_awburst), .m_awvalid_i (xm_awvalid), .m_awready_o (xm_awready),
    .m_wdata_i (xm_wdata), .m_wstrb_i (xm_wstrb), .m_wlast_i (xm_wlast),
    .m_wvalid_i (xm_wvalid), .m_wready_o (xm_wready),
    .m_bid_o (xm_bid), .m_bresp_o (xm_bresp), .m_bvalid_o (xm_bvalid), .m_bready_i (xm_bready),
    .m_arid_i (xm_arid), .m_araddr_i (xm_araddr), .m_arlen_i (xm_arlen), .m_arsize_i (xm_arsize),
    .m_arburst_i (xm_arburst), .m_arvalid_i (xm_arvalid), .m_arready_o (xm_arready),
    .m_rid_o (xm_rid), .m_rdata_o (xm_rdata), .m_rresp_o (xm_rresp), .m_rlast_o (xm_rlast),
    .m_rvalid_o (xm_rvalid), .m_rready_i (xm_rready),
    .s_awid_o (xs_awid), .s_awaddr_o (xs_awaddr), .s_awlen_o (xs_awlen), .s_awsize_o (xs_awsize),
    .s_awburst_o (xs_awburst), .s_awvalid_o (xs_awvalid), .s_awready_i (xs_awready),
    .s_wdata_o (xs_wdata), .s_wstrb_o (xs_wstrb), .s_wlast_o (xs_wlast),
    .s_wvalid_o (xs_wvalid), .s_wready_i (xs_wready),
    .s_bid_i (xs_bid), .s_bresp_i (xs_bresp), .s_bvalid_i (xs_bvalid), .s_bready_o (xs_bready),
    .s_arid_o (xs_arid), .s_araddr_o (xs_araddr), .s_arlen_o (xs_arlen), .s_arsize_o (xs_arsize),
    .s_arburst_o (xs_arburst), .s_arvalid_o (xs_arvalid), .s_arready_i (xs_arready),
    .s_rid_i (xs_rid), .s_rdata_i (xs_rdata), .s_rresp_i (xs_rresp), .s_rlast_i (xs_rlast),
    .s_rvalid_i (xs_rvalid), .s_rready_o (xs_rready),
    .evt_axi_read_beats_o       (evt_axi_read_beats_o),
    .evt_axi_write_beats_o      (evt_axi_write_beats_o),
    .evt_axi_read_outstanding_o (evt_axi_read_outstanding_o),
    .evt_axi_arb_stall_o        (evt_axi_arb_stall_o)
  );

  // ===========================================================================
  // Memory slaves 0 .. N_MEM-1: plain AXI4 pass-through (aliases were already
  // remapped by the crossbar's rule table)
  // ===========================================================================
  for (genvar s = 0; s < int'(N_MEM); s++) begin : g_mem
    assign mem_awid_o[s]    = xs_awid[s];
    assign mem_awaddr_o[s]  = xs_awaddr[s];
    assign mem_awlen_o[s]   = xs_awlen[s];
    assign mem_awsize_o[s]  = xs_awsize[s];
    assign mem_awburst_o[s] = xs_awburst[s];
    assign mem_awvalid_o[s] = xs_awvalid[s];
    assign xs_awready[s]    = mem_awready_i[s];
    assign mem_wdata_o[s]   = xs_wdata[s];
    assign mem_wstrb_o[s]   = xs_wstrb[s];
    assign mem_wlast_o[s]   = xs_wlast[s];
    assign mem_wvalid_o[s]  = xs_wvalid[s];
    assign xs_wready[s]     = mem_wready_i[s];
    assign xs_bid[s]        = mem_bid_i[s];
    assign xs_bresp[s]      = mem_bresp_i[s];
    assign xs_bvalid[s]     = mem_bvalid_i[s];
    assign mem_bready_o[s]  = xs_bready[s];
    assign mem_arid_o[s]    = xs_arid[s];
    assign mem_araddr_o[s]  = xs_araddr[s];
    assign mem_arlen_o[s]   = xs_arlen[s];
    assign mem_arsize_o[s]  = xs_arsize[s];
    assign mem_arburst_o[s] = xs_arburst[s];
    assign mem_arvalid_o[s] = xs_arvalid[s];
    assign xs_arready[s]    = mem_arready_i[s];
    assign xs_rid[s]        = mem_rid_i[s];
    assign xs_rdata[s]      = mem_rdata_i[s];
    assign xs_rresp[s]      = mem_rresp_i[s];
    assign xs_rlast[s]      = mem_rlast_i[s];
    assign xs_rvalid[s]     = mem_rvalid_i[s];
    assign mem_rready_o[s]  = xs_rready[s];
  end

  // ===========================================================================
  // Socket cfg windows N_MEM .. N_MEM+N_SOCK-1: AXI4 -> I4 AXI4-Lite cfg port
  // ===========================================================================
  for (genvar k = 0; k < int'(N_SOCK); k++) begin : g_sock
    localparam int unsigned S = S_SOCK0 + k;
    meds_s1_axi4_to_axil #(.ID_W(SID_W)) u_cfg (
      .clk_i (clk_i), .rst_ni (rst_ni),
      .awid_i (xs_awid[S]), .awaddr_i (xs_awaddr[S]), .awlen_i (xs_awlen[S]), .awsize_i (xs_awsize[S]),
      .awburst_i (xs_awburst[S]), .awvalid_i (xs_awvalid[S]), .awready_o (xs_awready[S]),
      .wdata_i (xs_wdata[S]), .wstrb_i (xs_wstrb[S]), .wlast_i (xs_wlast[S]),
      .wvalid_i (xs_wvalid[S]), .wready_o (xs_wready[S]),
      .bid_o (xs_bid[S]), .bresp_o (xs_bresp[S]), .bvalid_o (xs_bvalid[S]), .bready_i (xs_bready[S]),
      .arid_i (xs_arid[S]), .araddr_i (xs_araddr[S]), .arlen_i (xs_arlen[S]), .arsize_i (xs_arsize[S]),
      .arburst_i (xs_arburst[S]), .arvalid_i (xs_arvalid[S]), .arready_o (xs_arready[S]),
      .rid_o (xs_rid[S]), .rdata_o (xs_rdata[S]), .rresp_o (xs_rresp[S]), .rlast_o (xs_rlast[S]),
      .rvalid_o (xs_rvalid[S]), .rready_i (xs_rready[S]),
      .lite_req_o (sk_req_o[k]), .lite_rsp_i (sk_rsp_i[k])
    );
  end
  if (N_SOCK == 0) begin : g_no_sock
    // No sockets in this configuration: the 1-entry port array is unused.
    assign sk_req_o = '0;
    logic unused_ok;
    assign unused_ok = |sk_rsp_i;
  end

  // ===========================================================================
  // Peripheral subtree (last crossbar slave)
  // ===========================================================================
  meds_s1_axil_periph_subtree #(
    .ID_W       (SID_W),
    .NUM_PERIPH (NUM_PERIPH),
    .N_RULES    (PERIPH_N_RULES),
    .RULES      (PERIPH_RULES)
  ) u_periph (
    .clk_i (clk_i), .rst_ni (rst_ni),
    .axi_awid_i (xs_awid[S_PER]), .axi_awaddr_i (xs_awaddr[S_PER]),
    .axi_awlen_i (xs_awlen[S_PER]), .axi_awsize_i (xs_awsize[S_PER]),
    .axi_awburst_i (xs_awburst[S_PER]), .axi_awvalid_i (xs_awvalid[S_PER]),
    .axi_awready_o (xs_awready[S_PER]),
    .axi_wdata_i (xs_wdata[S_PER]), .axi_wstrb_i (xs_wstrb[S_PER]),
    .axi_wlast_i (xs_wlast[S_PER]), .axi_wvalid_i (xs_wvalid[S_PER]),
    .axi_wready_o (xs_wready[S_PER]),
    .axi_bid_o (xs_bid[S_PER]), .axi_bresp_o (xs_bresp[S_PER]),
    .axi_bvalid_o (xs_bvalid[S_PER]), .axi_bready_i (xs_bready[S_PER]),
    .axi_arid_i (xs_arid[S_PER]), .axi_araddr_i (xs_araddr[S_PER]),
    .axi_arlen_i (xs_arlen[S_PER]), .axi_arsize_i (xs_arsize[S_PER]),
    .axi_arburst_i (xs_arburst[S_PER]), .axi_arvalid_i (xs_arvalid[S_PER]),
    .axi_arready_o (xs_arready[S_PER]),
    .axi_rid_o (xs_rid[S_PER]), .axi_rdata_o (xs_rdata[S_PER]),
    .axi_rresp_o (xs_rresp[S_PER]), .axi_rlast_o (xs_rlast[S_PER]),
    .axi_rvalid_o (xs_rvalid[S_PER]), .axi_rready_i (xs_rready[S_PER]),
    .p_req_o (p_req_o), .p_rsp_i (p_rsp_i)
  );

endmodule : meds_s1_axi_fabric
