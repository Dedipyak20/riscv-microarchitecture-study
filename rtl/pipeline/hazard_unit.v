//=============================================================
// HAZARD DETECTION UNIT - load-use interlock
//
// STALL_ALL_RAW = 1 turns this into a stall-on-every-dependency
// interlock, which is what the pipeline needs when forwarding is
// disabled for the sweep.
//=============================================================
module hazard_unit #(parameter STALL_ALL_RAW = 0) (
    input  wire [4:0] IDEX_rd,
    input  wire       IDEX_mem_read,
    input  wire       IDEX_regwrite,
    input  wire [4:0] EXMEM_rd,
    input  wire       EXMEM_regwrite,
    input  wire [4:0] IFID_rs1,
    input  wire [4:0] IFID_rs2,
    input  wire       IFID_rs1_used,
    input  wire       IFID_rs2_used,
    output wire       stall
);
    wire hit_idex = (IDEX_rd != 5'd0) &&
                    ((IFID_rs1_used && (IDEX_rd == IFID_rs1)) ||
                     (IFID_rs2_used && (IDEX_rd == IFID_rs2)));

    wire hit_exmem = (EXMEM_rd != 5'd0) &&
                     ((IFID_rs1_used && (EXMEM_rd == IFID_rs1)) ||
                      (IFID_rs2_used && (EXMEM_rd == IFID_rs2)));

    assign stall = (STALL_ALL_RAW != 0)
                 ? ((IDEX_regwrite  && hit_idex) ||
                    (EXMEM_regwrite && hit_exmem))
                 :  (IDEX_mem_read  && hit_idex);
endmodule
