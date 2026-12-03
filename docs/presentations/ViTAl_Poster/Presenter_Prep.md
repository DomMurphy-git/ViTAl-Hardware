# ViTAl presentation and demo preparation

## One-minute explanation

Vision transformers use attention to relate information across an image, but
edge systems have limited memory and compute resources. ViTAl demonstrates a
streaming attention head on a PYNQ-Z2 FPGA. Rather than building a full
attention matrix, it processes one query against 196 keys and accumulates the
corresponding values using fixed-point arithmetic and an online softmax.

The initial design failed the 100 MHz timing constraint. An iterative divider,
pipeline registers, split multiplication, and a staged exponential lookup
shortened its critical paths. The final routed report showed +0.707 ns worst
setup slack. On the board, 20 reproducible synthetic inputs passed against a
NumPy reference, with a worst absolute output error of 0.031160 against the
configured 0.20 threshold. This demonstrates a working attention kernel and
PS-to-FPGA data path; end-to-end latency and a matched performance baseline
remain to be measured.

## Poster walkthrough

### The challenge and design

Attention uses a **query** to calculate scores against **keys**, turns those
scores into normalized weights, and uses the weights to combine **values**.
This demo processes one query with 32 elements, 196 keys of 32 elements each,
and 196 values of 16 elements each. It produces 16 output values.

The processor supplies synthetic Q/K/V data from memory. AXI DMA moves it
through a stream to the FPGA attention engine and returns the result. The
engine maintains a running maximum, normalization sum, and output
accumulators. It does not construct a full query-by-key attention matrix.
Streaming avoids that intermediate representation; it does not by itself
prove that this particular system moves fewer bytes or is faster than a
baseline.

**Q4** means values are represented in steps of 1/16. The demo sends one
signed 8-bit Q4 value per 32-bit stream word. Scores use Q12 and exponential
weights use Q15. Fixed-point arithmetic and a lookup table approximate the
attention calculation; they do not imply exact floating-point results.

### Timing closure

The 100 MHz target has a 10 ns clock period. Setup slack compares the time
available for a path against the time the tools calculate it needs; negative
slack means that path misses its constraint. The poster's sequence from
-249.555 ns to +0.707 ns refers to separate routed builds, not a measured
runtime speedup. The final report also showed +0.024 ns worst hold slack.

- **Iterative divider:** replaces one very long output division path with
  repeated shift/subtract work over 64 cycles per output lane.
- **Pipeline the recurrence:** registers intermediate score, maximum, and
  delta computations so the work is split across clock cycles.
- **Split multiplication:** calculates smaller accumulator partial products,
  registers them, then combines them.
- **Stage the exponent lookup:** separates index/shift, lookup, and weight
  calculations across cycles.

These are architectural timing changes: shorter paths help meet a clock
constraint but adding cycles does not automatically make a full transaction
faster.

### Board tests and graphs

The default random seed 20261108 and seeds 1–19 generated 20 reproducible
synthetic, quantized Q/K/V cases. Each run transferred one input through DMA
and compared its 16 output lanes with the reference. The pass criterion was
maximum absolute lane error no greater than 0.20. All 20 passed; seed 9 had
the largest observed maximum, 0.031160.

The **20-dot chart** plots one maximum lane error per input. The dark dot
identifies seed 9. Its vertical scale ends at 0.04; the separate bar compares
the worst case against the 0.20 limit. The **output-lane graph** shows FPGA
values and rounded NumPy values for the default seed. Output and error are
dimensionless, not percentages. The acceptance tolerance is a configured demo
threshold, not a classifier-accuracy target.

The 132-case Python arithmetic mirror is a separate software verification
run with different inputs; it is not another 132 board tests or a paired
comparison. The 12,848-cycle, 128.48 µs figure is a no-external-stall
schedule at 100 MHz, not measured board time; it excludes DMA and software
overhead.

### Resources and implications

The utilization chart is for the **whole routed design**, including system
components, not only the attention engine: 5,923 LUTs (11.13%), 7,415
registers (6.97%), 74 DSPs (33.64%), and 2.5 BRAM tiles (1.79%). The
denominators are the device resources. These are Vivado implementation
reports, not board measurements of power or throughput.

