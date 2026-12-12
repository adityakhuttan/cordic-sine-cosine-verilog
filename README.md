# Fixed-Point CORDIC Sine/Cosine Generator (Verilog)

Sine and cosine generator in Verilog using the CORDIC algorithm in rotation mode. It uses only shifts, adds and small lookup tables, with no multipliers. The repo has two implementations of the same algorithm:

- **Iterative core:** one shared shift-add stage, one iteration per clock (small area)
- **Pipelined core:** one unrolled stage per iteration, one result per clock (high throughput)

- **Language:** Verilog HDL
- **Tool:** Xilinx Vivado (simulation)
- **Accuracy:** max error about 1.3 LSB (Q2.14 output) with 16 iterations, over all 65,536 input phases

## Number formats

| Signal | Format |
|--------|--------|
| `phase` (input) | 16-bit unsigned binary angle, 2^16 = 2π. `phase[15:14]` is the quadrant, `phase[13:0]` the angle inside it |
| `cos_out`, `sin_out` | 16-bit signed Q2.14 (1.0 = 16384) |
| internal `x`, `y` | 20-bit signed Q2.18 (4 guard bits below the output LSB) |
| internal `z` (angle) | 22-bit signed, 2^22 = 2π |

## How it works

1. **Quadrant reduction.** The top two phase bits select the quadrant. The remaining angle is in [0, π/2), which is inside the CORDIC convergence range (about ±99.9°). After rotating, the result is mapped back to the full circle by swapping and negating `x` and `y`.
2. **Gain compensation.** CORDIC rotations stretch the vector by about 1.6468. Instead of multiplying at the end, `x` is preloaded with the inverse gain K ≈ 0.60725, so the outputs are already scaled.
3. **Micro-rotations.** For `i = 0 .. ITER-1`, with `d = +1` if `z ≥ 0`, else `-1`:
   ```
   x[i+1] = x[i] - d * (y[i] >>> i)
   y[i+1] = y[i] + d * (x[i] >>> i)
   z[i+1] = z[i] - d * atan(2^-i)
   ```
   Starting from `x = K, y = 0, z = angle`, after the last iteration `x ≈ cos(angle)` and `y ≈ sin(angle)`.
4. **Rounding.** The Q2.18 result is rounded to Q2.14.

## Repository layout

```
cordic-sine-cosine-verilog/
├── rtl/
│   ├── cordic_common.v     arctan table, gain table, rounding + quadrant mapping
│   ├── cordic_iter.v       iterative core
│   └── cordic_pipe.v       pipelined core
├── tb/
│   └── tb_cordic.v         self-checking testbench
├── docs/
│   └── waveform_sin_cos.png
└── README.md
```

## Interfaces

**`cordic_iter`** (parameter `ITER`, default 16)

| Port | Dir | Description |
|------|-----|-------------|
| `clk`, `rst_n` | in | Clock, active-low async reset |
| `start`, `phase[15:0]` | in | Start pulse with the input angle (ignored while busy) |
| `busy`, `done` | out | `done` is a one-clock pulse when the result is valid |
| `cos_out`, `sin_out` | out | Q2.14 results, held until the next start |

Latency: `ITER + 1` clocks after `start`.

**`cordic_pipe`** (parameter `ITER`, default 16)

| Port | Dir | Description |
|------|-----|-------------|
| `clk`, `rst_n` | in | Clock, active-low async reset |
| `valid_in`, `phase[15:0]` | in | Input angle with valid flag (gaps are allowed) |
| `valid_out`, `cos_out`, `sin_out` | out | Results with valid flag |

Latency: `ITER + 2` clocks. Throughput: one result per clock.

## Verification

`tb/tb_cordic.v` is self-checking and compares against double-precision `$sin` / `$cos`:

1. **Pipelined core:** all 65,536 phases (every step of the full circle), streamed with random gaps in `valid_in`.
2. **Iterative core:** every 16th phase (4,096 points, including 0°, 90°, 180° and 270°), checked against the reference **and bit-exact against the pipelined core**.
3. **Accuracy vs iteration count:** six pipelined cores (6 to 16 iterations) run on the same stimulus.

The test passes if no sample exceeds 1.5 LSB of error for the 16-iteration cores.

![Sine and cosine waveform](docs/waveform_sin_cos.png)

### Results

Error in output LSBs (1 LSB = 2^-14 = 6.1e-5), all 65,536 phases:

| Iterations | Max error (LSB) | RMS error (LSB) |
|-----------:|----------------:|----------------:|
| 6  | 511.5 | 208.0 |
| 8  | 127.7 | 51.9 |
| 10 | 32.3  | 13.0 |
| 12 | 8.5   | 3.3 |
| 14 | 2.6   | 0.88 |
| 16 | 1.29  | 0.39 |

Each pair of extra iterations cuts the error by about 4x, until the output rounding limit is reached. The iterative core over its 4,096 test phases: max error 1.15 LSB, identical to the pipelined core.

### Run the simulation

1. Create a Vivado RTL project.
2. Add the three files in `rtl/` as design sources and `tb/tb_cordic.v` as a simulation source, with `tb_cordic` as the simulation top.
3. Run Behavioral Simulation, then type `run all` in the Tcl console (about 1.6 ms of simulated time).
4. The console ends with the error table above, `Errors : 0` and `RESULT: PASS`.

To synthesize, set `cordic_pipe` or `cordic_iter` as the top module (`cordic_common.v` holds modules used by both).

## What I learned

- How CORDIC replaces multiplications with shifts and adds
- Quadrant reduction and pre-scaling by the inverse gain
- Fixed-point design: guard bits, rounding, and how table precision limits accuracy
- Area vs throughput: iterative vs fully pipelined architecture
- Verifying a numeric design against a golden model across an exhaustive input range

## Possible extensions

- Vectoring mode (arctangent and magnitude)
- Synthesis and timing results for both cores on Artix-7
- Higher precision (wider output, more iterations)
- Hyperbolic mode

## Author

Aditya Khuttan, M.Tech VLSI, Microelectronics and Semiconductors, Ahmedabad University
