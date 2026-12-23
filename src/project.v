/*
 * Copyright (c) 2024 Your Name
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

module tt_um_example (
    input  wire [7:0] ui_in,    // Dedicated inputs
    output wire [7:0] uo_out,   // Dedicated outputs
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (1=output, 0=input)
    input  wire       ena,      // Always 1 when design is powered
    input  wire       clk,      // System clock
    input  wire       rst_n     // Active-low reset (0 = reset, 1 = run)
);

    // Unused bidirectional pins safely tied to 0
    assign uio_out = 8'b0;
    assign uio_oe  = 8'b0;

    // ---------------------------------------------------------
    // 1. Input mapping
    // ---------------------------------------------------------
    wire load_en   = ui_in[0];
    wire load_clk  = ui_in[1];
    wire load_data = ui_in[2];

    // ---------------------------------------------------------
    // 2. 2-Flip-Flop Synchronizer + Rising-Edge Detector
    //    Safely converts slow external load_clk into a 1-cycle pulse
    // ---------------------------------------------------------
    reg load_clk_s1, load_clk_s2, load_clk_prev;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            load_clk_s1   <= 1'b0;
            load_clk_s2   <= 1'b0;
            load_clk_prev <= 1'b0;
        end else begin
            load_clk_s1   <= load_clk;
            load_clk_s2   <= load_clk_s1;
            load_clk_prev <= load_clk_s2;
        end
    end

    wire load_clk_rise = load_clk_s2 & ~load_clk_prev;

    // ---------------------------------------------------------
    // 3. Serial Loader + 4-Slot Instruction Memory (imem[0:3])
    //    Shifts 16 bits in (MSB first) when load_en == 1
    // ---------------------------------------------------------
    reg [15:0] imem [0:3];
    reg [15:0] shift_reg;
    reg [3:0]  bit_cnt;     // Counts 0 to 15
    reg [1:0]  wr_addr;     // Points to imem slot 0..3

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            imem[0]   <= 16'b0;
            imem[1]   <= 16'b0;
            imem[2]   <= 16'b0;
            imem[3]   <= 16'b0;
            shift_reg <= 16'b0;
            bit_cnt   <= 4'd0;
            wr_addr   <= 2'd0;
        end else if (load_en && load_clk_rise) begin
            shift_reg <= {shift_reg[14:0], load_data};
            if (bit_cnt == 4'd15) begin
                imem[wr_addr] <= {shift_reg[14:0], load_data};
                wr_addr       <= wr_addr + 2'd1;
                bit_cnt       <= 4'd0;
            end else begin
                bit_cnt <= bit_cnt + 4'd1;
            end
        end else if (!load_en) begin
            // Reset loader pointers when switching back to run mode
            bit_cnt <= 4'd0;
            wr_addr <= 2'd0;
        end
    end

    // ---------------------------------------------------------
    // 4. Program Counter (pc) + Countdown Timer
    //    Runs when load_en == 0
    // ---------------------------------------------------------
    reg [1:0]  pc;
    reg [14:0] timer;
    reg        tx_pin;
    reg        running;

    wire [15:0] current_instr = imem[pc];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pc      <= 2'd0;
            timer   <= 15'd0;
            tx_pin  <= 1'b0;
            running <= 1'b0;
        end else if (load_en) begin
            // Hold execution core in reset while loading new program
            pc      <= 2'd0;
            timer   <= 15'd0;
            tx_pin  <= 1'b0;
            running <= 1'b0;
        end else begin
            if (!running) begin
                // First cycle after load_en drops: load instruction 0
                tx_pin  <= current_instr[15];
                timer   <= current_instr[14:0];
                running <= 1'b1;
            end else if (timer > 15'd1) begin
                timer <= timer - 15'd1;
            end else begin
                // Timer expired: advance PC (wraps 3 -> 0) and load next instruction
                pc     <= pc + 2'd1;
                tx_pin <= imem[pc + 2'd1][15];
                timer  <= imem[pc + 2'd1][14:0];
            end
        end
    end

    // Drive output pins
    assign uo_out = {5'b0, pc, tx_pin};

endmodule
