//=============================================================
// BRANCH COMPARATOR
//=============================================================
`include "rv32_defs.vh"

module branch_unit(
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire [2:0]  funct3,
    output reg         take
);
    always @(*) begin
        case (funct3)
            `F3_BEQ : take = (a == b);
            `F3_BNE : take = (a != b);
            `F3_BLT : take = ($signed(a) <  $signed(b));
            `F3_BGE : take = ($signed(a) >= $signed(b));
            `F3_BLTU: take = (a <  b);
            `F3_BGEU: take = (a >= b);
            default : take = 1'b0;
        endcase
    end
endmodule
