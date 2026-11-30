`timescale 1ns/1ps

// pipe_tb.sv - runs test_pipe1.hex on the pipelined CPU (riscv_pipe)

module pipe_tb;                                   
    logic        clk = 0;
    logic        rst_n;
    logic [31:0] imem_addr, imem_rdata;
    logic [31:0] dmem_addr, dmem_wdata, dmem_rdata;
    logic        dmem_we;
    logic [3:0]  dmem_be;
    logic        halt;

    logic [31:0] imem [0:1023];
    logic [31:0] dmem [0:1023];

    int errors = 0;
    int tests  = 0;
    int cycles = 0;

    riscv_pipe uut (                              
        .clk(clk), .rst_n(rst_n),
        .imem_addr(imem_addr), .imem_rdata(imem_rdata),
        .dmem_addr(dmem_addr), .dmem_wdata(dmem_wdata), .dmem_rdata(dmem_rdata),
        .dmem_we(dmem_we), .dmem_be(dmem_be),
        .halt(halt)
    );

    always #5 clk = ~clk;

    assign imem_rdata = imem[imem_addr[11:2]];
    assign dmem_rdata = dmem[dmem_addr[11:2]];

    always @(posedge clk) begin
        if (dmem_we) begin
            if (dmem_be[0]) dmem[dmem_addr[11:2]][7:0]   <= dmem_wdata[7:0];
            if (dmem_be[1]) dmem[dmem_addr[11:2]][15:8]  <= dmem_wdata[15:8];
            if (dmem_be[2]) dmem[dmem_addr[11:2]][23:16] <= dmem_wdata[23:16];
            if (dmem_be[3]) dmem[dmem_addr[11:2]][31:24] <= dmem_wdata[31:24];
        end
    end

    task check_reg(input int r, input [31:0] expected, input string name);
        tests++;
        if (uut.u_regfile.regs[r] !== expected) begin
            errors++;
            $display("FAIL  x%-2d %-22s got %h, expected %h", r, name, uut.u_regfile.regs[r], expected);
        end else
            $display("pass  x%-2d %-22s = %h", r, name, expected);
    endtask

    task check_mem(input int word, input [31:0] expected, input string name);
        tests++;
        if (dmem[word] !== expected) begin
            errors++;
            $display("FAIL  mem %-22s got %h, expected %h", name, dmem[word], expected);
        end else
            $display("pass  mem %-22s = %h", name, expected);
    endtask

    initial begin
        $dumpfile("pipe.vcd");                    // CHANGED: waveform file name
        $dumpvars(0, pipe_tb);

        for (int i = 0; i < 1024; i++) begin
            imem[i] = 32'd0;
            dmem[i] = 32'd0;
        end
        $readmemh("programs/test_pipe1.hex", imem);   // CHANGED: the step-1 program

        rst_n = 0;
        repeat (2) @(negedge clk);
        rst_n = 1;

        while (halt !== 1'b1 && cycles < 10000) begin
            @(posedge clk);
            #1;
            cycles++;
        end

        if (halt !== 1'b1) begin
            $display("TIMEOUT: program never reached ecall (PC = %h)", imem_addr);
            errors++;
        end else
            $display("Program finished after %0d cycles", cycles);

        $display("------------------------------");
        // CHANGED: expected values for test_pipe1.hex
        check_reg(0,  32'h00000000, "x0 always zero");
        check_reg(1,  32'h0000000A, "addi");
        check_reg(2,  32'h00000003, "addi");
        check_reg(3,  32'h0000000D, "add");
        check_reg(4,  32'h00000007, "sub");
        check_reg(5,  32'h00000002, "and");
        check_reg(6,  32'h0000000B, "or");
        check_reg(7,  32'h00000009, "xor");
        check_reg(8,  32'h00000001, "slt");
        check_reg(9,  32'h00000050, "sll");
        check_reg(10, 32'hFFFFFFF8, "addi negative");
        check_reg(11, 32'hFFFFFFFC, "srai");
        check_reg(12, 32'h0000000F, "srli");
        check_reg(13, 32'h00002000, "lui");
        check_reg(14, 32'h0000000D, "sw then lw");
        check_reg(15, 32'hFFFFFFF8, "sb then lb");
        check_reg(16, 32'h000000F8, "sb then lbu");
        check_reg(17, 32'h0000000F, "addi from x3");
        check_reg(22, 32'h00000054, "auipc");
        check_reg(23, 32'hFFFFFFF8, "sh then lh");
        check_reg(24, 32'h0000FFF8, "sh then lhu");

        check_mem(0, 32'h0000000D, "0x2000 (sw)");
        check_mem(1, 32'h000000F8, "0x2004 (sb)");
        check_mem(2, 32'h0000FFF8, "0x2008 (sh)");

        $display("------------------------------");
        if (errors == 0) $display("ALL %0d TESTS PASSED", tests);
        else             $display("%0d of %0d TESTS FAILED", errors, tests);
        $finish;
    end

endmodule