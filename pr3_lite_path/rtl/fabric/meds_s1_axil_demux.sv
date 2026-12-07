// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// meds_s1_axil_demux -- one I4 AXI4-Lite master to N I4 AXI4-Lite slaves
// (meds_s1_lite_pkg: lite_req_t / lite_rsp_t on every port).
//
// The parent supplies the decode for the CURRENT request addresses
// (aw_hit_i/aw_sel_i from req_i.aw.addr, ar_hit_i/ar_sel_i from
// req_i.ar.addr), so this module holds no address map of its own and the
// generator can drive the decode later.
//
// Both directions work the same way:
//   IDLE : wait for the address VALID and latch its decode. READY stays low
//          here, which is legal slave behaviour.
//   FWD  : drive the request to the selected port.
//          Write: AW and W are driven TOGETHER and each handshake recorded
//          separately. Toward a peripheral the demux is a master, and a
//          master must not wait for AWREADY before WVALID (the peripheral's
//          meds_s1_lite_regif may take W first).
//   RESP : return that port's B / R.
// An address with no port is accepted locally and answered with DECERR.
//
// Handshake rules: no VALID depends on a READY (INTERFACES.md sec0), and no
// READY depends on its own VALID -- every READY here is a function of state
// and of the selected port's READY only.
// Unselected ports see all VALIDs and READYs low; payloads are broadcast.
// One transaction per direction at a time (the subtree has no bursts).

module meds_s1_axil_demux
  import meds_s1_lite_pkg::lite_req_t;
  import meds_s1_lite_pkg::lite_rsp_t;
  import meds_s1_lite_pkg::LITE_RSP_IDLE;
#(
  parameter int unsigned N  = 7,
  parameter int unsigned SW = 3
) (
  input  logic                clk_i,
  input  logic                rst_ni,

  // decode for the current AW / AR address
  input  logic                aw_hit_i,
  input  logic [SW-1:0]       aw_sel_i,
  input  logic                ar_hit_i,
  input  logic [SW-1:0]       ar_sel_i,

  // upstream: from one Lite master
  input  lite_req_t           req_i,
  output lite_rsp_t           rsp_o,

  // downstream: one Lite slave per port
  output lite_req_t [N-1:0]   req_o,
  input  lite_rsp_t [N-1:0]   rsp_i
);

  typedef enum logic [1:0] {IDLE_E, FWD_E, RESP_E} state_e;

  state_e        w_state_q, r_state_q;
  logic [SW-1:0] w_sel_q, r_sel_q;
  logic          w_hit_q, r_hit_q, aw_done_q, w_done_q;
  logic          aw_hs, w_hs, ar_hs;

  always_comb begin
    // ---------------- defaults ----------------
    for (int i = 0; i < N; i++) begin
      req_o[i]          = '0;
      req_o[i].aw       = req_i.aw;      // payloads broadcast,
      req_o[i].w        = req_i.w;       // VALIDs / READYs gated below
      req_o[i].ar       = req_i.ar;
    end
    rsp_o = LITE_RSP_IDLE;

    // ---------------- write ----------------
    unique case (w_state_q)
      IDLE_E: ;
      FWD_E: begin
        if (w_hit_q) begin
          req_o[w_sel_q].aw_valid = req_i.aw_valid && !aw_done_q;
          req_o[w_sel_q].w_valid  = req_i.w_valid  && !w_done_q;
          rsp_o.aw_ready          = rsp_i[w_sel_q].aw_ready && !aw_done_q;
          rsp_o.w_ready           = rsp_i[w_sel_q].w_ready  && !w_done_q;
        end else begin
          rsp_o.aw_ready = !aw_done_q;
          rsp_o.w_ready  = !w_done_q;
        end
      end
      RESP_E: begin
        if (w_hit_q) begin
          rsp_o.b_valid          = rsp_i[w_sel_q].b_valid;
          rsp_o.b                = rsp_i[w_sel_q].b;
          req_o[w_sel_q].b_ready = req_i.b_ready;
        end else begin
          rsp_o.b_valid = 1'b1;
          rsp_o.b.resp  = meds_s1_lite_pkg::RESP_DECERR;
        end
      end
      default: ;
    endcase

    // ---------------- read ----------------
    unique case (r_state_q)
      IDLE_E: ;
      FWD_E: begin
        if (r_hit_q) begin
          req_o[r_sel_q].ar_valid = req_i.ar_valid;
          rsp_o.ar_ready          = rsp_i[r_sel_q].ar_ready;
        end else begin
          rsp_o.ar_ready = 1'b1;
        end
      end
      RESP_E: begin
        if (r_hit_q) begin
          rsp_o.r_valid          = rsp_i[r_sel_q].r_valid;
          rsp_o.r                = rsp_i[r_sel_q].r;
          req_o[r_sel_q].r_ready = req_i.r_ready;
        end else begin
          rsp_o.r_valid = 1'b1;
          rsp_o.r.data  = '0;
          rsp_o.r.resp  = meds_s1_lite_pkg::RESP_DECERR;
        end
      end
      default: ;
    endcase
  end

  assign aw_hs = req_i.aw_valid && rsp_o.aw_ready;
  assign w_hs  = req_i.w_valid  && rsp_o.w_ready;
  assign ar_hs = req_i.ar_valid && rsp_o.ar_ready;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      w_state_q <= IDLE_E;  r_state_q <= IDLE_E;
      w_sel_q   <= '0;      r_sel_q   <= '0;
      w_hit_q   <= 1'b0;    r_hit_q   <= 1'b0;
      aw_done_q <= 1'b0;    w_done_q  <= 1'b0;
    end else begin
      // write
      unique case (w_state_q)
        IDLE_E: if (req_i.aw_valid) begin
          w_sel_q   <= aw_sel_i;
          w_hit_q   <= aw_hit_i;
          w_state_q <= FWD_E;
        end
        FWD_E: begin
          if ((aw_done_q || aw_hs) && (w_done_q || w_hs)) begin
            aw_done_q <= 1'b0;
            w_done_q  <= 1'b0;
            w_state_q <= RESP_E;
          end else begin
            if (aw_hs) aw_done_q <= 1'b1;
            if (w_hs)  w_done_q  <= 1'b1;
          end
        end
        RESP_E:  if (rsp_o.b_valid && req_i.b_ready) w_state_q <= IDLE_E;
        default: w_state_q <= IDLE_E;
      endcase
      // read
      unique case (r_state_q)
        IDLE_E: if (req_i.ar_valid) begin
          r_sel_q   <= ar_sel_i;
          r_hit_q   <= ar_hit_i;
          r_state_q <= FWD_E;
        end
        FWD_E:   if (ar_hs) r_state_q <= RESP_E;
        RESP_E:  if (rsp_o.r_valid && req_i.r_ready) r_state_q <= IDLE_E;
        default: r_state_q <= IDLE_E;
      endcase
    end
  end

endmodule : meds_s1_axil_demux
