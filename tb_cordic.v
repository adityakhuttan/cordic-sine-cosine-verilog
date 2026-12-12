`timescale 1ns/1ps
//------------------------------------------------------------------------------
// Self-checking testbench for the fixed-point CORDIC sine/cosine cores
//
//   1. Pipelined core: all 65,536 phases (full circle, every 2*pi/65536 step),
//      streamed with random bubbles, checked against $sin/$cos double precision.
//   2. Iterative core: every 16th phase (4,096 points incl. 0, 90, 180, 270 deg),
//      checked against the reference AND bit-exact against the pipelined core.
//   3. Accuracy vs iteration count: six pipelined cores (6..16 iterations) run
//      on the same stimulus; max and RMS error are printed in output LSBs.
//
//   Output format is Q2.14, so 1 LSB = 2^-14 = 6.1e-5.
//------------------------------------------------------------------------------
module tb_cordic;

    parameter ITER = 16;          // iteration count of the two main cores
    parameter real TOL = 1.5;     // max allowed |error| in LSBs (main cores)
    parameter ITER_STEP = 16;     // phase step for the iterative-core test

    localparam NPH = 65536;
    localparam real PI2   = 6.283185307179586;
    localparam real SCALE = 16384.0;

    reg clk = 0;
    always #5 clk = ~clk;
    reg rst_n = 0;

    //--------------------------------------------------------------------------
    // DUTs
    //--------------------------------------------------------------------------
    reg         start = 0;
    reg  [15:0] it_phase = 0;
    wire        busy, done;
    wire signed [15:0] it_cos, it_sin;

    cordic_iter #(.ITER(ITER)) u_iter (
        .clk(clk), .rst_n(rst_n), .start(start), .phase(it_phase),
        .busy(busy), .done(done), .cos_out(it_cos), .sin_out(it_sin));

    reg         pv = 0;
    reg  [15:0] p_phase = 0;
    wire        pvo;
    wire signed [15:0] p_cos, p_sin;

    cordic_pipe #(.ITER(ITER)) u_pipe (
        .clk(clk), .rst_n(rst_n), .valid_in(pv), .phase(p_phase),
        .valid_out(pvo), .cos_out(p_cos), .sin_out(p_sin));

    //--------------------------------------------------------------------------
    // Reference model and bookkeeping
    //--------------------------------------------------------------------------
    function real ref_cos;
        input [15:0] ph;
        begin ref_cos = $cos(PI2 * $itor(ph) / 65536.0) * SCALE; end
    endfunction

    function real ref_sin;
        input [15:0] ph;
        begin ref_sin = $sin(PI2 * $itor(ph) / 65536.0) * SCALE; end
    endfunction

    function real absr;
        input real v;
        begin absr = (v < 0.0) ? -v : v; end
    endfunction

    reg signed [15:0] res_c [0:NPH-1];
    reg signed [15:0] res_s [0:NPH-1];

    integer errors   = 0;
    integer pcnt     = 0;      // pipelined outputs checked
    integer icnt     = 0;      // iterative outputs checked
    real    pmax     = 0.0;    // max error, pipelined
    real    psumsq   = 0.0;
    real    imax     = 0.0;    // max error, iterative

    // pipelined-core checker (outputs arrive in input order)
    always @(posedge clk) begin : pipe_check
        real ec, es;
        if (pvo && pcnt < NPH) begin
            ec = $itor(p_cos) - ref_cos(pcnt[15:0]);
            es = $itor(p_sin) - ref_sin(pcnt[15:0]);
            if (absr(ec) > pmax) pmax = absr(ec);
            if (absr(es) > pmax) pmax = absr(es);
            psumsq = psumsq + ec*ec + es*es;
            if (absr(ec) > TOL || absr(es) > TOL) begin
                errors = errors + 1;
                if (errors < 20)
                    $display("[%0t] ERROR pipe phase=%0d cos=%0d (ref %f) sin=%0d (ref %f)",
                             $time, pcnt, p_cos, ref_cos(pcnt[15:0]), p_sin, ref_sin(pcnt[15:0]));
            end
            res_c[pcnt] = p_cos;
            res_s[pcnt] = p_sin;
            pcnt = pcnt + 1;
        end
    end

    //--------------------------------------------------------------------------
    // Accuracy vs iteration count: pipelined cores with 6, 8, ..., 16 iterations
    //--------------------------------------------------------------------------
    reg report = 0;

    genvar k;
    generate
        for (k = 0; k < 6; k = k + 1) begin : sweep
            localparam IT = 6 + 2*k;
            wire sv;
            wire signed [15:0] sc, ss;
            cordic_pipe #(.ITER(IT)) u (
                .clk(clk), .rst_n(rst_n), .valid_in(pv), .phase(p_phase),
                .valid_out(sv), .cos_out(sc), .sin_out(ss));

            integer cnt = 0;
            real    maxe = 0.0;
            real    sumsq = 0.0;

            always @(posedge clk) begin : chk
                real ec, es;
                if (sv && cnt < NPH) begin
                    ec = $itor(sc) - ref_cos(cnt[15:0]);
                    es = $itor(ss) - ref_sin(cnt[15:0]);
                    if (absr(ec) > maxe) maxe = absr(ec);
                    if (absr(es) > maxe) maxe = absr(es);
                    sumsq = sumsq + ec*ec + es*es;
                    cnt = cnt + 1;
                end
            end

            always @(posedge report)
                $display("  ITER=%2d   max |err| = %8.3f LSB (%9.6f)   rms = %7.3f LSB   (%0d samples)",
                         IT, maxe, maxe/SCALE, $sqrt(sumsq / (2.0*cnt)), cnt);
        end
    endgenerate

    //--------------------------------------------------------------------------
    // Stimulus tasks
    //--------------------------------------------------------------------------
    task run_pipe;
        integer n;
        begin
            n = 0;
            while (n < NPH) begin
                @(posedge clk);
                if (($random & 3) != 0) begin       // ~75 % valid, random bubbles
                    pv      <= 1'b1;
                    p_phase <= n[15:0];
                    n = n + 1;
                end else begin
                    pv <= 1'b0;
                end
            end
            @(posedge clk);
            pv <= 1'b0;
            repeat (ITER + 8) @(posedge clk);       // drain
        end
    endtask

    task run_iter;
        integer n;
        real ec, es;
        begin
            for (n = 0; n < NPH; n = n + ITER_STEP) begin
                @(posedge clk);
                start    <= 1'b1;
                it_phase <= n[15:0];
                @(posedge clk);
                start    <= 1'b0;
                @(posedge done);
                #1;
                ec = $itor(it_cos) - ref_cos(n[15:0]);
                es = $itor(it_sin) - ref_sin(n[15:0]);
                if (absr(ec) > imax) imax = absr(ec);
                if (absr(es) > imax) imax = absr(es);
                if (absr(ec) > TOL || absr(es) > TOL) begin
                    errors = errors + 1;
                    if (errors < 20)
                        $display("[%0t] ERROR iter phase=%0d cos=%0d (ref %f) sin=%0d (ref %f)",
                                 $time, n, it_cos, ref_cos(n[15:0]), it_sin, ref_sin(n[15:0]));
                end
                if (it_cos !== res_c[n] || it_sin !== res_s[n]) begin
                    errors = errors + 1;
                    if (errors < 20)
                        $display("[%0t] ERROR iter/pipe mismatch phase=%0d iter=(%0d,%0d) pipe=(%0d,%0d)",
                                 $time, n, it_cos, it_sin, res_c[n], res_s[n]);
                end
                icnt = icnt + 1;
            end
        end
    endtask

    //--------------------------------------------------------------------------
    // Main sequence
    //--------------------------------------------------------------------------
    initial begin
        $display("=== CORDIC testbench start (ITER=%0d, output Q2.14, 1 LSB = 6.1e-5) ===", ITER);
        repeat (5) @(posedge clk);
        #1 rst_n = 1;
        repeat (3) @(posedge clk);

        $display("[%0t] Test 1: pipelined core, all %0d phases", $time, NPH);
        run_pipe;

        $display("[%0t] Test 2: iterative core, every %0dth phase", $time, ITER_STEP);
        run_iter;

        // spot checks on exact quadrant boundaries (iterative results)
        // 0 deg -> cos=1, sin=0 ; verified through the reference comparison above

        $display("-------------------------------------------------");
        $display("Pipelined: %0d samples, max |err| = %0.3f LSB, rms = %0.3f LSB",
                 pcnt, pmax, $sqrt(psumsq / (2.0*pcnt)));
        $display("Iterative: %0d samples, max |err| = %0.3f LSB, bit-exact vs pipelined",
                 icnt, imax);
        $display("Accuracy vs iteration count (pipelined, all phases):");
        report = 1;
        #1;
        $display("Errors : %0d", errors);
        if (errors == 0 && pcnt == NPH && icnt == NPH/ITER_STEP)
            $display("RESULT: PASS");
        else
            $display("RESULT: FAIL");
        $display("-------------------------------------------------");
        $finish;
    end

    // watchdog
    initial begin
        #100_000_000;
        $display("ERROR: simulation timeout");
        $finish;
    end

endmodule
