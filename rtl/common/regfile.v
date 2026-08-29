//=============================================================
// REGISTER FILE - 32 x 32-bit, x0 hardwired to zero
//
// Asynchronous read(no clock required for read), synchronous write(we write on clock edge), with write-through
// bypass so a WB in the same cycle is visible to the read port.
//=============================================================
// BYPASS_WB: forward the in-flight write to the read ports.
//   0 = off. Required for single-cycle and multicycle, where wdata
//       is combinationally derived from rdata and the bypass would
//       close a combinational loop through the ALU.
//   1 = on.  Safe (and needed) in the pipeline, where wdata comes
//       from the registered MEM/WB stage.

module regfile #(parameter BYPASS_WB = 0) (
    input  wire        clk,
    input  wire        rst,
    input  wire [4:0]  rs1,
    input  wire [4:0]  rs2,
    input  wire [4:0]  rd,
    input  wire [31:0] wdata,
    input  wire        we, //write enable
    output wire [31:0] rdata1,
    output wire [31:0] rdata2
);

    reg [31:0] regs [0:31];
    integer i;

    initial begin
        for (i = 0; i < 32; i = i + 1) regs[i] = 32'h0;
    end

    always @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < 32; i = i + 1) regs[i] <= 32'h0;
        end else if (we && rd != 5'd0) begin
            regs[rd] <= wdata;
        end
    end

    wire byp1 = (BYPASS_WB != 0) && we && (rd != 5'd0) && (rd == rs1);
    wire byp2 = (BYPASS_WB != 0) && we && (rd != 5'd0) && (rd == rs2);

    assign rdata1 = (rs1 == 5'd0) ? 32'h0 : byp1 ? wdata : regs[rs1];
    assign rdata2 = (rs2 == 5'd0) ? 32'h0 : byp2 ? wdata : regs[rs2];
endmodule
