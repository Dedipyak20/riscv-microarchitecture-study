//=============================================================
// TESTBENCH - 5-stage pipelined RV32I+MUL core
//
//   CPI = 1 + (stall cycles / instret) + (flush cycles / instret)
//
//=============================================================
`timescale 1ns/1ps
`include "rv32_defs.vh"

module tb_pipeline_nofwd;
    localparam CORE = "pipe_nofwd";

    reg clk = 0, rst = 1;
    always #5 clk = ~clk;

    reg [1023:0] hexfile, runname, csvfile, dumpname;

    wire [31:0] pc, instr;
    wire retire, stall, flush;
    wire is_branch, branch_taken, is_load, is_store, is_jump, illegal;
    wire halted, drained;

    pipe_core #(.FORWARDING(0)) dut (
        .clk(clk), .rst(rst),
        .dbg_pc(pc), .dbg_instr(instr), .dbg_retire(retire),
        .dbg_stall(stall), .dbg_flush(flush),
        .dbg_is_branch(is_branch), .dbg_branch_taken(branch_taken),
        .dbg_is_load(is_load), .dbg_is_store(is_store),
        .dbg_is_jump(is_jump), .dbg_illegal(illegal),
        .dbg_halt(halted), .dbg_drained(drained)
    );

    //---------------------------------------------------------
    // Performance counters
    //---------------------------------------------------------
    integer cycles = 0, instret = 0, last_retire_cycle = 0;
    integer stall_cycles = 0, flush_cycles = 0;
    integer n_alu = 0, n_load = 0, n_store = 0;
    integer n_branch = 0, n_br_taken = 0, n_jump = 0, n_illegal = 0;

    reg counting = 0;

    always @(posedge clk) begin
        if (counting) begin
            cycles <= cycles + 1;

            if (stall) stall_cycles <= stall_cycles + 1;
            // A taken branch or jump resolves in EX, so the two
            // instructions already fetched behind it are squashed.
            if (flush) flush_cycles <= flush_cycles + 2;

            if (retire) begin
                instret           <= instret + 1;
                last_retire_cycle <= cycles + 1;
            end

            // Instruction mix is sampled in EX, where the valid bit
            // guarantees the slot holds a real instruction.
            if      (is_load)   n_load  <= n_load  + 1;
            else if (is_store)  n_store <= n_store + 1;
            else if (is_branch) begin
                n_branch <= n_branch + 1;
                if (branch_taken) n_br_taken <= n_br_taken + 1;
            end
            else if (is_jump)   n_jump  <= n_jump  + 1;
            if (illegal) n_illegal <= n_illegal + 1;
        end
    end

    //---------------------------------------------------------
    // Run control
    //---------------------------------------------------------
    integer fd, k;
    real cpi, cpi_stall, cpi_flush;
    integer timeout = 500000;

    initial begin
        if (!$value$plusargs("HEX=%s",  hexfile)) hexfile = "sw/hex/smoke.hex";
        if (!$value$plusargs("NAME=%s", runname)) runname = "smoke";
        if (!$value$plusargs("CSV=%s",  csvfile)) csvfile = "results/results.csv";

        #1;
        $readmemh(hexfile, dut.u_imem.mem);

        repeat (3) @(posedge clk);
        @(negedge clk);
        rst = 0;
        counting = 1;

        while (!(halted && drained) && cycles < timeout) @(posedge clk);
        @(posedge clk);
        counting = 0;

        // n_alu is everything that was not a memory, branch or jump op
        n_alu = instret - n_load - n_store - n_branch - n_jump;

        cpi       = (instret > 0) ? (last_retire_cycle * 1.0) / instret : 0.0;
        cpi_stall = (instret > 0) ? (stall_cycles      * 1.0) / instret : 0.0;
        cpi_flush = (instret > 0) ? (flush_cycles      * 1.0) / instret : 0.0;

        $display("");
        $display("================================================");
        $display(" PIPELINE (no forwarding)  |  %0s", runname);
        $display("================================================");
        $display("  cycles                 %0d", last_retire_cycle);
        $display("  instructions retired   %0d", instret);
        $display("  CPI                    %0.3f", cpi);
        $display("  ---- instruction mix ----");
        $display("  alu / logic            %0d", n_alu);
        $display("  loads                  %0d", n_load);
        $display("  stores                 %0d", n_store);
        $display("  branches               %0d  (taken %0d)", n_branch, n_br_taken);
        $display("  jumps                  %0d", n_jump);
        $display("  ---- CPI attribution ----");
        $display("  load-use stall cycles  %0d   (%0.3f CPI)", stall_cycles, cpi_stall);
        $display("  branch flush cycles    %0d   (%0.3f CPI)", flush_cycles, cpi_flush);
        $display("  everything else        %0.3f CPI", cpi - cpi_stall - cpi_flush);
        if (n_illegal > 0)
            $display("  !! illegal instructions %0d", n_illegal);
        if (cycles >= timeout)
            $display("  !! TIMEOUT - never reached halt");
        $display("================================================");

        fd = $fopen(csvfile, "a");
        $fwrite(fd, "pipeline_nofwd,%0s,%0d,%0d,%0.4f,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d\n",
                runname, last_retire_cycle, instret, cpi,
                n_alu, n_load, n_store, n_branch, n_br_taken, n_jump,
                stall_cycles, flush_cycles);
        $fclose(fd);

        $sformat(dumpname, "results/regdump_%0s_%0s.txt", CORE, runname);
        fd = $fopen(dumpname, "w");
        for (k = 0; k < 32; k = k + 1)
            $fwrite(fd, "x%0d %08h\n", k, dut.u_rf.regs[k]);
        $fclose(fd);
        $finish;
    end

    initial begin
        if ($test$plusargs("VCD")) begin
            $dumpfile("pipe_nofwd.vcd");
            $dumpvars(0, tb_pipeline_nofwd);
        end
    end
endmodule
