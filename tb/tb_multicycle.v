`timescale 1ns/1ps
`include "rv32_defs.vh"

module tb_multicycle;
    localparam CORE = "mc";

    reg clk = 0, rst = 1;
    always #5 clk = ~clk;

    reg [1023:0] hexfile, runname, csvfile, dumpname;

    wire [31:0] pc, instr;
    wire retire, is_branch, branch_taken, is_load, is_store, is_jump, illegal;
    wire halted;

    wire [3:0] state;
    mc_core dut (
        .clk(clk), .rst(rst), .dbg_state(state),
        .dbg_pc(pc), .dbg_instr(instr), .dbg_retire(retire),
        .dbg_is_branch(is_branch), .dbg_branch_taken(branch_taken),
        .dbg_is_load(is_load), .dbg_is_store(is_store),
        .dbg_is_jump(is_jump), .dbg_illegal(illegal), .dbg_halt(halted)
    );

    //---------------------------------------------------------
    // Performance counters
    //---------------------------------------------------------
    integer cycles = 0, instret = 0;
    integer n_alu = 0, n_load = 0, n_store = 0;
    integer n_branch = 0, n_br_taken = 0, n_jump = 0, n_illegal = 0;


    always @(posedge clk) begin
        if (!rst && !halted) begin
            cycles <= cycles + 1;
        end
        if (!rst && !halted && retire) begin
            instret <= instret + 1;
            if      (is_load)   n_load  <= n_load  + 1;
            else if (is_store)  n_store <= n_store + 1;
            else if (is_branch) begin
                n_branch <= n_branch + 1;
                if (branch_taken) n_br_taken <= n_br_taken + 1;
            end
            else if (is_jump)   n_jump  <= n_jump  + 1;
            else                n_alu   <= n_alu   + 1;
            if (illegal) n_illegal <= n_illegal + 1;
        end
    end

    //---------------------------------------------------------
    // Run control
    //---------------------------------------------------------
    integer fd, k;
    real    cpi;
    integer timeout = 500000;

    initial begin
        if (!$value$plusargs("HEX=%s",  hexfile)) hexfile = "sw/hex/smoke.hex";
        if (!$value$plusargs("NAME=%s", runname)) runname = "smoke";
        if (!$value$plusargs("CSV=%s",  csvfile)) csvfile = "results/results.csv";

        // #1 guarantees this lands after every t=0 initial block in the
        // design, so the NOP pre-fill in imem cannot overwrite the program.
        #1;
        $readmemh(hexfile, dut.u_mem.mem);

        repeat (3) @(posedge clk);
        // Release reset on the NEGEDGE. Driving it at a posedge puts the
        // assignment in the same timestep as every always @(posedge clk)
        // counter, and which value those blocks observe is then a race
        // between procedural blocks - Icarus and xsim resolved it
        // differently and the instruction count differed by one.
        @(negedge clk);
        rst = 0;

        while (!halted && cycles < timeout) @(posedge clk);
        @(posedge clk);

        cpi = (instret > 0) ? (cycles * 1.0) / instret : 0.0;

        $display("");
        $display("================================================");
        $display(" MULTICYCLE    |  %0s", runname);
        $display("================================================");
        $display("  cycles                 %0d", cycles);
        $display("  instructions retired   %0d", instret);
        $display("  CPI                    %0.3f", cpi);
        $display("  ---- instruction mix ----");
        $display("  alu / logic            %0d", n_alu);
        $display("  loads                  %0d", n_load);
        $display("  stores                 %0d", n_store);
        $display("  branches               %0d  (taken %0d)", n_branch, n_br_taken);
        $display("  jumps                  %0d", n_jump);
        $display("  ---- hazard cost ----");
        $display("  stall cycles           0   (no pipeline; cost is in the FSM)");
        $display("  flush cycles           0   (no speculation)");
        if (n_illegal > 0)
            $display("  !! illegal instructions %0d", n_illegal);
        if (cycles >= timeout)
            $display("  !! TIMEOUT - never reached halt");
        $display("================================================");

        fd = $fopen(csvfile, "a");
        $fwrite(fd, "multicycle,%0s,%0d,%0d,%0.4f,%0d,%0d,%0d,%0d,%0d,%0d,0,0\n",
                runname, cycles, instret, cpi,
                n_alu, n_load, n_store, n_branch, n_br_taken, n_jump);
        $fclose(fd);

        // Architectural state dump - all three cores must produce
        // bit-identical register files for the same program.
        $sformat(dumpname, "results/regdump_%0s_%0s.txt", CORE, runname);
        fd = $fopen(dumpname, "w");
        for (k = 0; k < 32; k = k + 1)
            $fwrite(fd, "x%0d %08h\n", k, dut.u_rf.regs[k]);
        $fclose(fd);
        $finish;
    end

    initial begin
        if ($test$plusargs("VCD")) begin
            $dumpfile("mc.vcd");
            $dumpvars(0, tb_multicycle);
        end
    end
endmodule
