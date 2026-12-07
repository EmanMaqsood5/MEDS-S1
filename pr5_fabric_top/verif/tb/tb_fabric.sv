// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// tb_fabric -- the complete meds_s1_axi_fabric, end to end:
//   3 narrow 64-bit masters (I$, D$, Debug DM) through the upsizers,
//   3 wide 256-bit masters (MXIF, Socket0 DMA, Socket1 DMA),
//   3 AXI4 memory models (Boot ROM, SRAM, DRAM), 2 socket cfg (I4) models,
//   7 peripheral AXI4-Lite models.
`timescale 1ns/1ps
module tb_fabric;
  import meds_s1_axi4_pkg::*;
  import tb_cfg_s1_ai_pkg::*;
  localparam IDW = AXI_ID_W, SIDW = AXI_SID_W, NP = NUM_PERIPH;
  logic clk = 0, rst_n = 0; always #5 clk = ~clk;
  int errors = 0, checks = 0;
  task automatic chk(string n, logic [255:0] g, logic [255:0] e);
    checks++; if (g !== e) begin errors++; if (errors < 25) $display("  [FAIL] %s  got=0x%0h exp=0x%0h", n, g, e); end
  endtask

  // narrow masters
  logic [2:0][IDW-1:0] n_awid, n_arid, n_bid, n_rid; logic [2:0][39:0] n_awaddr, n_araddr;
  logic [2:0][7:0] n_awlen, n_arlen; logic [2:0][2:0] n_awsize, n_arsize; logic [2:0][1:0] n_awburst, n_arburst, n_bresp, n_rresp;
  logic [2:0] n_awvalid, n_awready, n_wvalid, n_wready, n_wlast, n_bvalid, n_bready, n_arvalid, n_arready, n_rvalid, n_rready, n_rlast;
  logic [2:0][63:0] n_wdata, n_rdata; logic [2:0][7:0] n_wstrb;
  // wide masters
  logic [2:0][IDW-1:0] w_awid, w_arid, w_bid, w_rid; logic [2:0][39:0] w_awaddr, w_araddr;
  logic [2:0][7:0] w_awlen, w_arlen; logic [2:0][2:0] w_awsize, w_arsize; logic [2:0][1:0] w_awburst, w_arburst, w_bresp, w_rresp;
  logic [2:0] w_awvalid, w_awready, w_wvalid, w_wready, w_wlast, w_bvalid, w_bready, w_arvalid, w_arready, w_rvalid, w_rready, w_rlast;
  logic [2:0][255:0] w_wdata, w_rdata; logic [2:0][31:0] w_wstrb;
  // memories
  logic [2:0][SIDW-1:0] mm_awid, mm_arid, mm_bid, mm_rid; logic [2:0][39:0] mm_awaddr, mm_araddr;
  logic [2:0][7:0] mm_awlen, mm_arlen; logic [2:0][2:0] mm_awsize, mm_arsize; logic [2:0][1:0] mm_awburst, mm_arburst, mm_bresp, mm_rresp;
  logic [2:0] mm_awvalid, mm_awready, mm_wvalid, mm_wready, mm_wlast, mm_bvalid, mm_bready, mm_arvalid, mm_arready, mm_rvalid, mm_rready, mm_rlast;
  logic [2:0][255:0] mm_wdata, mm_rdata; logic [2:0][31:0] mm_wstrb;
  // socket cfg + peripherals (I4), sockets stored at indices NP, NP+1
  meds_s1_lite_pkg::lite_req_t [NP+1:0] l_req;
  meds_s1_lite_pkg::lite_rsp_t [NP+1:0] l_rsp;
  logic [7:0] ev_rb, ev_wb, ev_ro, ev_as;

  meds_s1_axi_fabric #(
    .N_NARROW(N_NARROW), .N_WIDE(N_WIDE), .N_MEM(N_MEM), .N_SOCK(N_SOCK), .NUM_PERIPH(NUM_PERIPH),
    .XBAR_N_RULES(XBAR_N_RULES), .XBAR_RULES(XBAR_RULES),
    .PERIPH_N_RULES(PERIPH_N_RULES), .PERIPH_RULES(PERIPH_RULES)
  ) dut (.clk_i(clk), .rst_ni(rst_n),
    .n_awid_i(n_awid), .n_awaddr_i(n_awaddr), .n_awlen_i(n_awlen), .n_awsize_i(n_awsize), .n_awburst_i(n_awburst),
    .n_awvalid_i(n_awvalid), .n_awready_o(n_awready), .n_wdata_i(n_wdata), .n_wstrb_i(n_wstrb), .n_wlast_i(n_wlast),
    .n_wvalid_i(n_wvalid), .n_wready_o(n_wready), .n_bid_o(n_bid), .n_bresp_o(n_bresp), .n_bvalid_o(n_bvalid),
    .n_bready_i(n_bready), .n_arid_i(n_arid), .n_araddr_i(n_araddr), .n_arlen_i(n_arlen), .n_arsize_i(n_arsize),
    .n_arburst_i(n_arburst), .n_arvalid_i(n_arvalid), .n_arready_o(n_arready), .n_rid_o(n_rid), .n_rdata_o(n_rdata),
    .n_rresp_o(n_rresp), .n_rlast_o(n_rlast), .n_rvalid_o(n_rvalid), .n_rready_i(n_rready),
    .w_awid_i(w_awid), .w_awaddr_i(w_awaddr), .w_awlen_i(w_awlen), .w_awsize_i(w_awsize), .w_awburst_i(w_awburst),
    .w_awvalid_i(w_awvalid), .w_awready_o(w_awready), .w_wdata_i(w_wdata), .w_wstrb_i(w_wstrb), .w_wlast_i(w_wlast),
    .w_wvalid_i(w_wvalid), .w_wready_o(w_wready), .w_bid_o(w_bid), .w_bresp_o(w_bresp), .w_bvalid_o(w_bvalid),
    .w_bready_i(w_bready), .w_arid_i(w_arid), .w_araddr_i(w_araddr), .w_arlen_i(w_arlen), .w_arsize_i(w_arsize),
    .w_arburst_i(w_arburst), .w_arvalid_i(w_arvalid), .w_arready_o(w_arready), .w_rid_o(w_rid), .w_rdata_o(w_rdata),
    .w_rresp_o(w_rresp), .w_rlast_o(w_rlast), .w_rvalid_o(w_rvalid), .w_rready_i(w_rready),
    .mem_awid_o(mm_awid), .mem_awaddr_o(mm_awaddr), .mem_awlen_o(mm_awlen), .mem_awsize_o(mm_awsize),
    .mem_awburst_o(mm_awburst), .mem_awvalid_o(mm_awvalid), .mem_awready_i(mm_awready), .mem_wdata_o(mm_wdata),
    .mem_wstrb_o(mm_wstrb), .mem_wlast_o(mm_wlast), .mem_wvalid_o(mm_wvalid), .mem_wready_i(mm_wready),
    .mem_bid_i(mm_bid), .mem_bresp_i(mm_bresp), .mem_bvalid_i(mm_bvalid), .mem_bready_o(mm_bready),
    .mem_arid_o(mm_arid), .mem_araddr_o(mm_araddr), .mem_arlen_o(mm_arlen), .mem_arsize_o(mm_arsize),
    .mem_arburst_o(mm_arburst), .mem_arvalid_o(mm_arvalid), .mem_arready_i(mm_arready), .mem_rid_i(mm_rid),
    .mem_rdata_i(mm_rdata), .mem_rresp_i(mm_rresp), .mem_rlast_i(mm_rlast), .mem_rvalid_i(mm_rvalid), .mem_rready_o(mm_rready),
    .sk_req_o(l_req[NP+1:NP]), .sk_rsp_i(l_rsp[NP+1:NP]),
    .p_req_o(l_req[NP-1:0]),    .p_rsp_i(l_rsp[NP-1:0]),
    .evt_axi_read_beats_o(ev_rb), .evt_axi_write_beats_o(ev_wb),
    .evt_axi_read_outstanding_o(ev_ro), .evt_axi_arb_stall_o(ev_as));

  for (genvar i = 0; i < 3; i++) begin : g_n
    tbm_axi4_master #(.DW(64), .IDW(IDW)) bfm (.clk(clk),
      .awid(n_awid[i]), .awaddr(n_awaddr[i]), .awlen(n_awlen[i]), .awsize(n_awsize[i]), .awburst(n_awburst[i]),
      .awvalid(n_awvalid[i]), .awready(n_awready[i]), .wdata(n_wdata[i]), .wstrb(n_wstrb[i]), .wlast(n_wlast[i]),
      .wvalid(n_wvalid[i]), .wready(n_wready[i]), .bid(n_bid[i]), .bresp(n_bresp[i]), .bvalid(n_bvalid[i]), .bready(n_bready[i]),
      .arid(n_arid[i]), .araddr(n_araddr[i]), .arlen(n_arlen[i]), .arsize(n_arsize[i]), .arburst(n_arburst[i]),
      .arvalid(n_arvalid[i]), .arready(n_arready[i]), .rid(n_rid[i]), .rdata(n_rdata[i]), .rresp(n_rresp[i]),
      .rlast(n_rlast[i]), .rvalid(n_rvalid[i]), .rready(n_rready[i]));
  end
  for (genvar i = 0; i < 3; i++) begin : g_w
    tbm_axi4_master #(.DW(256), .IDW(IDW)) bfm (.clk(clk),
      .awid(w_awid[i]), .awaddr(w_awaddr[i]), .awlen(w_awlen[i]), .awsize(w_awsize[i]), .awburst(w_awburst[i]),
      .awvalid(w_awvalid[i]), .awready(w_awready[i]), .wdata(w_wdata[i]), .wstrb(w_wstrb[i]), .wlast(w_wlast[i]),
      .wvalid(w_wvalid[i]), .wready(w_wready[i]), .bid(w_bid[i]), .bresp(w_bresp[i]), .bvalid(w_bvalid[i]), .bready(w_bready[i]),
      .arid(w_arid[i]), .araddr(w_araddr[i]), .arlen(w_arlen[i]), .arsize(w_arsize[i]), .arburst(w_arburst[i]),
      .arvalid(w_arvalid[i]), .arready(w_arready[i]), .rid(w_rid[i]), .rdata(w_rdata[i]), .rresp(w_rresp[i]),
      .rlast(w_rlast[i]), .rvalid(w_rvalid[i]), .rready(w_rready[i]));
  end
  for (genvar i = 0; i < 3; i++) begin : g_mem
    tbm_axi4_mem #(.IDW(SIDW)) mem (.clk(clk), .rst_n(rst_n),
      .awid(mm_awid[i]), .awaddr(mm_awaddr[i]), .awlen(mm_awlen[i]), .awsize(mm_awsize[i]), .awburst(mm_awburst[i]),
      .awvalid(mm_awvalid[i]), .awready(mm_awready[i]), .wdata(mm_wdata[i]), .wstrb(mm_wstrb[i]), .wlast(mm_wlast[i]),
      .wvalid(mm_wvalid[i]), .wready(mm_wready[i]), .bid(mm_bid[i]), .bresp(mm_bresp[i]), .bvalid(mm_bvalid[i]), .bready(mm_bready[i]),
      .arid(mm_arid[i]), .araddr(mm_araddr[i]), .arlen(mm_arlen[i]), .arsize(mm_arsize[i]), .arburst(mm_arburst[i]),
      .arvalid(mm_arvalid[i]), .arready(mm_arready[i]), .rid(mm_rid[i]), .rdata(mm_rdata[i]), .rresp(mm_rresp[i]),
      .rlast(mm_rlast[i]), .rvalid(mm_rvalid[i]), .rready(mm_rready[i]));
  end
  // I4 peripherals: CLINT and Debug 64-bit registers, everything else 32-bit
  // (INTERFACES.md sec3); accelerator cfg windows are 32-bit (widths: [4]).
  // ports 0..2 = clint (64-bit regs), plic, uart0; 3..4 = socket cfg windows (widths: [4])
  tbm_lite_regif_model #(.REG_DW(64), .MODE(1), .ADDR_W(16)) lm0 (.clk(clk), .rst_n(rst_n), .req(l_req[0]), .rsp(l_rsp[0]));
  tbm_lite_regif_model #(.REG_DW(32), .MODE(2), .ADDR_W(22)) lm1 (.clk(clk), .rst_n(rst_n), .req(l_req[1]), .rsp(l_rsp[1]));
  tbm_lite_regif_model #(.REG_DW(32), .MODE(0), .ADDR_W(12)) lm2 (.clk(clk), .rst_n(rst_n), .req(l_req[2]), .rsp(l_rsp[2]));
  tbm_lite_regif_model #(.REG_DW(32), .MODE(1), .ADDR_W(16)) lm3 (.clk(clk), .rst_n(rst_n), .req(l_req[3]), .rsp(l_rsp[3]));
  tbm_lite_regif_model #(.REG_DW(32), .MODE(2), .ADDR_W(16)) lm4 (.clk(clk), .rst_n(rst_n), .req(l_req[4]), .rsp(l_rsp[4]));

  // DRAM model must only ever see cached-range addresses (alias folded)
  int dram_bad_addr = 0;
  always @(posedge clk) begin
    if (mm_awvalid[SLV_DRAM] && (mm_awaddr[SLV_DRAM] < DRAM_BASE || mm_awaddr[SLV_DRAM] >= DRAM_BASE + DRAM_SIZE)) dram_bad_addr++;
    if (mm_arvalid[SLV_DRAM] && (mm_araddr[SLV_DRAM] < DRAM_BASE || mm_araddr[SLV_DRAM] >= DRAM_BASE + DRAM_SIZE)) dram_bad_addr++;
  end
  // last Lite address seen per port
  logic [NP+1:0][39:0] l_last_aw, l_last_ar;
  always @(posedge clk) for (int i = 0; i < NP + 2; i++) begin
    if (l_req[i].aw_valid && l_rsp[i].aw_ready) l_last_aw[i] <= l_req[i].aw.addr;
    if (l_req[i].ar_valid && l_rsp[i].ar_ready) l_last_ar[i] <= l_req[i].ar.addr;
  end

  // D$ (narrow master 1): repeated 64-bit store/load pairs in its SRAM area
  int dc_err = 0, dc_chk = 0;
  task automatic dcache_loop(int iters);
    for (int it = 0; it < iters; it++) begin
      logic [63:0] d[$], rd[$]; logic [7:0] s[$]; logic [1:0] r; logic [IDW-1:0] idb; int le; logic [39:0] a;
      d = {}; rd = {}; s = {};
      a = SRAM_BASE + 40'h8000 + $urandom_range(511) * 8;
      d.push_back({$urandom, $urandom}); s.push_back(8'hFF);
      g_n[1].bfm.write(a, 0, 3, BURST_INCR, 6'h1, d, s, r, idb);
      g_n[1].bfm.read(a, 0, 3, BURST_INCR, 6'h1, rd, r, idb, le);
      dc_chk += 2; if (rd[0] !== d[0]) dc_err++; if (r !== RESP_OKAY) dc_err++;
    end
  endtask

  // Debug DM (narrow master 2): 32-bit register writes/reads to both socket
  // cfg windows, upper and lower lane, while F7's bulk traffic runs.
  int sk_err = 0, sk_chk = 0;
  task automatic socket_loop(int iters);
    for (int it = 0; it < iters; it++) begin
      logic [63:0] d[$], rd[$]; logic [7:0] s[$]; logic [1:0] r; logic [IDW-1:0] idb; int le;
      logic [39:0] a; logic [31:0] v;
      d = {}; rd = {}; s = {};
      a = ($urandom_range(1) ? SOCKET1_BASE : SOCKET0_BASE) + 40'h20 + $urandom_range(63) * 4;
      v = $urandom;
      d.push_back(64'(v) << (a[2] * 32)); s.push_back(a[2] ? 8'hF0 : 8'h0F);
      g_n[2].bfm.write(a, 0, 2, BURST_INCR, 6'h2, d, s, r, idb);
      sk_chk++; if (r !== RESP_OKAY) sk_err++;
      g_n[2].bfm.read(a, 0, 2, BURST_INCR, 6'h2, rd, r, idb, le);
      sk_chk += 2; if (r !== RESP_OKAY) sk_err++; if (rd[0][a[2]*32 +: 32] !== v) sk_err++;
    end
  endtask

  // perf events vs the handshakes actually seen at the crossbar's slave ports
  longint ev_wb_sum = 0, ev_rb_sum = 0, act_wb = 0, act_rb = 0;
  always @(posedge clk) if (rst_n) begin
    ev_wb_sum += ev_wb; ev_rb_sum += ev_rb;
    act_wb += $countones(dut.xs_wvalid & dut.xs_wready);
    act_rb += $countones(dut.xs_rvalid & dut.xs_rready);
  end

  task automatic set_stalls(int mem_pct, int lite_pct, int bp_pct);
    g_mem[0].mem.stall = mem_pct; g_mem[1].mem.stall = mem_pct; g_mem[2].mem.stall = mem_pct;
    lm0.stall = lite_pct; lm1.stall = lite_pct; lm2.stall = lite_pct; lm3.stall = lite_pct; lm4.stall = lite_pct;
    g_n[0].bfm.bp = bp_pct; g_n[1].bfm.bp = bp_pct; g_n[2].bfm.bp = bp_pct;
    g_w[0].bfm.bp = bp_pct; g_w[1].bfm.bp = bp_pct; g_w[2].bfm.bp = bp_pct;
  endtask
  function automatic int bfm_chk();
    return g_n[0].bfm.sc_chk + g_n[1].bfm.sc_chk + g_n[2].bfm.sc_chk + g_w[0].bfm.sc_chk + g_w[1].bfm.sc_chk + g_w[2].bfm.sc_chk;
  endfunction
  function automatic int bfm_err();
    return g_n[0].bfm.sc_err + g_n[1].bfm.sc_err + g_n[2].bfm.sc_err + g_w[0].bfm.sc_err + g_w[1].bfm.sc_err + g_w[2].bfm.sc_err;
  endfunction
  function automatic logic [IDW-1:0] idv(input int v); return IDW'(v); endfunction

  initial begin
    logic [63:0] d[$], rd[$]; logic [7:0] s[$]; logic [255:0] D[$], RD[$]; logic [31:0] S[$];
    logic [1:0] r; logic [IDW-1:0] idb; int le;
    repeat (3) @(posedge clk); rst_n = 1; repeat (2) @(posedge clk);

    // F1: D$ writes a 64 B line (INCR8x8); I$ refills it WRAP8x8 from word 5
    d = {}; s = {};
    for (int i = 0; i < 8; i++) begin d.push_back(64'hC0DE_0000_0000_0000 | i); s.push_back(8'hFF); end
    g_n[1].bfm.write(40'h4000_0040, 7, 3, BURST_INCR, 6'h7, d, s, r, idb); chk("F1 D$ line write", r, RESP_OKAY);
    g_n[0].bfm.read (40'h4000_0068, 7, 3, BURST_WRAP, 6'h9, rd, r, idb, le);
    for (int i = 0; i < 8; i++) chk($sformatf("F1 I$ WRAP refill word %0d", i), rd[i], 64'hC0DE_0000_0000_0000 | ((5 + i) % 8));

    // F2: DMA writes through the uncached alias, D$ reads the cached address
    D = {256'hFACE_FEED}; S = {'1};
    g_w[1].bfm.write(40'h1_0000_2000, 0, 5, BURST_INCR, 6'h3, D, S, r, idb); chk("F2 DMA write via alias", r, RESP_OKAY);
    g_n[1].bfm.read(40'h8000_2000, 0, 3, BURST_INCR, 6'h3, rd, r, idb, le);
    chk("F2 cached read sees alias write", rd[0], 64'hFACE_FEED);
    chk("F2 DRAM port only saw folded addresses", dram_bad_addr, 0);

    // F3: D$ 64-bit sd/ld to CLINT mtimecmp (ONE Lite access); byte store to UART
    d = {64'h0000_0001_2345_6789}; s = {8'hFF};
    g_n[1].bfm.write(40'h0200_4000, 0, 3, BURST_INCR, 6'h4, d, s, r, idb); chk("F3 sd mtimecmp", r, RESP_OKAY);
    g_n[1].bfm.read (40'h0200_4000, 0, 3, BURST_INCR, 6'h4, rd, r, idb, le); chk("F3 ld mtimecmp", rd[0], 64'h0000_0001_2345_6789);
    chk("F3 sd was a single Lite write", lm0.aw_hs, 1);
    chk("F3 ld was a single Lite read",  lm0.ar_hs, 1);
    d = {64'h00AB_0000_0000_0000}; s = {8'h40};
    g_n[1].bfm.write(40'h1000_0006, 0, 0, BURST_INCR, 6'h4, d, s, r, idb); chk("F3 UART sb", r, RESP_OKAY);
    chk("F3 UART Lite address = byte's own address", l_last_aw[PER_UART0], 40'h1000_0006);

    // F4: Debug DM programs accelerator socket cfg registers
    d = {64'h0000_0004_0000_0000}; s = {8'hF0};
    g_n[2].bfm.write(40'h2000_000C, 0, 2, BURST_INCR, 6'h5, d, s, r, idb); chk("F4 DM -> socket0 cfg write", r, RESP_OKAY);
    chk("F4 socket0 cfg address (I4)", l_last_aw[NP], SOCKET0_BASE + ACC_REG_STATUS);
    g_n[2].bfm.read(40'h2000_000C, 0, 2, BURST_INCR, 6'h5, rd, r, idb, le); chk("F4 socket0 cfg readback", rd[0][63:32], 32'h4);
    d = {64'h0000_0000_0000_0001}; s = {8'h0F};
    g_n[2].bfm.write(40'h2001_0008, 0, 2, BURST_INCR, 6'h5, d, s, r, idb);
    chk("F4 socket1 CTRL address", l_last_aw[NP+1], SOCKET1_BASE + ACC_REG_CTRL);

    // F5: s1_ai.yaml has no Debug ROM region (open config question), so an I$
    // fetch from 0x800 must get DECERR rather than reach any peripheral.
    g_n[0].bfm.read(40'h0000_0800, 0, 2, BURST_INCR, 6'h6, rd, r, idb, le);
    chk("F5 0x800 (no Debug ROM region): DECERR", r, RESP_DECERR);

    // F6: unmapped from MXIF
    g_w[0].bfm.read(40'h3000_0000, 1, 5, BURST_INCR, 6'h8, RD, r, idb, le);
    chk("F6 unmapped -> DECERR", r, RESP_DECERR); chk("F6 two beats", RD.size(), 2);

    // F7: everyone at once
    g_mem[0].mem.stall = 20; g_mem[1].mem.stall = 30; g_mem[2].mem.stall = 40;
    g_w[0].bfm.bp = 20; g_w[1].bfm.bp = 20; g_w[2].bfm.bp = 20;
    fork
      g_w[0].bfm.selfcheck(40, BOOT_ROM_BASE, SRAM_BASE, DRAM_BASE, DRAM_UC_BASE, SRAM_BASE, DRAM_BASE, 40'h1000, 40'h3000_0000);
      g_w[1].bfm.selfcheck(40, BOOT_ROM_BASE, SRAM_BASE, DRAM_BASE, DRAM_UC_BASE, BOOT_ROM_BASE, DRAM_BASE, 40'h2000, 40'h3000_0000);
      g_w[2].bfm.selfcheck(40, BOOT_ROM_BASE, SRAM_BASE, DRAM_BASE, DRAM_UC_BASE, SRAM_BASE, BOOT_ROM_BASE, 40'h3000, 40'h3000_0000);
      dcache_loop(150);
      socket_loop(60);
    join
    chk("F7 MXIF scoreboard", g_w[0].bfm.sc_err, 0);
    chk("F7 Socket0 DMA scoreboard", g_w[1].bfm.sc_err, 0);
    chk("F7 Socket1 DMA scoreboard", g_w[2].bfm.sc_err, 0);
    chk("F7 D$ scoreboard", dc_err, 0);
    chk("F7 Debug DM socket-cfg scoreboard", sk_err, 0);
    chk("F7 DRAM port only saw folded addresses", dram_bad_addr, 0);

    // F8: backpressure everywhere -- memories, Lite peripherals, master B/R
    begin
      int e0;
      e0 = bfm_err() + dc_err + sk_err;
      set_stalls(60, 50, 50);
      fork
        g_w[0].bfm.selfcheck(15, BOOT_ROM_BASE, SRAM_BASE, DRAM_BASE, DRAM_UC_BASE, SRAM_BASE, DRAM_BASE, 40'h4000, 40'h3000_0000);
        g_w[1].bfm.selfcheck(15, BOOT_ROM_BASE, SRAM_BASE, DRAM_BASE, DRAM_UC_BASE, BOOT_ROM_BASE, DRAM_BASE, 40'h5000, 40'h3000_0000);
        g_n[0].bfm.wordcheck(20, SRAM_BASE + 40'h1_0000, 40'h1000);
        g_n[1].bfm.wordcheck(20, DRAM_BASE + 40'h1_1000, 40'h1000);
        socket_loop(20);
      join
      chk("F8 heavy backpressure: every beat correct", bfm_err() + dc_err + sk_err - e0, 0);
    end

    // F9: narrow and wide masters contending for the SAME slave (SRAM)
    begin
      int e0;
      e0 = bfm_err(); set_stalls(30, 0, 30);
      fork
        g_w[0].bfm.selfcheck(20, SRAM_BASE, SRAM_BASE, SRAM_BASE, SRAM_BASE, SRAM_BASE, SRAM_BASE, 40'h1000, 40'h3000_0000);
        g_w[1].bfm.selfcheck(20, SRAM_BASE, SRAM_BASE, SRAM_BASE, SRAM_BASE, SRAM_BASE, SRAM_BASE, 40'h2000, 40'h3000_0000);
        g_w[2].bfm.selfcheck(20, SRAM_BASE, SRAM_BASE, SRAM_BASE, SRAM_BASE, SRAM_BASE, SRAM_BASE, 40'h3000, 40'h3000_0000);
        g_n[0].bfm.wordcheck(25, SRAM_BASE + 40'h1_2000, 40'h1000);
        g_n[1].bfm.wordcheck(25, SRAM_BASE + 40'h1_3000, 40'h1000);
        g_n[2].bfm.wordcheck(25, SRAM_BASE + 40'h1_4000, 40'h1000);
      join
      chk("F9 6 masters (3 narrow + 3 wide) on one slave: every beat correct", bfm_err() - e0, 0);
    end

    // F10: DECERR through every path, checked beat by beat
    set_stalls(20, 20, 20);
    begin
      logic [63:0] nd; logic [255:0] wd; bit l; logic [IDW-1:0] rid_; logic [1:0] rr;
      // narrow master (through the upsizer): WRAP8x8 cache-refill read of a hole
      g_n[0].bfm.ar(40'h3000_0040, 8'd7, 3'd3, BURST_WRAP, idv(9));
      for (int i = 0; i < 8; i++) begin
        g_n[0].bfm.r_beat(nd, rr, rid_, l);
        chk($sformatf("F10 I$ WRAP8 hole beat%0d DECERR", i), rr, RESP_DECERR);
        chk($sformatf("F10 I$ WRAP8 hole beat%0d RLAST", i), l, i == 7);
        chk($sformatf("F10 I$ WRAP8 hole beat%0d RID", i), rid_, idv(9));
      end
      // wide master: 16-beat read of a hole
      g_w[0].bfm.ar(40'h3000_1000, 8'd15, 3'd5, BURST_INCR, idv(33));
      for (int i = 0; i < 16; i++) begin
        g_w[0].bfm.r_beat(wd, rr, rid_, l);
        chk($sformatf("F10 MXIF 16-beat hole beat%0d DECERR", i), rr, RESP_DECERR);
        chk($sformatf("F10 MXIF 16-beat hole beat%0d RLAST", i), l, i == 15);
        chk($sformatf("F10 MXIF 16-beat hole beat%0d RID", i), rid_, idv(33));
      end
      // narrow and wide write bursts to holes, then good traffic from the same masters
      d = {}; s = {}; for (int i = 0; i < 4; i++) begin d.push_back('1); s.push_back(8'hFF); end
      g_n[2].bfm.write(40'h3000_2000, 8'd3, 3'd3, BURST_INCR, idv(17), d, s, r, idb);
      chk("F10 DM 4-beat hole write: DECERR", r, RESP_DECERR); chk("F10 DM hole write: BID", idb, idv(17));
      begin
        logic [255:0] dq[$], rq[$]; logic [31:0] sq[$];
        dq = {}; sq = {}; for (int i = 0; i < 16; i++) begin dq.push_back('1); sq.push_back('1); end
        g_w[1].bfm.write(40'h3000_3000, 8'd15, 3'd5, BURST_INCR, idv(41), dq, sq, r, idb);
        chk("F10 DMA 16-beat hole write: DECERR", r, RESP_DECERR); chk("F10 DMA hole write: BID", idb, idv(41));
        dq = {256'hABCD}; sq = {'1};
        g_w[1].bfm.write(40'h4002_0000, 0, 5, BURST_INCR, idv(42), dq, sq, r, idb); chk("F10 DMA good write after DECERR", r, RESP_OKAY);
        g_w[1].bfm.read(40'h4002_0000, 0, 5, BURST_INCR, idv(42), rq, r, idb, le); chk("F10 DMA good read after DECERR", rq[0], 256'hABCD);
      end
      d = {64'h77}; s = {8'hFF};
      g_n[2].bfm.write(40'h4002_0100, 0, 3, BURST_INCR, idv(18), d, s, r, idb); chk("F10 DM good write after DECERR", r, RESP_OKAY);
      g_n[2].bfm.read(40'h4002_0100, 0, 3, BURST_INCR, idv(18), rd, r, idb, le); chk("F10 DM good read after DECERR", rd[0], 64'h77);
      // a hole access from the DM while the D$ streams good traffic
      fork
        begin d = {64'h1}; s = {8'hFF}; g_n[2].bfm.write(40'h3000_4000, 0, 3, BURST_INCR, idv(19), d, s, r, idb);
              chk("F10 DM hole write during D$ traffic: DECERR", r, RESP_DECERR); end
        g_n[1].bfm.wordcheck(10, SRAM_BASE + 40'h1_5000, 40'h1000);
      join
    end

    // F11: SLVERR from a peripheral or socket reaches the master
    d = {64'hFFFF_FFFF_FFFF_FFFF}; s = {8'hFF};
    g_n[2].bfm.write(SOCKET0_BASE + 40'h40, 0, 3, BURST_INCR, idv(5), d, s, r, idb);
    chk("F11 64-bit write to a 32-bit socket window: SLVERR", r, RESP_SLVERR);
    g_n[2].bfm.read(SOCKET1_BASE + 40'hFF8, 0, 2, BURST_INCR, idv(5), rd, r, idb, le);
    chk("F11 socket1 unmapped register read: SLVERR", r, RESP_SLVERR);
    d = {64'h1}; s = {8'h0F};
    g_n[2].bfm.write(SOCKET0_BASE + 40'hFF8, 0, 2, BURST_INCR, idv(5), d, s, r, idb);
    chk("F11 socket0 unmapped register write: SLVERR", r, RESP_SLVERR);
    g_n[1].bfm.read(UART0_BASE + 40'hFF8, 0, 2, BURST_INCR, idv(6), rd, r, idb, le);
    chk("F11 UART unmapped register read: SLVERR", r, RESP_SLVERR);

    // F12: cached and uncached views of DRAM agree, in both directions
    begin
      logic [255:0] dq[$], rq[$]; logic [31:0] sq[$];
      dq = {{4{64'hA11A_5000_0000_0000}} | 256'h1}; sq = {'1};
      g_w[2].bfm.write(DRAM_BASE + 40'h2_0000, 0, 5, BURST_INCR, idv(1), dq, sq, r, idb);
      g_n[1].bfm.read(DRAM_UC_BASE + 40'h2_0000, 0, 3, BURST_INCR, idv(1), rd, r, idb, le);
      chk("F12 DMA writes cached, D$ reads alias", rd[0], 64'hA11A_5000_0000_0001);
      d = {64'h5A5A_1234_8765_A5A5}; s = {8'hFF};
      g_n[1].bfm.write(DRAM_UC_BASE + 40'h2_0048, 0, 3, BURST_INCR, idv(2), d, s, r, idb);
      g_w[2].bfm.read(DRAM_BASE + 40'h2_0040, 0, 5, BURST_INCR, idv(2), rq, r, idb, le);
      chk("F12 D$ writes alias, DMA reads cached", rq[0][127:64], 64'h5A5A_1234_8765_A5A5);
      chk("F12 DRAM port never saw an alias address", dram_bad_addr, 0);
    end

    // F13 / end: perf events, protocol idle, nothing left in flight
    set_stalls(0, 0, 0);
    repeat (30) @(posedge clk);
    chk("F13 evt write beats == W handshakes at all crossbar slave ports", ev_wb_sum, act_wb);
    chk("F13 evt read beats == R handshakes at all crossbar slave ports",  ev_rb_sum, act_rb);
    chk("end: memory ports idle", |{mm_awvalid, mm_wvalid, mm_arvalid, mm_bvalid, mm_rvalid}, 1'b0);
    for (int i = 0; i < NP + 2; i++) begin
      chk($sformatf("end: Lite port %0d idle", i),
          l_req[i].aw_valid | l_req[i].w_valid | l_req[i].ar_valid | l_rsp[i].b_valid | l_rsp[i].r_valid, 1'b0);
    end
    for (int m = 0; m < N_NARROW + N_WIDE; m++) begin
      chk($sformatf("end: master %0d write counter 0", m), dut.u_xbar.wr_cnt_q[m], 0);
      chk($sformatf("end: master %0d read counter 0", m),  dut.u_xbar.rd_cnt_q[m], 0);
    end
    // every comparison counts
    checks += bfm_chk() + dc_chk + sk_chk;
    chk("all BFM self-checks over the whole run", bfm_err() + dc_err + sk_err, 0);
    $display("  traffic comparisons: %0d (BFM self-checks) + %0d (D$ loop) + %0d (socket loop)", bfm_chk(), dc_chk, sk_chk);

    $display("tb_fabric: %0d checks, %0d errors -> %s", checks, errors, errors ? "FAIL" : "PASS");
    $finish;
  end
  initial begin #20ms; $display("tb_fabric: TIMEOUT -> FAIL"); $finish; end
endmodule
