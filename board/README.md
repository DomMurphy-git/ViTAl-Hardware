# PYNQ-Z2 streaming-attention demo

This is the first FPGA-backed milestone toward the full ViT accelerator. It
computes **one attention head from fixed Q/K/V feature vectors** in the FPGA
programmable logic (PL), then compares the result with the NumPy reference.
It is not yet a camera/image-to-classification pipeline: the query, keys, and
values are deterministic synthetic inputs, and the Q/K/V projection layers
are not implemented in the PL.

## What is in this demo

- [`../rtl/streaming_attention_axis.sv`](../rtl/streaming_attention_axis.sv):
  fixed-shape AXI4-Stream engine; Q12 scores, a 64-entry fractional LUT,
  Q15 exponential weights, online max/sum recurrence, and signed Q4 output.
- [`../rtl/streaming_attention_axis_wrapper.v`](../rtl/streaming_attention_axis_wrapper.v):
  Verilog module-reference wrapper exposing the engine's AXI streams to Vivado.
- [`../vivado/build_pynq_z2.tcl`](../vivado/build_pynq_z2.tcl): Vivado project
  and Zynq processing-system, AXI DMA, clock/reset, and bitstream build.
- [`../sim/tb_streaming_attention_axis.sv`](../sim/tb_streaming_attention_axis.sv):
  RTL test using equal and varying scores, repeated transactions, input gaps,
  and output back-pressure.
- [`../sim/tb_accumulator_product.sv`](../sim/tb_accumulator_product.sv):
  focused test of the pipelined accumulator multiply, including signed extremes.
- [`../sim/tb_weight_pipeline.sv`](../sim/tb_weight_pipeline.sv): focused test
  of the pipelined exponential lookup and shift.
- [`run_demo.py`](./run_demo.py): PYNQ DMA transfer, deterministic input
  generation, Python-reference comparison, and pass/fail report.
- [`test_demo.py`](./test_demo.py): host-side checks for test vector shapes,
  stream packing, and reference output.

The stream contains 9,440 32-bit words in this order:

1. 32 query values.
2. For each of 196 tokens: 32 key values followed by 16 value values.

Each word contains one signed int8 value sign-extended to 32 bits. Inputs use
Q4 scaling (integer value divided by 16); the output is a signed Q4 value in
each of 16 lanes. The hardware handles one stream transaction at a time.

The key dot product is accumulated as key words arrive. Each token then takes
twelve cycles for score and recurrence processing. Output normalization uses a
64-cycle iterative division per lane, plus a preparation and output cycle.
With no external stream stalls, the modeled transaction schedule is 12,848
cycles (9,440 input, 196 times twelve processing, and 16 times 66 output
cycles). This is not a timing or board measurement; earlier cycle estimates
no longer apply.

## Build with Vivado

1. Install a Vivado release that supports the PYNQ-Z2's XC7Z020 and install
   the TUL PYNQ-Z2 board files. The build script targets Vivado 2023.2;
   board files must provide `tul.com.tw:pynq-z2:part0:1.0`.
2. From the repository root, run the RTL smoke test in the Vivado command
   shell:

   ```sh
   xvlog -sv rtl/streaming_attention_axis.sv sim/tb_streaming_attention_axis.sv
   xelab tb_streaming_attention_axis -s tb_attention
   xsim tb_attention -runall
   ```

   Then run the focused arithmetic test:

   ```sh
   xvlog -sv rtl/streaming_attention_axis.sv sim/tb_accumulator_product.sv
   xelab tb_accumulator_product -s tb_accumulator
   xsim tb_accumulator -runall
   ```

   Run the weight-pipeline test:

   ```sh
   xvlog -sv rtl/streaming_attention_axis.sv sim/tb_weight_pipeline.sv
   xelab tb_weight_pipeline -s tb_weights
   xsim tb_weights -runall
   ```

   All three tests should print `PASS` and exit successfully.
3. If simulation passes, build the bitstream from the repository root:

   ```sh
   vivado -mode batch -source vivado/build_pynq_z2.tcl
   ```

   If the board files were registered with `set_param board.repoPaths` only
   in an interactive Vivado session, run `source vivado/build_pynq_z2.tcl`
   in that same session instead. A separate batch process does not inherit
   that session's setting.

   The build preserves the [published TUL PYNQ-Z2 DDR preset](https://github.com/Xilinx/XilinxBoardStore/blob/master/boards/TUL/pynq-z2/A.0/preset.xml).
   It contains negative DQS-to-clock delays, which Vivado 2023.2 reports as
   critical warnings. Matching the preset does not establish DDR reliability;
   verify the board configuration and memory operation separately.
   The preset also marks the PS AXI frequency parameters as read-only at
   10 MHz, so Vivado may warn that it cannot propagate 100 MHz to them.
   Check the actual clock connections and routed timing rather than treating
   those preset parameter values as the clock frequency.

4. Check the new routed timing and critical warnings before board testing.
   The `.hwh` must be the XML block-design handoff, not a `.hwdef` archive,
   and must come from the same build as the bitstream.

   If those checks pass, copy these generated files to the board:

   ```text
   build/overlay/vital_pynq_z2.bit
   build/overlay/vital_pynq_z2.hwh
   board/run_demo.py
   software/base2_softmax.py
   ```

   Keep the `.bit` and `.hwh` files together. For example, copy all four
   files to `~/vital-demo/` on the board; the runner finds the model beside
   itself when it is deployed this way.

## Run on the PYNQ-Z2

Use the official PYNQ-Z2 image and its Jupyter terminal or SSH shell. Confirm
that NumPy is available, then run:

```sh
cd ~/vital-demo
python3 run_demo.py --bitstream vital_pynq_z2.bit
```

The program sends the generated vector through AXI DMA, waits for all 16
results, compares them with `base2_softmax.py`, and prints `BOARD DEMO PASSED`
only if every output component is within 0.20 of the reference. Re-run with
the same seed to reproduce the same inputs; use `--seed` to choose another
case.

On the PYNQ image used for the reported run, overlay download required root
and the XRT environment under `sudo`:

```sh
sudo env XILINX_XRT="$XILINX_XRT" /usr/local/share/pynq-venv/bin/python3 -u run_demo.py --bitstream vital_pynq_z2.bit --seed 9
```

In that environment, `XILINX_XRT` was `/usr`; paths and permissions may differ
on other images. The reported default-seed and seeds 1–19 runs all passed;
seed 9 had the largest maximum absolute error, 0.031160. The per-case summary
is available in [`board_errors.csv`](../docs/presentations/ViTAl_Poster/board_errors.csv).
The CSV transcribes reported results and does not replace raw board logs.

Run the host-side checks from the repository root before building:

```sh
python3 -m unittest discover -s board -p 'test_*.py'
python3 -m unittest discover -s sim -p 'test_*.py'
python3 sim/verify_demo.py
python3 software/base2_softmax.py --self-test
```

The expanded host verification writes a summary, per-case CSV, JSON metrics,
and presentation SVG to [`../sim/results/`](../sim/results/). It mirrors the
integer arithmetic in Python and does not replace the Vivado testbench or the
physical-board run.

## Important limits

The reported board tests demonstrate the specific synthetic transactions
described above; they do not establish comprehensive DDR, DMA, or system
reliability. Reproduce the build and board tests on the target environment.
A passing software test does not substitute for a physical-board test.

This is a hardware proof of the attention recurrence, not a complete ViT
accelerator or a performance result. It does not include image preprocessing,
the model's Q/K/V projection matrices, W4A8 projection MACs, camera input, or
claims of the 30 FPS / 5 W project targets.
