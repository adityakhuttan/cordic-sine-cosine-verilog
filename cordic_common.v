`timescale 1ns/1ps
//------------------------------------------------------------------------------
// Shared CORDIC building blocks
//
// Number formats
//   phase   : 16-bit unsigned binary angle, 2^16 = 2*pi.
//             phase[15:14] = quadrant, phase[13:0] = angle inside the quadrant
//   z       : 22-bit signed angle, 2^22 = 2*pi   (phase[13:0] << 6)
//   x, y    : 20-bit signed, Q2.18 (1.0 = 262144), 4 guard bits below the output LSB
//   outputs : 16-bit signed, Q2.14 (1.0 = 16384)
//------------------------------------------------------------------------------

// atan(2^-i) in units of 2*pi / 2^22
module cordic_atan_rom (
    input      [4:0]          idx,
    output reg signed [21:0]  ang
);
    always @(*) begin
        case (idx)
            5'd0: ang = 22'sd524288;
            5'd1: ang = 22'sd309505;
            5'd2: ang = 22'sd163534;
            5'd3: ang = 22'sd83012;
            5'd4: ang = 22'sd41667;
            5'd5: ang = 22'sd20854;
            5'd6: ang = 22'sd10430;
            5'd7: ang = 22'sd5215;
            5'd8: ang = 22'sd2608;
            5'd9: ang = 22'sd1304;
            5'd10: ang = 22'sd652;
            5'd11: ang = 22'sd326;
            5'd12: ang = 22'sd163;
            5'd13: ang = 22'sd81;
            5'd14: ang = 22'sd41;
            5'd15: ang = 22'sd20;
            default: ang = 22'sd0;
        endcase
    end
endmodule

// CORDIC gain compensation: K_n = prod_{i=0}^{n-1} 1/sqrt(1+2^-2i), in Q2.18
module cordic_k_rom (
    input      [4:0]          n,        // number of iterations (1..16)
    output reg signed [19:0]  k
);
    always @(*) begin
        case (n)
            5'd1: k = 20'sd185364;
            5'd2: k = 20'sd165794;
            5'd3: k = 20'sd160844;
            5'd4: k = 20'sd159602;
            5'd5: k = 20'sd159291;
            5'd6: k = 20'sd159214;
            5'd7: k = 20'sd159194;
            default: k = 20'sd159189;    // n >= 8
        endcase
    end
endmodule

// Round Q2.18 -> Q2.14 and map the quadrant-reduced result back to the full circle
module cordic_post (
    input  signed [19:0] x,        // cos(a) * 2^18
    input  signed [19:0] y,        // sin(a) * 2^18
    input         [1:0]  quad,
    output reg signed [15:0] cos_o,
    output reg signed [15:0] sin_o
);
    wire signed [19:0] xr = x + 20'sd8;      // +0.5 LSB of the output
    wire signed [19:0] yr = y + 20'sd8;
    wire signed [15:0] xq = xr[19:4];
    wire signed [15:0] yq = yr[19:4];

    always @(*) begin
        case (quad)
            2'd0: begin cos_o =  xq; sin_o =  yq; end   // 0   .. 90
            2'd1: begin cos_o = -yq; sin_o =  xq; end   // 90  .. 180
            2'd2: begin cos_o = -xq; sin_o = -yq; end   // 180 .. 270
            2'd3: begin cos_o =  yq; sin_o = -xq; end   // 270 .. 360
        endcase
    end
endmodule
