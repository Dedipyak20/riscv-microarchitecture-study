//=============================================================
// 5-STAGE PIPELINED RV32I+MUL CORE
//
// Stages:  IF | ID | EX | MEM | WB
//
// Hazard handling:
//   RAW            -> forwarded from EX/MEM and MEM/WB
//   load-use       -> 1-cycle interlock (hazard_unit)
//   control        -> branches and jumps resolve in EX, so a
//                     taken branch costs 2 flush cycles.
//                     Prediction is static not-taken.
//
// Parameters for the design-space sweep:
//   FORWARDING = 1 -> forwarding on, load-use stall only
//   FORWARDING = 0 -> forwarding off, interlock on every RAW
//
// CPI accounting: every cycle is either a retire, a stall, or a
// flush. The testbench counts all three separately, which is what
// lets you say "of the measured CPI, X came from load-use
// interlocks and Y from branch flushes."
//=============================================================
`include "rv32_defs.vh"

module pipe_core #(
    parameter IMEM_HEX   = "",
    parameter DMEM_HEX   = "",
    parameter FORWARDING = 1
)(
    input  wire        clk,
    input  wire        rst,
`ifdef EXT_MEM
    output wire [31:0] imem_addr,
    input  wire [31:0] imem_rdata,
    output wire [31:0] dmem_addr,
    output wire [31:0] dmem_wdata,
    output wire [3:0]  dmem_wstrb,
    output wire        dmem_we,
    input  wire [31:0] dmem_rdata,
`endif
    output wire [31:0] dbg_pc,
    output wire [31:0] dbg_instr,
    output wire        dbg_retire,
    output wire        dbg_stall,
    output wire        dbg_flush,
    output wire        dbg_is_branch,
    output wire        dbg_branch_taken,
    output wire        dbg_is_load,
    output wire        dbg_is_store,
    output wire        dbg_is_jump,
    output wire        dbg_illegal,
    output wire        dbg_halt,
    output wire        dbg_drained
);

    //=========================================================
    // IF - Instruction Fetch
    //=========================================================
    reg  [31:0] pc;
    wire        stall;
    wire        flush;
    wire [31:0] redirect_pc;

    wire [31:0] if_instr;
`ifdef EXT_MEM
    assign imem_addr = pc;
    assign if_instr  = imem_rdata;
