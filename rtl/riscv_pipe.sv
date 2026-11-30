`timescale 1ns/1ps

// step1: pipeline registers only. No forwadrding , stalls or flushes yet,
//so programs must not use a result in the next 2 instructions,and must not branch

module riscv_pipe (
    input logic clk,
    input logic rst_n,
    output logic [31:0] imem_addr,      // address of the instruction to fetch
    input logic [31:0] imem_rdata,      // instruction frm instruction memory
    output logic [31:0] dmem_addr,      // data memory address
    output logic [31:0] dmem_wdata,     // data to store
    input logic [31:0] dmem_rdata,      // data loaded from memory
    output logic dmem_we,               // 1 = store
    output logic [3:0] dmem_be,         // byte enables
    output logic halt                   // 1 = ecall reached the WB stage
);

localparam NOP = 32'h00000013;      // addi x0, x0, 0: 0: an instruction that does nothing

// Signals, grouped by stage. Prefix = which stage or tray it bellongs to:
// id_ = decode stage    ifid_ = IF / ID tray
// ex_ = execute stage   idex_ = ID / EX tray
// mem_ = memory stage   exmem_ = EX/ MEM tray
//                       memwb_ = MEM/WB tray

logic [31:0] pc;             // address of the instruction being fetch
logic stop_fetch;            // 1 = ecall seen,stop fetching new instructions

// IF/ ID tray
logic [31:0] ifid_pc, ifid_instr;

// ID stage outputs
logic [31:0] id_rs1_data, id_rs2_data, id_imm;
logic        id_reg_write, id_alu_b_sel, id_mem_read, id_mem_write;
logic        id_branch, id_jal, id_jalr, id_halt;
logic [2:0]  id_imm_sel;
logic [1:0]  id_alu_a_sel, id_wb_sel;
logic [3:0]  id_alu_ctrl;

// ID/EX tray
logic [31:0] idex_pc, idex_rs1_data, idex_rs2_data, idex_imm;
logic [4:0] idex_rd;
logic [2:0] idex_funct3;
logic       idex_reg_write, idex_alu_b_sel, idex_mem_write;
logic       idex_branch, idex_jal, idex_jalr, idex_halt;
logic [1:0] idex_alu_a_sel, idex_wb_sel;
logic [3:0] idex_alu_ctrl;

// EX stage
logic [31:0] ex_alu_a, ex_alu_b, ex_alu_result;

// EX/MEM tray
logic [31:0] exmem_alu_result, exmem_rs2_data, exmem_pc_plus4;
logic [4:0] exmem_rd;
logic [2:0] exmem_funct3;
logic       exmem_reg_write, exmem_mem_write, exmem_halt;
logic [1:0] exmem_wb_sel;

// MEM stage
logic [31:0] mem_load_data;

// MEM/WB tray
logic [31:0] memwb_alu_result, memwb_load_data, memwb_pc_plus4;
logic [4:0]  memwb_rd;
logic        memwb_reg_write, memwb_halt;
logic [1:0] memwb_wb_sel;

// WB stage
logic [31:0] wb_data;

// stage 1: IF (fetch)
assign imem_addr = pc;      // ask memory for the instruction at PC

always_ff @(posedge clk) begin
    if (!rst_n) begin
        pc <= 32'd0;            // start at address 0
        stop_fetch <= 1'b0;
        ifid_pc <= 32'd0;
        ifid_instr <= NOP;      // tray starts empty ( a bubble)
    end else begin
        if (id_halt) 
            stop_fetch <= 1'b1;        // ecall in decode:stop fetching
        if (id_halt || stop_fetch) begin
            ifid_instr <= NOP;          // after ecall, feed only bubbles
        end else begin
            pc <= pc + 32'd4;           // next instruction
            ifid_pc <= pc;              // pass this instruction to the IF/ID tray
            ifid_instr <= imem_rdata;
        end
    end
end

// stage 2: ID (decode)

control u_control (
        .instr(ifid_instr),
        .reg_write(id_reg_write), .imm_sel(id_imm_sel),
        .alu_a_sel(id_alu_a_sel), .alu_b_sel(id_alu_b_sel), .alu_ctrl(id_alu_ctrl),
        .mem_read(id_mem_read),   .mem_write(id_mem_write), .wb_sel(id_wb_sel),
        .branch(id_branch), .jal(id_jal), .jalr(id_jalr), .halt(id_halt)
    );

 regfile #(.BYPASS(1)) u_regfile (           // bypass ON: WB writes and ID reads in the same cycle
        .clk(clk), .rst_n(rst_n),
        .we(memwb_reg_write),                   // the WRITE comes from the WB stage
        .rs1(ifid_instr[19:15]),                // the READS come from the ID stage
        .rs2(ifid_instr[24:20]),
        .rd(memwb_rd),                          // rd of the instruction in WB
        .rd_data(wb_data),
        .rs1_data(id_rs1_data), .rs2_data(id_rs2_data)
    );

imm_gen u_imm_gen (
        .instr(ifid_instr), .imm_sel(id_imm_sel), .imm(id_imm)
    );

// ID / EX tray: carry the values AND the control signals to the next stage
always_ff @(posedge clk) begin
    idex_pc  <= ifid_pc;
    idex_rs1_data <= id_rs1_data;
    idex_rs2_data <= id_rs2_data;
    idex_imm <= id_imm;
    idex_rd <= ifid_instr[11:7];
    idex_funct3 <= ifid_instr[14:12];
    idex_alu_a_sel <= id_alu_a_sel;
    idex_alu_b_sel <= id_alu_b_sel;
    idex_alu_ctrl <= id_alu_ctrl;
    idex_wb_sel <= id_wb_sel;

if (!rst_n) begin
    idex_reg_write <= 1'b0;
    idex_mem_write <= 1'b0;
    idex_branch <= 1'b0;
    idex_jal <= 1'b0;
    idex_jalr <= 1'b0;
    idex_halt <= 1'b0;
end else begin
    idex_reg_write <=  id_reg_write;
    idex_mem_write <= id_mem_write;         // carried along, used in step 3
    idex_branch <= id_branch;               
    idex_jal <= id_jal;
    idex_jalr <= id_jalr;
    idex_halt <= id_halt;
end
end

// stage 3: EX(execute)

always_comb begin                   // ALU input A selector
    case (idex_alu_a_sel)
    2'd1 : ex_alu_a = idex_pc;              // auipc
    2'd2 : ex_alu_a = 32'd0;                // lui
    default: ex_alu_a = idex_rs1_data;      // rs1
    endcase
end
assign ex_alu_b = idex_alu_b_sel ? idex_imm : idex_rs2_data;        // immediate or rs2

alu u_alu (
    .a(ex_alu_a), .b(ex_alu_b), .alu_ctrl(idex_alu_ctrl),
    .result (ex_alu_result), .zero()
);

// EX/ MEM tray
always_ff @( posedge clk) begin
    exmem_alu_result <= ex_alu_result;
    exmem_rs2_data <= idex_rs2_data;        // data for stores
    exmem_pc_plus4 <= idex_pc + 32'd4;      // return address for jal/jalr
    exmem_rd <= idex_rd;
    exmem_funct3 <= idex_funct3;
    exmem_wb_sel <= idex_wb_sel;
    if (!rst_n) begin
        exmem_reg_write <= 1'b0;
        exmem_mem_write <= 1'b0;
        exmem_halt <= 1'b0;
    end else begin
        exmem_reg_write <= idex_reg_write;
        exmem_mem_write <= idex_mem_write;
        exmem_halt <= idex_halt;
    end
end

// stage 4: MEM (memory)
load_store u_load_store (
        .addr_low(exmem_alu_result[1:0]),
        .funct3(exmem_funct3),
        .mem_write(exmem_mem_write),
        .store_data(exmem_rs2_data),
        .mem_rdata(dmem_rdata),
        .be(dmem_be), .wdata(dmem_wdata),
        .load_data(mem_load_data)
    );

    assign dmem_addr = exmem_alu_result;        // address calculated
    assign dmem_we = exmem_mem_write;

    // MEM/ WB tray
    always_ff @(posedge clk) begin
        memwb_alu_result <= exmem_alu_result;
        memwb_load_data <= mem_load_data;
        memwb_pc_plus4 <= exmem_pc_plus4;
        memwb_rd <= exmem_rd;
        memwb_wb_sel <= exmem_wb_sel;
        if (!rst_n) begin
            memwb_reg_write <= 1'b0;
            memwb_halt <= 1'b0;
        end else begin
            memwb_reg_write <= exmem_reg_write ;
            memwb_halt <= exmem_halt;
        end
    end

    // stage 5: WB( writeback)

    always_comb begin
        case(memwb_wb_sel)
            2'd1: wb_data = memwb_load_data;        // loads
            2'd2: wb_data = memwb_pc_plus4;         // jal/jalr
            default: wb_data = memwb_alu_result;     // everything else 
        endcase
    end

    assign halt = memwb_halt;           // finished ecall
endmodule


