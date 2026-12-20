# JTAGG primitive spec vs this implementation

The Lattice JTAGG primitive (ECP5) is barely documented in the Primitive
Library Reference Guide ("used for some cores, such as Reveal Logic
Analyzer").  The pin semantics below are from the Lattice FPGA Libraries
Reference Guide (the JTAGG pinout matches the earlier JTAGx primitives)
and tomverbeure's ecp5_jtag write-up; each fact is mapped to this
repository's implementation and the test that verifies it.

## Pin semantics

| Pin | Spec | This implementation | Verified by |
| --- | --- | --- | --- |
| JTCK | output, the external TCK | the fabric TCK, everything clocks on it | all TBs |
| JTDI | output, TDI **registered on JTCK posedge** (one TCK behind the pin) | the fabric samples it at the posedge; the ER2 write shifts `jtdi_n` (negedge-banked) | tb_ecp5_jtagg_debug (ER2 write/readback) |
| JSHIFT | output, high during Shift-DR | gates `er1_shift` and the ER2 shift-in (`jshift_q && er2_bit < 8`) | burst tests |
| JUPDATE | output, high during Update-DR (a LEVEL; the fast path can stretch it across 2+ fabric clocks) | the er2_wr_toggle shim edge-detects `er2_commit` so each write toggles exactly once | tb_ecp5_jtagg_debug `dr_write8_stretch` |
| JCE1/JCE2 | output, high when ER1/ER2 is selected and the TAP is in Capture-DR **or** Shift-DR | `jce2_n && !jce2_q` captures at the Capture-DR edge; `jshift_q` gates the shift | ER2 write/readback tests |
| JRSTN | output, low in Test-Logic-Reset | the async reset for the ER1/ER2 registers | tap_reset |
| JTDO1/JTDO2 | input, registered on JTCK **negedge** | the fabric launches at the posedge (the value is stable before the JTAGG's negedge capture) -- see the banking note below | dr_read32 (samples `jtto1`) |
| JRT1/JRT2 | output, high in Run-Test/Idle when ER1/ER2 selected | unused (left open) | -- |

## Instructions

ER1 = IR 0x32, ER2 = IR 0x38 (the only two user instructions the JTAGG
exposes; 8-bit IR).  This repository uses ER1 for the 32-bit channel
readback and ER2 for the channel index / reserved-command writes.

## The negedge input banking (why)

The JTAGG's control outputs (JTDI/JSHIFT/JUPDATE/JCE1/JCE2) are launched
at the JTCK posedge.  Fabric FFs sampling them at the same posedge are
hold-critical paths whose slack is pure clock skew -- nextpnr does not
analyze JTAGG-output clocks, so the result depends on placement (this
broke every ER2 commit in one build while the same RTL worked in
another).  `rtl/ecp5_jtagg_debug.v` banks all five inputs at the JTCK
negedge: half a TCK period of margin that no placement can violate, with
the (JTDI, JSHIFT, ...) pairing preserved bit-for-bit.  The output side
(JTDO1/JTDO2) is NOT banked: the JTAGG registers those on its negedge,
so the fabric must keep launching at the posedge.

## The er2_wdata latch (why)

The host's fast path runs the ER2-readback access in the same USB packet,
so `er2_in` is overwritten ~2 TCK after the commit; core-clock consumers
sample `wr_data` 2-3 core_clk later and must not see that churn.
`er2_wdata` is latched at the commit edge and held until the next commit,
making the wr_data CDC rate-independent (at 2 MHz TCK it was safe by
timing, which is why loads worked before the latch too).

## Known instrument behavior (debug rx probe)

The rx probe (the BMC/S/PDIF-side decoder used for the output health
check) drops lock during the tx elastic-repeat and re-locks -- the
repeated frames decode but the lock semantics flag the underrun.  This is
an instrument behavior, not a product path.
