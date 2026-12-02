module objram(
    input clk,
    input [10:0] addr,
    input we,
    input [15:0] data,
    output logic [15:0] q,
    output reg [63:0] q64
);
    wire [1:0] col = addr[1:0];
    wire [8:0] word_addr = addr[10:2];
    (* ram_style = "block" *) reg [63:0] ram [0:511];

    always @(posedge clk) begin
        if (we) begin
            case (col)
                2'd0: ram[word_addr][15:0]  <= data;
                2'd1: ram[word_addr][31:16] <= data;
                2'd2: ram[word_addr][47:32] <= data;
                2'd3: ram[word_addr][63:48] <= data;
            endcase
        end
        q64 <= ram[word_addr];
    end

    assign q = (col == 2'd0) ? q64[15:0]  :
               (col == 2'd1) ? q64[31:16] :
               (col == 2'd2) ? q64[47:32] : q64[63:48];
endmodule
