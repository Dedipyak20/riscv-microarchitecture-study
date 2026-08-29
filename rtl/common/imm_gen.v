//=============================================================
// IMMEDIATE GENERATOR
//
// Immediates are split across non-contiguous instruction bits so that every format
// drives the same physical wires - cheaper sign-extend hardware
// at the cost of an ugly-looking encoding.
//
//   I : imm[11:0]  = instr[31:20]
//   S : imm[11:5]  = instr[31:25], imm[4:0] = instr[11:7]
//   B : imm[12]    = instr[31],  imm[10:5] = instr[30:25],
//       imm[4:1]   = instr[11:8], imm[11]  = instr[7], imm[0]=0
//   U : imm[31:12] = instr[31:12], low 12 bits zero
//   J : imm[20]    = instr[31],  imm[10:1] = instr[30:21],
//       imm[11]    = instr[20], imm[19:12] = instr[19:12], imm[0]=0
//=============================================================
`include "rv32_defs.vh"

module imm_gen(
    input  wire [31:0] instr,
    input  wire [2:0]  imm_sel,
    output reg  [31:0] imm
);
    always @(*) begin
        case (imm_sel)
            `IMM_I: imm = {{20{instr[31]}}, instr[31:20]};
            `IMM_S: imm = {{20{instr[31]}}, instr[31:25], instr[11:7]};
            `IMM_B: imm = {{19{instr[31]}}, instr[31], instr[7],
                           instr[30:25], instr[11:8], 1'b0};
            `IMM_U: imm = {instr[31:12], 12'h0};
            `IMM_J: imm = {{11{instr[31]}}, instr[31], instr[19:12],
                           instr[20], instr[30:21], 1'b0};
            default: imm = 32'h0;
        endcase
    end
endmodule
