//=============================================================
// CONTROL / DECODE UNIT  (combinational)
//
// One decoder shared by the single-cycle and pipelined cores.
// The multicycle core reuses the alu_ctrl and imm_sel outputs
// but drives its datapath enables from its own FSM instead.
//
// This is what guarantees all three cores speak the same ISA:
// there is exactly one place where an opcode becomes meaning.
//=============================================================
`include "rv32_defs.vh"

module control(
    input  wire [31:0] instr,
    output reg         reg_write,
    output reg         mem_read,
    output reg         mem_write,
    output reg  [1:0]  result_src,
    output reg  [1:0]  alu_src_a,
    output reg         alu_src_b,
    output reg  [3:0]  alu_ctrl,
    output reg  [2:0]  imm_sel,
    output reg         branch,
    output reg         jump,
    output reg         jalr,
    output reg         rs1_used,
    output reg         rs2_used,
    output reg         illegal
);
    wire [6:0] opcode = instr[6:0];
    wire [2:0] funct3 = instr[14:12];
    wire [6:0] funct7 = instr[31:25];

    always @(*) begin
        reg_write  = 1'b0;
        mem_read   = 1'b0;
        mem_write  = 1'b0;
        result_src = `RES_ALU;
        alu_src_a  = `SRCA_RS1;
        alu_src_b  = 1'b0;
        alu_ctrl   = `ALU_ADD;
        imm_sel    = `IMM_I;
        branch     = 1'b0;
        jump       = 1'b0;
        jalr       = 1'b0;
        illegal    = 1'b0;

        // Which source registers this instruction actually reads.
        // The hazard unit needs this: stalling on a register the
        // consumer never reads is a false stall, and your original
        // hazard_unit.v had exactly that bug.
        rs1_used = (opcode == `OP_REG)  || (opcode == `OP_IMM)  ||
                   (opcode == `OP_LOAD) || (opcode == `OP_STORE)||
                   (opcode == `OP_BRANCH)|| (opcode == `OP_JALR);
        rs2_used = (opcode == `OP_REG)  || (opcode == `OP_STORE)||
                   (opcode == `OP_BRANCH);

        case (opcode)
            `OP_LUI: begin
                reg_write = 1'b1;
                alu_src_a = `SRCA_ZERO;
                alu_src_b = 1'b1;
                alu_ctrl  = `ALU_PASSB;
                imm_sel   = `IMM_U;
            end

            `OP_AUIPC: begin
                reg_write = 1'b1;
                alu_src_a = `SRCA_PC;
                alu_src_b = 1'b1;
                alu_ctrl  = `ALU_ADD;
                imm_sel   = `IMM_U;
            end

            `OP_JAL: begin
                reg_write  = 1'b1;
                result_src = `RES_PC4;
                alu_src_a  = `SRCA_PC;
                alu_src_b  = 1'b1;
                alu_ctrl   = `ALU_ADD;
                imm_sel    = `IMM_J;
                jump       = 1'b1;
            end

            `OP_JALR: begin
                reg_write  = 1'b1;
                result_src = `RES_PC4;
                alu_src_a  = `SRCA_RS1;
                alu_src_b  = 1'b1;
                alu_ctrl   = `ALU_ADD;
                imm_sel    = `IMM_I;
                jump       = 1'b1;
                jalr       = 1'b1;
            end

            `OP_BRANCH: begin
                alu_src_b = 1'b0;
                alu_ctrl  = `ALU_SUB;
                imm_sel   = `IMM_B;
                branch    = 1'b1;
            end

            `OP_LOAD: begin
                reg_write  = 1'b1;
                mem_read   = 1'b1;
                result_src = `RES_MEM;
                alu_src_b  = 1'b1;
                alu_ctrl   = `ALU_ADD;
                imm_sel    = `IMM_I;
            end

            `OP_STORE: begin
                mem_write = 1'b1;
                alu_src_b = 1'b1;
                alu_ctrl  = `ALU_ADD;
                imm_sel   = `IMM_S;
            end

            `OP_IMM: begin
                reg_write = 1'b1;
                alu_src_b = 1'b1;
                imm_sel   = `IMM_I;
                case (funct3)
                    3'b000: alu_ctrl = `ALU_ADD;   // ADDI
                    3'b010: alu_ctrl = `ALU_SLT;   // SLTI
                    3'b011: alu_ctrl = `ALU_SLTU;  // SLTIU
                    3'b100: alu_ctrl = `ALU_XOR;   // XORI
                    3'b110: alu_ctrl = `ALU_OR;    // ORI
                    3'b111: alu_ctrl = `ALU_AND;   // ANDI
                    3'b001: alu_ctrl = `ALU_SLL;   // SLLI
                    3'b101: alu_ctrl = funct7[5] ? `ALU_SRA : `ALU_SRL;
                    default: alu_ctrl = `ALU_ADD;
                endcase
            end

            `OP_REG: begin
                reg_write = 1'b1;
                alu_src_b = 1'b0;
                if (funct7 == 7'b0000001) begin
                    // M-extension: only MUL is implemented
                    case (funct3)
                        3'b000:  alu_ctrl = `ALU_MUL;
                        default: begin alu_ctrl = `ALU_ADD; illegal = 1'b1; end
                    endcase
                end else begin
                    case (funct3)
                        3'b000: alu_ctrl = funct7[5] ? `ALU_SUB : `ALU_ADD;
                        3'b001: alu_ctrl = `ALU_SLL;
                        3'b010: alu_ctrl = `ALU_SLT;
                        3'b011: alu_ctrl = `ALU_SLTU;
                        3'b100: alu_ctrl = `ALU_XOR;
                        3'b101: alu_ctrl = funct7[5] ? `ALU_SRA : `ALU_SRL;
                        3'b110: alu_ctrl = `ALU_OR;
                        3'b111: alu_ctrl = `ALU_AND;
                        default: alu_ctrl = `ALU_ADD;
                    endcase
                end
            end

            default: illegal = 1'b1;
        endcase
    end
endmodule
