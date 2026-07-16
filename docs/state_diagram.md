# State Diagram

A quick overview of how `cfi_fsm` moves between states.

## States

* **IDLE** is the default state. The FSM waits for a `SET` command to store a label or a `JUMP` command to start a control-flow check.
* **CHECK** is entered after a `JUMP`. The FSM then expects an `LPAD` with the stored label.
* **ERR** is entered when a control-flow violation is detected. Once the FSM reaches this state, it stays here until reset.

There's also one unused state value. It isn't part of the normal design, but the `default` case sends it to `ERR` as a safety precaution.

## Diagram

```mermaid
stateDiagram-v2
    [*] --> IDLE

    IDLE --> IDLE: SET (store label)
    IDLE --> IDLE: Any other command
    IDLE --> CHECK: JUMP

    CHECK --> IDLE: LPAD with matching label
    CHECK --> ERR: LPAD with incorrect label
    CHECK --> ERR: Any other command

    ERR --> ERR: Remains here until reset

    note right of ERR
        Only reset exits this state
    end note
```

## Why `CHECK` Is Strict

I considered letting `CHECK` ignore unrelated commands the same way `IDLE` does, but that doesn't really match the behavior this FSM is trying to model.

After an indirect `JUMP`, the next command should be a valid `LPAD` with the expected label. If anything else shows up—another `JUMP`, a `SET`, an unknown command, or an `LPAD` with the wrong label—it means control flow didn't land where it was supposed to. In that case, the FSM treats it as a control-flow violation and moves to `ERR`.
