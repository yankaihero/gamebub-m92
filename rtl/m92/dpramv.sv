`timescale 1ns / 1ps

module dualport_ram #(
    parameter width = 8,
    parameter widthad = 10
) (
    input  wire               clock_a,
    input  wire               wren_a,
    input  wire [widthad-1:0] address_a,
    input  wire [width-1:0]   data_a,
    output reg  [width-1:0]   q_a,

    input  wire               clock_b,
    input  wire               wren_b,
    input  wire [widthad-1:0] address_b,
    input  wire [width-1:0]   data_b,
    output reg  [width-1:0]   q_b
);
    (* ram_style = "block" *) reg [width-1:0] ram [0:(2**widthad)-1];

    always @(posedge clock_a) begin
        if (wren_a) begin
            ram[address_a] <= data_a;
            q_a <= data_a;
        end else begin
            q_a <= ram[address_a];
        end
    end

    always @(posedge clock_b) begin
        if (wren_b) begin
            ram[address_b] <= data_b;
            q_b <= data_b;
        end else begin
            q_b <= ram[address_b];
        end
    end
endmodule

module singleport_ram #(
    parameter width = 8,
    parameter widthad = 10,
    parameter name = "NONE"
) (
    input  wire               clock,
    input  wire               wren,
    input  wire [widthad-1:0] address,
    input  wire [width-1:0]   data,
    output reg  [width-1:0]   q
);
    (* ram_style = "block" *) reg [width-1:0] ram [0:(2**widthad)-1];
    reg [width-1:0] q_int;

    always @(posedge clock) begin
        if (wren) ram[address] <= data;
        q_int <= ram[address];
        q     <= q_int;
    end
endmodule

module singleport_unreg_ram #(
    parameter width = 8,
    parameter widthad = 10,
    parameter name = "NONE"
) (
    input  wire               clock,
    input  wire               wren,
    input  wire [widthad-1:0] address,
    input  wire [width-1:0]   data,
    output reg  [width-1:0]   q
);
    (* ram_style = "block" *) reg [width-1:0] ram [0:(2**widthad)-1];

    always @(posedge clock) begin
        if (wren) ram[address] <= data;
        q <= ram[address];
    end
endmodule
