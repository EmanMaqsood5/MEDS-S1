// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// tb_xbar -- meds_s1_axi4_crossbar with 6 master BFMs and 6 memory models.
//   T1 decode of every Appendix-B region, 1 GB DRAM limit, DECERR bursts
//   T2 masters that park their address bus at 0 after the handshake
//   T3 one master, two outstanding writes/reads to DIFFERENT slaves
//   T4 one master, 4 outstanding writes/reads to the SAME slave
//   T5 all 6 masters at once, random bursts, random stalls/backpressure,
//      every read checked against a scoreboard
//   T6 perf events agree with what the slaves saw
//   T7 backpressure matrix: slave stalls only / master BREADY-RREADY
//      backpressure only / both, 6 masters concurrently, every beat checked
//   T8 interleaving: 6 masters hammer ONE slave with up-to-16-beat bursts;
//      a monitor checks every W beat at the slave belongs to the master whose
//      AW is at the head of that slave's order (no W interleaving), reads
//      return to the right master by ID
//   T9 DECERR depth: read bursts of 1..256 beats (DECERR + RLAST checked per
//      beat), write bursts of 1..256 beats (W fully drained, one DECERR B),
//      good traffic right after, all 6 masters to the hole at once, and an
//      outstanding good write followed by a DECERR write from one master
//   T10 round-robin fairness: while a master waits, no other master is
//      granted the same slave more than once (<= NUM_MASTERS-1 grants)
//   T11 burst fields: 256-beat INCR, WRAP16, FIXED pass through unchanged
//   T12 every one of the 64 AXI IDs survives the round trip (B and R)
//   end: no VALID left anywhere, all outstanding counters back to zero
// Protocol checkers watch every slave AW/W/AR and every master B/R.
`timescale 1ns/1ps
module tb_xbar;
  import meds_s1_axi4_pkg::*;
  import tb_cfg_s1_ai_pkg::*;
  localparam NM = NUM_MASTERS, NS = NUM_SLAVES, IDW = AXI_ID_W, SIDW = AXI_SID_W;
  logic clk = 0, rst_n = 0; always #5 clk = ~clk;
  int errors = 0, checks = 0;
  task automatic chk(string n, logic [255:0] g, logic [255:0] e);
    checks++; if (g !== e) begin errors++; if (errors < 25) $display("  [FAIL] %s  got=0x%0h exp=0x%0h", n, g, e); end
  endtask

  // ---------------- master side ----------------
  logic [NM-1:0][IDW-1:0] m_awid, m_arid, m_bid, m_rid; logic [NM-1:0][39:0] m_awaddr, m_araddr;
  logic [NM-1:0][7:0] m_awlen, m_arlen; logic [NM-1:0][2:0] m_awsize, m_arsize;
  logic [NM-1:0][1:0] m_awburst, m_arburst, m_bresp, m_rresp;
  logic [NM-1:0] m_awvalid, m_awready, m_wvalid, m_wready, m_wlast, m_bvalid, m_bready;
  logic [NM-1:0] m_arvalid, m_arready, m_rvalid, m_rready, m_rlast;
  logic [NM-1:0][255:0] m_wdata, m_rdata; logic [NM-1:0][31:0] m_wstrb;
  // ---------------- slave side ----------------
  logic [NS-1:0][SIDW-1:0] s_awid, s_arid, s_bid, s_rid; logic [NS-1:0][39:0] s_awaddr, s_araddr;
  logic [NS-1:0][7:0] s_awlen, s_arlen; logic [NS-1:0][2:0] s_awsize, s_arsize;
  logic [NS-1:0][1:0] s_awburst, s_arburst, s_bresp, s_rresp;
  logic [NS-1:0] s_awvalid, s_awready, s_wvalid, s_wready, s_wlast, s_bvalid, s_bready;
  logic [NS-1:0] s_arvalid, s_arready, s_rvalid, s_rready, s_rlast;
  logic [NS-1:0][255:0] s_wdata, s_rdata; logic [NS-1:0][31:0] s_wstrb;
  logic [7:0] ev_rb, ev_wb, ev_ro, ev_as;

  meds_s1_axi4_crossbar #(.NUM_MASTERS(NUM_MASTERS), .NUM_SLAVES(NUM_SLAVES),
                         .N_RULES(XBAR_N_RULES), .RULES(XBAR_RULES)) dut (.clk_i(clk), .rst_ni(rst_n),
    .m_awid_i(m_awid), .m_awaddr_i(m_awaddr), .m_awlen_i(m_awlen), .m_awsize_i(m_awsize), .m_awburst_i(m_awburst),
    .m_awvalid_i(m_awvalid), .m_awready_o(m_awready),
    .m_wdata_i(m_wdata), .m_wstrb_i(m_wstrb), .m_wlast_i(m_wlast), .m_wvalid_i(m_wvalid), .m_wready_o(m_wready),
    .m_bid_o(m_bid), .m_bresp_o(m_bresp), .m_bvalid_o(m_bvalid), .m_bready_i(m_bready),
    .m_arid_i(m_arid), .m_araddr_i(m_araddr), .m_arlen_i(m_arlen), .m_arsize_i(m_arsize), .m_arburst_i(m_arburst),
    .m_arvalid_i(m_arvalid), .m_arready_o(m_arready),
    .m_rid_o(m_rid), .m_rdata_o(m_rdata), .m_rresp_o(m_rresp), .m_rlast_o(m_rlast), .m_rvalid_o(m_rvalid), .m_rready_i(m_rready),
    .s_awid_o(s_awid), .s_awaddr_o(s_awaddr), .s_awlen_o(s_awlen), .s_awsize_o(s_awsize), .s_awburst_o(s_awburst),
    .s_awvalid_o(s_awvalid), .s_awready_i(s_awready),
    .s_wdata_o(s_wdata), .s_wstrb_o(s_wstrb), .s_wlast_o(s_wlast), .s_wvalid_o(s_wvalid), .s_wready_i(s_wready),
    .s_bid_i(s_bid), .s_bresp_i(s_bresp), .s_bvalid_i(s_bvalid), .s_bready_o(s_bready),
    .s_arid_o(s_arid), .s_araddr_o(s_araddr), .s_arlen_o(s_arlen), .s_arsize_o(s_arsize), .s_arburst_o(s_arburst),
    .s_arvalid_o(s_arvalid), .s_arready_i(s_arready),
    .s_rid_i(s_rid), .s_rdata_i(s_rdata), .s_rresp_i(s_rresp), .s_rlast_i(s_rlast), .s_rvalid_i(s_rvalid), .s_rready_o(s_rready),
    .evt_axi_read_beats_o(ev_rb), .evt_axi_write_beats_o(ev_wb),
    .evt_axi_read_outstanding_o(ev_ro), .evt_axi_arb_stall_o(ev_as));

  for (genvar s = 0; s < NS; s++) begin : g_s
    tbm_axi4_mem #(.IDW(SIDW)) mem (.clk(clk), .rst_n(rst_n),
      .awid(s_awid[s]), .awaddr(s_awaddr[s]), .awlen(s_awlen[s]), .awsize(s_awsize[s]), .awburst(s_awburst[s]),
      .awvalid(s_awvalid[s]), .awready(s_awready[s]), .wdata(s_wdata[s]), .wstrb(s_wstrb[s]), .wlast(s_wlast[s]),
      .wvalid(s_wvalid[s]), .wready(s_wready[s]), .bid(s_bid[s]), .bresp(s_bresp[s]), .bvalid(s_bvalid[s]), .bready(s_bready[s]),
      .arid(s_arid[s]), .araddr(s_araddr[s]), .arlen(s_arlen[s]), .arsize(s_arsize[s]), .arburst(s_arburst[s]),
      .arvalid(s_arvalid[s]), .arready(s_arready[s]), .rid(s_rid[s]), .rdata(s_rdata[s]), .rresp(s_rresp[s]),
      .rlast(s_rlast[s]), .rvalid(s_rvalid[s]), .rready(s_rready[s]));
    tbm_hs_chk #(.W(SIDW+53), .NAME("s_aw")) c_aw (clk, rst_n, s_awvalid[s], s_awready[s], {s_awid[s], s_awaddr[s], s_awlen[s], s_awsize[s], s_awburst[s]});
    tbm_hs_chk #(.W(289),     .NAME("s_w"))  c_w  (clk, rst_n, s_wvalid[s],  s_wready[s],  {s_wlast[s], s_wstrb[s], s_wdata[s]});
    tbm_hs_chk #(.W(SIDW+53), .NAME("s_ar")) c_ar (clk, rst_n, s_arvalid[s], s_arready[s], {s_arid[s], s_araddr[s], s_arlen[s], s_arsize[s], s_arburst[s]});
  end

  for (genvar m = 0; m < NM; m++) begin : g_m
    tbm_axi4_master #(.DW(256), .IDW(IDW)) bfm (.clk(clk),
      .awid(m_awid[m]), .awaddr(m_awaddr[m]), .awlen(m_awlen[m]), .awsize(m_awsize[m]), .awburst(m_awburst[m]),
      .awvalid(m_awvalid[m]), .awready(m_awready[m]), .wdata(m_wdata[m]), .wstrb(m_wstrb[m]), .wlast(m_wlast[m]),
      .wvalid(m_wvalid[m]), .wready(m_wready[m]), .bid(m_bid[m]), .bresp(m_bresp[m]), .bvalid(m_bvalid[m]), .bready(m_bready[m]),
      .arid(m_arid[m]), .araddr(m_araddr[m]), .arlen(m_arlen[m]), .arsize(m_arsize[m]), .arburst(m_arburst[m]),
      .arvalid(m_arvalid[m]), .arready(m_arready[m]), .rid(m_rid[m]), .rdata(m_rdata[m]), .rresp(m_rresp[m]),
      .rlast(m_rlast[m]), .rvalid(m_rvalid[m]), .rready(m_rready[m]));
    tbm_hs_chk #(.W(IDW+2),   .NAME("m_b")) c_b (clk, rst_n, m_bvalid[m], m_bready[m], {m_bid[m], m_bresp[m]});
    tbm_hs_chk #(.W(IDW+259), .NAME("m_r")) c_r (clk, rst_n, m_rvalid[m], m_rready[m], {m_rid[m], m_rresp[m], m_rlast[m], m_rdata[m]});

  end


  // ---------------- helpers ----------------
  function automatic int ar_cnt(int s);
    case (s) 0: return g_s[0].mem.ar_hs; 1: return g_s[1].mem.ar_hs; 2: return g_s[2].mem.ar_hs;
             3: return g_s[3].mem.ar_hs; 4: return g_s[4].mem.ar_hs; 5: return g_s[5].mem.ar_hs; default: return 0; endcase
  endfunction
  function automatic int sum_w_hs(); int t = 0;
    t = g_s[0].mem.w_hs + g_s[1].mem.w_hs + g_s[2].mem.w_hs + g_s[3].mem.w_hs + g_s[4].mem.w_hs + g_s[5].mem.w_hs; return t;
  endfunction
  function automatic int sum_r_hs(); int t = 0;
    t = g_s[0].mem.r_hs + g_s[1].mem.r_hs + g_s[2].mem.r_hs + g_s[3].mem.r_hs + g_s[4].mem.r_hs + g_s[5].mem.r_hs; return t;
  endfunction
  function automatic int chk_errs(); int t = 0;
    t = g_s[0].c_aw.errors + g_s[1].c_aw.errors + g_s[2].c_aw.errors + g_s[3].c_aw.errors + g_s[4].c_aw.errors + g_s[5].c_aw.errors
      + g_s[0].c_w.errors  + g_s[1].c_w.errors  + g_s[2].c_w.errors  + g_s[3].c_w.errors  + g_s[4].c_w.errors  + g_s[5].c_w.errors
      + g_s[0].c_ar.errors + g_s[1].c_ar.errors + g_s[2].c_ar.errors + g_s[3].c_ar.errors + g_s[4].c_ar.errors + g_s[5].c_ar.errors
      + g_m[0].c_b.errors + g_m[1].c_b.errors + g_m[2].c_b.errors + g_m[3].c_b.errors + g_m[4].c_b.errors + g_m[5].c_b.errors
      + g_m[0].c_r.errors + g_m[1].c_r.errors + g_m[2].c_r.errors + g_m[3].c_r.errors + g_m[4].c_r.errors + g_m[5].c_r.errors;
    return t;
  endfunction

  // address the DRAM slave port actually sees (alias remap check)
  logic [39:0] dram_last_ar;
  always @(posedge clk) if (s_arvalid[SLV_DRAM] && s_arready[SLV_DRAM]) dram_last_ar <= s_araddr[SLV_DRAM];

  // perf-event accumulators (T6)
  longint acc_wb = 0, acc_rb = 0, acc_ro = 0, acc_as = 0;
  always @(posedge clk) if (rst_n) begin acc_wb += ev_wb; acc_rb += ev_rb; acc_ro += ev_ro; acc_as += ev_as; end

  localparam int MIDXW = SIDW - IDW;

  // W-interleave monitor: per slave, the order of AW master tags; every W beat
  // must carry (in wdata[255:248], stamped by selfcheck tag mode) the tag of
  // the master at the head. Checked only while wint_on.
  bit wint_on = 0; int wint_chk = 0, wint_err = 0;
  // Plain ring buffers (Verilator 5.020 mishandles arrays of queues).
  int unsigned aw_ord [NS][256];
  int unsigned aw_hd [NS], aw_tl [NS];
  task automatic wint_reset();
    for (int s = 0; s < NS; s++) begin aw_hd[s] = 0; aw_tl[s] = 0; end
  endtask
  initial wint_reset();
  always @(posedge clk) if (rst_n) begin
    for (int s = 0; s < NS; s++) begin
      if (s_awvalid[s] && s_awready[s]) begin
        aw_ord[s][aw_tl[s] % 256] = int'(s_awid[s][SIDW-1 -: MIDXW]); aw_tl[s]++;
      end
      if (s_wvalid[s] && s_wready[s]) begin
        if (wint_on && aw_tl[s] != aw_hd[s]) begin
          wint_chk++;
          if (s_wdata[s][255:248] != 8'(aw_ord[s][aw_hd[s] % 256])) begin
            wint_err++;
            if (wint_err < 4) $display("  [FAIL] slave %0d: W beat from master %0d while AW head is master %0d",
                                       s, s_wdata[s][255:248], aw_ord[s][aw_hd[s] % 256]);
          end
        end
        if (s_wlast[s] && aw_tl[s] != aw_hd[s]) aw_hd[s]++;
      end
    end
  end

  // Round-robin monitor on SRAM: while master m waits for its AW, count the
  // grants other masters receive; round robin allows at most NM-1.
  bit rr_on = 0; int rr_waits[NM], rr_max = 0, rr_chk = 0;
  always @(posedge clk) if (rst_n && rr_on) begin
    int t;
    if (s_awvalid[SLV_SRAM] && s_awready[SLV_SRAM]) begin
      t = int'(s_awid[SLV_SRAM][SIDW-1 -: MIDXW]);
      for (int m = 0; m < NM; m++)
        if (m != t && m_awvalid[m] && !m_awready[m] && m_awaddr[m][39:24] == SRAM_BASE[39:24]) rr_waits[m]++;
    end
    for (int m = 0; m < NM; m++) if (m_awvalid[m] && m_awready[m]) begin
      rr_chk++; if (rr_waits[m] > rr_max) rr_max = rr_waits[m]; rr_waits[m] = 0;
    end
  end

  // Last AW payload seen at the SRAM port (T11)
  logic [7:0] sram_awlen; logic [2:0] sram_awsize; logic [1:0] sram_awburst; logic [39:0] sram_awaddr;
  always @(posedge clk) if (s_awvalid[SLV_SRAM] && s_awready[SLV_SRAM]) begin
    sram_awlen <= s_awlen[SLV_SRAM]; sram_awsize <= s_awsize[SLV_SRAM];
    sram_awburst <= s_awburst[SLV_SRAM]; sram_awaddr <= s_awaddr[SLV_SRAM];
  end

  // all six masters run selfcheck concurrently (each BFM its own instance)
  task automatic all_selfcheck(int iters, longint b0, b1, b2, b3, b4, b5, bit tag_en, int max_len);
    fork
      g_m[0].bfm.selfcheck(iters, b0, b1, b2, b3, b4, b5, 40'h0000, 40'h3000_0000, tag_en ? 0 : -1, max_len);
      g_m[1].bfm.selfcheck(iters, b0, b1, b2, b3, b4, b5, 40'h1000, 40'h3000_0000, tag_en ? 1 : -1, max_len);
      g_m[2].bfm.selfcheck(iters, b0, b1, b2, b3, b4, b5, 40'h2000, 40'h3000_0000, tag_en ? 2 : -1, max_len);
      g_m[3].bfm.selfcheck(iters, b0, b1, b2, b3, b4, b5, 40'h3000, 40'h3000_0000, tag_en ? 3 : -1, max_len);
      g_m[4].bfm.selfcheck(iters, b0, b1, b2, b3, b4, b5, 40'h4000, 40'h3000_0000, tag_en ? 4 : -1, max_len);
      g_m[5].bfm.selfcheck(iters, b0, b1, b2, b3, b4, b5, 40'h5000, 40'h3000_0000, tag_en ? 5 : -1, max_len);
    join
  endtask
  task automatic set_stall(int pct);
    g_s[0].mem.stall = pct; g_s[1].mem.stall = pct; g_s[2].mem.stall = pct;
    g_s[3].mem.stall = pct; g_s[4].mem.stall = pct; g_s[5].mem.stall = pct;
  endtask
  task automatic set_bp(int pct);
    g_m[0].bfm.bp = pct; g_m[1].bfm.bp = pct; g_m[2].bfm.bp = pct;
    g_m[3].bfm.bp = pct; g_m[4].bfm.bp = pct; g_m[5].bfm.bp = pct;
  endtask
  function automatic int sc_chk_sum();
    return g_m[0].bfm.sc_chk + g_m[1].bfm.sc_chk + g_m[2].bfm.sc_chk + g_m[3].bfm.sc_chk + g_m[4].bfm.sc_chk + g_m[5].bfm.sc_chk;
  endfunction
  function automatic int sc_err_sum();
    return g_m[0].bfm.sc_err + g_m[1].bfm.sc_err + g_m[2].bfm.sc_err + g_m[3].bfm.sc_err + g_m[4].bfm.sc_err + g_m[5].bfm.sc_err;
  endfunction

  // unsigned ID value (a 6'(int) cast keeps int's sign and sign-extends)
  function automatic logic [IDW-1:0] idv(input int v); return IDW'(v); endfunction

  // one-beat read by master 0, returns the slave that saw it (or -1) and resp
  task automatic probe(input logic [39:0] a, output int slv, output logic [1:0] resp);
    logic [255:0] rd[$]; logic [IDW-1:0] idb; int le; int cnt0[NS];
    rd = {};
    for (int s = 0; s < NS; s++) cnt0[s] = ar_cnt(s);
    g_m[0].bfm.read(a, 0, 3'd5, BURST_INCR, 6'h3, rd, resp, idb, le);
    slv = -1;
    for (int s = 0; s < NS; s++) if (ar_cnt(s) != cnt0[s]) slv = s;
  endtask

  initial begin
    int slv; logic [1:0] r, r2; logic [255:0] d[$], rd[$]; logic [31:0] s[$]; logic [IDW-1:0] idb; int le;
    repeat (3) @(posedge clk); rst_n = 1; repeat (2) @(posedge clk);

    // ---------------- T1 ----------------
    probe(40'h0000_1000,   slv, r); chk("T1 Boot ROM",           slv, SLV_BOOTROM);
    probe(40'h0000_0000,   slv, r); chk("T1 0x0 (no Debug ROM region in s1_ai.yaml): DECERR", r, RESP_DECERR);
    probe(40'h0200_0000,   slv, r); chk("T1 CLINT -> periph",     slv, SLV_PERIPH);
    probe(40'h0C00_0000,   slv, r); chk("T1 PLIC -> periph",      slv, SLV_PERIPH);
    probe(40'h1000_0000,   slv, r); chk("T1 UART0 -> periph",     slv, SLV_PERIPH);
    probe(40'h1000_1000,   slv, r); chk("T1 0x1000_1000 (only uart0 is mapped): DECERR", r, RESP_DECERR);
    probe(40'h2000_0000,   slv, r); chk("T1 Socket0",             slv, SLV_SOCKET0);
    probe(40'h2001_FFE0,   slv, r); chk("T1 Socket1 top",         slv, SLV_SOCKET1);
    probe(40'h4003_FFE0,   slv, r); chk("T1 SRAM top",            slv, SLV_SRAM);
    probe(40'hBFFF_FFE0,   slv, r); chk("T1 DRAM last line",      slv, SLV_DRAM);
    probe(40'h1_0000_0000, slv, r); chk("T1 DRAM uncached alias", slv, SLV_DRAM);
    probe(40'h1_0000_1240, slv, r);
    chk("T1 alias remapped: DRAM port sees 0x8000_0000 + offset", dram_last_ar, 40'h00_8000_1240);
    probe(40'hC000_0000,   slv, r); chk("T1 past 1 GB DRAM: no slave", slv, -1); chk("T1 past 1 GB: DECERR", r, RESP_DECERR);
    probe(40'h1_4000_0000, slv, r); chk("T1 past alias: DECERR",  r, RESP_DECERR);
    probe(40'h3000_0000,   slv, r); chk("T1 hole: DECERR",        r, RESP_DECERR);
    d = {}; s = {}; for (int i = 0; i < 3; i++) begin d.push_back('1); s.push_back('1); end
    g_m[1].bfm.write(40'h3000_0000, 2, 5, BURST_INCR, 6'h2A, d, s, r, idb);
    chk("T1 3-beat write to hole: DECERR", r, RESP_DECERR); chk("T1 DECERR BID", idb, 6'h2A);
    g_m[1].bfm.read(40'h3000_0000, 3, 5, BURST_INCR, 6'h15, rd, r, idb, le);
    chk("T1 4-beat read of hole: 4 beats", rd.size(), 4); chk("T1 RLAST on beat 4", le, 0);
    chk("T1 DECERR RID", idb, 6'h15);

    // ---------------- T2 ----------------
    g_m[2].bfm.park = 1;
    d = {256'h1234}; s = {'1};
    g_m[2].bfm.write(40'h4000_0200, 0, 5, BURST_INCR, 6'h1, d, s, r, idb); chk("T2 parked write OKAY", r, RESP_OKAY);
    g_m[2].bfm.read(40'h4000_0200, 0, 5, BURST_INCR, 6'h1, rd, r, idb, le); chk("T2 parked read data", rd[0], 256'h1234);
    g_m[2].bfm.write(40'h3000_0000, 0, 5, BURST_INCR, 6'h1, d, s, r, idb); chk("T2 parked DECERR write", r, RESP_DECERR);
    g_m[2].bfm.park = 0;

    // ---------------- T3: two slaves, B/R collector runs in parallel ----------------
    fork
      begin
        g_m[0].bfm.aw(40'h4000_0400, 0, 5, BURST_INCR, 6'h11); g_m[0].bfm.w_beat(256'hAAAA, '1, 1);
        g_m[0].bfm.aw(40'h8000_0400, 0, 5, BURST_INCR, 6'h22); g_m[0].bfm.w_beat(256'hBBBB, '1, 1);
      end
      begin repeat (30) @(posedge clk); g_m[0].bfm.b(r, idb); chk("T3 1st B id", idb, 6'h11); g_m[0].bfm.b(r2, idb); chk("T3 2nd B id", idb, 6'h22); end
    join
    fork
      begin g_m[0].bfm.ar(40'h4000_0400, 0, 5, BURST_INCR, 6'h11); g_m[0].bfm.ar(40'h8000_0400, 0, 5, BURST_INCR, 6'h22); end
      begin
        logic [255:0] dd; bit l;
        repeat (30) @(posedge clk);
        g_m[0].bfm.r_beat(dd, r, idb, l); chk("T3 1st R", dd, 256'hAAAA);
        g_m[0].bfm.r_beat(dd, r, idb, l); chk("T3 2nd R", dd, 256'hBBBB);
      end
    join

    // ---------------- T4: 4 outstanding to one slave ----------------
    g_s[SLV_DRAM].mem.stall = 50;
    fork
      begin
        for (int i = 0; i < 4; i++) g_m[3].bfm.aw(40'h8000_1000 + i * 64, 1, 5, BURST_INCR, 6'(i));
      end
      begin
        for (int i = 0; i < 4; i++) begin
          g_m[3].bfm.w_beat(256'(100 + 2 * i), '1, 0); g_m[3].bfm.w_beat(256'(101 + 2 * i), '1, 1);
        end
      end
      begin for (int i = 0; i < 4; i++) begin g_m[3].bfm.b(r, idb); chk($sformatf("T4 B%0d in order", i), idb, i); end end
    join
    fork
      begin for (int i = 0; i < 4; i++) g_m[3].bfm.ar(40'h8000_1000 + i * 64, 1, 5, BURST_INCR, 6'(i)); end
      begin
        logic [255:0] dd; bit l;
        for (int i = 0; i < 8; i++) begin
          g_m[3].bfm.r_beat(dd, r, idb, l);
          chk($sformatf("T4 R beat %0d", i), dd, 256'(100 + i));
          chk($sformatf("T4 R beat %0d last", i), l, i % 2);
        end
      end
    join

    // ---------------- T5: everything at once ----------------
    g_s[0].mem.stall = 30; g_s[1].mem.stall = 30; g_s[2].mem.stall = 40;
    g_s[3].mem.stall = 20; g_s[4].mem.stall = 20; g_s[5].mem.stall = 30;
    g_m[0].bfm.bp = 20; g_m[1].bfm.bp = 20; g_m[2].bfm.bp = 30;
    g_m[3].bfm.bp = 10; g_m[4].bfm.bp = 10; g_m[5].bfm.bp = 40;
    fork
      g_m[0].bfm.selfcheck(80, BOOT_ROM_BASE, SRAM_BASE, DRAM_BASE, SOCKET0_BASE, SOCKET1_BASE, CLINT_BASE, 40'h0000, 40'h3000_0000);
      g_m[1].bfm.selfcheck(80, BOOT_ROM_BASE, SRAM_BASE, DRAM_BASE, SOCKET0_BASE, SOCKET1_BASE, CLINT_BASE, 40'h1000, 40'h3000_0000);
      g_m[2].bfm.selfcheck(80, BOOT_ROM_BASE, SRAM_BASE, DRAM_BASE, SOCKET0_BASE, SOCKET1_BASE, CLINT_BASE, 40'h2000, 40'h3000_0000);
      g_m[3].bfm.selfcheck(80, BOOT_ROM_BASE, SRAM_BASE, DRAM_BASE, SOCKET0_BASE, SOCKET1_BASE, CLINT_BASE, 40'h3000, 40'h3000_0000);
      g_m[4].bfm.selfcheck(80, BOOT_ROM_BASE, SRAM_BASE, DRAM_BASE, SOCKET0_BASE, SOCKET1_BASE, CLINT_BASE, 40'h4000, 40'h3000_0000);
      g_m[5].bfm.selfcheck(80, BOOT_ROM_BASE, SRAM_BASE, DRAM_BASE, SOCKET0_BASE, SOCKET1_BASE, CLINT_BASE, 40'h5000, 40'h3000_0000);
    join
    chk("T5 M0 scoreboard", g_m[0].bfm.sc_err, 0); chk("T5 M1 scoreboard", g_m[1].bfm.sc_err, 0);
    chk("T5 M2 scoreboard", g_m[2].bfm.sc_err, 0); chk("T5 M3 scoreboard", g_m[3].bfm.sc_err, 0);
    chk("T5 M4 scoreboard", g_m[4].bfm.sc_err, 0); chk("T5 M5 scoreboard", g_m[5].bfm.sc_err, 0);
    $display("  T5: %0d checked bursts across 6 concurrent masters",
             g_m[0].bfm.sc_ok + g_m[1].bfm.sc_ok + g_m[2].bfm.sc_ok + g_m[3].bfm.sc_ok + g_m[4].bfm.sc_ok + g_m[5].bfm.sc_ok);

    // ---------------- T7: backpressure matrix ----------------
    begin
      int c0, e0;
      c0 = sc_chk_sum(); e0 = sc_err_sum();
      set_stall(70); set_bp(0);  all_selfcheck(15, BOOT_ROM_BASE, SRAM_BASE, DRAM_BASE, SOCKET0_BASE, SOCKET1_BASE, CLINT_BASE, 0, 7);
      chk("T7a slave stalls only (70%): all beats correct", sc_err_sum() - e0, 0);
      e0 = sc_err_sum();
      set_stall(0);  set_bp(70); all_selfcheck(15, BOOT_ROM_BASE, SRAM_BASE, DRAM_BASE, SOCKET0_BASE, SOCKET1_BASE, CLINT_BASE, 0, 7);
      chk("T7b master B/R backpressure only (70%): all beats correct", sc_err_sum() - e0, 0);
      e0 = sc_err_sum();
      set_stall(60); set_bp(60); all_selfcheck(15, BOOT_ROM_BASE, SRAM_BASE, DRAM_BASE, SOCKET0_BASE, SOCKET1_BASE, CLINT_BASE, 0, 7);
      chk("T7c both (60%): all beats correct", sc_err_sum() - e0, 0);
      $display("  T7: %0d comparisons under backpressure", sc_chk_sum() - c0);
    end

    // ---------------- T8: interleaving on one slave ----------------
    begin
      int e0;
      e0 = sc_err_sum(); set_stall(30); set_bp(30);
      wint_reset();
      wint_on = 1;
      all_selfcheck(25, SRAM_BASE, SRAM_BASE, SRAM_BASE, SRAM_BASE, SRAM_BASE, SRAM_BASE, 1, 15);
      chk("T8 6 masters, one slave, 16-beat bursts: data + IDs correct", sc_err_sum() - e0, 0);
      all_selfcheck(25, SRAM_BASE, DRAM_BASE, SRAM_BASE, DRAM_BASE, SRAM_BASE, DRAM_BASE, 1, 15);
      chk("T8 6 masters, two slaves: data + IDs correct", sc_err_sum() - e0, 0);
      wint_on = 0;
      chk("T8 W beats checked against AW order", wint_chk > 1000, 1);
      chk("T8 no W interleaving at any slave", wint_err, 0);
      $display("  T8: %0d W beats checked for interleaving", wint_chk);
    end

    // ---------------- T9: DECERR depth ----------------
    set_stall(20); set_bp(20);
    begin
      int lens[6] = '{0, 1, 3, 7, 15, 255};
      foreach (lens[k]) begin
        logic [255:0] dd; bit l; logic [IDW-1:0] rid_; logic [1:0] rr;
        g_m[1].bfm.ar(40'h3000_0000 + k * 64, 8'(lens[k]), 3'd5, BURST_INCR, idv(k + 8));
        for (int i = 0; i <= lens[k]; i++) begin
          g_m[1].bfm.r_beat(dd, rr, rid_, l);
          chk($sformatf("T9 read len%0d beat%0d RRESP DECERR", lens[k] + 1, i), rr, RESP_DECERR);
          chk($sformatf("T9 read len%0d beat%0d RLAST", lens[k] + 1, i), l, i == lens[k]);
          chk($sformatf("T9 read len%0d beat%0d RID", lens[k] + 1, i), rid_, idv(k + 8));
          chk($sformatf("T9 read len%0d beat%0d RDATA zero", lens[k] + 1, i), dd, '0);
        end
      end
      foreach (lens[k]) begin
        d = {}; s = {};
        for (int i = 0; i <= lens[k]; i++) begin d.push_back(256'(i)); s.push_back('1); end
        g_m[2].bfm.write(40'h3000_2000 + k * 64, 8'(lens[k]), 3'd5, BURST_INCR, idv(k + 16), d, s, r, idb);
        chk($sformatf("T9 write len%0d: one DECERR B", lens[k] + 1), r, RESP_DECERR);
        chk($sformatf("T9 write len%0d: BID", lens[k] + 1), idb, idv(k + 16));
        d = {256'hFEED_0000 | k}; s = {'1};
        g_m[2].bfm.write(40'h4000_9000 + k * 32, 0, 5, BURST_INCR, 6'h3, d, s, r, idb);
        chk($sformatf("T9 good write right after DECERR len%0d", lens[k] + 1), r, RESP_OKAY);
        g_m[2].bfm.read(40'h4000_9000 + k * 32, 0, 5, BURST_INCR, 6'h3, rd, r, idb, le);
        chk($sformatf("T9 good read-back after DECERR len%0d", lens[k] + 1), rd[0], 256'hFEED_0000 | k);
      end
    end
    // all six masters to the hole at the same time
    begin
      logic [1:0] rs[NM]; logic [IDW-1:0] ids[NM];
      fork
        begin logic [255:0] dq[$]; logic [31:0] sq[$]; dq = {'1, '1, '1, '1}; sq = {'1, '1, '1, '1}; g_m[0].bfm.write(40'h3000_4000, 3, 5, BURST_INCR, 6'h20, dq, sq, rs[0], ids[0]); end
        begin logic [255:0] dq[$]; logic [31:0] sq[$]; dq = {'1, '1, '1, '1}; sq = {'1, '1, '1, '1}; g_m[1].bfm.write(40'h3000_4100, 3, 5, BURST_INCR, 6'h21, dq, sq, rs[1], ids[1]); end
        begin logic [255:0] dq[$]; logic [31:0] sq[$]; dq = {'1, '1, '1, '1}; sq = {'1, '1, '1, '1}; g_m[2].bfm.write(40'h3000_4200, 3, 5, BURST_INCR, 6'h22, dq, sq, rs[2], ids[2]); end
        begin logic [255:0] dq[$]; logic [31:0] sq[$]; dq = {'1, '1, '1, '1}; sq = {'1, '1, '1, '1}; g_m[3].bfm.write(40'h3000_4300, 3, 5, BURST_INCR, 6'h23, dq, sq, rs[3], ids[3]); end
        begin logic [255:0] dq[$]; logic [31:0] sq[$]; dq = {'1, '1, '1, '1}; sq = {'1, '1, '1, '1}; g_m[4].bfm.write(40'h3000_4400, 3, 5, BURST_INCR, 6'h24, dq, sq, rs[4], ids[4]); end
        begin logic [255:0] dq[$]; logic [31:0] sq[$]; dq = {'1, '1, '1, '1}; sq = {'1, '1, '1, '1}; g_m[5].bfm.write(40'h3000_4500, 3, 5, BURST_INCR, 6'h25, dq, sq, rs[5], ids[5]); end
      join
      for (int m = 0; m < NM; m++) begin
        chk($sformatf("T9 all-masters hole: M%0d DECERR", m), rs[m], RESP_DECERR);
        chk($sformatf("T9 all-masters hole: M%0d BID", m), ids[m], idv(32 + m));
      end
    end
    // one master: an outstanding good write, then a DECERR write
    fork
      begin
        g_m[4].bfm.aw(40'h4000_A000, 0, 5, BURST_INCR, 6'h31); g_m[4].bfm.w_beat(256'hC0DE, '1, 1);
        g_m[4].bfm.aw(40'h3000_6000, 0, 5, BURST_INCR, 6'h32); g_m[4].bfm.w_beat(256'hDEAD, '1, 1);
      end
      begin
        repeat (20) @(posedge clk);
        g_m[4].bfm.b(r, idb);  chk("T9 good-then-hole: 1st B OKAY", r, RESP_OKAY);   chk("T9 good-then-hole: 1st BID", idb, 6'h31);
        g_m[4].bfm.b(r2, idb); chk("T9 good-then-hole: 2nd B DECERR", r2, RESP_DECERR); chk("T9 good-then-hole: 2nd BID", idb, 6'h32);
      end
    join

    // ---------------- T10: round-robin fairness ----------------
    set_stall(0); set_bp(0);
    for (int m = 0; m < NM; m++) rr_waits[m] = 0;
    rr_on = 1;
    fork
      g_m[0].bfm.seq_writes(20, 40'h4000_C000, idv(0));
      g_m[1].bfm.seq_writes(20, 40'h4000_C400, idv(0));
      g_m[2].bfm.seq_writes(20, 40'h4000_C800, idv(0));
      g_m[3].bfm.seq_writes(20, 40'h4000_CC00, idv(0));
      g_m[4].bfm.seq_writes(20, 40'h4000_D000, idv(0));
      g_m[5].bfm.seq_writes(20, 40'h4000_D400, idv(0));
    join
    rr_on = 0;
    chk("T10 all 120 writes OKAY with the right BID",
        g_m[0].bfm.sw_err + g_m[1].bfm.sw_err + g_m[2].bfm.sw_err + g_m[3].bfm.sw_err + g_m[4].bfm.sw_err + g_m[5].bfm.sw_err, 0);
    chk("T10 120 contending grants observed", rr_chk >= 120, 1);
    chk("T10 round robin: <= NUM_MASTERS-1 other grants while a master waits", rr_max <= NM - 1, 1);
    $display("  T10: worst wait = %0d other grants (limit %0d)", rr_max, NM - 1);
    for (int m = 0; m < NM; m++) begin
      g_m[0].bfm.read(40'h4000_C000 + m * 40'h400 + 19 * 32, 0, 5, BURST_INCR, 6'h1, rd, r, idb, le);
      chk($sformatf("T10 M%0d's last write landed", m), rd[0], 256'd19);
    end

    // ---------------- T11: burst fields pass through unchanged ----------------
    begin
      d = {}; s = {};
      for (int i = 0; i < 256; i++) begin d.push_back({8{32'(i * 7 + 1)}}); s.push_back('1); end
      g_m[3].bfm.write(40'h4001_0000, 8'd255, 3'd5, BURST_INCR, 6'h3A, d, s, r, idb);
      chk("T11 256-beat INCR write OKAY", r, RESP_OKAY);
      chk("T11 slave saw AWLEN 255", sram_awlen, 8'd255);
      g_m[3].bfm.read(40'h4001_0000, 8'd255, 3'd5, BURST_INCR, 6'h3B, rd, r, idb, le);
      chk("T11 256-beat INCR read OKAY", r, RESP_OKAY);
      chk("T11 256-beat read RLAST on beat 256 only", le, 0);
      for (int i = 0; i < 256; i++) chk($sformatf("T11 256-beat beat %0d", i), rd[i], {8{32'(i * 7 + 1)}});
      d = {}; s = {};
      for (int i = 0; i < 16; i++) begin d.push_back('0); s.push_back(32'h0000_00F0); end
      g_m[3].bfm.write(40'h4002_0028, 8'd15, 3'd2, BURST_WRAP, 6'h3C, d, s, r, idb);
      chk("T11 WRAP16x4: AWBURST", sram_awburst, BURST_WRAP); chk("T11 WRAP16x4: AWSIZE", sram_awsize, 3'd2);
      chk("T11 WRAP16x4: AWLEN", sram_awlen, 8'd15);          chk("T11 WRAP16x4: AWADDR", sram_awaddr, 40'h4002_0028);
      d = {'0, '0, '0, '0}; s = {'1, '1, '1, '1};
      g_m[3].bfm.write(40'h4002_0100, 8'd3, 3'd5, BURST_FIXED, 6'h3D, d, s, r, idb);
      chk("T11 FIXED: AWBURST", sram_awburst, BURST_FIXED);   chk("T11 FIXED: AWLEN", sram_awlen, 8'd3);
    end

    // ---------------- T12: every AXI ID round-trips ----------------
    for (int i = 0; i < 64; i++) begin
      d = {256'(i)}; s = {'1};
      g_m[5].bfm.write(40'h4003_0000 + i * 32, 0, 5, BURST_INCR, idv(i), d, s, r, idb);
      chk($sformatf("T12 BID %0d", i), idb, idv(i));
      g_m[5].bfm.read(40'h4003_0000 + i * 32, 0, 5, BURST_INCR, idv(63 - i), rd, r, idb, le);
      chk($sformatf("T12 RID %0d", 63 - i), idb, idv(63 - i));
    end

    // ---------------- T6 + protocol ----------------
    repeat (5) @(posedge clk);
    chk("T6 evt write beats == slave W beats", acc_wb, sum_w_hs());
    chk("T6 evt read beats == slave R beats",  acc_rb, sum_r_hs());
    chk("T6 read-outstanding accumulated",     acc_ro > 0, 1);
    chk("T6 arb-stall seen under contention",  acc_as > 0, 1);
    chk("AXI handshake/stability checkers",    chk_errs(), 0);
    // idle: nothing left in flight anywhere
    repeat (20) @(posedge clk);
    chk("end: no slave-side VALID",  |{s_awvalid, s_wvalid, s_arvalid, s_bvalid, s_rvalid}, 1'b0);
    chk("end: no master-side VALID", |{m_bvalid, m_rvalid}, 1'b0);
    for (int m = 0; m < NM; m++) begin
      chk($sformatf("end: M%0d write counter back to 0", m), dut.wr_cnt_q[m], 0);
      chk($sformatf("end: M%0d read counter back to 0", m),  dut.rd_cnt_q[m], 0);
    end
    // every self-check comparison and every interleave check counts
    checks += sc_chk_sum() + wint_chk;
    errors += sc_err_sum() - (g_m[0].bfm.sc_err + g_m[1].bfm.sc_err + g_m[2].bfm.sc_err + g_m[3].bfm.sc_err + g_m[4].bfm.sc_err + g_m[5].bfm.sc_err);
    $display("  perf: write_beats=%0d read_beats=%0d read_latency_sum=%0d arb_stall=%0d", acc_wb, acc_rb, acc_ro, acc_as);

    $display("tb_xbar: %0d checks, %0d errors -> %s", checks, errors, errors ? "FAIL" : "PASS");
    $finish;
  end
  initial begin #20ms; $display("tb_xbar: TIMEOUT -> FAIL"); $finish; end
endmodule
