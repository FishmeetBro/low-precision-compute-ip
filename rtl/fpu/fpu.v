`timescale 1ns/1ps
// Four registered stages. Two E4M3 lanes or one IEEE binary16 lane.
// Both formats share lane 0 arithmetic and the parameterized rounding encoder.
module fpu(
    input wire clk, rstn, valid_in,
    input wire [15:0] da, db,
    input wire op_mode, fp_format,
    output reg valid_out,
    output reg [15:0] dc
);
    reg [2:0] valid_pipe;
    reg op_s1, fmt_s1, fmt_s2;
    reg [39:0] a_s1 [0:1], b_s1 [0:1];
    reg sa_s1 [0:1], sb_s1 [0:1];
    reg nan_s1 [0:1], inf_s1 [0:1], infsign_s1 [0:1];
    reg [79:0] mag_s2 [0:1];
    reg sign_s2 [0:1], nan_s2 [0:1], inf_s2 [0:1];
    reg [15:0] result_s3;
    reg [15:0] xa, xb;
    reg ai,bi,an,bn,az,bz,asign,bsign;
    integer lane;

    // All finite inputs are exact multiples of 2^-24 in either format.
    function [39:0] decode;
        input [15:0] x;
        input half;
        reg [39:0] m;
        begin
            if (half) begin
                m={29'b0,1'b1,x[9:0]};
                if(x[14:10]==0) decode={30'b0,x[9:0]};
                else decode=m << (x[14:10]-1);
            end else begin
                m={36'b0,1'b1,x[2:0]};
                if(x[6:3]==0) decode={37'b0,x[2:0]} << 15;
                else decode=m << (x[6:3]+14);
            end
        end
    endfunction

    // Shared encoder. Magnitude M is exact in units of 2^-48.
    function [15:0] encode;
        input [79:0] magnitude;
        input negative, is_nan, is_inf, half;
        integer k,msb,shift,exponent,fracbits,minshift,bias_shift;
        reg [79:0] q,r,h;
        reg [15:0] code;
        begin
            fracbits=half ? 10 : 3;
            minshift=half ? 24 : 39;
            bias_shift=half ? 23 : 38;
            msb=0;
            for(k=0;k<80;k=k+1) if(magnitude[k]) msb=k;
            shift=msb-fracbits;
            if(shift<minshift) shift=minshift;
            q=magnitude >> shift;
            r=magnitude-(q << shift);
            h=80'd1 << (shift-1);
            if((r>h)||((r==h)&&q[0])) q=q+1;
            if(q==(80'd1 << (fracbits+1))) begin q=q >> 1;shift=shift+1;end
            exponent=shift-bias_shift;
            if(half) begin
                if(q<1024) code={negative,5'b0,q[9:0]};
                else if(exponent>=31) code={negative,5'h1f,10'b0};
                else code={negative,exponent[4:0],q[9:0]};
                if(is_inf) code={negative,5'h1f,10'b0};
                if(is_nan) code=16'h7e00;
            end else begin
                if(q<8) code={8'b0,negative,4'b0,q[2:0]};
                else if((exponent>15)||((exponent==15)&&(q>=15))) code={8'b0,negative,7'h7e};
                else code={8'b0,negative,exponent[3:0],q[2:0]};
                if(is_nan) code=16'h007f;
            end
            encode=code;
        end
    endfunction

    always @(posedge clk or negedge rstn) begin
        if(!rstn) begin
            valid_pipe<=0;valid_out<=0;dc<=0;result_s3<=0;
            op_s1<=0;fmt_s1<=0;fmt_s2<=0;
            xa=0;xb=0;ai=0;bi=0;an=0;bn=0;az=0;bz=0;asign=0;bsign=0;
            for(lane=0;lane<2;lane=lane+1) begin
                a_s1[lane]<=0;b_s1[lane]<=0;sa_s1[lane]<=0;sb_s1[lane]<=0;
                nan_s1[lane]<=0;inf_s1[lane]<=0;infsign_s1[lane]<=0;
                mag_s2[lane]<=0;sign_s2[lane]<=0;nan_s2[lane]<=0;inf_s2[lane]<=0;
            end
        end else begin
            valid_pipe<={valid_pipe[1:0],valid_in};valid_out<=valid_pipe[2];
            op_s1<=op_mode;fmt_s1<=fp_format;fmt_s2<=fmt_s1;
            for(lane=0;lane<2;lane=lane+1) begin
                // S1 decode; lane 1 is inactive for binary16.
                if(fp_format) begin
                    xa=(lane==0) ? da : 16'b0;
                    xb=(lane==0) ? db : 16'b0;
                    asign=xa[15];bsign=xb[15];
                    ai=(xa[14:10]==31)&&(xa[9:0]==0);
                    bi=(xb[14:10]==31)&&(xb[9:0]==0);
                    an=(xa[14:10]==31)&&(xa[9:0]!=0);
                    bn=(xb[14:10]==31)&&(xb[9:0]!=0);
                    az=(xa[14:0]==0);bz=(xb[14:0]==0);
                end else begin
                    xa={8'b0,da[lane*8 +: 8]};xb={8'b0,db[lane*8 +: 8]};
                    asign=xa[7];bsign=xb[7];ai=0;bi=0;
                    an=(xa[6:0]==127);bn=(xb[6:0]==127);
                    az=(xa[6:0]==0);bz=(xb[6:0]==0);
                end
                a_s1[lane]<=(ai||an)?40'b0:decode(xa,fp_format);
                b_s1[lane]<=(bi||bn)?40'b0:decode(xb,fp_format);
                sa_s1[lane]<=asign;sb_s1[lane]<=bsign;
                nan_s1[lane]<=an||bn||(op_mode ? (ai&&bi&&(asign!=bsign)) : ((ai&&bz)||(bi&&az)));
                inf_s1[lane]<=ai||bi;
                infsign_s1[lane]<=op_mode ? (ai?asign:bsign) : (asign^bsign);
                // S2 shared exact arithmetic and special-value metadata.
                nan_s2[lane]<=nan_s1[lane];inf_s2[lane]<=inf_s1[lane];
                if(!op_s1) begin
                    mag_s2[lane]<={40'b0,a_s1[lane]}*{40'b0,b_s1[lane]};
                    sign_s2[lane]<=sa_s1[lane]^sb_s1[lane];
                end else if(sa_s1[lane]==sb_s1[lane]) begin
                    mag_s2[lane]<=({40'b0,a_s1[lane]}+{40'b0,b_s1[lane]}) << 24;
                    sign_s2[lane]<=sa_s1[lane];
                end else if(a_s1[lane]>=b_s1[lane]) begin
                    mag_s2[lane]<=({40'b0,a_s1[lane]}-{40'b0,b_s1[lane]}) << 24;
                    sign_s2[lane]<=(a_s1[lane]==b_s1[lane])?1'b0:sa_s1[lane];
                end else begin
                    mag_s2[lane]<=({40'b0,b_s1[lane]}-{40'b0,a_s1[lane]}) << 24;
                    sign_s2[lane]<=sb_s1[lane];
                end
                if(inf_s1[lane]) sign_s2[lane]<=infsign_s1[lane];
            end
            // S3 lane 0 encoder switches precision; no separate FP16 FPU.
            if(fmt_s2) result_s3<=encode(mag_s2[0],sign_s2[0],nan_s2[0],inf_s2[0],1'b1);
            else begin
                result_s3[7:0]<=encode(mag_s2[0],sign_s2[0],nan_s2[0],1'b0,1'b0);
                result_s3[15:8]<=encode(mag_s2[1],sign_s2[1],nan_s2[1],1'b0,1'b0);
            end
            // S4 output; bubbles hold dc and clear valid_out.
            if(valid_pipe[2]) dc<=result_s3;
        end
    end
endmodule