The contribution is a physically tested building block and a concrete
timing-closure path for streaming, fixed-point attention. A full image
pipeline, projection layers, W4A8 hardware, end-to-end latency, power, and a
matched CPU or other hardware comparison were not demonstrated. Do not claim
a speedup, energy savings, drone deployment, or classifier accuracy from the
20 tests.

## Video: a 3–4 minute recorded demo

1. **0:00–0:25 — Hook and scope.** Show the board and introduce one streaming
   attention head for a resource-constrained edge device. Say the inputs are
   synthetic and this is not full image classification.
2. **0:25–1:00 — Explain the path.** Show the poster's PS/DDR → DMA → FPGA →
   output diagram. Explain query/key scoring, online accumulation, and the
   16-value result.
3. **1:00–1:45 — Show the real board run.** With the PYNQ-Z2 powered and the
   matching `.bit`, `.hwh`, runner, and reference model already copied, show
   the board and terminal. Run:

   ```sh
   cd ~/vital-demo
   sudo env XILINX_XRT="$XILINX_XRT" /usr/local/share/pynq-venv/bin/python3 -u run_demo.py --bitstream vital_pynq_z2.bit --seed 9
   ```

   This is the command used in the reported PYNQ environment; interpreter
   paths and permissions may differ. Seed 9's reported maximum error was
   0.031160. Show the output and `BOARD DEMO PASSED`, and explain the 0.20
   tolerance. Do not show passwords or sensitive network details.
4. **1:45–2:30 — Explain the engineering.** Show the routed timing history
   and four timing-closure diagrams. Explain why a shorter critical path
   enabled the 100 MHz constraint.
5. **2:30–3:10 — Summarize evidence.** Show the 20-case plot, worst error,
   and whole-design resource chart. Identify the 128.48 µs figure as a
   no-stall model, not measured DMA-to-completion latency.
6. **3:10–3:40 — Close.** Summarize the working board transaction and
   timing closure; describe measured system latency, power, and a matched
   baseline as the next validation steps.

Record a genuine board run rather than recreating output. Test the command
before recording, enlarge the terminal, capture readable audio, and keep a
backup recording of a successful run. If using a previously recorded run,
label it as recorded. For software-only visuals, say they are modeled.

## Preparation game plan

1. **Verify the story:** rehearse the one-minute explanation, then point to
   each chart and describe its input, units, and evidence source.
2. **Practice the mechanism:** draw Q/K/V → scores → online weights →
   accumulated output and explain the four timing fixes without notes.
3. **Know the numbers:** 20/20 cases, 0.031160 worst error, 0.20 tolerance,
   100 MHz, +0.707 ns setup slack, +0.024 ns hold slack, and the modeled—not
   measured—128.48 µs schedule.
4. **Prepare the demo:** verify board boot, XRT environment, bitstream/HWH
   pair, successful seed 9 run, and a backup capture. Archive raw logs and
   matching reports and confirm which source revision produced the bitstream.
5. **Rehearse questions:** explain that board testing proves the tested
   synthetic transactions, not full ViT inference, CPU speedup, power, or
   comprehensive memory reliability.

## Questions you may be asked

- **Why not show a speedup?** No matched end-to-end baseline or board
  latency measurement was collected.
- **Does the DMA test include DMA time?** DMA was used to move the data,
  but the runner checked correctness and did not time the transaction.
- **Why is the worst error near 0.03?** Outputs are Q4, so their step is
  0.0625; quantization contributes to the difference. Other approximations
  can also contribute, so this is not a universal error guarantee.
- **Is this a full ViT or drone demo?** No: it is one attention head using
  synthetic vectors, and no camera-to-classification pipeline was tested.
- **Is the 0.20 tolerance a percentage or model accuracy?** No, it is the
  configured unitless maximum absolute output-error threshold for this demo.
- **Does +0.707 ns mean the board was measured at a faster clock?** No. It is
  the worst setup slack reported for a routed design constrained to 100 MHz.
