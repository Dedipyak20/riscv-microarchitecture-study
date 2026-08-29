//=============================================================
// rv32_defs.vh - RV32I + MUL shared definitions
//
// Included by all three cores so the ISA is provably identical.
// Verilog-2001. Compatible with Vivado xsim and Icarus.
//=============================================================
`ifndef RV32_DEFS_VH
`define RV32_DEFS_VH

// ---------- Opcodes (instr[6:0]) ----------
`define OP_LUI      7'b0110111
`define OP_AUIPC    7'b0010111
`define OP_JAL      7'b1101111
`define OP_JALR     7'b1100111
`define OP_BRANCH   7'b1100011
`define OP_LOAD     7'b0000011
`define OP_STORE    7'b0100011
`define OP_IMM      7'b0010011
`define OP_REG      7'b0110011

// ---------- ALU control encoding ----------
`define ALU_ADD     4'd0
`define ALU_SUB     4'd1
`define ALU_SLL     4'd2
`define ALU_SLT     4'd3
`define ALU_SLTU    4'd4
`define ALU_XOR     4'd5
`define ALU_SRL     4'd6
`define ALU_SRA     4'd7
`define ALU_OR      4'd8
`define ALU_AND     4'd9
`define ALU_MUL     4'd10
`define ALU_PASSB   4'd11   // LUI: result = operand B

// ---------- Immediate format select ----------
`define IMM_I       3'd0
`define IMM_S       3'd1
`define IMM_B       3'd2
`define IMM_U       3'd3
`define IMM_J       3'd4

// ---------- ALU operand A source ----------
`define SRCA_RS1    2'd0
`define SRCA_PC     2'd1
`define SRCA_ZERO   2'd2

// ---------- Writeback result source ----------
`define RES_ALU     2'd0
`define RES_MEM     2'd1
`define RES_PC4     2'd2

// ---------- funct3 for BRANCH ----------
`define F3_BEQ      3'b000
`define F3_BNE      3'b001
`define F3_BLT      3'b100
`define F3_BGE      3'b101
`define F3_BLTU     3'b110
`define F3_BGEU     3'b111

// ---------- funct3 for LOAD/STORE width ----------
`define F3_B        3'b000
`define F3_H        3'b001
`define F3_W        3'b010
`define F3_BU       3'b100
`define F3_HU       3'b101

// ---------- Memory sizing (words) ----------
// Guarded so synthesis can shrink them from the command line:
//   synth_design -verilog_define IMEM_WORDS=256 ...
// This matters. With 1024-word combinational-read memories, Vivado
// infers ~32 Kbit of distributed LUTRAM whose output mux dominates
// the critical path in ALL THREE cores - which would mask exactly
// the microarchitectural differences the comparison is about.
`ifndef IMEM_WORDS
`define IMEM_WORDS  1024
`endif
`ifndef DMEM_WORDS
`define DMEM_WORDS  1024
`endif

`endif
