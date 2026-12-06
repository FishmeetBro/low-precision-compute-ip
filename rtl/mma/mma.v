`timescale 1ns/1ps

// Single-port RAM with registered read data and a shared bidirectional bus.
module spm #(
    parameter data_width = 16,
    parameter addr_width = 4
) (
    input  wire                  clk,
    input  wire                  rstn,
    input  wire                  rw,
    input  wire                  en,
    inout  wire [data_width-1:0] data,
    input  wire [addr_width-1:0] addr
);
    reg [data_width-1:0] memory [0:(2**addr_width)-1];
    reg [data_width-1:0] read_data;

    assign data = (rstn && en && !rw) ? read_data : {data_width{1'bz}};

    // Reset clears the read register. Stored words are not initialized by reset.
    always @(posedge clk or negedge rstn) begin
        if (!rstn)
            read_data <= {data_width{1'b0}};
        else if (en && !rw)
            read_data <= memory[addr];
    end

    always @(posedge clk) begin
        if (rstn && en && rw)
            memory[addr] <= data;
    end
endmodule

module mma (
    input  wire        clk,
    input  wire        rstn,
    input  wire        kick_start,
    output wire        complete,
    output wire        rd_req,
    input  wire        rd_ack,
    input  wire [15:0] rd_data,
    output wire [7:0]  rd_addr,
    input  wire [7:0]  rd_addr_base,
    output wire        wr_req,
    input  wire        wr_ack,
    output wire [15:0] wr_data,
    output wire [7:0]  wr_addr,
    input  wire [7:0]  wr_addr_base
);
    localparam [2:0] IDLE = 0, LOAD = 1, READ_AB = 2,
                     MAC = 3, WRITE_P = 4, DONE = 5;
    reg [2:0] state;
    reg start_previous;
    reg [7:0] read_base, write_base;
    reg [4:0] load_index;
    reg [3:0] pool_index, write_index;
    reg [1:0] region_element;
    reg [2:0] k;
    reg [10:0] dot_sum;
    reg [12:0] pool_sum;
    reg [10:0] pooled [0:15];

    assign rd_req = rstn && state == LOAD;
    assign rd_addr = rd_req ? read_base + {3'b000, load_index} : 8'd0;
    assign wr_req = rstn && state == WRITE_P;
    assign wr_addr = wr_req ? write_base + {4'b0000, write_index} : 8'd0;
    assign wr_data = wr_req ? {5'b00000, pooled[write_index]} : 16'd0;
    assign complete = rstn && state == DONE;

    // A[r,k] and B[k,c] are in distinct banks. Each row spans two words.
    wire [2:0] row = {pool_index[3:2], region_element[1]};
    wire [2:0] col = {pool_index[1:0], region_element[0]};
    wire [3:0] a_compute_addr = {row, k[2]};
    wire [3:0] b_compute_addr = {k, col[2]};
    wire load_word = rd_req && rd_ack;
    wire a_write = load_word && !load_index[4];
    wire b_write = load_word && load_index[4];
    wire compute_read = state == READ_AB || state == MAC;
    wire [3:0] a_addr = compute_read ? a_compute_addr : load_index[3:0];
    wire [3:0] b_addr = compute_read ? b_compute_addr : load_index[3:0];
    wire [15:0] a_bus, b_bus;
    assign a_bus = a_write ? rd_data : 16'bz;
    assign b_bus = b_write ? rd_data : 16'bz;

    spm #(.data_width(16), .addr_width(4)) ram_a (
        .clk(clk), .rstn(rstn), .rw(a_write), .en(compute_read || a_write),
        .data(a_bus), .addr(a_addr)
    );
    spm #(.data_width(16), .addr_width(4)) ram_b (
        .clk(clk), .rstn(rstn), .rw(b_write), .en(compute_read || b_write),
        .data(b_bus), .addr(b_addr)
    );

    wire [3:0] a_operand = a_bus[{k[1:0], 2'b00} +: 4];
    wire [3:0] b_operand = b_bus[{col[1:0], 2'b00} +: 4];
    wire [7:0] product = a_operand * b_operand;
    wire [10:0] dot_next = dot_sum + {3'b000, product};
    wire [12:0] pool_next = pool_sum + {2'b00, dot_next};

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state          <= IDLE;
            start_previous <= 1'b0;
            read_base      <= 8'd0;
            write_base     <= 8'd0;
            load_index     <= 5'd0;
            pool_index     <= 4'd0;
            write_index    <= 4'd0;
            region_element <= 2'd0;
            k              <= 3'd0;
            dot_sum        <= 11'd0;
            pool_sum       <= 13'd0;
        end else begin
            start_previous <= kick_start;
            case (state)
                IDLE: if (kick_start && !start_previous) begin
                    read_base      <= rd_addr_base;
                    write_base     <= wr_addr_base;
                    load_index     <= 5'd0;
                    pool_index     <= 4'd0;
                    write_index    <= 4'd0;
                    region_element <= 2'd0;
                    k              <= 3'd0;
                    dot_sum        <= 11'd0;
                    pool_sum       <= 13'd0;
                    state          <= LOAD;
                end

                LOAD: if (load_word) begin
                    if (load_index == 5'd31)
                        state <= READ_AB;
                    else
                        load_index <= load_index + 5'd1;
                end

                READ_AB: state <= MAC;

                MAC: begin
                    state <= READ_AB;
                    if (k != 3'd7) begin
                        dot_sum <= dot_next;
                        k <= k + 3'd1;
                    end else begin
                        // Include the eighth product before moving to the next C[r,c].
                        dot_sum <= 11'd0;
                        k <= 3'd0;
                        if (region_element != 2'd3) begin
                            pool_sum <= pool_next;
                            region_element <= region_element + 2'd1;
                        end else begin
                            // Include the fourth dot product before dividing by four.
                            pooled[pool_index] <= pool_next[12:2];
                            pool_sum <= 13'd0;
                            region_element <= 2'd0;
                            if (pool_index == 4'd15)
                                state <= WRITE_P;
                            else
                                pool_index <= pool_index + 4'd1;
                        end
                    end
                end

                WRITE_P: if (wr_req && wr_ack) begin
                    if (write_index == 4'd15)
                        state <= DONE;
                    else
                        write_index <= write_index + 4'd1;
                end

                DONE: state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end
endmodule

