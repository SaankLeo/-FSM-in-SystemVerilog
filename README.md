# riscv-cfi-fsm

A small SystemVerilog implementation of a 3-state finite state machine that performs a simplified Control-Flow Integrity (CFI) check. The design is inspired by the landing-pad concept used in the RISC-V CFI extension (Zicfilp), but only models the basic behavior required for this exercise.

## Overview

The FSM receives a 32-bit packet every clock cycle.

* `packet[31:24]` contains the command.
* `packet[23:0]` contains the associated data.

Supported commands:

| Command |  Value | Description                                        |
| ------- | -----: | -------------------------------------------------- |
| `SET`   | `0x01` | Stores the label.                                  |
| `JUMP`  | `0x02` | Starts a control-flow check.                       |
| `LPAD`  | `0x03` | Verifies the landing pad against the stored label. |

The FSM behaves as follows:

* **IDLE**

  * `SET` stores the label and remains in `IDLE`.
  * `JUMP` transitions to `CHECK`.
  * Any other command is ignored.

* **CHECK**

  * A matching `LPAD` returns to `IDLE`.
  * Any other input (incorrect `LPAD` or different command) is treated as a control-flow violation and transitions to `ERROR`.

* **ERROR**

  * Once entered, the FSM remains in this state until reset.

## Project Structure

```text
rtl/
    cfi_fsm.sv          RTL implementation

tb/
    cfi_fsm_tb.sv       Testbench

docs/
    state_diagram.md    State diagram and design notes
```

## Module Interface

| Signal    | Direction | Width | Description                         |
| --------- | --------- | ----: | ----------------------------------- |
| `clk`     | Input     |     1 | Clock                               |
| `rst_n`   | Input     |     1 | Active-low asynchronous reset       |
| `packet`  | Input     |    32 | `{command, data}`                   |
| `error`   | Output    |     1 | Asserted while in the `ERROR` state |
| `state_o` | Output    |     2 | Current state (debug output)        |
| `label_o` | Output    |    24 | Current stored label (debug output) |

`state_o` and `label_o` were added for visibility during simulation and verification. They are not required for the FSM itself but make debugging and checking the design much easier.

## Running the Simulation

The design was tested using Icarus Verilog.

```bash
iverilog -g2012 -o sim.out rtl/cfi_fsm.sv tb/cfi_fsm_tb.sv
vvp sim.out
```

Running the testbench also generates `cfi_fsm_tb.vcd`, which can be viewed using GTKWave.

### Simulator Notes

The testbench includes a covergroup and a few SystemVerilog Assertions. Some of these features (such as cross coverage, `inside`, and certain property operators) are not fully supported by Icarus Verilog or Verilator.

If you're using one of those simulators and encounter compilation issues, simply comment out:

* the `covergroup` / `cg` block
* the assertion properties that use `inside`
* the assertion properties that use `|=>`

The reference model, directed tests, randomized testing, and remaining assertions work correctly without those features.

## Verification

Verification is based on an independent reference model implemented inside the testbench. The model follows the specification rather than the RTL implementation, and its outputs are compared against the DUT every cycle.

The testbench includes:

* Directed test cases covering:

  * Normal operation
  * Incorrect landing pads
  * Sticky `ERROR` behavior
  * Reset behavior
  * Unknown commands in `IDLE`
  * Invalid commands while in `CHECK`
  * Multiple consecutive `SET` operations
  * Recovery from `ERROR` through reset

* Approximately 2000 cycles of randomized testing, with:

  * Random commands and data
  * Data occasionally biased to match the stored label so valid `LPAD` transitions occur regularly
  * Random reset events

* Assertions checking:

  * Valid state encoding
  * Sticky `ERROR` behavior
  * Consistency between the `ERROR` state and the `error` output

* Functional coverage using a state × command cross to verify that all relevant combinations were exercised.

## Design Decisions

* The FSM uses the standard two-process style with separate combinational next-state logic and sequential state registers for clarity.
* Label updates are controlled using an explicit write-enable signal (`label_we`) instead of being inferred from the current state.
* An active-low asynchronous reset is used, matching the reset style commonly seen in hardware designs.
* The unused state encoding is handled by the `default` case and transitions to `ERROR` to provide a safe fallback if the state register ever reaches an unexpected value.

## License

Released under the MIT License. See `LICENSE` for details.