`else
    imem #(.HEXFILE(IMEM_HEX)) u_imem (.addr(pc), .instr(if_instr));
`endif

    // Halt sentinel: freeze fetch the moment it reaches ID, then let
    // the instructions already in flight drain out of the pipeline so
    // the final architectural state is complete.
    // ~flush is load-bearing. The pipeline fetches down the not-taken
    // path, so when a loop's backward branch sits immediately before the
    // halt sentinel, the halt gets fetched speculatively every iteration.
    // Without this gate the core stops on the first pass through the loop.
    wire halt_now = (ifid_instr == 32'h0000006F) & ifid_valid & ~flush;
    reg  halted_r;
    always @(posedge clk) begin
        if (rst)            halted_r <= 1'b0;
        else if (halt_now)  halted_r <= 1'b1;
    end
    wire frozen = halt_now | halted_r;

    always @(posedge clk) begin
        if (rst)                        pc <= 32'h0;
        else if (frozen)                pc <= pc;
        else if (flush)                 pc <= redirect_pc;
        else if (!stall)                pc <= pc + 32'd4;
    end

    //=========================================================
    // IF/ID
    //=========================================================
    reg [31:0] ifid_instr, ifid_pc, ifid_pc4;
    reg        ifid_valid;

    always @(posedge clk) begin
        if (rst || flush || frozen) begin
            ifid_instr <= 32'h00000013;
            ifid_pc    <= 32'h0;
            ifid_pc4   <= 32'h0;
            ifid_valid <= 1'b0;
        end else if (!stall) begin
            ifid_instr <= if_instr;
            ifid_pc    <= pc;
            ifid_pc4   <= pc + 32'd4;
            ifid_valid <= 1'b1;
        end
    end

    //=========================================================
    // ID - Decode / register read
    //=========================================================
    wire [4:0] id_rs1 = ifid_instr[19:15];
    wire [4:0] id_rs2 = ifid_instr[24:20];
    wire [4:0] id_rd  = ifid_instr[11:7];
    wire [2:0] id_f3  = ifid_instr[14:12];

    wire       id_reg_write, id_mem_read, id_mem_write;
    wire [1:0] id_result_src, id_alu_src_a;
    wire       id_alu_src_b;
    wire [3:0] id_alu_ctrl;
    wire [2:0] id_imm_sel;
    wire       id_branch, id_jump, id_jalr;
    wire       id_rs1_used, id_rs2_used, id_illegal;

    control u_ctrl(
        .instr(ifid_instr), .reg_write(id_reg_write),
        .mem_read(id_mem_read), .mem_write(id_mem_write),
        .result_src(id_result_src), .alu_src_a(id_alu_src_a),
        .alu_src_b(id_alu_src_b), .alu_ctrl(id_alu_ctrl),
        .imm_sel(id_imm_sel), .branch(id_branch),
        .jump(id_jump), .jalr(id_jalr),
        .rs1_used(id_rs1_used), .rs2_used(id_rs2_used),
        .illegal(id_illegal)
    );

    wire [31:0] id_imm;
    imm_gen u_imm(.instr(ifid_instr), .imm_sel(id_imm_sel), .imm(id_imm));

    wire [31:0] wb_data;
    wire [4:0]  memwb_rd;
    wire        memwb_regwrite;

    wire [31:0] id_rdata1, id_rdata2;
    regfile #(.BYPASS_WB(1)) u_rf (
        .clk(clk), .rst(rst),
        .rs1(id_rs1), .rs2(id_rs2), .rd(memwb_rd),
        .wdata(wb_data), .we(memwb_regwrite),
        .rdata1(id_rdata1), .rdata2(id_rdata2)
    );

    //=========================================================
    // Hazard detection
    //=========================================================
    hazard_unit #(.STALL_ALL_RAW(FORWARDING == 0 ? 1 : 0)) u_hzd (
        .IDEX_rd       (idex_rd),
        .IDEX_mem_read (idex_mem_read),
        .IDEX_regwrite (idex_reg_write),
        .EXMEM_rd      (exmem_rd),
        .EXMEM_regwrite(exmem_reg_write),
        .IFID_rs1      (id_rs1),
        .IFID_rs2      (id_rs2),
        .IFID_rs1_used (id_rs1_used),
        .IFID_rs2_used (id_rs2_used),
        .stall         (stall)
    );

    //=========================================================
    // ID/EX
    //=========================================================
    reg [31:0] idex_rdata1, idex_rdata2, idex_imm, idex_pc, idex_pc4;
    reg [4:0]  idex_rs1, idex_rs2, idex_rd;
    reg [2:0]  idex_f3;
    reg [3:0]  idex_alu_ctrl;
    reg [1:0]  idex_result_src, idex_alu_src_a;
    reg        idex_alu_src_b, idex_reg_write, idex_mem_read, idex_mem_write;
    reg        idex_branch, idex_jump, idex_jalr, idex_valid, idex_illegal;

    wire idex_bubble = rst | flush | stall | frozen;

    always @(posedge clk) begin
        if (idex_bubble) begin
            idex_rdata1 <= 32'h0; idex_rdata2 <= 32'h0; idex_imm <= 32'h0;
            idex_pc     <= 32'h0; idex_pc4    <= 32'h0;
            idex_rs1    <= 5'd0;  idex_rs2    <= 5'd0;  idex_rd  <= 5'd0;
            idex_f3     <= 3'd0;  idex_alu_ctrl   <= `ALU_ADD;
            idex_result_src <= `RES_ALU;  idex_alu_src_a <= `SRCA_RS1;
            idex_alu_src_b  <= 1'b0; idex_reg_write <= 1'b0;
            idex_mem_read   <= 1'b0; idex_mem_write <= 1'b0;
            idex_branch     <= 1'b0; idex_jump      <= 1'b0;
            idex_jalr       <= 1'b0; idex_valid     <= 1'b0;
            idex_illegal    <= 1'b0;
        end else begin
            idex_rdata1 <= id_rdata1;  idex_rdata2 <= id_rdata2;
            idex_imm    <= id_imm;     idex_pc     <= ifid_pc;
            idex_pc4    <= ifid_pc4;
            idex_rs1    <= id_rs1;     idex_rs2    <= id_rs2;
            idex_rd     <= id_rd;      idex_f3     <= id_f3;
            idex_alu_ctrl   <= id_alu_ctrl;
            idex_result_src <= id_result_src;
            idex_alu_src_a  <= id_alu_src_a;
            idex_alu_src_b  <= id_alu_src_b;
            idex_reg_write  <= id_reg_write;
            idex_mem_read   <= id_mem_read;
            idex_mem_write  <= id_mem_write;
            idex_branch     <= id_branch;
            idex_jump       <= id_jump;
            idex_jalr       <= id_jalr;
            idex_valid      <= ifid_valid;
            idex_illegal    <= id_illegal;
        end
    end

    //=========================================================
    // EX - Execute, forwarding, branch resolution
    //=========================================================
    wire [1:0] fwd_a, fwd_b;
    forwarding_unit #(.ENABLE(FORWARDING)) u_fwd (
        .IDEX_rs1(idex_rs1), .IDEX_rs2(idex_rs2),
        .EXMEM_rd(exmem_rd), .EXMEM_regwrite(exmem_reg_write),
        .MEMWB_rd(memwb_rd), .MEMWB_regwrite(memwb_regwrite),
        .fwd_a(fwd_a), .fwd_b(fwd_b)
    );

    wire [31:0] fwd_val_a = (fwd_a == 2'b10) ? exmem_result :
                            (fwd_a == 2'b01) ? wb_data      : idex_rdata1;
    wire [31:0] fwd_val_b = (fwd_b == 2'b10) ? exmem_result :
                            (fwd_b == 2'b01) ? wb_data      : idex_rdata2;

    reg [31:0] ex_op_a;
    always @(*) begin
        case (idex_alu_src_a)
            `SRCA_PC  : ex_op_a = idex_pc;
            `SRCA_ZERO: ex_op_a = 32'h0;
            default   : ex_op_a = fwd_val_a;
        endcase
    end
    wire [31:0] ex_op_b = idex_alu_src_b ? idex_imm : fwd_val_b;

    wire [31:0] ex_result;
    alu u_alu(.a(ex_op_a), .b(ex_op_b), .alu_ctrl(idex_alu_ctrl),
              .result(ex_result));

    // Branch comparison uses the FORWARDED values, not the stale
    // register-file reads - otherwise a branch immediately after a
    // producing instruction would compare the wrong operands.
    wire ex_br_take;
    branch_unit u_br(.a(fwd_val_a), .b(fwd_val_b),
                     .funct3(idex_f3), .take(ex_br_take));

    wire ex_take_branch = idex_valid & idex_branch & ex_br_take;
    wire ex_take_jump   = idex_valid & idex_jump;

    assign flush       = ex_take_branch | ex_take_jump;
    assign redirect_pc = idex_jalr ? ((fwd_val_a + idex_imm) & ~32'h1)
                                   : (idex_pc + idex_imm);

    //=========================================================
    // EX/MEM
    //=========================================================
    reg [31:0] exmem_result, exmem_store_data, exmem_pc4;
    reg [4:0]  exmem_rd;
    reg [2:0]  exmem_f3;
    reg [1:0]  exmem_result_src;
    reg        exmem_reg_write, exmem_mem_read, exmem_mem_write;
    reg        exmem_valid, exmem_illegal;

    always @(posedge clk) begin
        if (rst) begin
            exmem_result <= 32'h0; exmem_store_data <= 32'h0;
            exmem_pc4    <= 32'h0; exmem_rd         <= 5'd0;
            exmem_f3     <= 3'd0;  exmem_result_src <= `RES_ALU;
            exmem_reg_write <= 1'b0; exmem_mem_read <= 1'b0;
            exmem_mem_write <= 1'b0; exmem_valid    <= 1'b0;
            exmem_illegal   <= 1'b0;
        end else begin
            exmem_result     <= ex_result;
            exmem_store_data <= fwd_val_b;   // forwarded store data
            exmem_pc4        <= idex_pc4;
            exmem_rd         <= idex_rd;
            exmem_f3         <= idex_f3;
            exmem_result_src <= idex_result_src;
            exmem_reg_write  <= idex_reg_write & idex_valid;
            exmem_mem_read   <= idex_mem_read  & idex_valid;
            exmem_mem_write  <= idex_mem_write & idex_valid;
            exmem_valid      <= idex_valid;
            exmem_illegal    <= idex_illegal & idex_valid;
        end
    end

    //=========================================================
    // MEM
    //=========================================================
    wire [31:0] st_wdata;
    wire [3:0]  st_wstrb;
    store_align u_sa(
        .rs2(exmem_store_data), .offset(exmem_result[1:0]),
        .funct3(exmem_f3), .wdata(st_wdata), .wstrb(st_wstrb)
    );

    wire [31:0] mem_word;
`ifdef EXT_MEM
    assign dmem_addr  = exmem_result;
    assign dmem_wdata = st_wdata;
    assign dmem_wstrb = st_wstrb;
    assign dmem_we    = exmem_mem_write;
    assign mem_word   = dmem_rdata;
`else
    dmem #(.HEXFILE(DMEM_HEX)) u_dmem (
        .clk(clk), .addr(exmem_result), .wdata(st_wdata),
        .wstrb(st_wstrb), .we(exmem_mem_write), .rdata(mem_word)
    );
`endif

    wire [31:0] mem_load_data;
    load_extend u_le(
        .word(mem_word), .offset(exmem_result[1:0]),
        .funct3(exmem_f3), .data(mem_load_data)
    );

    //=========================================================
    // MEM/WB
    //=========================================================
    reg [31:0] memwb_alu, memwb_mem, memwb_pc4;
    reg [4:0]  memwb_rd_r;
    reg [1:0]  memwb_result_src;
    reg        memwb_reg_write, memwb_valid;

    always @(posedge clk) begin
        if (rst) begin
            memwb_alu <= 32'h0; memwb_mem <= 32'h0; memwb_pc4 <= 32'h0;
            memwb_rd_r <= 5'd0; memwb_result_src <= `RES_ALU;
            memwb_reg_write <= 1'b0; memwb_valid <= 1'b0;
        end else begin
            memwb_alu        <= exmem_result;
            memwb_mem        <= mem_load_data;
            memwb_pc4        <= exmem_pc4;
            memwb_rd_r       <= exmem_rd;
            memwb_result_src <= exmem_result_src;
            memwb_reg_write  <= exmem_reg_write;
            memwb_valid      <= exmem_valid;
        end
    end

    assign memwb_rd       = memwb_rd_r;
    assign memwb_regwrite = memwb_reg_write;

    //=========================================================
    // WB
    //=========================================================
    assign wb_data = (memwb_result_src == `RES_MEM) ? memwb_mem :
                     (memwb_result_src == `RES_PC4) ? memwb_pc4 :
                                                      memwb_alu;

    //=========================================================
    // Trace taps
    //=========================================================
    assign dbg_pc           = idex_pc;
    assign dbg_instr        = ifid_instr;
    assign dbg_retire       = memwb_valid & ~rst;
    assign dbg_stall        = stall & ~rst;
    assign dbg_flush        = flush & ~rst;
    assign dbg_is_branch    = idex_branch & idex_valid;
    assign dbg_branch_taken = ex_take_branch;
    assign dbg_is_load      = idex_mem_read  & idex_valid;
    assign dbg_is_store     = idex_mem_write & idex_valid;
    assign dbg_is_jump      = idex_jump      & idex_valid;
    assign dbg_illegal      = idex_illegal   & idex_valid;

    assign dbg_halt    = halted_r;
    assign dbg_drained = ~idex_valid & ~exmem_valid & ~memwb_valid;

endmodule
