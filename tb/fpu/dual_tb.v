`timescale 1ns/1ps
`include "dual_count.vh"
module dual_tb;
    localparam N=`DUAL_COUNT;
    reg clk=0;
    always #5 clk=~clk;
    reg rstn=0,valid_in=0,op_mode=0,fp_format=0;
    reg [15:0] da=0,db=0;
    wire valid_out;
    wire [15:0] dc;
    fpu dut(clk,rstn,valid_in,da,db,op_mode,fp_format,valid_out,dc);
    reg [51:0] vectors [0:N-1];
    reg [15:0] expected [0:N-1];
    reg [3:0] expected_valid=0;
    integer i,sent=0,received=0;
    always @(posedge clk) begin
        if(!rstn) expected_valid=0;
        else begin
            expected_valid={expected_valid[2:0],valid_in};
            #1;
            if(valid_out !== expected_valid[3]) $fatal(1,"dual valid mismatch");
            if(valid_out) begin
                if(dc !== expected[received]) $fatal(1,"dual index %0d got %h expected %h vector %h",received,dc,expected[received],vectors[received]);
                received=received+1;
            end
        end
    end
    initial begin
        $readmemh("dual_vectors.hex",vectors);
        repeat(2) @(negedge clk);rstn=1;
        for(i=0;i<N;i=i+1) begin
            if(i%509==0) begin @(negedge clk);valid_in=0;end
            @(negedge clk);valid_in=1;
            {fp_format,op_mode,da,db}=vectors[i][49:16];
            expected[sent]=vectors[i][15:0];sent=sent+1;
        end
        @(negedge clk);valid_in=0;
        repeat(6) @(negedge clk);
        if(received!=sent) $fatal(1,"missing dual outputs");
        // Flush a pending FP16 transaction, then verify successful FP8 recovery.
        @(negedge clk);valid_in=1;fp_format=1;op_mode=0;da=16'h3c00;db=16'h4000;
        @(negedge clk);valid_in=0;#2 rstn=0;
        #1;if(valid_out !== 0 || dc !== 0) $fatal(1,"dual reset failed");
        @(negedge clk);rstn=1;
        repeat(5) @(negedge clk);
        if(received!=sent) $fatal(1,"pending FP16 result leaked");
        // Reuse the scoreboard head for one additional post-reset transaction.
        sent=0;received=0;
        @(negedge clk);valid_in=1;fp_format=0;op_mode=1;da=16'h3c38;db=16'h4040;expected[0]=16'h4644;sent=1;
        @(negedge clk);valid_in=0;
        repeat(6) @(negedge clk);
        if(received!=1) $fatal(1,"post-reset recovery failed");
        $display("PASS: %0d dual-format reference transactions, bubbles, FP16 reset flush and FP8 recovery",N);
        $finish;
    end
endmodule
