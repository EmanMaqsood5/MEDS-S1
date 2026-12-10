// Copyright 2026 Maktab-e-Digital Systems Lahore.
// Licensed under the Apache License, Version 2.0, see LICENSE file for details.
// SPDX-License-Identifier: Apache-2.0
//
// meds_s1_axi4_to_axil -- AXI4 (256-bit, bursts) slave to an I4 AXI4-Lite
// master (meds_s1_lite_pkg: one lite_req_t out, one lite_rsp_t in, 64-bit
// data). Used for:
//   * the peripheral subtree bridge (SPEC sec18.1, "AXI4-Lite bridge"), and
//   * each accelerator socket's cfg port (INTERFACES.md sec4, I5).
//
// Every AXI4 beat is split into 64-bit AXI4-Lite transactions (4 per beat):
//   write: one Lite write per 64-bit word whose WSTRB byte is non-zero, with
//          that byte as the Lite WSTRB and the data on its natural lanes.
//          The Lite address is the word base plus the offset of the lowest
//          strobed byte, so a 32-bit access to the upper half carries
//          addr[2] = 1. meds_s1_lite_regif uses that bit to pick the lane of
//          a 32-bit register file (REG_DW = 32), and the strobes say which
//          bytes. A 64-bit `sd` to CLINT mtimecmp is ONE Lite write.
//          A write whose strobes span both 32-bit lanes of a 32-bit
//          peripheral is answered SLVERR by that peripheral's regif (P3);
//          this bridge never splits a word to hide that.
//   read : one Lite read per 64-bit word the beat touches. The first word of
//          a beat is addressed at the transfer's own start address (so
//          addr[2] selects the lane); later words at their word base.
//          Words outside the beat's byte range are not read (some registers
//          change when read).
// Bursts are walked beat by beat with axi_next_addr(). The B response and
// each R beat carry the worst Lite response seen (DECERR > SLVERR > OKAY).
//
// Handshake rules (INTERFACES.md sec0): no Lite VALID depends on a READY.
// Lite AW and W are raised together and handshaken independently, so a
// peripheral may accept them in either order.
// prot is driven 3'b000 until the AXI4 backbone carries AxPROT (open item).
// One AXI4 transaction per direction at a time.

module meds_s1_axi4_to_axil
  import meds_s1_axi4_pkg::*;
