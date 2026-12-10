// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// tb_periph -- meds_s1_axil_periph_subtree with I4 ports (meds_s1_lite_pkg).
// Configured from tb_cfg_s1_ai_pkg (configs/s1_ai.yaml: clint, plic, uart0).
// Behind it: tbm_lite_regif_model peripherals with the widths INTERFACES.md
// sec3 gives them (CLINT 64-bit registers, PLIC/UART 32-bit), accepting AW/W
// in all three orders (one order each), with random READY stalls.
//
// Checks: every window reachable; one Lite access for a 64-bit sd/ld to the
// CLINT; a 4-byte write to one half of mtimecmp keeps the other half;
// 32-bit registers at +0 and +4 of the PLIC land in different registers
// (address bit 2 + strobes); 64-bit and 256-bit writes to a 32-bit
// peripheral return SLVERR and write nothing; 256-bit bursts to the CLINT;
// byte stores; a read touches exactly one Lite read; DECERR for holes;
// SLVERR propagation; a write right after a burst; a random mix against a
// byte-level reference; handshake stability on every Lite port.
`timescale 1ns/1ps
module tb_periph;
  import meds_s1_axi4_pkg::*;
  import tb_cfg_s1_ai_pkg::*;
  localparam IDW = AXI_SID_W, NP = NUM_PERIPH;
  logic clk = 0, rst_n = 0; always #5 clk = ~clk;
  int errors = 0, checks = 0;
  task automatic chk(string n, logic [255:0] g, logic [255:0] e);
    checks++; if (g !== e) begin errors++; if (errors < 25) $display("  [FAIL] %s  got=0x%0h exp=0x%0h", n, g, e); end
  endtask

  logic [IDW-1:0] awid, arid, bid, rid; logic [39:0] awaddr, araddr; logic [7:0] awlen, arlen;
  logic [2:0] awsize, arsize; logic [1:0] awburst, arburst, bresp, rresp;
  logic awvalid, awready, wvalid, wready, wlast, bvalid, bready, arvalid, arready, rvalid, rready, rlast;
  logic [255:0] wdata, rdata; logic [31:0] wstrb;
  meds_s1_lite_pkg::lite_req_t [NP-1:0] p_req;
  meds_s1_lite_pkg::lite_rsp_t [NP-1:0] p_rsp;

  tbm_axi4_master #(.DW(256), .IDW(IDW)) m (.clk(clk),
    .awid(awid), .awaddr(awaddr), .awlen(awlen), .awsize(awsize), .awburst(awburst),
    .awvalid(awvalid), .awready(awready), .wdata(wdata), .wstrb(wstrb), .wlast(wlast),
    .wvalid(wvalid), .wready(wready), .bid(bid), .bresp(bresp), .bvalid(bvalid), .bready(bready),
    .arid(arid), .araddr(araddr), .arlen(arlen), .arsize(arsize), .arburst(arburst),
    .arvalid(arvalid), .arready(arready), .rid(rid), .rdata(rdata), .rresp(rresp),
    .rlast(rlast), .rvalid(rvalid), .rready(rready));

  meds_s1_axil_periph_subtree #(.ID_W(AXI_SID_W), .NUM_PERIPH(NUM_PERIPH),
    .N_RULES(PERIPH_N_RULES), .RULES(PERIPH_RULES)) dut (.clk_i(clk), .rst_ni(rst_n),
    .axi_awid_i(awid), .axi_awaddr_i(awaddr), .axi_awlen_i(awlen), .axi_awsize_i(awsize),
    .axi_awburst_i(awburst), .axi_awvalid_i(awvalid), .axi_awready_o(awready),
    .axi_wdata_i(wdata), .axi_wstrb_i(wstrb), .axi_wlast_i(wlast), .axi_wvalid_i(wvalid), .axi_wready_o(wready),
    .axi_bid_o(bid), .axi_bresp_o(bresp), .axi_bvalid_o(bvalid), .axi_bready_i(bready),
    .axi_arid_i(arid), .axi_araddr_i(araddr), .axi_arlen_i(arlen), .axi_arsize_i(arsize),
    .axi_arburst_i(arburst), .axi_arvalid_i(arvalid), .axi_arready_o(arready),
    .axi_rid_o(rid), .axi_rdata_o(rdata), .axi_rresp_o(rresp), .axi_rlast_o(rlast),
    .axi_rvalid_o(rvalid), .axi_rready_i(rready),
    .p_req_o(p_req), .p_rsp_i(p_rsp));

  // Peripherals: width / AW-W order / window bits as on the real platform.
  tbm_lite_regif_model #(.REG_DW(64), .MODE(1), .ADDR_W(16)) pm0 (.clk(clk), .rst_n(rst_n), .req(p_req[PER_CLINT]), .rsp(p_rsp[PER_CLINT]));
  tbm_lite_regif_model #(.REG_DW(32), .MODE(2), .ADDR_W(22)) pm1 (.clk(clk), .rst_n(rst_n), .req(p_req[PER_PLIC]),  .rsp(p_rsp[PER_PLIC]));
  tbm_lite_regif_model #(.REG_DW(32), .MODE(0), .ADDR_W(12)) pm2 (.clk(clk), .rst_n(rst_n), .req(p_req[PER_UART0]), .rsp(p_rsp[PER_UART0]));
  localparam int WIDE [NP] = '{1, 0, 0};    // 1 = 64-bit registers

  for (genvar i = 0; i < NP; i++) begin : g_c
    tbm_hs_chk #(.W($bits(meds_s1_lite_pkg::lite_ax_chan_t)), .NAME("lite_aw")) c_aw (clk, rst_n, p_req[i].aw_valid, p_rsp[i].aw_ready, p_req[i].aw);
    tbm_hs_chk #(.W($bits(meds_s1_lite_pkg::lite_w_chan_t)),  .NAME("lite_w"))  c_w  (clk, rst_n, p_req[i].w_valid,  p_rsp[i].w_ready,  p_req[i].w);
    tbm_hs_chk #(.W($bits(meds_s1_lite_pkg::lite_ax_chan_t)), .NAME("lite_ar")) c_ar (clk, rst_n, p_req[i].ar_valid, p_rsp[i].ar_ready, p_req[i].ar);
    tbm_hs_chk #(.W(2),  .NAME("lite_b")) c_b (clk, rst_n, p_rsp[i].b_valid, p_req[i].b_ready, p_rsp[i].b);
    tbm_hs_chk #(.W(66), .NAME("lite_r")) c_r (clk, rst_n, p_rsp[i].r_valid, p_req[i].r_ready, p_rsp[i].r);
  end

  // At most one Lite port may see a write VALID, and at most one a read VALID.
  int multi_sel = 0;
  always @(negedge clk) if (rst_n) begin
    int nw = 0, nr = 0;
    for (int i = 0; i < NP; i++) begin
      nw += (p_req[i].aw_valid || p_req[i].w_valid);
      nr += p_req[i].ar_valid;
    end
    if (nw > 1 || nr > 1) begin
      multi_sel++; $display("  [FAIL] VALID on more than one Lite port at t=%0t", $time);
    end
  end

  // ---- accessors (hierarchical names need constant indices) ----
  function automatic int aw_cnt(int p);
    case (p) 0: return pm0.aw_hs; 1: return pm1.aw_hs; 2: return pm2.aw_hs; default: return 0; endcase
  endfunction
  function automatic int ar_cnt(int p);
    case (p) 0: return pm0.ar_hs; 1: return pm1.ar_hs; 2: return pm2.ar_hs; default: return 0; endcase
  endfunction
  function automatic int wr_cnt(int p);
    case (p) 0: return pm0.wr_exec; 1: return pm1.wr_exec; 2: return pm2.wr_exec; default: return 0; endcase
  endfunction
  function automatic int chk_err();
    int t = 0;
    t += g_c[0].c_aw.errors + g_c[0].c_w.errors + g_c[0].c_ar.errors + g_c[0].c_b.errors + g_c[0].c_r.errors;
    t += g_c[1].c_aw.errors + g_c[1].c_w.errors + g_c[1].c_ar.errors + g_c[1].c_b.errors + g_c[1].c_r.errors;
    t += g_c[2].c_aw.errors + g_c[2].c_w.errors + g_c[2].c_ar.errors + g_c[2].c_b.errors + g_c[2].c_r.errors;
    return t;
  endfunction
  task automatic set_stall(int pct);
    pm0.stall = pct; pm1.stall = pct; pm2.stall = pct;
  endtask

  // ---- byte-level reference + helpers ----
  logic [7:0] ref_mem [longint];
  function automatic longint beat_addr(longint start, int i, int size, int len, int burst);
    longint step = 1 << size, total = step * (len + 1), base;
    if (burst == 0) return start;
    if (burst == 2) begin base = (start / total) * total; return base + ((start - base + i * step) % total); end
    if (i == 0) return start;
    return (start / step) * step + i * step;
  endfunction

  // Write a burst of random data, then read it back and compare every byte.
  task automatic xfer(longint start, int len, int size, int burst, string tag);
    logic [255:0] d[$], rd[$]; logic [31:0] s[$]; logic [1:0] r; logic [IDW-1:0] idb; int le;
    d = {}; rd = {}; s = {};
    for (int i = 0; i <= len; i++) begin
      longint a, hi; logic [255:0] dd; logic [31:0] ss;
      a  = beat_addr(start, i, size, len, burst);
      hi = (a / (1 << size)) * (1 << size) + (1 << size) - 1;
      for (int k = 0; k < 8; k++) dd[k*32 +: 32] = $urandom;
      ss = 0;
      for (longint b = a; b <= hi; b++) begin ss[b % 32] = 1; ref_mem[b] = dd[(b % 32) * 8 +: 8]; end
      d.push_back(dd); s.push_back(ss);
    end
    m.write(40'(start), 8'(len), 3'(size), 2'(burst), 9'h1C3, d, s, r, idb);
    chk({tag, " BRESP"}, r, RESP_OKAY);
    chk({tag, " BID"}, idb, 9'h1C3);
    m.read(40'(start), 8'(len), 3'(size), 2'(burst), 9'h0A7, rd, r, idb, le);
    chk({tag, " RRESP"}, r, RESP_OKAY);
    chk({tag, " RID"}, idb, 9'h0A7);
    chk({tag, " RLAST"}, le, 0);
    for (int i = 0; i <= len; i++) begin
      longint a, hi;
      a  = beat_addr(start, i, size, len, burst);
      hi = (a / (1 << size)) * (1 << size) + (1 << size) - 1;
      for (longint b = a; b <= hi; b++)
        chk($sformatf("%s beat%0d byte %0h", tag, i, b), rd[i][(b % 32) * 8 +: 8], ref_mem[b]);
    end
  endtask

  // Single-beat write of 2^size bytes of v (v's low bytes) at a; returns BRESP.
  task automatic wr(input logic [39:0] a, input int size, input logic [63:0] v, output logic [1:0] resp);
    logic [255:0] d[$]; logic [31:0] s[$]; logic [IDW-1:0] idb; logic [255:0] dd; logic [31:0] ss;
    d = {}; s = {};
    dd = '0; dd[a[4:3]*64 +: 64] = v << (a[2:0] * 8);
    ss = 32'((64'(1) << (1 << size)) - 1) << a[4:0];
    d.push_back(dd); s.push_back(ss);
    m.write(a, 0, 3'(size), 1, 0, d, s, resp, idb);
  endtask
  // Single-beat read; returns the 64-bit lane that holds address a.
  task automatic rd64(input logic [39:0] a, input int size, output logic [63:0] v, output logic [1:0] resp);
    logic [255:0] rd[$]; logic [IDW-1:0] idb; int le;
    rd = {};
    m.read(a, 0, 3'(size), 1, 0, rd, resp, idb, le);
    v = rd[0][a[4:3]*64 +: 64];
  endtask

  longint base_of [NP];
  initial begin
    logic [1:0] r; logic [63:0] v; int n0, w0;
    base_of = '{CLINT_BASE, PLIC_BASE, UART0_BASE};
    repeat (3) @(posedge clk); rst_n = 1; repeat (2) @(posedge clk);

    // ---- every window reaches its own port ----
    for (int p = 0; p < NP; p++) begin
      n0 = aw_cnt(p);
      xfer(base_of[p] + 8, 0, WIDE[p] ? 3 : 2, 1, $sformatf("periph%0d", p));
      chk($sformatf("periph%0d write reached its own port", p), aw_cnt(p) - n0, 1);
    end

    // ---- CLINT: 64-bit registers in ONE access ----
    n0 = aw_cnt(PER_CLINT); w0 = ar_cnt(PER_CLINT);
    xfer(CLINT_BASE + 40'h4000, 0, 3, 1, "CLINT mtimecmp sd/ld");
    chk("64-bit sd to mtimecmp = exactly 1 Lite write", aw_cnt(PER_CLINT) - n0, 1);
    chk("64-bit ld of mtimecmp = exactly 1 Lite read",  ar_cnt(PER_CLINT) - w0, 1);
    chk("sd presented 8-byte aligned", pm0.last_aw_addr, CLINT_BASE + 40'h4000);
    chk("sd strobes all 8 bytes", pm0.last_strb, 8'hFF);
    wr(CLINT_BASE + 40'h4000, 3, 64'h1111_2222_3333_4444, r);
    wr(CLINT_BASE + 40'h4004, 2, 64'h0000_0000_AAAA_BBBB, r);
    chk("4-byte write to upper half: strobes 0xF0", pm0.last_strb, 8'hF0);
    chk("4-byte write to upper half: addr bit 2 set", pm0.last_aw_addr[2], 1'b1);
    rd64(CLINT_BASE + 40'h4000, 3, v, r);
    chk("upper-half write keeps the lower half", v, 64'hAAAA_BBBB_3333_4444);
    n0 = aw_cnt(PER_CLINT);
    xfer(CLINT_BASE + 40'h100, 3, 5, 1, "CLINT 4-beat 256-bit burst");
    chk("4 beats x 4 words = 16 Lite writes", aw_cnt(PER_CLINT) - n0, 16);

    // ---- PLIC: 32-bit registers, lane chosen by addr[2] + strobes ----
    wr(PLIC_BASE + 40'h1000, 2, 64'h0000_0000_1111_1111, r); chk("PLIC +0 write OKAY", r, RESP_OKAY);
    chk("PLIC +0: addr bit 2 clear", pm1.last_aw_addr[2], 1'b0);
    chk("PLIC +0: strobes 0x0F", pm1.last_strb, 8'h0F);
    wr(PLIC_BASE + 40'h1004, 2, 64'h0000_0000_2222_2222, r); chk("PLIC +4 write OKAY", r, RESP_OKAY);
    chk("PLIC +4: addr bit 2 set", pm1.last_aw_addr[2], 1'b1);
    chk("PLIC +4: strobes 0xF0", pm1.last_strb, 8'hF0);
    rd64(PLIC_BASE + 40'h1000, 2, v, r); chk("PLIC +0 reads its own register", v[31:0],  32'h1111_1111);
    rd64(PLIC_BASE + 40'h1004, 2, v, r); chk("PLIC +4 reads its own register", v[63:32], 32'h2222_2222);
    w0 = wr_cnt(PER_PLIC);
    wr(PLIC_BASE + 40'h1000, 3, 64'hDEAD_BEEF_DEAD_BEEF, r);
    chk("64-bit write to a 32-bit peripheral -> SLVERR (P3)", r, RESP_SLVERR);
    chk("... and nothing was written", wr_cnt(PER_PLIC) - w0, 0);
    rd64(PLIC_BASE + 40'h1000, 2, v, r); chk("... register unchanged", v[31:0], 32'h1111_1111);
    begin
      logic [255:0] d[$]; logic [31:0] s[$]; logic [IDW-1:0] idb;
      d = {}; s = {}; d.push_back('1); s.push_back('1);
      m.write(PLIC_BASE + 40'h2000, 0, 3'd5, 1, 0, d, s, r, idb);
      chk("256-bit write to a 32-bit peripheral -> SLVERR", r, RESP_SLVERR);
    end

    // ---- byte / half stores, one Lite read per narrow read ----
    xfer(UART0_BASE + 40'h3, 0, 0, 1, "UART byte store @+3");
    xfer(UART0_BASE + 40'h106, 0, 1, 1, "UART half store @+6");
    xfer(PLIC_BASE + 40'h40, 3, 2, 2, "PLIC WRAP4x4");
    n0 = ar_cnt(PER_UART0);
    rd64(UART0_BASE + 40'h4, 2, v, r);
    chk("32-bit read issues exactly one Lite read", ar_cnt(PER_UART0) - n0, 1);
    chk("32-bit read at +4 addressed with bit 2 set", pm2.last_ar_addr[2], 1'b1);

    // ---- errors ----
    wr(40'h1000_1000, 2, 64'h1, r); chk("unmapped (past uart0): write DECERR", r, RESP_DECERR);
    rd64(40'h1000_1000, 2, v, r);   chk("unmapped (past uart0): read DECERR",  r, RESP_DECERR);
    wr(UART0_BASE + 40'hFF8, 2, 64'h1, r); chk("peripheral SLVERR propagated on B", r, RESP_SLVERR);
    rd64(UART0_BASE + 40'hFF8, 2, v, r);   chk("peripheral SLVERR propagated on R", r, RESP_SLVERR);

    // ---- a burst followed by a single write (old bridge left a beat behind) ----
    xfer(UART0_BASE + 40'h180, 1, 2, 1, "2-beat burst");
    xfer(PLIC_BASE + 40'h200, 0, 2, 1, "write right after a burst");

    // ---- random mix under backpressure and peripheral stalls ----
    m.bp = 25; set_stall(30);
    for (int it = 0; it < 200; it++) begin
      int p = $urandom_range(NP - 1), len = $urandom_range(3), burst = $urandom_range(1), size;
      longint start;
      size  = WIDE[p] ? $urandom_range(5) : $urandom_range(2);   // 32-bit peripherals: <= 4 bytes
      start = base_of[p] + 40'h100 + ($urandom_range(40'h200) & ~((1 << size) - 1));
      xfer(start, len, size, burst, $sformatf("rand%0d", it));
    end

    chk("Lite handshakes stable on every port", chk_err(), 0);
    chk("never more than one Lite port selected", multi_sel, 0);
    $display("tb_periph: %0d checks, %0d errors -> %s", checks, errors, errors ? "FAIL" : "PASS");
    $finish;
  end
  initial begin #10ms; $display("tb_periph: TIMEOUT -> FAIL"); $finish; end
endmodule
