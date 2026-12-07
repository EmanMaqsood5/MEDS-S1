// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// Verification library for the MEDS-S1 fabric testbenches.
//
// Timing discipline (the reason these benches give the same answer in the
// open-source and commercial simulators): every signal a BFM or model drives changes at
// the NEGEDGE of clk, and every handshake is decided by sampling at the
// negedge (+#1). Nothing samples DUT outputs right after a posedge, which is
// the race that made the old testbenches simulator-dependent.

`timescale 1ns/1ps

// =============================================================================
// Handshake checker: VALID must stay high and the payload stable until READY
// (AXI IHI0022 A3.2.1). Counts violations in `errors`.
// =============================================================================
module tbm_hs_chk #(parameter int W = 1, parameter string NAME = "ch") (
  input logic clk, rst_n, valid, ready,
  input logic [W-1:0] payload
);
  int errors = 0;
  logic pend = 0; logic [W-1:0] held;
  always @(posedge clk) begin
    if (!rst_n) pend <= 0;
    else begin
      if (pend && (!valid || payload !== held)) begin
        errors++;
        $display("  [CHK] %s: VALID dropped or payload changed before READY (t=%0t)", NAME, $time);
      end
      pend <= valid && !ready;
      held <= payload;
    end
  end
endmodule

// =============================================================================
// AXI4 master BFM
// =============================================================================
module tbm_axi4_master #(parameter int DW = 256, parameter int IDW = 6) (
  input  logic clk,
  output logic [IDW-1:0] awid,   output logic [39:0] awaddr, output logic [7:0] awlen,
  output logic [2:0]     awsize, output logic [1:0]  awburst, output logic awvalid, input logic awready,
  output logic [DW-1:0]  wdata,  output logic [DW/8-1:0] wstrb, output logic wlast, output logic wvalid,
  input  logic wready,
  input  logic [IDW-1:0] bid,    input logic [1:0] bresp, input logic bvalid, output logic bready,
  output logic [IDW-1:0] arid,   output logic [39:0] araddr, output logic [7:0] arlen,
  output logic [2:0]     arsize, output logic [1:0]  arburst, output logic arvalid, input logic arready,
  input  logic [IDW-1:0] rid,    input logic [DW-1:0] rdata, input logic [1:0] rresp,
  input  logic rlast, input logic rvalid, output logic rready
);
  int  bp = 0;          // % chance per cycle to hold BREADY/RREADY low (backpressure)
  bit  park = 0;        // after an address handshake, drive the address bus to 0
  initial begin
    awvalid = 0; wvalid = 0; bready = 0; arvalid = 0; rready = 0;
    awaddr = '0; araddr = '0; awid = '0; arid = '0; wdata = '0; wstrb = '0; wlast = 0;
    awlen = '0; arlen = '0; awsize = '0; arsize = '0; awburst = '0; arburst = '0;
  end

  task automatic aw(input logic [39:0] a, input logic [7:0] len, input logic [2:0] size,
                    input logic [1:0] burst, input logic [IDW-1:0] id);
    @(negedge clk);
    awaddr = a; awlen = len; awsize = size; awburst = burst; awid = id; awvalid = 1; #1;
    while (!awready) begin @(negedge clk); #1; end
    @(posedge clk); #1 awvalid = 0; if (park) awaddr = '0;
  endtask

  task automatic w_beat(input logic [DW-1:0] d, input logic [DW/8-1:0] s, input bit last);
    @(negedge clk);
    wdata = d; wstrb = s; wlast = last; wvalid = 1; #1;
    while (!wready) begin @(negedge clk); #1; end
    @(posedge clk); #1 wvalid = 0;
  endtask

  task automatic b(output logic [1:0] resp, output logic [IDW-1:0] id);
    forever begin
      @(negedge clk); bready = ($urandom_range(99) >= bp); #1;
      if (bvalid && bready) break;
    end
    resp = bresp; id = bid;
    @(posedge clk); #1 bready = 0;
  endtask

  task automatic ar(input logic [39:0] a, input logic [7:0] len, input logic [2:0] size,
                    input logic [1:0] burst, input logic [IDW-1:0] id);
    @(negedge clk);
    araddr = a; arlen = len; arsize = size; arburst = burst; arid = id; arvalid = 1; #1;
    while (!arready) begin @(negedge clk); #1; end
    @(posedge clk); #1 arvalid = 0; if (park) araddr = '0;
  endtask

  task automatic r_beat(output logic [DW-1:0] d, output logic [1:0] resp,
                        output logic [IDW-1:0] id, output bit last);
    forever begin
      @(negedge clk); rready = ($urandom_range(99) >= bp); #1;
      if (rvalid && rready) break;
    end
    d = rdata; resp = rresp; id = rid; last = rlast;
    @(posedge clk); #1 rready = 0;
  endtask

  // Whole write burst. data/strb hold one entry per beat.
  task automatic write(input logic [39:0] a, input logic [7:0] len, input logic [2:0] size,
                       input logic [1:0] burst, input logic [IDW-1:0] id,
                       input logic [DW-1:0] data[$], input logic [DW/8-1:0] strb[$],
                       output logic [1:0] resp, output logic [IDW-1:0] rid_o);
    aw(a, len, size, burst, id);
    for (int i = 0; i <= len; i++) w_beat(data[i], strb[i], i == len);
    b(resp, rid_o);
  endtask

  // Whole read burst. Returns every beat and the worst response.
  task automatic read(input logic [39:0] a, input logic [7:0] len, input logic [2:0] size,
                      input logic [1:0] burst, input logic [IDW-1:0] id,
                      output logic [DW-1:0] data[$], output logic [1:0] resp,
                      output logic [IDW-1:0] rid_o, output int last_err);
    logic [DW-1:0] d; logic [1:0] rr; bit l;
    data = {}; resp = 0; last_err = 0;
    ar(a, len, size, burst, id);
    for (int i = 0; i <= len; i++) begin
      r_beat(d, rr, rid_o, l);
      data.push_back(d);
      if (rr > resp) resp = rr;
      if (l != (i == len)) last_err++;
    end
  endtask

  // Self-checking random traffic (used by the crossbar/fabric benches).
  // Random INCR bursts of full 256-bit beats into [base + part, +4 KB) of a
  // randomly chosen base; ~10% go to `hole` and must return DECERR.
  // Only for DW = 256. Each BFM instance runs its own copy, so several
  // masters can run concurrently without sharing task-local storage.
  // Full-width INCR bursts (1..8 beats) of random data inside [base, base+span),
  // written then read back; every comparison counted in sc_chk / sc_err.
  // Works for any DW (64-bit narrow masters and 256-bit wide masters).
  // base must be 4 KB aligned and span <= 4 KB (no burst crosses 4 KB).
  task automatic wordcheck(input int iters, input longint base, input longint span);
    for (int it = 0; it < iters; it++) begin
      logic [DW-1:0] d[$], rd[$]; logic [DW/8-1:0] s[$]; logic [1:0] r; logic [IDW-1:0] idb, id;
      int le, len; longint a;
      d = {}; rd = {}; s = {};
      len = $urandom_range(7);
      a   = base + longint'($urandom_range(int'(span / (DW / 8)) - 8)) * (DW / 8);
      id  = IDW'($urandom);
      for (int i = 0; i <= len; i++) begin
        logic [DW-1:0] dd;
        for (int k = 0; k < DW / 32; k++) dd[k*32 +: 32] = $urandom;
        d.push_back(dd); s.push_back('1);
      end
      write(40'(a), 8'(len), 3'($clog2(DW / 8)), 2'b01, id, d, s, r, idb);
      sck(r === 2'b00); sck(idb === id);
      read(40'(a), 8'(len), 3'($clog2(DW / 8)), 2'b01, id, rd, r, idb, le);
      sck(r === 2'b00); sck(idb === id); sck(le == 0);
      for (int i = 0; i <= len; i++) begin
        sck(rd[i] === d[i]);
        if (rd[i] !== d[i] && sc_err < 4) $display("  [FAIL] %m wordcheck mismatch @%h beat %0d", a, i);
      end
    end
  endtask

  // n single-beat writes, one at a time (each waits for its B): data = index.
  // Used by fairness tests: the master always has exactly one AW pending.
  int sw_err = 0;
  task automatic seq_writes(input int n, input longint base, input logic [IDW-1:0] id);
    for (int i = 0; i < n; i++) begin
      logic [DW-1:0] d[$]; logic [DW/8-1:0] s[$]; logic [1:0] r; logic [IDW-1:0] idb;
      d = {}; s = {}; d.push_back(DW'(i)); s.push_back('1);
      write(40'(base + i * (DW / 8)), 8'd0, 3'($clog2(DW / 8)), 2'b01, id, d, s, r, idb);
      if (r !== 2'b00 || idb !== id) sw_err++;
    end
  endtask

  // sc_chk counts every comparison made, sc_err the failed ones.
  // tag >= 0 stamps wdata[255:248] of every beat with `tag` (lets a bench
  // check, at the slave, that W beats of different masters never interleave).
  int sc_err = 0, sc_ok = 0, sc_chk = 0;
  function automatic void sck(bit ok);
    sc_chk++; if (!ok) sc_err++;
  endfunction
  task automatic selfcheck(input int iters, input longint b0, b1, b2, b3, b4, b5,
                           input longint part, input longint hole, input int tag = -1,
                           input int max_len = 7);
    longint bases[6];
    bases[0] = b0; bases[1] = b1; bases[2] = b2; bases[3] = b3; bases[4] = b4; bases[5] = b5;
    for (int it = 0; it < iters; it++) begin
      logic [DW-1:0] d[$], rd[$]; logic [DW/8-1:0] s[$]; logic [1:0] r; logic [IDW-1:0] idb, id;
      int le, len; longint a; bit is_hole;
      d = {}; rd = {}; s = {};
      id      = IDW'($urandom);
      len     = $urandom_range(max_len);
      is_hole = ($urandom_range(9) == 0);
      a = is_hole ? hole + part : bases[$urandom_range(5)] + part + ($urandom_range(15) * 32);
      for (int i = 0; i <= len; i++) begin
        logic [DW-1:0] dd;
        for (int k = 0; k < DW / 32; k++) dd[k*32 +: 32] = $urandom;
        if (tag >= 0) dd[DW-1 -: 8] = 8'(tag);
        d.push_back(dd); s.push_back('1);
      end
      write(40'(a), 8'(len), 3'd5, 2'b01, id, d, s, r, idb);
      sck(idb === id);
      if (is_hole) begin
        sck(r === 2'b11);
        read(40'(a), 8'(len), 3'd5, 2'b01, id, rd, r, idb, le);
        sck(r === 2'b11); sck(le == 0); sck(rd.size() == len + 1); sck(idb === id);
      end else begin
        sck(r === 2'b00);
        read(40'(a), 8'(len), 3'd5, 2'b01, ~id, rd, r, idb, le);
        sck(r === 2'b00); sck(idb === ~id); sck(le == 0);
        for (int i = 0; i <= len; i++) begin
          sck(rd[i] === d[i]);
          if (rd[i] !== d[i] && sc_err < 4) $display("  [FAIL] %m data mismatch @%h beat %0d", a, i);
        end
        sc_ok++;
      end
    end
  endtask
endmodule

// =============================================================================
// AXI4 memory slave model: up to 4 outstanding AW and AR, in-order
// responses, optional random stalls. Stores 32-byte lines with strobes.
// =============================================================================
module tbm_axi4_mem #(parameter int IDW = 9) (
  input  logic clk, rst_n,
  input  logic [IDW-1:0] awid, input logic [39:0] awaddr, input logic [7:0] awlen,
  input  logic [2:0] awsize, input logic [1:0] awburst, input logic awvalid, output logic awready,
  input  logic [255:0] wdata, input logic [31:0] wstrb, input logic wlast, input logic wvalid,
  output logic wready,
  output logic [IDW-1:0] bid, output logic [1:0] bresp, output logic bvalid, input logic bready,
  input  logic [IDW-1:0] arid, input logic [39:0] araddr, input logic [7:0] arlen,
  input  logic [2:0] arsize, input logic [1:0] arburst, input logic arvalid, output logic arready,
  output logic [IDW-1:0] rid, output logic [255:0] rdata, output logic [1:0] rresp,
  output logic rlast, output logic rvalid, input logic rready
);
  import meds_s1_axi4_pkg::*;
  typedef struct { logic [IDW-1:0] id; logic [39:0] addr; logic [7:0] len; logic [2:0] size; logic [1:0] burst; } req_t;
  logic [255:0] mem [longint];
  req_t aw_q[$], ar_q[$]; logic [IDW-1:0] b_q[$];
  int   stall = 0;          // % chance per cycle of withholding a READY / VALID
  int   aw_hs = 0, w_hs = 0, b_hs = 0, ar_hs = 0, r_hs = 0, errors = 0;
  logic [7:0]  wbeat = 0, rbeat = 0;
  logic [39:0] waddr, raddr;

  function automatic logic [255:0] rd_line(logic [39:0] a);
    return mem.exists(a >> 5) ? mem[a >> 5] : {8{32'hA5A5_0000 | 32'(a[15:0])}};
  endfunction
  function automatic bit roll(); return $urandom_range(99) >= stall; endfunction

  always @(negedge clk) begin
    if (!rst_n) begin
      awready <= 0; wready <= 0; bvalid <= 0; arready <= 0; rvalid <= 0;
      aw_q = {}; ar_q = {}; b_q = {}; wbeat = 0; rbeat = 0;
    end else begin
      awready <= (aw_q.size() < 4) && roll();
      wready  <= (aw_q.size() > 0) && roll();
      if (!bvalid) begin
        if (b_q.size() > 0 && roll()) begin bvalid <= 1; bid <= b_q[0]; end
      end
      arready <= (ar_q.size() < 4) && roll();
      if (!rvalid && ar_q.size() > 0 && roll()) begin
        if (rbeat == 0) raddr = ar_q[0].addr;
        rvalid <= 1; rid <= ar_q[0].id; rdata <= rd_line(raddr); rlast <= (rbeat == ar_q[0].len);
      end
    end
  end
  assign bresp = RESP_OKAY;
  assign rresp = RESP_OKAY;

  always @(posedge clk) if (rst_n) begin
    if (awvalid && awready) begin req_t t; t.id = awid; t.addr = awaddr; t.len = awlen; t.size = awsize; t.burst = awburst; aw_q.push_back(t); aw_hs++; end
    if (wvalid && wready) begin
      logic [255:0] o;
      if (wbeat == 0) waddr = aw_q[0].addr;
      o = rd_line(waddr);
      for (int i = 0; i < 32; i++) if (wstrb[i]) o[i*8 +: 8] = wdata[i*8 +: 8];
      mem[waddr >> 5] = o; w_hs++;
      if (wlast != (wbeat == aw_q[0].len)) begin errors++; $display("  [MEM] WLAST mismatch"); end
      if (wbeat == aw_q[0].len) begin b_q.push_back(aw_q[0].id); void'(aw_q.pop_front()); wbeat = 0; end
      else begin waddr = axi_next_addr(waddr, aw_q[0].size, aw_q[0].len, aw_q[0].burst); wbeat++; end
      wready <= 0;
    end
    if (bvalid && bready) begin void'(b_q.pop_front()); bvalid <= 0; b_hs++; end
    if (arvalid && arready) begin req_t t; t.id = arid; t.addr = araddr; t.len = arlen; t.size = arsize; t.burst = arburst; ar_q.push_back(t); ar_hs++; end
    if (rvalid && rready) begin
      r_hs++; rvalid <= 0;
      if (rbeat == ar_q[0].len) begin void'(ar_q.pop_front()); rbeat = 0; end
      else begin raddr = axi_next_addr(raddr, ar_q[0].size, ar_q[0].len, ar_q[0].burst); rbeat++; end
    end
    if (awvalid && awready) awready <= 0;
    if (arvalid && arready) arready <= 0;
  end
endmodule

// =============================================================================
// I4 peripheral model: behaves like a register file behind meds_s1_lite_regif
// (contract in the regif header, INTERFACES.md sec3). Used until T-05 lands;
// the real CLINT/PLIC then plug into the same lite_req_t / lite_rsp_t ports.
//
//   * AW, W, AR each captured in their own holding register; READY = "slot
//     empty" (never a function of VALID).  MODE 0: AW and W both taken when
//     empty; MODE 1: W only after AW is held; MODE 2: AW only after W is held.
//   * offset = addr[ADDR_W-1:0] aligned down to REG_DW/8.
//   * REG_DW = 32: addr[2] picks the lane; a WRITE whose strobes span both
//     lanes is SLVERR and writes nothing (rule P3).  Reads return the register
//     in its lane, zeros in the other (regif's documented limitation).
//   * ERR_OFF maps to nothing -> SLVERR.  `stall` (%) randomly holds READYs.
// =============================================================================
module tbm_lite_regif_model
  import meds_s1_lite_pkg::*;
#(parameter int REG_DW = 64, parameter int MODE = 0, parameter int ADDR_W = 16,
  parameter logic [31:0] ERR_OFF = 32'hFF8) (
  input  logic clk, rst_n,
  input  lite_req_t req,
  output lite_rsp_t rsp
);
  logic [REG_DW-1:0] mem [longint];
  int aw_hs = 0, w_hs = 0, ar_hs = 0, wr_exec = 0, stall = 0;
  logic [39:0] last_aw_addr, last_ar_addr; logic [7:0] last_strb;
  logic aw_full, w_full, ar_full;
  lite_ax_chan_t aw_q, ar_q; lite_w_chan_t w_q;
  logic rd_turn;
  function automatic bit roll(); return $urandom_range(99) >= stall; endfunction
  function automatic longint offs(logic [39:0] a);
    return longint'(a[ADDR_W-1:0]) & ~longint'(REG_DW / 8 - 1);
  endfunction

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rsp <= LITE_RSP_IDLE; aw_full <= 0; w_full <= 0; ar_full <= 0; rd_turn <= 0;
    end else begin
      logic aw_f, w_f, ar_f, b_busy, r_busy;
      aw_f = aw_full; w_f = w_full; ar_f = ar_full;
      b_busy = rsp.b_valid; r_busy = rsp.r_valid;
      // --- capture ---
      if (req.aw_valid && rsp.aw_ready) begin aw_q <= req.aw; aw_f = 1; aw_hs++; last_aw_addr <= req.aw.addr; end
      if (req.w_valid  && rsp.w_ready)  begin w_q  <= req.w;  w_f  = 1; w_hs++;  last_strb <= req.w.strb; end
      if (req.ar_valid && rsp.ar_ready) begin ar_q <= req.ar; ar_f = 1; ar_hs++; last_ar_addr <= req.ar.addr; end
      if (rsp.b_valid && req.b_ready) begin rsp.b_valid <= 0; b_busy = 0; end
      if (rsp.r_valid && req.r_ready) begin rsp.r_valid <= 0; r_busy = 0; end
      // --- execute one access per cycle, alternating when both are ready ---
      if (aw_full && w_full && !rsp.b_valid && (!(ar_full && !rsp.r_valid) || !rd_turn)) begin
        longint o = offs(aw_q.addr); logic [1:0] resp = RESP_OKAY;
        logic [REG_DW-1:0] cur, d; logic [REG_DW/8-1:0] s;
        if (REG_DW == 32) begin
          if (w_q.strb[3:0] != 0 && w_q.strb[7:4] != 0) resp = RESP_SLVERR;
          d = aw_q.addr[2] ? w_q.data[63:32] : w_q.data[31:0];
          s = aw_q.addr[2] ? w_q.strb[7:4]   : w_q.strb[3:0];
        end else begin d = REG_DW'(w_q.data); s = (REG_DW/8)'(w_q.strb); end
        if (o == (longint'(ERR_OFF) & ~longint'(REG_DW / 8 - 1))) resp = RESP_SLVERR;
        if (resp == RESP_OKAY) begin
          cur = mem.exists(o) ? mem[o] : '0;
          for (int i = 0; i < REG_DW / 8; i++) if (s[i]) cur[i*8 +: 8] = d[i*8 +: 8];
          mem[o] = cur; wr_exec++;
        end
        rsp.b_valid <= 1; rsp.b.resp <= resp; aw_f = 0; w_f = 0; rd_turn <= 1;
      end else if (ar_full && !rsp.r_valid) begin
        longint o = offs(ar_q.addr); logic [REG_DW-1:0] v; logic [63:0] bus;
        v = mem.exists(o) ? mem[o] : '0;
        bus = (REG_DW == 32) ? (ar_q.addr[2] ? {32'(v), 32'h0} : {32'h0, 32'(v)}) : 64'(v);
        rsp.r_valid <= 1; rsp.r.data <= bus;
        rsp.r.resp <= (o == (longint'(ERR_OFF) & ~longint'(REG_DW / 8 - 1))) ? RESP_SLVERR : RESP_OKAY;
        ar_f = 0; rd_turn <= 0;
      end
      aw_full <= aw_f; w_full <= w_f; ar_full <= ar_f;
      // --- READYs for the next cycle: "slot empty", ordering mode, random stall ---
      rsp.aw_ready <= !aw_f && (MODE != 2 || w_f) && roll();
      rsp.w_ready  <= !w_f  && (MODE != 1 || aw_f) && roll();
      rsp.ar_ready <= !ar_f && roll();
    end
  end
endmodule
