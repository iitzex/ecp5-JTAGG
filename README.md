# ecp5-JTAGG

Reusable debug infrastructure for Lattice ECP5 built on the hard **JTAGG**
primitive — no GPIO, no LPF pins, one JTAGG instance total:

- **`rtl/ecp5_jtagg_debug.v`** — probe channel mux over ER1/ER2.
  ER2 (IR `0x38`) writes the channel index (bit7 = enable, `0x7F` =
  auto-rotate scan), ER1 (IR `0x32`) reads the selected 32-bit channel,
  LSB first. Probes are synchronized into the JTCK domain with two flops.
- **`rtl/datapath_ila_bram.v`** — embedded logic analyzer with inferred
  dual-port BRAM capture (DP16KD): ARMED → POST → FROZEN FSM, pre/post
  trigger window, parameter guards, burst readout sequencer.
- **`rtl/ecp5_jtagg_ila.v`** — the two integrated: user probes on channels
  `0..CHANNELS-1`, then `ILA_STATUS`, `ILA_DATA`, `ILA_STATUS2`. A frozen
  capture reads out in **one long ER1 scan** (`capture_len*32` bits,
  words back to back, no dummy bits).

## Quick start

```verilog
ecp5_jtagg_ila #(
    .CHANNELS(12), .DEPTH(512), .POST_LEN(128), .PRE_MIN(128)
) u_debug (
    .probes(probes),                 // CHANNELS x 32-bit packed probes
    .clk(core_clk), .reset_n(reset_n), .arm(arm),
    .capture_en(1'b1), .sample_valid(sample_valid),
    .sample_data(sample_data), .trigger(trigger),
    .ila_triggered(), .ila_frozen()
);
```

Each probe channel must be exactly 32 bits; declare each as `wire [31:0]`
before concatenating or the channel mapping shifts.

## ILA readout protocol

Manual channel mode (auto-rotate off):

1. Select `ILA_STATUS` (channel `CHANNELS`), ER1 read 32 bits:
   `{8'hA6, frozen, triggered, 6'd0, capture_len[15:0]}`.
   The Capture-DR edge rewinds the read pointer to window[0].
2. Optionally select `ILA_STATUS2` (channel `CHANNELS+2`):
   `{8'hA7, trig_offset[15:0], 5'b0, ctl_src}` — trigger position and the
   selected trigger source.  The trigger source is software-selectable via
   ER2 control writes `0x70..0x77` (`bit3` = arm strobe, `bit2:0` = source:
   `0` = external `trigger`, `1` = `trig_alt`, `2` = immediate,
   `3` = full window).
3. Read `ILA_STATUS` again to re-prime window[0], select `ILA_DATA`
   (channel `CHANNELS+1`), and shift `capture_len*32` bits in one ER1
   scan. Bits beyond the window read as 0.

Host side (dirtyJTAG): `host/ila_read.py --channels 12 [--out capture.csv]`
(`--slow` reads one 32-bit word per ER1 access instead of a single long
scan — slower but transport-safe on flaky USB probes; `--retries N`
retries the whole capture).  Both readout paths are word-aligned and
covered by simulation (see below).  Board-validated on the i2s_spdif
design.

## Simulation

```
make sim        # debug core + ILA + integration testbenches (iverilog)
make lint       # verilator -Wall, zero warnings
```

The behavioral TAP/JTAGG pin model and ER1/ER2 access tasks shared by
the debug and integration testbenches live in `tb/jtag_tap_model.vh`
(include it inside the TB module after `` `define JTAG_DUT <path> ``).
CI (`.github/workflows/ci.yml`) runs lint + sim on push/PR.

Coverage includes parameter-boundary and randomized ILA tests (golden
stream comparison), illegal-parameter guard checks, auto-rotate scan, an
end-to-end capture → status → burst readout, the software-selectable
trigger sources (underrun/trig_alt/immediate/full), stretched control
writes, a TAP-reset recovery, a mid-stream channel switch (stream_on
clear), and randomized end-to-end integration tests -- all over a
behavioral TAP model.  `make coverage` runs RTL line coverage
(verilator --coverage-line, TB files excluded): 182/182 = 100%.
`docs/jtagg-spec.md` maps the Lattice JTAGG primitive pin semantics to
this implementation, fact by fact, with the verifying tests.
(`tb_ecp5_jtagg_ila_rand`): all four trigger sources, decoy control
writes that must not re-arm, user-probe readback, both readout paths
(one long ER1 scan and one 32-bit access per word), and the post-burst
auto re-arm capture, each checked against a monitor-derived golden
stream.

## Resources (yosys synth_ecp5, standalone)

`ecp5_jtagg_ila` with CHANNELS=12, DEPTH=512: 938 LUT4, 1124 FF,
122 CCU2C, 1× DP16KD, 1× JTAGG. Most FFs are the two-flop probe
synchronizers (15 channels × 32 bits × 2); the ILA itself is ~103 LUT4
plus the BRAM. P&R verified in the i2s_spdif board design (nextpnr-ecp5 0.6,
LFE5U-25F CABGA381 speed 6): core_clk Fmax 27.37 MHz (actual 5.64 MHz),
JTCK Fmax 92.48 MHz (actual 6 MHz), 3x DP16KD total (FIFO 2 + ILA 1),
1x JTAGG, IOLOGIC packing of the S/PDIF output register preserved.
Auto-rotate sweeps user probe channels only, never the ILA channels.

## Notes

- ECP5 has exactly one JTAGG primitive. Anything else that needs JTAG
  fabric access (e.g. a JTAG-to-cJTAG bridge host) must merge into this
  instance, not instantiate a second one.
- `ecp5_jtagg_debug` exposes ER2 write observation (`er2_commit`,
  `er2_wdata`, `er2_wr_toggle`). The toggle is edge-detected, so a
  stretched Update-DR commits exactly once; core-clock consumers should
  double-sync the toggle and sample `er2_wdata` on the toggle edge.
- JTAGG inputs are banked at the JTCK negedge. Same-posedge fabric
  sampling is hold-critical and nextpnr does not analyze JTAGG-output
  clocks, so placement can break ER2 commits; the negedge bank is
  placement-immune.
- This repo is the source of truth for these files; i2s_spdif vendors
  copies of `rtl/`, the testbenches and `host/` and verifies them with
  `make check-vendor`. Edit here first, then copy over.
- Host transport (`host/jtag_common.py`) exposes `long_er1_scan()` /
  `load_er1()` for the burst readout; `host/ila_read.py` only speaks the
  ILA protocol on top of it.
- Design background and verification log: `docs/bram-ila-design.md`.
- License: MIT.
