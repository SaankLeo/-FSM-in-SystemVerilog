// cfi_fsm.sv
//
// 3-state FSM implementing a simplified Control-Flow Integrity (CFI)
// check inspired by the RISC-V landing-pad mechanism.
//
// A 32-bit packet is received every cycle:
//   - Bits [31:24] contain the command.
//   - Bits [23:0] contain the associated data.
//
// Commands:
//   0x01 = SET   : Store the label.
//   0x02 = JUMP  : Begin a control-flow check.
//   0x03 = LPAD  : Verify the landing pad against the stored label.
//
// States:
//   IDLE  : Waiting for a SET or JUMP command.
//   CHECK : Waiting for a matching LPAD after a JUMP.
//   ERROR : A control-flow violation was detected. The FSM remains in
//           this state until reset.
//

module cfi_fsm (
    input  logic        clk,
    input  logic        rst_n,      // active low, async

    input  logic [31:0] packet,

    output logic        error,      // high once we've hit ERROR
    output logic [1:0]  state_o,    // exposing state for the TB / debug
    output logic [23:0] label_o     // exposing label reg too
);

    typedef enum logic [1:0] {
        IDLE  = 2'b00,
        CHECK = 2'b01,
        ERROR = 2'b10
        // 2'b11 not used, handled in default below
    } state_t;

    state_t state, next_state;

    localparam logic [7:0] CMD_SET  = 8'h01;
    localparam logic [7:0] CMD_JUMP = 8'h02;
    localparam logic [7:0] CMD_LPAD = 8'h03;

    logic [7:0]  cmd;
    logic [23:0] data;

    assign cmd  = packet[31:24];
    assign data = packet[23:0];

    logic [23:0] label, next_label;
    logic        label_we;

    // next-state logic
    always_comb begin
        // defaults -- stay put unless something below says otherwise
        next_state = state;
        next_label = label;
        label_we   = 1'b0;

        case (state)

            IDLE: begin
                case (cmd)
                    CMD_SET: begin
                        next_label = data;
                        label_we   = 1'b1;
                        // stays IDLE
                    end
                    CMD_JUMP: next_state = CHECK;
                    default:  ; // anything else, just ignore it
                endcase
            end

            CHECK: begin
                // only a matching LPAD gets us back to IDLE. anything
                // else here -- wrong cmd, or LPAD with the wrong data --
                // means the jump didn't land where it was supposed to.
                if (cmd == CMD_LPAD && data == label)
                    next_state = IDLE;
                else
                    next_state = ERROR;
            end

            ERROR: begin
                next_state = ERROR; // stuck here, on purpose
            end

            default: next_state = ERROR; // shouldn't happen, but just in case

        endcase
    end

    // state / label register
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            label <= 24'd0;
        end else begin
            state <= next_state;
            if (label_we)
                label <= next_label;
        end
    end

    assign error   = (state == ERROR);
    assign state_o = state;
    assign label_o = label;

endmodule