#(
  parameter int unsigned ID_W = AXI_ID_W + 3   // the crossbar passes its SID_W
) (
  input  logic                  clk_i,
  input  logic                  rst_ni,

  // ---------------- AXI4 slave side ----------------
  input  logic [ID_W-1:0]       awid_i,
  input  logic [AXI_ADDR_W-1:0] awaddr_i,
  input  logic [7:0]            awlen_i,
  input  logic [2:0]            awsize_i,
  input  logic [1:0]            awburst_i,
  input  logic                  awvalid_i,
  output logic                  awready_o,
  input  logic [AXI_DATA_W-1:0] wdata_i,
  input  logic [AXI_STRB_W-1:0] wstrb_i,
  input  logic                  wlast_i,
  input  logic                  wvalid_i,
  output logic                  wready_o,
  output logic [ID_W-1:0]       bid_o,
  output logic [1:0]            bresp_o,
  output logic                  bvalid_o,
  input  logic                  bready_i,
  input  logic [ID_W-1:0]       arid_i,
  input  logic [AXI_ADDR_W-1:0] araddr_i,
  input  logic [7:0]            arlen_i,
  input  logic [2:0]            arsize_i,
  input  logic [1:0]            arburst_i,
  input  logic                  arvalid_i,
  output logic                  arready_o,
  output logic [ID_W-1:0]       rid_o,
  output logic [AXI_DATA_W-1:0] rdata_o,
  output logic [1:0]            rresp_o,
  output logic                  rlast_o,
  output logic                  rvalid_o,
  input  logic                  rready_i,

  // ---------------- I4 AXI4-Lite master side ----------------
  output meds_s1_lite_pkg::lite_req_t lite_req_o,
  input  meds_s1_lite_pkg::lite_rsp_t lite_rsp_i
);

  localparam int unsigned WORDS = AXI_DATA_W / meds_s1_lite_pkg::LITE_DW;   // 4
  localparam int unsigned WB    = meds_s1_lite_pkg::LITE_SW;                // 8 bytes

  // ===========================================================================
  // Write path
  // ===========================================================================
  typedef enum logic [2:0] {W_IDLE_E, W_BEAT_E, W_WORD_E, W_LBRESP_E, W_BRESP_E} w_state_e;

  w_state_e              w_state_q;
  logic [ID_W-1:0]       w_id_q;
  logic [AXI_ADDR_W-1:0] w_addr_q;            // address of the current beat
  logic [7:0]            w_len_q, w_beat_q;
  logic [2:0]            w_size_q;
  logic [1:0]            w_burst_q;
  logic [AXI_DATA_W-1:0] w_data_q;
  logic [AXI_STRB_W-1:0] w_strb_q;
  logic [1:0]            w_word_q;            // 64-bit word within the beat
  logic [1:0]            w_resp_q;
  logic                  l_aw_done_q, l_w_done_q;

  logic [WB-1:0] w_bytes;                     // this word's strobe byte
  logic [2:0]    w_first_byte;                // lowest strobed byte in the word
  logic          w_word_last, w_beat_last;

  assign w_bytes     = w_strb_q[w_word_q*WB +: WB];
  assign w_word_last = (w_word_q == 2'(WORDS - 1));
  assign w_beat_last = (w_beat_q == w_len_q);

  always_comb begin
    w_first_byte = '0;
    for (int b = WB - 1; b >= 0; b--) if (w_bytes[b]) w_first_byte = 3'(b);
  end

  assign awready_o = (w_state_q == W_IDLE_E);
  assign wready_o  = (w_state_q == W_BEAT_E);
  assign bvalid_o  = (w_state_q == W_BRESP_E);
  assign bid_o     = w_id_q;
  assign bresp_o   = w_resp_q;

  // ===========================================================================
  // Read path (declared here so the request struct can be built in one place)
  // ===========================================================================
  typedef enum logic [1:0] {R_IDLE_E, R_WORD_E, R_LRDATA_E, R_SEND_E} r_state_e;

  r_state_e              r_state_q;
  logic [ID_W-1:0]       r_id_q;
  logic [AXI_ADDR_W-1:0] r_addr_q;
  logic [7:0]            r_len_q, r_beat_q;
  logic [2:0]            r_size_q;
  logic [1:0]            r_burst_q;
  logic [1:0]            r_word_q;
  logic [AXI_DATA_W-1:0] r_data_q;
  logic [1:0]            r_resp_q;

  // Last 64-bit word touched by this beat: bytes [addr, aligned+2^size).
  logic [AXI_ADDR_W-1:0] r_bytes, r_end;
  logic [1:0]            r_last_word;
  assign r_bytes     = AXI_ADDR_W'(1) << r_size_q;
  assign r_end       = (r_addr_q & ~(r_bytes - 1)) + r_bytes - 1;
  assign r_last_word = (r_size_q >= 3'd5) ? 2'(WORDS - 1) : r_end[4:3];

  assign arready_o = (r_state_q == R_IDLE_E);
  assign rvalid_o  = (r_state_q == R_SEND_E);
  assign rid_o     = r_id_q;
  assign rdata_o   = r_data_q;
  assign rresp_o   = r_resp_q;
  assign rlast_o   = (r_beat_q == r_len_q);

  // ===========================================================================
  // I4 request bundle
  // ===========================================================================
  always_comb begin
    lite_req_o = '0;
    // write address + data: one 64-bit word of the current beat
    lite_req_o.aw.addr  = {w_addr_q[AXI_ADDR_W-1:5], w_word_q, w_first_byte};
    lite_req_o.aw.prot  = 3'b000;
    lite_req_o.aw_valid = (w_state_q == W_WORD_E) && (w_bytes != '0) && !l_aw_done_q;
    lite_req_o.w.data   = w_data_q[w_word_q*meds_s1_lite_pkg::LITE_DW +: meds_s1_lite_pkg::LITE_DW];
    lite_req_o.w.strb   = w_bytes;
    lite_req_o.w_valid  = (w_state_q == W_WORD_E) && (w_bytes != '0) && !l_w_done_q;
    lite_req_o.b_ready  = (w_state_q == W_LBRESP_E);
    // read address: first word of the beat at the transfer's own address
    lite_req_o.ar.addr  = (r_word_q == r_addr_q[4:3]) ? r_addr_q
                                                      : {r_addr_q[AXI_ADDR_W-1:5], r_word_q, 3'b000};
    lite_req_o.ar.prot  = 3'b000;
    lite_req_o.ar_valid = (r_state_q == R_WORD_E);
    lite_req_o.r_ready  = (r_state_q == R_LRDATA_E);
  end

  // ===========================================================================
  // Write FSM
  // ===========================================================================
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      w_state_q   <= W_IDLE_E;
      w_id_q      <= '0;  w_addr_q  <= '0;  w_len_q  <= '0; w_beat_q <= '0;
      w_size_q    <= '0;  w_burst_q <= '0;  w_data_q <= '0; w_strb_q <= '0;
      w_word_q    <= '0;  w_resp_q  <= RESP_OKAY;
      l_aw_done_q <= 1'b0; l_w_done_q <= 1'b0;
    end else begin
      unique case (w_state_q)

        W_IDLE_E: if (awvalid_i) begin
          w_id_q    <= awid_i;
          w_addr_q  <= awaddr_i;
          w_len_q   <= awlen_i;
          w_size_q  <= awsize_i;
          w_burst_q <= awburst_i;
          w_beat_q  <= '0;
          w_resp_q  <= RESP_OKAY;
          w_state_q <= W_BEAT_E;
        end

        W_BEAT_E: if (wvalid_i) begin
          w_data_q  <= wdata_i;
          w_strb_q  <= wstrb_i;
          w_word_q  <= '0;
          w_state_q <= W_WORD_E;
        end

        W_WORD_E: begin
          if (w_bytes == '0) begin
            // nothing to write in this word: move on
            if (!w_word_last) w_word_q <= w_word_q + 2'd1;
            else if (w_beat_last) w_state_q <= W_BRESP_E;
            else begin
              w_beat_q  <= w_beat_q + 8'd1;
              w_addr_q  <= axi_next_addr(w_addr_q, w_size_q, w_len_q, w_burst_q);
              w_state_q <= W_BEAT_E;
            end
          end else begin
            // Lite AW and W handshake independently
            if ((l_aw_done_q || lite_rsp_i.aw_ready) && (l_w_done_q || lite_rsp_i.w_ready)) begin
              l_aw_done_q <= 1'b0;
              l_w_done_q  <= 1'b0;
              w_state_q   <= W_LBRESP_E;
            end else begin
              if (lite_req_o.aw_valid && lite_rsp_i.aw_ready) l_aw_done_q <= 1'b1;
              if (lite_req_o.w_valid  && lite_rsp_i.w_ready)  l_w_done_q  <= 1'b1;
            end
          end
        end

        W_LBRESP_E: if (lite_rsp_i.b_valid) begin
          w_resp_q <= resp_merge(w_resp_q, lite_rsp_i.b.resp);
          if (!w_word_last) begin
            w_word_q  <= w_word_q + 2'd1;
            w_state_q <= W_WORD_E;
          end else if (w_beat_last) begin
            w_state_q <= W_BRESP_E;
          end else begin
            w_beat_q  <= w_beat_q + 8'd1;
            w_addr_q  <= axi_next_addr(w_addr_q, w_size_q, w_len_q, w_burst_q);
            w_state_q <= W_BEAT_E;
          end
        end

        W_BRESP_E: if (bready_i) w_state_q <= W_IDLE_E;

        default: w_state_q <= W_IDLE_E;
      endcase
    end
  end

  // ===========================================================================
  // Read FSM
  // ===========================================================================
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      r_state_q <= R_IDLE_E;
      r_id_q    <= '0; r_addr_q  <= '0; r_len_q  <= '0; r_beat_q <= '0;
      r_size_q  <= '0; r_burst_q <= '0; r_word_q <= '0; r_data_q <= '0;
      r_resp_q  <= RESP_OKAY;
    end else begin
      unique case (r_state_q)

        R_IDLE_E: if (arvalid_i) begin
          r_id_q    <= arid_i;
          r_addr_q  <= araddr_i;
          r_len_q   <= arlen_i;
          r_size_q  <= arsize_i;
          r_burst_q <= arburst_i;
          r_beat_q  <= '0;
          r_word_q  <= araddr_i[4:3];
          r_data_q  <= '0;
          r_resp_q  <= RESP_OKAY;
          r_state_q <= R_WORD_E;
        end

        R_WORD_E: if (lite_rsp_i.ar_ready) r_state_q <= R_LRDATA_E;

        R_LRDATA_E: if (lite_rsp_i.r_valid) begin
          r_data_q[r_word_q*meds_s1_lite_pkg::LITE_DW +: meds_s1_lite_pkg::LITE_DW] <= lite_rsp_i.r.data;
          r_resp_q <= resp_merge(r_resp_q, lite_rsp_i.r.resp);
          if (r_word_q == r_last_word) r_state_q <= R_SEND_E;
          else begin
            r_word_q  <= r_word_q + 2'd1;
            r_state_q <= R_WORD_E;
          end
        end

        R_SEND_E: if (rready_i) begin
          if (rlast_o) r_state_q <= R_IDLE_E;
          else begin : next_beat
            logic [AXI_ADDR_W-1:0] nxt;
            nxt       = axi_next_addr(r_addr_q, r_size_q, r_len_q, r_burst_q);
            r_addr_q  <= nxt;
            r_beat_q  <= r_beat_q + 8'd1;
            r_word_q  <= nxt[4:3];
            r_data_q  <= '0;
            r_resp_q  <= RESP_OKAY;
            r_state_q <= R_WORD_E;
          end
        end

        default: r_state_q <= R_IDLE_E;
      endcase
    end
  end

endmodule : meds_s1_axi4_to_axil
