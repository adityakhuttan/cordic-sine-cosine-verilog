`timescale 1ns/1ps
//------------------------------------------------------------------------------
// Iterative CORDIC (rotation mode) sine/cosine generator
//   - one shift-add iteration per clock, one shared datapath
//   - start / busy / done handshake, latency = ITER + 1 clocks after start
//   - outputs are held until the next start
//------------------------------------------------------------------------------
module cordic_iter #(
    parameter ITER = 16               // 1..16
)(
    input                    clk,
    input                    rst_n,
    input                    start,   // pulse with phase valid, ignored while busy
    input  [15:0]            phase,   // 2^16 = 2*pi
    output reg               busy,
    output reg               done,    // 1-clock pulse, results valid
    output signed [15:0]     cos_out, // Q2.14
    output signed [15:0]     sin_out  // Q2.14
);
    reg signed [19:0] x, y;
    reg signed [21:0] z;
    reg        [1:0]  quad;
    reg        [4:0]  i;

    wire signed [21:0] atan_i;
    wire signed [19:0] k_init;
    cordic_atan_rom u_rom (.idx(i), .ang(atan_i));
    cordic_k_rom    u_k   (.n(ITER[4:0]), .k(k_init));

    wire signed [19:0] x_sh = x >>> i;
    wire signed [19:0] y_sh = y >>> i;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            busy <= 1'b0;
            done <= 1'b0;
            x <= 0; y <= 0; z <= 0; quad <= 0; i <= 0;
        end else begin
            done <= 1'b0;
            if (!busy) begin
                if (start) begin
                    x    <= k_init;                       // pre-scaled by 1/gain
                    y    <= 20'sd0;
                    z    <= {2'b00, phase[13:0], 6'b000000};  // angle inside quadrant
                    quad <= phase[15:14];
                    i    <= 5'd0;
                    busy <= 1'b1;
                end
            end else begin
                if (!z[21]) begin                         // z >= 0 : rotate +
                    x <= x - y_sh;
                    y <= y + x_sh;
                    z <= z - atan_i;
                end else begin                            // z <  0 : rotate -
                    x <= x + y_sh;
                    y <= y - x_sh;
                    z <= z + atan_i;
                end
                if (i == ITER-1) begin
                    busy <= 1'b0;
                    done <= 1'b1;
                end else begin
                    i <= i + 5'd1;
                end
            end
        end
    end

    cordic_post u_post (.x(x), .y(y), .quad(quad), .cos_o(cos_out), .sin_o(sin_out));
endmodule
