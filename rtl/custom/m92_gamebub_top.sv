`timescale 1ns / 1ps
import m92_pkg::*;

module m92_gamebub_top (
  input  logic               clock,
  input  logic               reset,
  input  logic               clocks_clockIn50M,
  output logic               clocks_clockOutSystem,
  output logic               clocks_clockOutDisplay,
  output logic               clocks_clockOutSpi,
  output logic               clocks_locked,
  output logic        [4:0]  video_data_r,
  output logic        [4:0]  video_data_g,
  output logic        [4:0]  video_data_b,
  output logic               video_dataEnable,
  output logic               video_vblank,
  output logic               video_hblank,
  input  logic               host_mem_enable,
  input  logic               host_mem_write,
  output logic               host_mem_done,
  input  logic        [31:0] host_mem_address,
  output logic        [31:0] host_mem_dataRead,
  input  logic        [31:0] host_mem_dataWrite,
  input  logic               host_commandHost_request,
  output logic               host_commandHost_busy,
  output logic               host_commandHost_done,
  output logic               host_commandHost_error,
  output logic               host_commandCore_request,
  input  logic               host_commandCore_busy,
  input  logic               host_commandCore_done,
  input  logic               host_commandCore_error,
  output logic signed [15:0] audio_left,
  output logic signed [15:0] audio_right,
  input  logic               input_buttons_a,
  input  logic               input_buttons_b,
  input  logic               input_buttons_x,
  input  logic               input_buttons_y,
  input  logic               input_buttons_up,
  input  logic               input_buttons_down,
  input  logic               input_buttons_left,
  input  logic               input_buttons_right,
  input  logic               input_buttons_l,
  input  logic               input_buttons_r,
  input  logic               input_buttons_start,
  input  logic               input_buttons_select,
  output logic               sdram_clock,
  output logic               sdram_cke,
  output logic               sdram_cs,
  output logic               sdram_ras,
  output logic               sdram_cas,
  output logic               sdram_we,
  output logic        [1:0]  sdram_dqm,
  output logic        [1:0]  sdram_bank,
  output logic        [12:0] sdram_address,
  input  logic        [15:0] sdram_dataIn,
  output logic        [15:0] sdram_dataOut,
  output logic               sdram_dataDir,
  output logic               sram_ceN,
  output logic               sram_weN,
  output logic               sram_oeN,
  output logic        [1:0]  sram_writeMaskN,
  output logic        [17:0] sram_address,
  input  logic        [15:0] sram_dataIn,
  output logic        [15:0] sram_dataOut,
  output logic               sram_dataDir
);

  // 1. MMCM: 50MHz * 24 = 1200MHz VCO -> 120M(RAM) / 40M(SYS) / 33.33M(DPI) / 200M(SPI) / 120M-90(SDRAM)
  wire clk_fb, clk120_raw, clk40_raw, clk_dpi_raw, clk_spi_raw, clk_sdr_raw, pll_locked;
  MMCME2_BASE #(
    .BANDWIDTH("OPTIMIZED"), .CLKFBOUT_MULT_F(24.0), .CLKIN1_PERIOD(20.0),
    .DIVCLK_DIVIDE(1), .CLKOUT0_DIVIDE_F(10.0), .CLKOUT1_DIVIDE(30),
    .CLKOUT2_DIVIDE(36), .CLKOUT3_DIVIDE(6), .CLKOUT5_DIVIDE(10), .CLKOUT5_PHASE(-90.0)
  ) u_mmcm (
    .CLKOUT0(clk120_raw), .CLKOUT1(clk40_raw), .CLKOUT2(clk_dpi_raw),
    .CLKOUT3(clk_spi_raw), .CLKOUT4(), .CLKOUT5(clk_sdr_raw),
    .CLKFBOUT(clk_fb), .LOCKED(pll_locked), .CLKIN1(clocks_clockIn50M),
    .PWRDWN(1'b0), .RST(1'b0), .CLKFBIN(clk_fb)
  );

  wire clk120, clk40;
  BUFG b120 (.I(clk120_raw),  .O(clk120));
  BUFG b40  (.I(clk40_raw),   .O(clk40));
  BUFG bdpi (.I(clk_dpi_raw), .O(clocks_clockOutDisplay));
  BUFG bspi (.I(clk_spi_raw), .O(clocks_clockOutSpi));
  BUFG bsdr (.I(clk_sdr_raw), .O(sdram_clock));

  assign clocks_clockOutSystem = clk40;
  assign clocks_locked         = pll_locked;

  reg [3:0] rst40_sr = 4'hF;
  always @(posedge clk40) rst40_sr <= {rst40_sr[2:0], reset | ~pll_locked};
  wire rst40 = rst40_sr[3];

  // 2. HostV0 Bridge + 32-bit -> 8-bit ROM Streamer
  reg        core_running  = 1'b0;
  reg        dl_active_r   = 1'b0;
  reg  [2:0] host_status_r = 3'd2;
  reg [31:0] cmd_mem [0:15];
  reg [31:0] user_reg_0    = 32'd0;
  reg [31:0] user_reg_1000 = 32'd0;
  reg [31:0] user_reg_1004 = 32'd0;
  reg [31:0] user_reg_2000 = 32'd0;
  reg  [7:0] soft_rst_cnt  = 8'd0;

  reg        mem_done_r    = 1'b0;
  reg [31:0] mem_rdata_r   = 32'd0;
  reg  [1:0] cmd_state     = 2'd0;
  reg        cmd_busy_r    = 1'b0;
  reg        cmd_done_r    = 1'b0;
  reg        cmd_err_r     = 1'b0;

  reg        rom_busy      = 1'b0;
  reg [11:0] rom_timeout   = 12'd0;
  reg        ioctl_wr      = 1'b0;
  reg  [7:0] ioctl_data    = 8'd0;
  reg  [1:0] byte_idx      = 2'd0;
  reg [31:0] rom_word      = 32'd0;
  wire       ioctl_wait;
  integer    ci;

  always @(posedge clk40) begin
    if (rst40) begin
      core_running  <= 1'b0;
      dl_active_r   <= 1'b0;
      host_status_r <= 3'd2;
      user_reg_0    <= 32'd0;
      user_reg_1000 <= 32'd0;
      user_reg_1004 <= 32'd0;
      user_reg_2000 <= 32'd0;
      soft_rst_cnt  <= 8'd0;
      mem_done_r    <= 1'b0;
      cmd_state     <= 2'd0;
      cmd_busy_r    <= 1'b0;
      cmd_done_r    <= 1'b0;
      cmd_err_r     <= 1'b0;
      rom_busy      <= 1'b0;
      ioctl_wr      <= 1'b0;
      byte_idx      <= 2'd0;
      for (ci = 0; ci < 16; ci = ci + 1) cmd_mem[ci] <= 32'd0;
    end else begin
      mem_done_r <= 1'b0;
      ioctl_wr   <= 1'b0;
      if (soft_rst_cnt != 8'd0) soft_rst_cnt <= soft_rst_cnt - 8'd1;

      if (rom_busy) begin
        rom_timeout <= rom_timeout + 12'd1;
        if (rom_timeout == 12'hFFF) begin
          rom_busy    <= 1'b0;
          rom_timeout <= 12'd0;
          mem_done_r  <= 1'b1;
        end else if (!ioctl_wait && !ioctl_wr) begin
          rom_timeout <= 12'd0;
          ioctl_wr   <= 1'b1;
          ioctl_data <= rom_word[byte_idx*8 +: 8];
          if (byte_idx == 2'd3) begin
            rom_busy   <= 1'b0;
            mem_done_r <= 1'b1;
          end else begin
            byte_idx <= byte_idx + 2'd1;
          end
        end
      end else if (host_mem_enable && !mem_done_r) begin
        if (host_mem_write) begin
          if (host_mem_address[31:28] == 4'h1) begin
            dl_active_r <= 1'b1;
            rom_word    <= host_mem_dataWrite;
            byte_idx    <= 2'd0;
            rom_busy    <= 1'b1;
          end else if (host_mem_address[31:12] == 20'hF0000) begin
            mem_done_r <= 1'b1;
            cmd_mem[host_mem_address[5:2]] <= host_mem_dataWrite;
          end else begin
            mem_done_r <= 1'b1;
            if (host_mem_address[15:0] == 16'h0000)      user_reg_0    <= host_mem_dataWrite;
            else if (host_mem_address[15:0] == 16'h1000) user_reg_1000 <= host_mem_dataWrite;
            else if (host_mem_address[15:0] == 16'h1004) user_reg_1004 <= host_mem_dataWrite;
            else if (host_mem_address[15:0] == 16'h2000) begin
              user_reg_2000 <= host_mem_dataWrite;
              if (host_mem_dataWrite[0]) soft_rst_cnt <= 8'hFF;
            end
          end
        end else begin
          mem_done_r <= 1'b1;
          if (host_mem_address[31:12] == 20'hF0000)      mem_rdata_r <= cmd_mem[host_mem_address[5:2]];
          else if (host_mem_address[15:0] == 16'h0000)   mem_rdata_r <= user_reg_0;
          else if (host_mem_address[15:0] == 16'h1000)   mem_rdata_r <= user_reg_1000;
          else if (host_mem_address[15:0] == 16'h1004)   mem_rdata_r <= user_reg_1004;
          else if (host_mem_address[15:0] == 16'h2000)   mem_rdata_r <= user_reg_2000;
          else                                           mem_rdata_r <= {29'd0, host_status_r};
        end
      end

      case (cmd_state)
        2'd0: begin
          cmd_done_r <= 1'b0;
          cmd_err_r  <= 1'b0;
          if (host_commandHost_request) begin
            cmd_busy_r <= 1'b1;
            cmd_state  <= 2'd1;
          end
        end
        2'd1: begin
          case (cmd_mem[0][15:0])
            16'h0000: cmd_mem[0] <= {29'd0, host_status_r};
            16'h0100: begin dl_active_r <= 1'b0; core_running <= 1'b1; host_status_r <= 3'd4; end
            16'h0101: begin core_running <= 1'b0; host_status_r <= 3'd3; end
            16'h0102: begin dl_active_r <= 1'b0; core_running <= 1'b0; host_status_r <= 3'd3; end
            16'h0300: dl_active_r <= 1'b1;
            16'h0301: dl_active_r <= 1'b0;
            16'h0302: cmd_mem[0]  <= 32'd0;
            default: ;
          endcase
          cmd_busy_r <= 1'b0;
          cmd_done_r <= 1'b1;
          cmd_state  <= 2'd2;
        end
        2'd2: begin
          if (!host_commandHost_request) begin
            cmd_done_r <= 1'b0;
            cmd_state  <= 2'd0;
          end
        end
        default: cmd_state <= 2'd0;
      endcase
    end
  end

  assign host_mem_done            = mem_done_r;
  assign host_mem_dataRead        = mem_rdata_r;
  assign host_commandHost_busy    = cmd_busy_r;
  assign host_commandHost_done    = cmd_done_r;
  assign host_commandHost_error   = cmd_err_r;
  assign host_commandCore_request = 1'b0;

  // 3. M92 ROM Loader & 4-Channel SDRAM Connection (clk120)
  wire [24:0] sdr_rom_addr, sdr_sprite_addr, sdr_bg_addr, sdr_cpu_addr, sdr_audio_addr;
  wire [15:0] sdr_rom_data;
  wire [31:0] sdr_bg_dout;
  wire [63:0] sdr_sprite_dout, sdr_cpu_dout, sdr_audio_dout;
  wire  [1:0] sdr_rom_be;
  wire        sdr_rom_req, sdr_sprite_req, sdr_bg_req, sdr_cpu_req, sdr_audio_req;
  wire        sdr_sprite_rdy, sdr_bg_rdy, sdr_ch3_rdy, sdr_audio_rdy, sdr_sprite_refresh;
  wire [19:0] bram_addr;
  wire  [7:0] bram_data;
  wire  [4:0] bram_cs;
  wire        bram_wr;
  board_cfg_t board_cfg;

  rom_loader u_loader (
    .sys_clk(clk40), .ram_clk(clk120),
    .ioctl_wr(ioctl_wr), .ioctl_data(ioctl_data), .ioctl_wait(ioctl_wait),
    .sdr_addr(sdr_rom_addr), .sdr_data(sdr_rom_data), .sdr_be(sdr_rom_be),
    .sdr_req(sdr_rom_req), .sdr_rdy(sdr_ch3_rdy),
    .bram_addr(bram_addr), .bram_data(bram_data), .bram_cs(bram_cs), .bram_wr(bram_wr),
    .board_cfg(board_cfg)
  );

  wire [24:0] ch3_addr = dl_active_r ? sdr_rom_addr : sdr_cpu_addr;
  wire  [1:0] ch3_be   = dl_active_r ? sdr_rom_be   : 2'b00;
  wire        ch3_rnw  = dl_active_r ? 1'b0         : 1'b1;
  wire        ch3_req  = dl_active_r ? sdr_rom_req  : sdr_cpu_req;

  sdram u_sdram (
    .init(~pll_locked), .clk(clk120), .doRefresh(dl_active_r ? 1'b1 : sdr_sprite_refresh),
    .SDRAM_DQ_IN(sdram_dataIn), .SDRAM_DQ_OUT(sdram_dataOut), .SDRAM_DQ_DIR(sdram_dataDir),
    .SDRAM_A(sdram_address), .SDRAM_DQML(sdram_dqm[0]), .SDRAM_DQMH(sdram_dqm[1]),
    .SDRAM_BA(sdram_bank), .SDRAM_nCS(sdram_cs), .SDRAM_nWE(sdram_we),
    .SDRAM_nRAS(sdram_ras), .SDRAM_nCAS(sdram_cas), .SDRAM_CKE(sdram_cke),
    .ch1_addr({2'b00, sdr_bg_addr[24:1]}),     .ch1_dout(sdr_bg_dout),     .ch1_req(sdr_bg_req),     .ch1_ready(sdr_bg_rdy),
    .ch2_addr({2'b00, sdr_sprite_addr[24:1]}), .ch2_dout(sdr_sprite_dout), .ch2_req(sdr_sprite_req), .ch2_ready(sdr_sprite_rdy),
    .ch3_addr({2'b00, ch3_addr[24:1]}),        .ch3_dout(sdr_cpu_dout),    .ch3_din(sdr_rom_data),
    .ch3_be(ch3_be), .ch3_req(ch3_req), .ch3_rnw(ch3_rnw), .ch3_ready(sdr_ch3_rdy),
    .ch4_addr({2'b00, sdr_audio_addr[24:1]}),  .ch4_dout(sdr_audio_dout),  .ch4_req(sdr_audio_req),  .ch4_ready(sdr_audio_rdy)
  );

  // 4. Irem M92 Core
  wire ce_pix, HSync, VSync, HBlank, VBlank;
  wire [7:0] R, G, B;
  wire signed [15:0] m92_audio_l, m92_audio_r;
  wire core_rst_n = core_running && !dl_active_r && !rst40 && (soft_rst_cnt == 8'd0);

  wire [9:0] p1_in = {
    2'b00,
    input_buttons_x, input_buttons_y, input_buttons_a, input_buttons_b,
    input_buttons_up, input_buttons_down, input_buttons_left, input_buttons_right
  };

  m92 u_m92 (
    .clk_sys(clk40), .clk_ram(clk120),
    .reset_n(core_rst_n), .ce_pix(ce_pix),
    .board_cfg(board_cfg), .z80_reset_n(core_rst_n),
    .R(R), .G(G), .B(B), .HSync(HSync), .VSync(VSync), .HBlank(HBlank), .VBlank(VBlank),
    .AUDIO_L(m92_audio_l), .AUDIO_R(m92_audio_r),
    .coin({3'b000, input_buttons_select}),
    .start_buttons({3'b000, input_buttons_start}),
    .p1_input(p1_in), .p2_input(10'd0), .p3_input(10'd0), .p4_input(10'd0),
    .dip_sw(24'h000000),
    .pause_rq(1'b0), .cpu_paused(), .cpu_turbo(1'b0), .sample_attn(2'd0),
    .sdr_sprite_addr(sdr_sprite_addr), .sdr_sprite_dout(sdr_sprite_dout),
    .sdr_sprite_req(sdr_sprite_req), .sdr_sprite_rdy(sdr_sprite_rdy), .sdr_sprite_refresh(sdr_sprite_refresh),
    .sdr_bg_addr(sdr_bg_addr), .sdr_bg_dout(sdr_bg_dout), .sdr_bg_req(sdr_bg_req), .sdr_bg_rdy(sdr_bg_rdy),
    .sdr_cpu_addr(sdr_cpu_addr), .sdr_cpu_dout(sdr_cpu_dout), .sdr_cpu_req(sdr_cpu_req), .sdr_cpu_rdy(sdr_ch3_rdy),
    .sdr_audio_addr(sdr_audio_addr), .sdr_audio_dout(sdr_audio_dout), .sdr_audio_req(sdr_audio_req), .sdr_audio_rdy(sdr_audio_rdy),
    .clk_bram(clk40), .bram_wr(bram_wr), .bram_data(bram_data), .bram_addr(bram_addr), .bram_cs(bram_cs),
    .ioctl_download(1'b0), .ioctl_index(16'd0), .ioctl_wr(1'b0), .ioctl_addr(27'd0), .ioctl_dout(8'd0),
    .ioctl_upload(1'b0), .ioctl_upload_index(), .ioctl_din(), .ioctl_rd(1'b0), .ioctl_upload_req(),
    .hs_address(20'd0), .hs_din(8'd0), .hs_dout(), .hs_write(1'b0), .hs_read(1'b0),
    .dbg_en_layers(3'b111), .dbg_solid_sprites(1'b0), .en_sprites(1'b1),
    .en_audio_filters(user_reg_1004[0]), .sprite_freeze(1'b0),
    .sram_ceN(sram_ceN), .sram_weN(sram_weN), .sram_oeN(sram_oeN),
    .sram_writeMaskN(sram_writeMaskN), .sram_address(sram_address),
    .sram_dataIn(sram_dataIn), .sram_dataOut(sram_dataOut), .sram_dataDir(sram_dataDir)
  );

  assign audio_left  = core_rst_n ? m92_audio_l : 16'sd0;
  assign audio_right = core_rst_n ? m92_audio_r : 16'sd0;

  reg [8:0] line_px = 9'd0;
  always @(posedge clk40) begin
    if (HBlank || VBlank)
      line_px <= 9'd0;
    else if (ce_pix && line_px < 9'd320)
      line_px <= line_px + 9'd1;
  end

  assign video_data_r     = R[7:3];
  assign video_data_g     = G[7:3];
  assign video_data_b     = B[7:3];
  assign video_dataEnable = ce_pix && !HBlank && !VBlank && (line_px < 9'd320);
  assign video_hblank     = HBlank;
  assign video_vblank     = VBlank;
endmodule
