//=============================================================
// ALU - shared by all three cores
//=============================================================
`include "rv32_defs.vh"  //Before compiling this file, insert the contents of rv32_defs.vh here.

module alu(
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire [3:0]  alu_ctrl,
    output reg  [31:0] result
);
    wire [4:0] shamt = b[4:0];

    always @(*) begin
        case (alu_ctrl)
	// ` means "substitute the macro named ALU_ADD here."
            `ALU_ADD  : result = a + b;
            `ALU_SUB  : result = a - b;
            `ALU_SLL  : result = a << shamt;
            `ALU_SLT  : result = ($signed(a) < $signed(b)) ? 32'd1 : 32'd0;
            `ALU_SLTU : result = (a < b)                   ? 32'd1 : 32'd0;
            `ALU_XOR  : result = a ^ b;
            `ALU_SRL  : result = a >> shamt;
            `ALU_SRA  : result = $signed(a) >>> shamt;
            `ALU_OR   : result = a | b;
            `ALU_AND  : result = a & b;
`ifdef NO_MUL  //If the macro NO_MUL has been defined, compile this version.
            // MUL replaced by a cheap XOR. Synthesis-only ablation for
            // isolating how much of the critical path is the multiplier
            // rather than the microarchitecture.
            //
            // DO NOT SIMULATE WITH THIS SET - matmul and fir would give
            // wrong answers.
            `ALU_MUL  : result = a ^ b;
`else
            `ALU_MUL  : result = a * b;
`endif
            `ALU_PASSB: result = b;
            default   : result = 32'd0;
        endcase
    end
endmodule
