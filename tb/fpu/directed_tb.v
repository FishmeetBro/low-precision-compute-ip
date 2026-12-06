`timescale 1ns/1ps
// Standalone, self-checking directed test; no external vector file required.
module testbench;
    reg clk = 0;
    always #5 clk = ~clk;
    reg rstn = 0, valid_in = 0, op_mode = 0, fp_format = 0;
    reg [15:0] da = 0, db = 0;
    wire valid_out;
    wire [15:0] dc;
    fpu dut(clk,rstn,valid_in,da,db,op_mode,fp_format,valid_out,dc);
    reg [15:0] expected [0:1023];
    reg [3:0] expected_valid = 0;
    reg [15:0] expected_now;
    integer sent = 0, received = 0, cycles = 0;
    task send;
        input [15:0] a,b,answer;
        input mode,format;
        begin
            @(negedge clk);
            da=a; db=b; op_mode=mode; fp_format=format; valid_in=1;
            expected[sent]=answer; sent=sent+1;
        end
    endtask
    always @(posedge clk) begin
        if (!rstn) expected_valid = 0;
        else begin
            expected_valid = {expected_valid[2:0],valid_in};
            #1;
            if (valid_out !== expected_valid[3]) $fatal(1,"valid timing mismatch");
            if (valid_out) begin
                expected_now=expected[received];
                if (dc !== expected_now)
                    $fatal(1,"transaction %0d got %h expected %h",received,dc,expected_now);
                received=received+1;
            end
        end
        cycles=cycles+1;
        if (cycles>200) $fatal(1,"timeout");
    end
    initial begin
        $dumpfile("fpu_smoke.vcd"); $dumpvars(0,testbench);
        repeat(2) @(negedge clk);
        rstn=1;
        send(16'h3c38,16'h4040,16'h4644,1,0);
        send(16'h3c38,16'h4040,16'h4440,0,0);
        send(16'hb838,16'h38b8,16'h0000,1,0);
        send(16'h7e01,16'h4040,16'h7e02,0,0);
        @(negedge clk); valid_in=0;
        send(16'h7f38,16'h3838,16'h7f40,1,0);
        send(16'h8080,16'h8080,16'h8080,1,0);
        send(16'h8080,16'h3838,16'h8080,0,0);
        send(16'h0000,16'h0000,16'h0000,0,1);
        // Nearest-even ties, underflow, subnormal boundary, signed saturation.
        send(16'h3938,16'h1818,16'h3a38,1,0);
        send(16'h0301,16'h3030,16'h0200,0,0);
        send(16'h0707,16'h0101,16'h0808,1,0);
        send(16'hfefe,16'h4040,16'hfefe,0,0);
        // Interleave formats and operations on successive clock cycles.
        send(16'h3e00,16'h4000,16'h4300,1,1);
        send(16'h3c38,16'h4040,16'h4440,0,0);
        send(16'h3e00,16'h4000,16'h4200,0,1);
        send(16'h7c00,16'hfc00,16'h7e00,1,1);
        send(16'h7c00,16'h0000,16'h7e00,0,1);
        send(16'h7bff,16'h4000,16'h7c00,0,1);
        send(16'h0001,16'h3800,16'h0000,0,1);
        send(16'h0003,16'h3800,16'h0002,0,1);
        send(16'h03ff,16'h0001,16'h0400,1,1);
        send(16'h3c01,16'h1000,16'h3c02,1,1);
        send(16'h8000,16'h8000,16'h8000,1,1);
        send(16'hfc00,16'hbc00,16'h7c00,0,1);
        send(16'h7e01,16'h3c00,16'h7e00,1,1);
        @(negedge clk); valid_in=0;
        repeat(6) @(negedge clk);
        if(received!=sent) $fatal(1,"missing outputs");
        // Start new work, then reset between clock edges to flush the pipeline.
        @(negedge clk); valid_in=1; da=16'h3838; db=16'h3838;
        @(negedge clk); valid_in=0;
        #2 rstn=0;
        #1;
        if(valid_out !== 0 || dc !== 0) $fatal(1,"reset failed");
        @(negedge clk); rstn=1;
        repeat(5) @(negedge clk);
        if(received!=sent) $fatal(1,"pre-reset transaction leaked");
        $display("PASS: %0d directed transactions and reset flush",received);
        $finish;
    end
endmodule
