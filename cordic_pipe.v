`timescale 1ns/1ps
//------------------------------------------------------------------------------
// Fully pipelined CORDIC (rotation mode) sine/cosine generator
//   - one unrolled stage per iteration, one result per clock after the pipe fills
//   - latency = ITER + 2 clocks (input register + ITER stages + output register)
//   - valid_in / valid_out travel with the data, so bubbles are allowed
//------------------------------------------------------------------------------
module cordic_pipe #(
    parameter ITER = 16               // 1..16
)(
    input                    clk,
    input                    rst_n,
    input                    valid_in,
    input  [15:0]            phase,     // 2^16 = 2*pi
    output reg               valid_out,
    output reg signed [15:0] cos_out,   // Q2.14
    output reg signed [15:0] sin_out    // Q2.14
);
    localparam XW = 20;     // x, y : Q2.18
    localparam ZW = 22;     // z    : 2^22 = 2*pi

    reg signed [XW-1:0] xs [0:ITER];
    reg signed [XW-1:0] ys [0:ITER];
    reg signed [ZW-1:0] zs [0:ITER];
    reg        [1:0]    qs [0:ITER];
    reg        [ITER:0] vs;

    wire signed [XW-1:0] k_init;
    cordic_k_rom u_k (.n(ITER[4:0]), .k(k_init));

    // stage 0: input register
    always @(posedge clk) begin
        xs[0] <= k_init;
        ys[0] <= 20'sd0;
        zs[0] <= {2'b00, phase[13:0], 6'b000000};
        qs[0] <= phase[15:14];
    end

    // stages 1..ITER: one micro-rotation each
    genvar s;
    generate
        for (s = 0; s < ITER; s = s + 1) begin : stage
            localparam [4:0] IDX = s;
            wire signed [ZW-1:0] atan_s;
            cordic_atan_rom u_rom (.idx(IDX), .ang(atan_s));

            wire signed [XW-1:0] x_sh = xs[s] >>> s;
            wire signed [XW-1:0] y_sh = ys[s] >>> s;

            always @(posedge clk) begin
                if (!zs[s][ZW-1]) begin
                    xs[s+1] <= xs[s] - y_sh;
                    ys[s+1] <= ys[s] + x_sh;
                    zs[s+1] <= zs[s] - atan_s;
                end else begin
                    xs[s+1] <= xs[s] + y_sh;
                    ys[s+1] <= ys[s] - x_sh;
                    zs[s+1] <= zs[s] + atan_s;
                end
                qs[s+1] <= qs[s];
            end
        end
    endgenerate

    // output stage: rounding + quadrant mapping, registered
    wire signed [15:0] c_w, s_w;
    cordic_post u_post (.x(xs[ITER]), .y(ys[ITER]), .quad(qs[ITER]), .cos_o(c_w), .sin_o(s_w));

    always @(posedge clk) begin
        cos_out <= c_w;
        sin_out <= s_w;
    end

    // valid pipeline
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            vs        <= 0;
            valid_out <= 1'b0;
        end else begin
            vs        <= {vs[ITER-1:0], valid_in};
            valid_out <= vs[ITER];
        end
    end
endmodule
