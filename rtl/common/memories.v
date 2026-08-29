//=============================================================
// MEMORIES
//
// imem  - combinational-read instruction ROM (single-cycle, pipeline)
// dmem  - byte-enabled data RAM, sync write / comb read
// unified_mem - single port, used by the multicycle core
//
// All three load from the same $readmemh image, so the exact
// same binary runs on all three cores. Rewritten from your
// multicycle instruction_memory.v, which wrote to the array
// inside always @(*) and inferred latches - that would have
// wrecked the Fmax numbers.
//=============================================================
`include "rv32_defs.vh"

module imem #(parameter HEXFILE = "") (
    input  wire [31:0] addr,
    output wire [31:0] instr
);
    reg [31:0] mem [0:`IMEM_WORDS-1];
    integer i;
    initial begin
        for (i = 0; i < `IMEM_WORDS; i = i + 1) mem[i] = 32'h00000013; // NOP
        if (HEXFILE != "") $readmemh(HEXFILE, mem);
    end
    assign instr = mem[addr[31:2] & (`IMEM_WORDS-1)];
endmodule

module dmem #(parameter HEXFILE = "") (
    input  wire        clk,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    input  wire        we,
    output wire [31:0] rdata
);
    reg [31:0] mem [0:`DMEM_WORDS-1];
    wire [31:0] widx = addr[31:2] & (`DMEM_WORDS-1);
    integer i;
    initial begin
        for (i = 0; i < `DMEM_WORDS; i = i + 1) mem[i] = 32'h0;
        if (HEXFILE != "") $readmemh(HEXFILE, mem);
    end

    always @(posedge clk) begin
        if (we) begin
            if (wstrb[0]) mem[widx][7:0]   <= wdata[7:0];
            if (wstrb[1]) mem[widx][15:8]  <= wdata[15:8];
            if (wstrb[2]) mem[widx][23:16] <= wdata[23:16];
            if (wstrb[3]) mem[widx][31:24] <= wdata[31:24];
        end
    end

    assign rdata = mem[widx];
endmodule

//-------------------------------------------------------------
// Unified memory for the multicycle core. Holding instructions
// and data in one array with one port is the whole reason the
// multicycle organisation exists, so this is kept authentic.
//-------------------------------------------------------------
module unified_mem #(parameter HEXFILE = "") (
    input  wire        clk,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    input  wire        we,
    output wire [31:0] rdata
);
    reg [31:0] mem [0:`IMEM_WORDS-1];
    wire [31:0] widx = addr[31:2] & (`IMEM_WORDS-1);
    integer i;
    initial begin
        for (i = 0; i < `IMEM_WORDS; i = i + 1) mem[i] = 32'h00000013;
        if (HEXFILE != "") $readmemh(HEXFILE, mem);
    end

    always @(posedge clk) begin
        if (we) begin
            if (wstrb[0]) mem[widx][7:0]   <= wdata[7:0];
            if (wstrb[1]) mem[widx][15:8]  <= wdata[15:8];
            if (wstrb[2]) mem[widx][23:16] <= wdata[23:16];
            if (wstrb[3]) mem[widx][31:24] <= wdata[31:24];
        end
    end

    assign rdata = mem[widx];
endmodule
