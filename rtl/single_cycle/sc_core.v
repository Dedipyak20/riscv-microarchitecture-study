//=============================================================
// SINGLE-CYCLE RV32I+MUL CORE
//
// Every instruction completes in one clock. CPI is therefore
// exactly 1.00 by construction - the interesting number for
// this core is Fmax, because the critical path runs through
// imem -> regfile -> ALU -> dmem -> writeback mux in a single
// combinational sweep.
//
// Retires exactly one instruction per cycle, so:
//   instret = cycles   ->  CPI = 1.000
//=============================================================
`include "rv32_defs.vh"

module sc_core #(
    parameter IMEM_HEX = "",
    parameter DMEM_HEX = ""
)(
    input  wire        clk,
    input  wire        rst,
`ifdef EXT_MEM
    // Memory lifted to top-level ports for synthesis. On-chip RAM is
    // not part of the microarchitecture under comparison, and leaving
    // it inside lets synthesis constant-fold the whole core away.
    output wire [31:0] imem_addr,
    input  wire [31:0] imem_rdata,
    output wire [31:0] dmem_addr,
    output wire [31:0] dmem_wdata,
    output wire [3:0]  dmem_wstrb,
    output wire        dmem_we,
    input  wire [31:0] dmem_rdata,
`endif
    // ---- performance / trace taps ----
    output wire [31:0] dbg_pc,
    output wire [31:0] dbg_instr,
    output wire        dbg_retire,
    output wire        dbg_is_branch,
    output wire        dbg_branch_taken,
    output wire        dbg_is_load,
    output wire        dbg_is_store,
    output wire        dbg_is_jump,
    output wire        dbg_illegal,
    output wire        dbg_halt
);

    //---------------------------------------------------------
    // Program counter
    //---------------------------------------------------------
    reg  [31:0] pc;
    wire [31:0] pc_plus4 = pc + 32'd4;
    wire [31:0] pc_next;

    always @(posedge clk) begin
        if (rst) pc <= 32'h0;
        else     pc <= pc_next;
    end

    //---------------------------------------------------------
    // Fetch
    //---------------------------------------------------------
    wire [31:0] instr;
`ifdef EXT_MEM
    assign imem_addr = pc;
    assign instr     = imem_rdata;
`else
    imem #(.HEXFILE(IMEM_HEX)) u_imem (.addr(pc), .instr(instr));
`endif

    wire [4:0] rs1 = instr[19:15];
    wire [4:0] rs2 = instr[24:20];
    wire [4:0] rd  = instr[11:7];
    wire [2:0] f3  = instr[14:12];

    //---------------------------------------------------------
    // Decode / control
    //---------------------------------------------------------
    wire       reg_write, mem_read, mem_write;
    wire [1:0] result_src, alu_src_a;
    wire       alu_src_b;
    wire [3:0] alu_ctrl;
    wire [2:0] imm_sel;
    wire       branch, jump, jalr, illegal;

    control u_ctrl(
        .instr(instr), .reg_write(reg_write),
        .mem_read(mem_read), .mem_write(mem_write),
        .result_src(result_src), .alu_src_a(alu_src_a),
        .alu_src_b(alu_src_b), .alu_ctrl(alu_ctrl),
        .imm_sel(imm_sel), .branch(branch),
        .jump(jump), .jalr(jalr), .rs1_used(), .rs2_used(), .illegal(illegal)
    );

    wire [31:0] imm;
    imm_gen u_imm(.instr(instr), .imm_sel(imm_sel), .imm(imm));

    //---------------------------------------------------------
    // Register file
    //---------------------------------------------------------
    wire [31:0] rdata1, rdata2, wb_data;
    regfile u_rf(
        .clk(clk), .rst(rst),
        .rs1(rs1), .rs2(rs2), .rd(rd),
        .wdata(wb_data), .we(reg_write),
        .rdata1(rdata1), .rdata2(rdata2)
    );

    //---------------------------------------------------------
    // Execute
    //---------------------------------------------------------
    reg [31:0] op_a;
    always @(*) begin
        case (alu_src_a)
            `SRCA_RS1 : op_a = rdata1;
            `SRCA_PC  : op_a = pc;
            `SRCA_ZERO: op_a = 32'h0;
            default   : op_a = rdata1;
        endcase
    end
    wire [31:0] op_b = alu_src_b ? imm : rdata2;

    wire [31:0] alu_result;
    alu u_alu(.a(op_a), .b(op_b), .alu_ctrl(alu_ctrl), .result(alu_result));

    wire br_take;
    branch_unit u_br(.a(rdata1), .b(rdata2), .funct3(f3), .take(br_take));

    //---------------------------------------------------------
    // Next-PC selection
    //---------------------------------------------------------
    wire        do_branch  = branch & br_take;
    wire [31:0] br_target  = pc + imm;
    wire [31:0] jalr_target= (rdata1 + imm) & ~32'h1;

    assign pc_next = jalr      ? jalr_target :
                     jump      ? (pc + imm)  :
                     do_branch ? br_target   :
                                 pc_plus4;

    //---------------------------------------------------------
    // Memory
    //---------------------------------------------------------
    wire [31:0] st_wdata;
    wire [3:0]  st_wstrb;
    store_align u_sa(
        .rs2(rdata2), .offset(alu_result[1:0]), .funct3(f3),
        .wdata(st_wdata), .wstrb(st_wstrb)
    );

    wire [31:0] mem_word;
`ifdef EXT_MEM
    assign dmem_addr  = alu_result;
    assign dmem_wdata = st_wdata;
    assign dmem_wstrb = st_wstrb;
    assign dmem_we    = mem_write;
    assign mem_word   = dmem_rdata;
`else
    dmem #(.HEXFILE(DMEM_HEX)) u_dmem (
        .clk(clk), .addr(alu_result), .wdata(st_wdata),
        .wstrb(st_wstrb), .we(mem_write), .rdata(mem_word)
    );
`endif

    wire [31:0] load_data;
    load_extend u_le(
        .word(mem_word), .offset(alu_result[1:0]),
        .funct3(f3), .data(load_data)
    );

    //---------------------------------------------------------
    // Write-back
    //---------------------------------------------------------
    assign wb_data = (result_src == `RES_MEM) ? load_data :
                     (result_src == `RES_PC4) ? pc_plus4  :
                                                alu_result;

    //---------------------------------------------------------
    // Trace taps
    //---------------------------------------------------------
    assign dbg_pc            = pc;
    assign dbg_instr         = instr;
    assign dbg_retire        = ~rst;          // 1 IPC by construction
    assign dbg_is_branch     = branch;
    assign dbg_branch_taken  = do_branch;
    assign dbg_is_load       = mem_read;
    assign dbg_is_store      = mem_write;
    assign dbg_is_jump       = jump;
    assign dbg_illegal       = illegal;
    assign dbg_halt          = (instr == 32'h0000006F);

endmodule
