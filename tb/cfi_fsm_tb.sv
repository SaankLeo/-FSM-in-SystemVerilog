`timescale 1ns/1ps

//
// Testbench for cfi_fsm
//
// Uses a simple reference model to predict the expected outputs and
// compares them against the DUT every cycle. Includes directed and
// random stimulus, basic assertions, and functional coverage.
//

module cfi_fsm_tb;

    logic clk;
    logic rst_n;

    logic [31:0] packet;
    logic        error;
    logic [1:0]  state_o;
    logic [23:0] label_o;

    cfi_fsm dut (
        .clk     (clk),
        .rst_n   (rst_n),
        .packet  (packet),
        .error   (error),
        .state_o (state_o),
        .label_o (label_o)
    );

    // 10ns clock
    initial clk = 0;
    always #5 clk = ~clk;

    // redefine these locally rather than importing from the RTL -- if
    // the RTL's encoding were ever wrong, reusing its own constants
    // wouldn't catch it
    localparam logic [7:0] CMD_SET  = 8'h01;
    localparam logic [7:0] CMD_JUMP = 8'h02;
    localparam logic [7:0] CMD_LPAD = 8'h03;

    typedef enum logic [1:0] {IDLE = 2'b00, CHECK = 2'b01, ERR = 2'b10} state_t;

    // ---- reference model ----
    state_t      exp_state;
    logic [23:0] exp_label;

    task automatic ref_step(input logic [7:0] cmd, input logic [23:0] data);
        case (exp_state)
            IDLE: begin
                if (cmd == CMD_SET)
                    exp_label = data;
                else if (cmd == CMD_JUMP)
                    exp_state = CHECK;
            end
            CHECK: begin
                if (cmd == CMD_LPAD && data == exp_label)
                    exp_state = IDLE;
                else
                    exp_state = ERR;
            end
            ERR: ; // stays
            default: exp_state = ERR;
        endcase
    endtask

    int errors = 0;
    int checks = 0;

    task automatic send(input logic [7:0] cmd, input logic [23:0] data);
        packet = {cmd, data};
        ref_step(cmd, data);
        @(posedge clk);
        #1;
        checks++;
        if (state_o !== exp_state) begin
            errors++;
            $display("MISMATCH t=%0t state: got %0d expected %0d (cmd=%0h data=%0h)",
                      $time, state_o, exp_state, cmd, data);
        end
        if (label_o !== exp_label) begin
            errors++;
            $display("MISMATCH t=%0t label: got %0h expected %0h", $time, label_o, exp_label);
        end
        if (error !== (exp_state == ERR)) begin
            errors++;
            $display("MISMATCH t=%0t error flag: got %0b expected %0b",
                      $time, error, (exp_state == ERR));
        end
    endtask

    task automatic do_reset();
        rst_n = 0;
        packet = 0;
        exp_state = IDLE;
        exp_label = 0;
        repeat (2) @(posedge clk);
        #1;
        rst_n = 1;
        @(posedge clk);
        #1;
        checks++;
        if (state_o !== IDLE || label_o !== 0) begin
            errors++;
            $display("MISMATCH after reset: state=%0d label=%0h", state_o, label_o);
        end
    endtask

    // ---- coverage ----
    // note: covergroups with cross coverage aren't supported by every
    // open-source sim (iverilog / verilator only have partial support
    // as of writing) -- this ran fine on the simulator I used, but if
    // it doesn't compile for you, this block is safe to comment out,
    // everything else in the file doesn't depend on it.
    covergroup cg @(posedge clk);
        cp_state: coverpoint state_o {
            bins idle  = {IDLE};
            bins check = {CHECK};
            bins err   = {ERR};
        }
        cp_cmd: coverpoint packet[31:24] {
            bins set   = {CMD_SET};
            bins jump  = {CMD_JUMP};
            bins lpad  = {CMD_LPAD};
            bins other = default;
        }
        cross cp_state, cp_cmd;
    endgroup
    cg cg_inst = new();

    // ---- a few sanity assertions ----
    // state should never land on the unused 2'b11 encoding
    assert property (@(posedge clk) disable iff (!rst_n)
        state_o inside {IDLE, CHECK, ERR})
        else $error("illegal state encoding %0d", state_o);

    // once in ERR, stays in ERR next cycle
    assert property (@(posedge clk) disable iff (!rst_n)
        (state_o == ERR) |=> (state_o == ERR))
        else $error("ERROR state didn't stay sticky");

    // error output should always match state == ERR
    assert property (@(posedge clk) (state_o == ERR) == error)
        else $error("error flag doesn't match state");

    // ---- test sequence ----
    initial begin
        $dumpfile("cfi_fsm_tb.vcd");
        $dumpvars(0, cfi_fsm_tb);

        $display("starting cfi_fsm tests...");

        do_reset();

        // happy path
        send(CMD_SET,  24'hAABBCC);
        send(CMD_JUMP, 24'h000000);
        send(CMD_LPAD, 24'hAABBCC);
        if (state_o != IDLE) $display("FAIL: expected IDLE after good LPAD");

        // bad landing pad -> error, and it should stick around
        send(CMD_SET,  24'h123456);
        send(CMD_JUMP, 24'h000000);
        send(CMD_LPAD, 24'hFFFFFF);
        if (state_o != ERR) $display("FAIL: expected ERROR after bad LPAD");

        send(CMD_SET,  24'hDEADBE); // shouldn't matter, we're stuck
        send(CMD_LPAD, 24'h000000);
        send(8'h00,    24'h000000);
        if (state_o != ERR) $display("FAIL: ERROR state should be sticky");

        do_reset();

        // jump with no SET first -- label should just be 0 from reset
        send(CMD_JUMP, 24'hFEEDFE);
        send(CMD_LPAD, 24'h000000);
        if (state_o != IDLE) $display("FAIL: expected IDLE, default label is 0");

        // random/unknown commands in IDLE shouldn't do anything
        send(8'hFF,    24'h111111);
        send(CMD_LPAD, 24'h111111); // LPAD while idle is a no-op too
        if (state_o != IDLE) $display("FAIL: unknown cmd in IDLE moved state");

        // SET or JUMP while in CHECK is also a violation, not just a
        // bad LPAD -- worth checking explicitly since it's easy to miss
        do_reset();
        send(CMD_SET,  24'hA5A5A5);
        send(CMD_JUMP, 24'h000000);
        send(CMD_SET,  24'hFFFFFF);
        if (state_o != ERR) $display("FAIL: SET during CHECK should fault");

        do_reset();
        send(CMD_SET,  24'hA5A5A5);
        send(CMD_JUMP, 24'h000000);
        send(CMD_JUMP, 24'h000000);
        if (state_o != ERR) $display("FAIL: JUMP during CHECK should fault");

        // last SET wins if you do a few in a row
        do_reset();
        send(CMD_SET, 24'h1);
        send(CMD_SET, 24'h2);
        send(CMD_SET, 24'h3);
        send(CMD_JUMP, 24'h0);
        send(CMD_LPAD, 24'h3);
        if (state_o != IDLE) $display("FAIL: expected last SET (0x3) to be the one that counts");

        // reset should pull us out of ERROR too
        do_reset();
        send(CMD_SET,  24'hABCDEF);
        send(CMD_JUMP, 24'h000000);
        send(CMD_LPAD, 24'h000000); // mismatch, goes to ERR
        if (state_o != ERR) $display("FAIL: expected ERR before mid-test reset");
        do_reset();
        if (state_o != IDLE || label_o != 0)
            $display("FAIL: reset out of ERROR didn't clear state/label");

        // now just throw a couple thousand random packets at it and
        // let the reference model catch anything directed testing missed
        begin
            int n;
            logic [7:0]  rc;
            logic [23:0] rd;
            n = 2000;
            for (int i = 0; i < n; i++) begin
                if ($urandom_range(0, 199) == 0) begin
                    do_reset();
                end else begin
                    case ($urandom_range(0, 9))
                        0, 1, 2: rc = CMD_SET;
                        3, 4, 5: rc = CMD_JUMP;
                        6, 7, 8: rc = CMD_LPAD;
                        default: rc = $urandom_range(0, 255);
                    endcase
                    // half the time use the actual expected label so we
                    // actually hit the "match" path with decent frequency
                    // instead of almost never by pure chance
                    rd = $urandom_range(0, 1) ? exp_label : $urandom_range(0, (1<<24)-1);
                    send(rc, rd);
                end
            end
        end

        $display("done. checks=%0d errors=%0d", checks, errors);
        if (errors == 0)
            $display("PASSED");
        else
            $display("FAILED (%0d mismatches)", errors);

        $finish;
    end

    // just in case something hangs
    initial begin
        #1000000;
        $display("TIMEOUT, something's wrong");
        $finish;
    end

endmodule
