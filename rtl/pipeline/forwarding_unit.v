//=============================================================
// FORWARDING UNIT
//
//   ENABLE = 1 : full EX/MEM and MEM/WB forwarding
//   ENABLE = 0 : forwarding removed. The hazard unit is then
//                built with STALL_ALL_RAW=1 and interlocks on
//                every RAW dependency instead. This pair of
//                parameters is the "what did forwarding buy"
//                experiment.
//
// Encoding:  00 = register file   10 = EX/MEM   01 = MEM/WB
//=============================================================
module forwarding_unit #(parameter ENABLE = 1) (
    input  wire [4:0] IDEX_rs1,
    input  wire [4:0] IDEX_rs2,
    input  wire [4:0] EXMEM_rd,
    input  wire       EXMEM_regwrite,
    input  wire [4:0] MEMWB_rd,
    input  wire       MEMWB_regwrite,
    output wire [1:0] fwd_a,
    output wire [1:0] fwd_b
);
    wire ex_a = EXMEM_regwrite && (EXMEM_rd != 5'd0) && (EXMEM_rd == IDEX_rs1);
    wire ex_b = EXMEM_regwrite && (EXMEM_rd != 5'd0) && (EXMEM_rd == IDEX_rs2);
    wire wb_a = MEMWB_regwrite && (MEMWB_rd != 5'd0) && (MEMWB_rd == IDEX_rs1);
    wire wb_b = MEMWB_regwrite && (MEMWB_rd != 5'd0) && (MEMWB_rd == IDEX_rs2);

    // Continuous assignment, not always @(*). With ENABLE=0 an always
    // block would have no signals on any right-hand side, so its inferred
    // sensitivity list is empty, it never triggers, and the outputs sit
    // at X forever. Continuous assigns have no such failure mode.
    assign fwd_a = (ENABLE == 0) ? 2'b00 :
                   ex_a          ? 2'b10 :   // EX/MEM wins: newer value
                   wb_a          ? 2'b01 : 2'b00;

    assign fwd_b = (ENABLE == 0) ? 2'b00 :
                   ex_b          ? 2'b10 :
                   wb_b          ? 2'b01 : 2'b00;
endmodule
