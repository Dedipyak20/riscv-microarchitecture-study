//=============================================================
// MULTICYCLE RV32I+MUL CORE
//
// The state graph (IF -> ID -> EX -> MEM -> WB)
//
// Two bugs from the original are fixed here:
//
// Cycle counts per instruction class (this is where CPI > 1
// comes from, and it is entirely determined by the state graph):
//     R-type / ALU-imm / LUI / AUIPC   4   IF ID EX WB
//     load                             5   IF ID EX MEM WB
//     store                            4   IF ID EX MEM
//     branch                           3   IF ID EX
//     JAL / JALR                       3   IF ID EX
//
// Unified instruction+data memory, one port, as in the classic
// multicycle organisation - sharing the memory port is the whole
// reason this microarchitecture exists.
//=============================================================
`include "rv32_defs.vh"

module mc_core #(
    parameter MEM_HEX = ""
)(
    input  wire        clk,
    input  wire        rst,
`ifdef EXT_MEM
    output wire [31:0] mem_addr_o,
    output wire [31:0] mem_wdata_o,
    output wire [3:0]  mem_wstrb_o,
    output wire        mem_we_o,
    input  wire [31:0] mem_rdata_i,
`endif
    output wire [31:0] dbg_pc,
    output wire [31:0] dbg_instr,
    output wire [3:0]  dbg_state,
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
    // FSM state encoding
    //---------------------------------------------------------
    localparam S_IF     = 4'd0,
               S_ID     = 4'd1,
               S_EX_ALU = 4'd2,
               S_WB_ALU = 4'd3,
               S_EX_MEM = 4'd4,
               S_MEM_RD = 4'd5,
               S_WB_MEM = 4'd6,
               S_MEM_WR = 4'd7,
               S_EX_BR  = 4'd8,
               S_EX_JMP = 4'd9;

    reg [3:0] state, next_state;

    //---------------------------------------------------------
    // Architectural + temporary registers
    //---------------------------------------------------------
    reg [31:0] pc;        // next instruction address
    reg [31:0] pc_instr;  // address of the instruction in flight
    reg [31:0] ir;        // instruction register
    reg [31:0] mdr;       // memory data register
    reg [31:0] reg_a, reg_b;
    reg [31:0] alu_out;

    wire [6:0] opcode = ir[6:0];
    wire [2:0] f3     = ir[14:12];
    wire [4:0] rs1    = ir[19:15];
    wire [4:0] rs2    = ir[24:20];
    wire [4:0] rd     = ir[11:7];

    //---------------------------------------------------------
    // Shared decode (same module the other two cores use)
    //---------------------------------------------------------
    wire       c_reg_write, c_mem_read, c_mem_write;
    wire [1:0] c_result_src, c_alu_src_a;
    wire       c_alu_src_b;
    wire [3:0] c_alu_ctrl;
    wire [2:0] c_imm_sel;
    wire       c_branch, c_jump, c_jalr, c_illegal;

    control u_ctrl(
        .instr(ir), .reg_write(c_reg_write),
        .mem_read(c_mem_read), .mem_write(c_mem_write),
        .result_src(c_result_src), .alu_src_a(c_alu_src_a),
        .alu_src_b(c_alu_src_b), .alu_ctrl(c_alu_ctrl),
        .imm_sel(c_imm_sel), .branch(c_branch),
        .jump(c_jump), .jalr(c_jalr), .rs1_used(), .rs2_used(), .illegal(c_illegal)
    );

    wire [31:0] imm;
    imm_gen u_imm(.instr(ir), .imm_sel(c_imm_sel), .imm(imm));

    //---------------------------------------------------------
    // FSM: next-state logic
    //---------------------------------------------------------
    always @(*) begin
        case (state)
            S_IF: next_state = S_ID;
            S_ID: begin
                case (opcode)
                    `OP_LOAD  : next_state = S_EX_MEM;
                    `OP_STORE : next_state = S_EX_MEM;
                    `OP_BRANCH: next_state = S_EX_BR;
                    `OP_JAL   : next_state = S_EX_JMP;
                    `OP_JALR  : next_state = S_EX_JMP;
                    `OP_REG   : next_state = S_EX_ALU;
                    `OP_IMM   : next_state = S_EX_ALU;
                    `OP_LUI   : next_state = S_EX_ALU;
                    `OP_AUIPC : next_state = S_EX_ALU;
                    default   : next_state = S_IF;
                endcase
            end
            S_EX_ALU: next_state = S_WB_ALU;
            S_WB_ALU: next_state = S_IF;
            S_EX_MEM: next_state = (opcode == `OP_LOAD) ? S_MEM_RD : S_MEM_WR;
            S_MEM_RD: next_state = S_WB_MEM;
            S_WB_MEM: next_state = S_IF;
            S_MEM_WR: next_state = S_IF;
            S_EX_BR : next_state = S_IF;
            S_EX_JMP: next_state = S_IF;
            default : next_state = S_IF;
        endcase
    end

    always @(posedge clk) begin
        if (rst) state <= S_IF;
        else     state <= next_state;
    end

    //---------------------------------------------------------
    // ALU operand selection (state dependent)
    //---------------------------------------------------------
    reg [31:0] alu_a, alu_b;
    reg [3:0]  alu_op;

    always @(*) begin
        case (state)
            S_IF: begin                       // PC + 4
                alu_a  = pc;  alu_b = 32'd4;  alu_op = `ALU_ADD;
            end
            S_ID: begin                       // speculative branch/jal target
                alu_a  = pc_instr; alu_b = imm; alu_op = `ALU_ADD;
            end
            S_EX_MEM: begin                   // effective address
                alu_a  = reg_a; alu_b = imm;  alu_op = `ALU_ADD;
            end
            S_EX_JMP: begin                   // JALR target (JAL uses alu_out)
                alu_a  = reg_a; alu_b = imm;  alu_op = `ALU_ADD;
            end
            default: begin                    // EX_ALU / EX_BR
                case (c_alu_src_a)
                    `SRCA_PC  : alu_a = pc_instr;
                    `SRCA_ZERO: alu_a = 32'h0;
                    default   : alu_a = reg_a;
                endcase
                alu_b  = c_alu_src_b ? imm : reg_b;
                alu_op = c_alu_ctrl;
            end
        endcase
    end

    wire [31:0] alu_result;
    alu u_alu(.a(alu_a), .b(alu_b), .alu_ctrl(alu_op), .result(alu_result));

    wire br_take;
    branch_unit u_br(.a(reg_a), .b(reg_b), .funct3(f3), .take(br_take));

    //---------------------------------------------------------
    // Unified memory - address from PC in IF, from ALUOut in MEM
    //---------------------------------------------------------
    wire        ior_d    = (state == S_MEM_RD) || (state == S_MEM_WR);
    wire [31:0] mem_addr = ior_d ? alu_out : pc;
    wire        mem_we   = (state == S_MEM_WR);

    wire [31:0] st_wdata;
    wire [3:0]  st_wstrb;
    store_align u_sa(
        .rs2(reg_b), .offset(alu_out[1:0]), .funct3(f3),
        .wdata(st_wdata), .wstrb(st_wstrb)
    );

    wire [31:0] mem_rdata;
`ifdef EXT_MEM
    assign mem_addr_o  = mem_addr;
    assign mem_wdata_o = st_wdata;
    assign mem_wstrb_o = st_wstrb;
    assign mem_we_o    = mem_we;
    assign mem_rdata   = mem_rdata_i;
`else
    unified_mem #(.HEXFILE(MEM_HEX)) u_mem (
        .clk(clk), .addr(mem_addr), .wdata(st_wdata),
        .wstrb(st_wstrb), .we(mem_we), .rdata(mem_rdata)
    );
`endif

    wire [31:0] load_data;
    load_extend u_le(
        .word(mdr), .offset(alu_out[1:0]), .funct3(f3), .data(load_data)
    );

    //---------------------------------------------------------
    // Write-back
    //---------------------------------------------------------
    wire wb_alu = (state == S_WB_ALU);
    wire wb_mem = (state == S_WB_MEM);
    wire wb_jmp = (state == S_EX_JMP);

    wire        reg_we = (wb_alu | wb_mem | wb_jmp) & c_reg_write;
    wire [31:0] wb_data = wb_mem ? load_data :
                          wb_jmp ? pc        :   // pc already holds pc_instr+4
                                   alu_out;

    wire [31:0] rdata1, rdata2;
    regfile #(.BYPASS_WB(0)) u_rf (
        .clk(clk), .rst(rst),
        .rs1(rs1), .rs2(rs2), .rd(rd),
        .wdata(wb_data), .we(reg_we),
        .rdata1(rdata1), .rdata2(rdata2)
    );

    //---------------------------------------------------------
    // Sequential datapath registers
    //---------------------------------------------------------
    wire        take_branch = (state == S_EX_BR)  && br_take;
    wire        take_jump   = (state == S_EX_JMP);
    wire [31:0] jump_target = c_jalr ? (alu_result & ~32'h1) : alu_out;

    always @(posedge clk) begin
        if (rst) begin
            pc <= 32'h0;  pc_instr <= 32'h0;  ir  <= 32'h00000013;
            mdr <= 32'h0; reg_a <= 32'h0; reg_b <= 32'h0; alu_out <= 32'h0;
        end else begin
            case (state)
                S_IF: begin
                    // IR loads DIRECTLY from memory, not via MDR.
                    ir       <= mem_rdata;
                    pc_instr <= pc;
                    pc       <= alu_result;   // PC + 4
                end
                S_ID: begin
                    reg_a   <= rdata1;
                    reg_b   <= rdata2;
                    alu_out <= alu_result;    // branch / JAL target
                end
                S_EX_ALU: alu_out <= alu_result;
                S_EX_MEM: alu_out <= alu_result;
                S_MEM_RD: mdr     <= mem_rdata;
                default: ;
            endcase

            if (take_branch) pc <= alu_out;
            if (take_jump)   pc <= jump_target;
        end
    end

    //---------------------------------------------------------
    // Trace taps
    //---------------------------------------------------------
    assign dbg_pc           = pc_instr;
    assign dbg_instr        = ir;
    assign dbg_state        = state;
    assign dbg_retire       = (next_state == S_IF) && !rst;
    assign dbg_is_branch    = c_branch;
    assign dbg_branch_taken = take_branch;
    assign dbg_is_load      = c_mem_read;
    assign dbg_is_store     = c_mem_write;
    assign dbg_is_jump      = c_jump;
    assign dbg_illegal      = c_illegal;
    assign dbg_halt         = (state == S_IF) && (mem_rdata == 32'h0000006F);

endmodule
