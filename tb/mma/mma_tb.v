`timescale 1ns/1ps
module testbench;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg rstn, kick_start;
    wire complete, rd_req, wr_req;
    reg rd_ack, wr_ack;
    wire [15:0] rd_data;
    wire [15:0] wr_data;
    wire [7:0] rd_addr, wr_addr;
    reg [7:0] rd_addr_base, wr_addr_base;
    mma dut (
        .clk(clk), .rstn(rstn), .kick_start(kick_start), .complete(complete),
        .rd_req(rd_req), .rd_ack(rd_ack), .rd_data(rd_data), .rd_addr(rd_addr),
        .rd_addr_base(rd_addr_base), .wr_req(wr_req), .wr_ack(wr_ack),
        .wr_data(wr_data), .wr_addr(wr_addr), .wr_addr_base(wr_addr_base)
    );
    wire [10:0] trace_pool_00 = dut.pooled[0];

    reg ram_en, ram_rw, ram_host_drive;
    reg [2:0] ram_addr;
    reg [6:0] ram_host_data;
    wire [6:0] ram_bus;
    assign ram_bus = ram_host_drive ? ram_host_data : 7'bz;
    spm #(.data_width(7), .addr_width(3)) ram_test (
        .clk(clk), .rstn(rstn), .rw(ram_rw), .en(ram_en), .data(ram_bus), .addr(ram_addr)
    );

    // Exercise the same single-port RAM through initialization, DUT transfers
    // and read-back. The host owns the port only between jobs.
    reg host_en, host_write, read_pending;
    reg [7:0] host_addr;
    reg [15:0] host_data;
    wire system_read = rd_req && (read_pending || rd_ack);
    wire system_write = wr_req && wr_ack;
    wire [7:0] system_addr = host_en ? host_addr : (system_write ? wr_addr : rd_addr);
    wire [15:0] system_bus;
    assign system_bus = host_en ? (host_write ? host_data : 16'bz)
                               : (system_write ? wr_data : 16'bz);
    assign rd_data = rd_ack ? system_bus : 16'hxxxx;
    spm #(.data_width(16), .addr_width(8)) system_spm (
        .clk(clk), .rstn(rstn),
        .rw(host_en ? host_write : system_write),
        .en(host_en || system_read || system_write),
        .data(system_bus), .addr(system_addr)
    );

    integer a [0:63], b [0:63], c [0:63], expected [0:15];
    integer cycle = 0;
    integer read_count, write_count, start_cycle, last_write_cycle;
    integer read_stall, write_stall, read_wait, write_wait;
    integer completed_runs = 0;
    integer checked_values = 0;
    integer case_id, random_seed, sample, addr_i;
    integer first_read, first_write;
    reg active, finished, inhibit_reads, inhibit_writes;
    reg held_read, held_write;
    reg [7:0] held_read_addr, held_write_addr;
    reg [15:0] held_write_data;

    // The adapter sets up a registered SPM read before acknowledging it.
    // Accepted writes are captured by the SPM at the same edge as wr_ack.
    always @(negedge clk) begin
        #1;
        rd_ack = 1'b0;
        wr_ack = 1'b0;
        if (rstn && !host_en && rd_req && !inhibit_reads) begin
            if (read_pending) begin
                rd_ack = 1'b1;
                read_pending = 1'b0;
                read_wait = read_stall == 0 ? 0 : (read_count * 3 + 1) % 5;
            end else if (read_wait == 0)
                read_pending = 1'b1;
            else
                read_wait = read_wait - 1;
        end else
            read_pending = 1'b0;
        if (rstn && !host_en && wr_req && !inhibit_writes) begin
            if (write_wait == 0) begin
                wr_ack = 1'b1;
                write_wait = write_stall == 0 ? 0 : (write_count * 2 + 2) % 5;
            end else
                write_wait = write_wait - 1;
        end
    end

    always @(posedge clk) begin
        cycle = cycle + 1;
        if (!rstn) begin
            held_read = 1'b0;
            held_write = 1'b0;
            if (rd_req !== 1'b0 || wr_req !== 1'b0 || complete !== 1'b0)
                $fatal(1, "Requests or complete active during reset");
        end else begin
            if ((^ {rd_req, wr_req, complete}) === 1'bx)
                $fatal(1, "Unknown control output");
            if (!active && (rd_req || wr_req || complete))
                $fatal(1, "Bus activity outside an active job");
            if (rd_req && wr_req)
                $fatal(1, "Read and write asserted together");
            if (held_read && (!rd_req || rd_addr !== held_read_addr))
                $fatal(1, "Read request changed before acknowledge");
            if (held_write && (!wr_req || wr_addr !== held_write_addr ||
                              wr_data !== held_write_data))
                $fatal(1, "Write request changed before acknowledge");
            held_read = rd_req && !rd_ack;
            held_write = wr_req && !wr_ack;
            held_read_addr = rd_addr;
            held_write_addr = wr_addr;
            held_write_data = wr_data;
            if (rd_req && rd_ack) begin
                if (read_count >= 32 || rd_addr !== ((first_read + read_count) & 32'hff))
                    $fatal(1, "Unexpected read %0d at %h", read_count, rd_addr);
                read_count = read_count + 1;
            end
            if (wr_req && wr_ack) begin
                if (read_count != 32 || write_count >= 16 ||
                    wr_addr !== ((first_write + write_count) & 32'hff))
                    $fatal(1, "Unexpected write %0d at %h", write_count, wr_addr);
                if (wr_data !== expected[write_count][15:0])
                    $fatal(1, "Case %0d output %0d: got %0d expected %0d",
                           case_id, write_count, wr_data, expected[write_count]);
                if (system_bus !== wr_data)
                    $fatal(1, "External SPM write bus mismatch or contention");
                if (case_id == 1)
                    $display("ASYM P[%0d]=%0d", write_count, wr_data);
                write_count = write_count + 1;
                if (write_count == 16)
                    last_write_cycle = cycle;
            end
            if (complete) begin
                if (finished || write_count != 16 || read_count != 32 ||
                    cycle != last_write_cycle + 1 || rd_req || wr_req)
                    $fatal(1, "Incorrect timing or width of complete");
                finished = 1'b1;
                completed_runs = completed_runs + 1;
                checked_values = checked_values + write_count;
                $display("PASS case=%0d reads=%0d writes=%0d start_to_last_ack=%0d cycles",
                         case_id, read_count, write_count, last_write_cycle - start_cycle);
            end else if (active && write_count == 16 && !finished && cycle > last_write_cycle)
                $fatal(1, "Missing complete in the cycle after the final write");
        end
    end

    task check_spm;
        integer j;
        begin
            for (j = 0; j < 8; j = j + 1) begin
                @(negedge clk);
                ram_en = 1'b1;
                ram_rw = 1'b1;
                ram_host_drive = 1'b1;
                ram_addr = j[2:0];
                ram_host_data = 7'h55 ^ (j * 9);
                @(posedge clk);
                #1;
                if (ram_bus !== ram_host_data)
                    $fatal(1, "SPM write bus contention");
            end
            @(negedge clk);
            ram_en = 1'b0;
            ram_host_drive = 1'b1;
            ram_addr = 3'd7;
            ram_host_data = ~7'h6a;  // Disabled write must preserve address 7 (0x6a).
            @(posedge clk);
            #1;
            ram_host_drive = 1'b0;
            #1;
            if (ram_bus !== 7'bz)
                $fatal(1, "SPM must release its data bus when disabled");
            for (j = 7; j >= 0; j = j - 1) begin
                @(negedge clk);
                ram_en = 1'b1;
                ram_rw = 1'b0;
                ram_addr = j[2:0];
                @(posedge clk);
                #1;
                if (ram_bus !== (7'h55 ^ (j * 9)))
                    $fatal(1, "SPM read mismatch at address %0d", j);
            end
            @(negedge clk);
            rstn = 1'b0;
            #1;
            if (ram_bus !== 7'bz)
                $fatal(1, "SPM must release the bus during reset");
            @(negedge clk);
            rstn = 1'b1;
            #1;
            if (ram_bus !== 7'd0)
                $fatal(1, "SPM read register did not reset");
            @(posedge clk);
            #1;
            if (ram_bus !== 7'h55)
                $fatal(1, "SPM word was not preserved across reset");
            @(negedge clk);
            ram_en = 1'b0;
            $display("PASS standalone SPM (7-bit data, 8 words)");
        end
    endtask

    task write_system_word;
        input [7:0] address;
        input [15:0] value;
        begin
            @(negedge clk);
            host_en = 1'b1;
            host_write = 1'b1;
            host_addr = address;
            host_data = value;
            @(posedge clk);
            #1;
        end
    endtask

    task check_system_word;
        input [7:0] address;
        input [15:0] value;
        begin
            @(negedge clk);
            host_en = 1'b1;
            host_write = 1'b0;
            host_addr = address;
            @(posedge clk);
            #1;
            if (system_bus !== value)
                $fatal(1, "SPM read-back at %h: got %h expected %h", address, system_bus, value);
        end
    endtask

    task prepare_case;
        input integer test_id, source_base, destination_base, use_stalls;
        integer i, j, k_ref, r, s, word_index;
        reg [15:0] packed_a, packed_b;
        begin
            case_id = test_id;
            first_read = source_base;
            first_write = destination_base;
            rd_addr_base = source_base[7:0];
            wr_addr_base = destination_base[7:0];
            read_stall = use_stalls;
            write_stall = use_stalls;
            read_wait = use_stalls ? 3 : 0;
            write_wait = use_stalls ? 4 : 0;
            read_count = 0;
            write_count = 0;
            finished = 1'b0;
            inhibit_reads = 1'b0;
            inhibit_writes = 1'b0;
            for (i = 0; i < 16; i = i + 1)
                write_system_word(destination_base + i, 16'hdead);
            for (i = 0; i < 64; i = i + 1) begin
                case (test_id)
                    0: begin a[i] = 0; b[i] = 0; end
                    1: begin
                        a[i] = (5*i + 3*(i/8) + 1) % 16;
                        b[i] = (7*i + 4*(i/8) + 2) % 16;
                    end
                    2: begin a[i] = 15; b[i] = 15; end
                    3: begin a[i] = i == 0 ? 1 : 0; b[i] = i == 0 ? 7 : 0; end
                    default: begin
                        a[i] = $random(random_seed) & 15;
                        b[i] = $random(random_seed) & 15;
                    end
                endcase
            end
            if (test_id == 1) begin
                a[0] = 1; a[1] = 2; a[2] = 3; a[3] = 4;
            end
            for (word_index = 0; word_index < 16; word_index = word_index + 1) begin
                i = 4*word_index;
                packed_a = {a[i+3][3:0], a[i+2][3:0], a[i+1][3:0], a[i][3:0]};
                packed_b = {b[i+3][3:0], b[i+2][3:0], b[i+1][3:0], b[i][3:0]};
                write_system_word(source_base + word_index, packed_a);
                write_system_word(source_base + 16 + word_index, packed_b);
            end
            if (test_id == 1)
                check_system_word(source_base, 16'h4321);
            @(negedge clk);
            host_en = 1'b0;

            // The reference computes every C element in ordinary row-major order.
            for (r = 0; r < 8; r = r + 1)
                for (s = 0; s < 8; s = s + 1) begin
                    c[8*r+s] = 0;
                    for (k_ref = 0; k_ref < 8; k_ref = k_ref + 1)
                        c[8*r+s] = c[8*r+s] + a[8*r+k_ref] * b[8*k_ref+s];
                end
            for (i = 0; i < 4; i = i + 1)
                for (j = 0; j < 4; j = j + 1) begin
                    r = 16*i + 2*j;
                    expected[4*i+j] = (c[r]+c[r+1]+c[r+8]+c[r+9]) / 4;
                end
            if (test_id == 2 && expected[15] != 1800)
                $fatal(1, "Incorrect maximum-value reference");
            if (test_id == 3 && (expected[0] != 1 || expected[1] != 0))
                $fatal(1, "Incorrect fractional pooling reference");
        end
    endtask

    task start_job;
        begin
            active = 1'b1;
            start_cycle = cycle + 1;
            kick_start = 1'b1;
            @(negedge clk);
            kick_start = 1'b0;
            // The DUT must use the bases captured at launch.
            rd_addr_base = ~rd_addr_base;
            wr_addr_base = ~wr_addr_base;
        end
    endtask

    task finish_job;
        integer i;
        begin
            wait (finished);
            @(negedge clk);
            active = 1'b0;
            for (i = 0; i < 16; i = i + 1)
                check_system_word(first_write + i, expected[i][15:0]);
            @(negedge clk);
            host_en = 1'b0;
        end
    endtask

    initial begin
        if ($test$plusargs("vcd")) begin
            $dumpfile("mma.vcd");
            $dumpvars(1, testbench);
            $dumpvars(1, dut);
        end
        rstn = 1'b0;
        kick_start = 1'b0;
        active = 1'b0;
        finished = 1'b0;
        inhibit_reads = 1'b0;
        inhibit_writes = 1'b0;
        host_en = 1'b0;
        host_write = 1'b0;
        host_addr = 8'd0;
        host_data = 16'd0;
        read_pending = 1'b0;
        ram_en = 1'b0;
        ram_rw = 1'b0;
        ram_host_drive = 1'b0;
        rd_addr_base = 0;
        wr_addr_base = 0;
        random_seed = 5726;
        repeat (2) @(negedge clk);
        rstn = 1'b1;
        check_spm;

        prepare_case(1, 'h25, 'ha0, 1);
        start_job;
        wait (read_count == 2);
        @(negedge clk);
        kick_start = 1'b1; // A second start while busy must not queue another job.
        finish_job;
        repeat (3) @(negedge clk);
        kick_start = 1'b0;
        @(negedge clk);

        prepare_case(0, 'h00, 'h70, 0);
        start_job;
        finish_job;
        prepare_case(2, 'he0, 'hf0, 0); // Highest non-wrapping bases, with overlap.
        start_job;
        finish_job;
        prepare_case(3, 'h11, 'h80, 1);
        start_job;
        finish_job;

        prepare_case(4, 'h05, 'h70, 0);
        inhibit_reads = 1'b1;
        start_job;
        repeat (4) @(negedge clk);
        if (!rd_req || read_count != 0)
            $fatal(1, "Expected a pending read");
        rstn = 1'b0;
        active = 1'b0;
        repeat (2) @(negedge clk);
        rstn = 1'b1;
        $display("PASS reset cancels a pending read");
        @(negedge clk);

        prepare_case(5, 'h31, 'h90, 1);
        start_job;
        wait (write_count == 2);
        @(negedge clk);
        inhibit_writes = 1'b1;
        repeat (4) @(negedge clk);
        if (!wr_req || write_count != 2)
            $fatal(1, "Expected a pending write after two accepted transfers");
        rstn = 1'b0;
        active = 1'b0;
        repeat (2) @(negedge clk);
        rstn = 1'b1;
        check_system_word(8'h90, expected[0][15:0]);
        check_system_word(8'h91, expected[1][15:0]);
        check_system_word(8'h92, 16'hdead);
        @(negedge clk);
        host_en = 1'b0;
        $display("PASS reset cancels a pending write and preserves accepted writes");
        @(negedge clk);

        for (sample = 0; sample < 32; sample = sample + 1) begin
            addr_i = (sample*7 + 177) & 255;
            prepare_case(10+sample, addr_i, (32 + sample*11) & 255, sample % 2);
            start_job;
            finish_job;
        end
        repeat (3) @(negedge clk);
        if (completed_runs != 36 || checked_values != 576)
            $fatal(1, "Unexpected regression counts");
        $display("PASS all: %0d completed jobs, %0d matched outputs, 2 reset-aborted jobs",
                 completed_runs, checked_values);
        $finish;
    end

    initial begin
        #1000000;
        $fatal(1, "Simulation timeout");
    end
endmodule
