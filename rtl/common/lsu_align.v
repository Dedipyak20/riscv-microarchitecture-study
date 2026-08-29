//=============================================================
// LOAD/STORE ALIGNMENT
//
// Converts between the 32-bit memory word and the byte /
// halfword / word views required by LB LH LW LBU LHU SB SH SW.
// Shared so all three cores handle sub-word access identically.
//=============================================================
`include "rv32_defs.vh"

module load_extend(
    input  wire [31:0] word,      // raw word from memory
    input  wire [1:0]  offset,    // address[1:0]
    input  wire [2:0]  funct3,
    output reg  [31:0] data
);
    reg [7:0]  b;
    reg [15:0] h;
    always @(*) begin
        case (offset)
            2'd0: b = word[7:0];
            2'd1: b = word[15:8];
            2'd2: b = word[23:16];
            2'd3: b = word[31:24];
        endcase
        h = offset[1] ? word[31:16] : word[15:0];

        case (funct3)
            `F3_B : data = {{24{b[7]}},  b};
            `F3_H : data = {{16{h[15]}}, h};
            `F3_W : data = word;
            `F3_BU: data = {24'b0, b};
            `F3_HU: data = {16'b0, h};
            default: data = word;
        endcase
    end
endmodule

module store_align(
    input  wire [31:0] rs2,
    input  wire [1:0]  offset,
    input  wire [2:0]  funct3,
    output reg  [31:0] wdata,
    output reg  [3:0]  wstrb
);
    always @(*) begin
        case (funct3)
            `F3_B: begin
                wdata = {4{rs2[7:0]}};
                wstrb = 4'b0001 << offset;
            end
            `F3_H: begin
                wdata = {2{rs2[15:0]}};
                wstrb = offset[1] ? 4'b1100 : 4'b0011;
            end
            default: begin
                wdata = rs2;
                wstrb = 4'b1111;
            end
        endcase
    end
endmodule
