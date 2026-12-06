`timescale 1ns/1ps
// Verification helper only. Submission smoke test remains inside fpu.v.
module exhaustive_tb;
    reg clk=0;
    always #5 clk=~clk;
    reg rstn=0, valid_in=0, op_mode=0;
    reg [15:0] da=0,db=0;
    wire valid_out;
    wire [15:0] dc;
    fpu dut(clk,rstn,valid_in,da,db,op_mode,1'b0,valid_out,dc);
    reg [51:0] vectors [0:131071];
    reg [15:0] expected [0:131071];
    reg [3:0] expected_valid=0;
    integer i, sent=0, received=0, phase=0;
    always @(posedge clk) begin
        if (!rstn) expected_valid=0;
        else begin
            expected_valid={expected_valid[2:0],valid_in};
            #1;
            if(valid_out !== expected_valid[3]) $fatal(1,"valid mismatch phase %0d",phase);
            if(valid_out) begin
                if(dc !== expected[received])
                    $fatal(1,"index %0d got %h expected %h",received,dc,expected[received]);
                received=received+1;
            end
        end
    end
    initial begin
        $readmemh("fp8_vectors.hex",vectors);
        repeat(2) @(negedge clk);
        rstn=1;
        // Reset with pending work: no pre-reset transaction may leak out.
        valid_in=1; da=16'h3838; db=16'h3838;
        @(negedge clk); rstn=0; valid_in=0;
        #1;
        if(valid_out !== 0 || dc !== 0) $fatal(1,"asynchronous reset failed");
        repeat(2) @(negedge clk);
        rstn=1; phase=1;
        repeat(5) @(negedge clk);
        for(i=0;i<131072;i=i+1) begin
            // Occasional bubbles also exercise changes in operation control.
            if(i%257==0) begin
                @(negedge clk); valid_in=0;
            end
            @(negedge clk);
            valid_in=1;
            // Alternate operation each cycle, while visiting every operand pair.
            if(i%2==0) begin
                {op_mode,da,db}=vectors[i/2][48:16];
                expected[sent]=vectors[i/2][15:0];
            end else begin
                {op_mode,da,db}=vectors[65536+i/2][48:16];
                expected[sent]=vectors[65536+i/2][15:0];
            end
            sent=sent+1;
        end
        @(negedge clk); valid_in=0;
        repeat(6) @(negedge clk);
        if(received!=sent) $fatal(1,"missing outputs %0d/%0d",received,sent);
        $display("PASS: %0d transactions, %0d lane comparisons; bubbles, alternating ops, reset flush",received,2*received);
        $finish;
    end
endmodule
