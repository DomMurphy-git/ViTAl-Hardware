# ViTAl-Hardware: Vision Transformer Acceleration Hardware
PYNQ-Z2 streaming attention proof of concept

[![Target Platform](https://img.shields.io/badge/Target-Xilinx%20Zynq--7000%20(XC7Z020)-orange.svg)](https://www.amd.com/en/products/adaptive-socs-and-fpgas/zynq/zynq-7000.html)
ViTAl explores hardware for vision-transformer attention on resource-constrained
edge systems. The implemented milestone is **one fixed-shape streaming
attention head** on a PYNQ-Z2, connected to the processing system through AXI
DMA. It uses synthetic query, key, and value inputs; it is not a complete ViT
or an image classifier.

---

## 🚁 Operational Scenario & Motivation

The longer-term motivation is vision processing on autonomous unmanned aerial
vehicles operating under tight latency, memory, and power constraints. The
proposed 5 W and 30 FPS targets are goals, not measured results.

The failure cost is strictly asymmetric:
* **False Negative (Missed Hazard):** Dropping a subtle high-speed obstacle (e.g., thin wiring, rebar, or conduit) leads to a **catastrophic hull strike and mission failure**.
* **False Positive (Phantom Hazard):** Numerical noise flagging a non-existent barrier triggers a momentary, recoverable braking maneuver with minimal battery cost.

### Why Standard Edge Accelerators Fall Short
Conventional attention implementations may materialize an $N \times N$ score
matrix. Streaming online attention avoids constructing that full matrix; its
actual end-to-end memory-traffic, latency, and energy benefits depend on the
implementation and have not yet been benchmarked for this demo.

---

## ⚡ Implemented architecture

- **Streaming online attention:** one 32-element query is compared against
  196 keys; the 16-element output is accumulated without materializing a full
  attention matrix.
- **Fixed-point arithmetic:** signed Q4 inputs and outputs, Q12 scores, and Q15
  exponential weights use an approximation with a 64-entry fractional LUT.
- **Timing closure:** iterative output division, a pipelined recurrence, split
  accumulator multiplication, and a staged exponent lookup shortened critical
  paths for the 100 MHz routed design.

W4A8 projection hardware, complete multi-head inference, and the proposed UAV
application remain future work. In the current DMA interface each 8-bit input
is carried in a 32-bit stream word; a transfer-volume reduction is not claimed.

## Board bring-up results

The reported PYNQ-Z2 board run passed **20 / 20** synthetic input cases
(default seed 20261108 and seeds 1–19). Each case compared 16 FPGA output
values against the NumPy reference with a configured maximum-absolute-error
tolerance of 0.20. The largest observed error was **0.031160** (seed 9).
[Per-case errors](./docs/presentations/ViTAl_Poster/board_errors.csv) are
transcribed from the board output; they are not raw logs.

The reported routed Vivado build achieved **+0.707 ns** worst setup slack and
**+0.024 ns** worst hold slack at a 100 MHz constraint, with no failing
setup/hold endpoints. Whole-design utilization was 5,923 LUTs, 7,415 registers,
74 DSPs, and 2.5 BRAM tiles. These are implementation-report values, not
board-measured performance. Confirm the source revision and archive the
matching bitstream, HWH, reports, and raw board logs to establish provenance.

The no-external-stall schedule is **12,848 cycles** (128.48 µs at 100 MHz);
it is a model, not a measured board latency, and excludes DMA and software
overhead. No CPU speedup, measured power, or memory-traffic reduction has been
established.

[Final editable poster](./docs/presentations/ViTAl_Poster/ViTAl_40x30_Poster_Test_Cases.pptx)
and [print PDF](./docs/presentations/ViTAl_Poster/Murphy_ViTAl_Poster_Print.pdf)
summarize the design, test cases, and results. The
[presenter preparation guide](./docs/presentations/ViTAl_Poster/Presenter_Prep.md)
includes a poster walkthrough, video outline, and suggested questions.

---

## 📊 12-Week Implementation Roadmap

| Sprint / Phase | Timeframe | Focus / Deliverables |
| :--- | :--- | :--- |
| **Sprint 1** | Weeks 1–2 | Proposed preparation: board bring-up, reference models, quantization modeling, and test vectors. |
| **Sprint 2** | Weeks 3–7 | RTL SystemVerilog design: sub-byte unpacker, Xilinx DSP48E1 SIMD MAC array, and fused streaming normalizer. Standalone simulation in Vivado xsim/Verilator. |
| **Sprint 3** | Weeks 8–9 | SoC Block Design integration: Zynq ARM Processing System (PS), Xilinx AXI DMA controller, and custom Programmable Logic (PL) IP wrapper. Timing closure at $\ge 100\text{ MHz}$. |
| **Sprint 4** | Weeks 10–12 | Proposed benchmarking, jitter profiling, and final demo packaging. |

This table describes the original plan, not a checklist of completed work.

---

## Repository Structure

```text
.
├── board/                    # PYNQ-Z2 runner, tests, and setup instructions
├── docs/                     # Proposal, sprint plan, and presentation assets
│   └── presentations/
├── rtl/                      # FPGA SystemVerilog
├── sim/                      # RTL testbench, host verification, and reports
│   └── results/
├── software/                 # NumPy/PyTorch reference models
└── vivado/                   # Vivado project build scripts
```

Project documents: [Sprint 1 plan](./docs/sprint1.md), [proposal PDF](./docs/Murphy_Edge_ViT_Proposal.pdf), and [presentation assets](./docs/presentations/).

### Streaming Base-2 Softmax Model

[`software/base2_softmax.py`](./software/base2_softmax.py) is a NumPy
reference model for the online running-maximum/running-sum softmax recurrence.
It uses fixed-point scores, a 64-entry fractional base-2 exponential LUT, Q15
weights, and integer shifts. Its `streaming_attention` function processes
key/value blocks without materializing the full query-by-key score matrix.

Run its deterministic checks with:

```sh
python3 software/base2_softmax.py --self-test
```

NumPy is required; if PyTorch is installed, the self-test also compares the
approximate probabilities and attention output with PyTorch Softmax. Since the
LUT and fixed-point conversions are approximations, parity is numerical within
the self-test tolerances rather than bit-identical to floating-point PyTorch.

### PYNQ-Z2 FPGA Demo

The first FPGA-backed attention demo is under [`board/`](./board/README.md).
It includes a fixed-shape AXI-stream attention engine, a Vivado build script,
and a PYNQ DMA runner that compares FPGA output to the NumPy reference. It is
an attention-kernel proof with synthetic Q/K/V vectors, not yet full image
inference or a measured performance result. A reported board run is summarized
above; reproduce it with a matching Vivado bitstream and HWH file.

Host-side verification scripts and generated presentation results are
documented in [`sim/`](./sim/README.md). Their software mirror is not a
substitute for RTL simulation or FPGA testing.

The historical [`Sprint 2 progress deck`](./docs/presentations/Sprint2_Progress.pptx)
and [timed speaker script](./docs/presentations/Sprint2_Speaker_Script.md)
summarize the current implementation, software-only validation evidence,
and remaining hardware verification. The
[interactive Sprint 2 presentation](./docs/presentations/Sprint2_Interactive.html)
adds an animated data-path diagram and a model-generated attention progress
trace, alongside clickable explanations and speaker notes. It is an expanded
eight-slide browser deck; open it in a browser and use the arrow keys or
on-screen controls.
