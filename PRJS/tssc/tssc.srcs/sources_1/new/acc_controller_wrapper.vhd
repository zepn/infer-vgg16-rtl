----------------------------------------------------------------------------------
-- Module Name: acc_controller_axi_wrapper - rtl
-- Description: Complete AMBA AXI4-Lite Slave (S_AXI) + AXI4 Full Master (M_AXI)
--              Wrapper for acc_controller (VGG16 TSSC)
--              - S_AXI (Slave, 256 KB): Control, Status, Bias BRAM, I/O Buf, Config
--              - M_AXI (Master, 32-bit): 4 KB Direct-Mapped Weight Cache -> PS DDR
--              - Clock Gating: Xilinx BUFGCE freezes core_clk on weight cache miss
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

library UNISIM;
use UNISIM.VComponents.all;

entity acc_controller_axi_wrapper is
    generic (
        -- acc_controller generics
        MAX_LAYERS          : integer := 32;
        BUF_AW              : integer := 14;  -- 2^14 = 16,384 bytes
        W_AW                : integer := 28;  -- 2^28 = 256 MB weight address space
        B_AW                : integer := 12;  -- 2^12 = 4,096 x 32-bit bias words (16 KB)
        TSSC_EN             : integer := 1;
        -- AXI4-Lite Slave generics (PS -> PL Control/Data)
        C_S_AXI_DATA_WIDTH  : integer := 32;
        C_S_AXI_ADDR_WIDTH  : integer := 18;  -- 256 KB window
        -- AXI4 Full Master generics (PL Weight Cache -> PS DDR HP/HPC)
        C_M_AXI_ADDR_WIDTH  : integer := 32;
        C_M_AXI_DATA_WIDTH  : integer := 32;
        C_M_AXI_ID_WIDTH    : integer := 1
    );
    port (
        -- Global Clock & Reset
        S_AXI_ACLK          : in  std_logic;
        S_AXI_ARESETN       : in  std_logic;

        -- =====================================================================
        -- AXI4-Lite Slave Interface (S_AXI): Registers, Bias, Buffer, Config
        -- =====================================================================
        S_AXI_AWADDR        : in  std_logic_vector(C_S_AXI_ADDR_WIDTH-1 downto 0);
        S_AXI_AWPROT        : in  std_logic_vector(2 downto 0);
        S_AXI_AWVALID       : in  std_logic;
        S_AXI_AWREADY       : out std_logic;

        S_AXI_WDATA         : in  std_logic_vector(C_S_AXI_DATA_WIDTH-1 downto 0);
        S_AXI_WSTRB         : in  std_logic_vector((C_S_AXI_DATA_WIDTH/8)-1 downto 0);
        S_AXI_WVALID        : in  std_logic;
        S_AXI_WREADY        : out std_logic;

        S_AXI_BRESP         : out std_logic_vector(1 downto 0);
        S_AXI_BVALID        : out std_logic;
        S_AXI_BREADY        : in  std_logic;

        S_AXI_ARADDR        : in  std_logic_vector(C_S_AXI_ADDR_WIDTH-1 downto 0);
        S_AXI_ARPROT        : in  std_logic_vector(2 downto 0);
        S_AXI_ARVALID       : in  std_logic;
        S_AXI_ARREADY       : out std_logic;

        S_AXI_RDATA         : out std_logic_vector(C_S_AXI_DATA_WIDTH-1 downto 0);
        S_AXI_RRESP         : out std_logic_vector(1 downto 0);
        S_AXI_RVALID        : out std_logic;
        S_AXI_RREADY        : in  std_logic;

        -- =====================================================================
        -- AXI4 Full Master Interface (M_AXI): Weight Cache Refill from PS DDR
        -- =====================================================================
        M_AXI_ARID          : out std_logic_vector(C_M_AXI_ID_WIDTH-1 downto 0);
        M_AXI_ARADDR        : out std_logic_vector(C_M_AXI_ADDR_WIDTH-1 downto 0);
        M_AXI_ARLEN         : out std_logic_vector(7 downto 0);
        M_AXI_ARSIZE        : out std_logic_vector(2 downto 0);
        M_AXI_ARBURST       : out std_logic_vector(1 downto 0);
        M_AXI_ARLOCK        : out std_logic;
        M_AXI_ARCACHE       : out std_logic_vector(3 downto 0);
        M_AXI_ARPROT        : out std_logic_vector(2 downto 0);
        M_AXI_ARQOS         : out std_logic_vector(3 downto 0);
        M_AXI_ARVALID       : out std_logic;
        M_AXI_ARREADY       : in  std_logic;

        M_AXI_RID           : in  std_logic_vector(C_M_AXI_ID_WIDTH-1 downto 0);
        M_AXI_RDATA         : in  std_logic_vector(C_M_AXI_DATA_WIDTH-1 downto 0);
        M_AXI_RRESP         : in  std_logic_vector(1 downto 0);
        M_AXI_RLAST         : in  std_logic;
        M_AXI_RVALID        : in  std_logic;
        M_AXI_RREADY        : out std_logic;

        -- Interrupt to PS (IRQ_F2P)
        irq                 : out std_logic
    );
end acc_controller_axi_wrapper;

architecture rtl of acc_controller_axi_wrapper is

    -- =========================================================================
    -- Vivado IP Integrator Interface Attributes
    -- =========================================================================
    attribute X_INTERFACE_INFO      : string;
    attribute X_INTERFACE_PARAMETER : string;

    attribute X_INTERFACE_INFO of S_AXI_ACLK    : signal is "xilinx.com:signal:clock:1.0 S_AXI_ACLK CLK";
    attribute X_INTERFACE_PARAMETER of S_AXI_ACLK : signal is "ASSOCIATED_BUSIF S_AXI:M_AXI, ASSOCIATED_RESET S_AXI_ARESETN";

    attribute X_INTERFACE_INFO of S_AXI_ARESETN : signal is "xilinx.com:signal:reset:1.0 S_AXI_ARESETN RST";
    attribute X_INTERFACE_PARAMETER of S_AXI_ARESETN : signal is "POLARITY ACTIVE_LOW";

    attribute X_INTERFACE_INFO of irq           : signal is "xilinx.com:signal:interrupt:1.0 irq INTERRUPT";
    attribute X_INTERFACE_PARAMETER of irq    : signal is "SENSITIVITY LEVEL_HIGH";

    -- S_AXI (AXI4-Lite Slave)
    attribute X_INTERFACE_INFO of S_AXI_AWADDR  : signal is "xilinx.com:interface:aximm:1.0 S_AXI AWADDR";
    attribute X_INTERFACE_INFO of S_AXI_AWPROT  : signal is "xilinx.com:interface:aximm:1.0 S_AXI AWPROT";
    attribute X_INTERFACE_INFO of S_AXI_AWVALID : signal is "xilinx.com:interface:aximm:1.0 S_AXI AWVALID";
    attribute X_INTERFACE_INFO of S_AXI_AWREADY : signal is "xilinx.com:interface:aximm:1.0 S_AXI AWREADY";
    attribute X_INTERFACE_INFO of S_AXI_WDATA   : signal is "xilinx.com:interface:aximm:1.0 S_AXI WDATA";
    attribute X_INTERFACE_INFO of S_AXI_WSTRB   : signal is "xilinx.com:interface:aximm:1.0 S_AXI WSTRB";
    attribute X_INTERFACE_INFO of S_AXI_WVALID  : signal is "xilinx.com:interface:aximm:1.0 S_AXI WVALID";
    attribute X_INTERFACE_INFO of S_AXI_WREADY  : signal is "xilinx.com:interface:aximm:1.0 S_AXI WREADY";
    attribute X_INTERFACE_INFO of S_AXI_BRESP   : signal is "xilinx.com:interface:aximm:1.0 S_AXI BRESP";
    attribute X_INTERFACE_INFO of S_AXI_BVALID  : signal is "xilinx.com:interface:aximm:1.0 S_AXI BVALID";
    attribute X_INTERFACE_INFO of S_AXI_BREADY  : signal is "xilinx.com:interface:aximm:1.0 S_AXI BREADY";
    attribute X_INTERFACE_INFO of S_AXI_ARADDR  : signal is "xilinx.com:interface:aximm:1.0 S_AXI ARADDR";
    attribute X_INTERFACE_INFO of S_AXI_ARPROT  : signal is "xilinx.com:interface:aximm:1.0 S_AXI ARPROT";
    attribute X_INTERFACE_INFO of S_AXI_ARVALID : signal is "xilinx.com:interface:aximm:1.0 S_AXI ARVALID";
    attribute X_INTERFACE_INFO of S_AXI_ARREADY : signal is "xilinx.com:interface:aximm:1.0 S_AXI ARREADY";
    attribute X_INTERFACE_INFO of S_AXI_RDATA   : signal is "xilinx.com:interface:aximm:1.0 S_AXI RDATA";
    attribute X_INTERFACE_INFO of S_AXI_RRESP   : signal is "xilinx.com:interface:aximm:1.0 S_AXI RRESP";
    attribute X_INTERFACE_INFO of S_AXI_RVALID  : signal is "xilinx.com:interface:aximm:1.0 S_AXI RVALID";
    attribute X_INTERFACE_INFO of S_AXI_RREADY  : signal is "xilinx.com:interface:aximm:1.0 S_AXI RREADY";
    attribute X_INTERFACE_PARAMETER of S_AXI_AWADDR : signal is "PROTOCOL AXI4LITE, DATA_WIDTH 32, ADDR_WIDTH 18, READ_WRITE_MODE READ_WRITE, HAS_BURST 0, HAS_LOCK 0, HAS_PROT 1, HAS_CACHE 0, HAS_QOS 0, HAS_REGION 0, HAS_WSTRB 1, HAS_BRESP 1, HAS_RRESP 1";

    -- M_AXI (AXI4 Full Read-Only Master)
    attribute X_INTERFACE_INFO of M_AXI_ARID    : signal is "xilinx.com:interface:aximm:1.0 M_AXI ARID";
    attribute X_INTERFACE_INFO of M_AXI_ARADDR  : signal is "xilinx.com:interface:aximm:1.0 M_AXI ARADDR";
    attribute X_INTERFACE_INFO of M_AXI_ARLEN   : signal is "xilinx.com:interface:aximm:1.0 M_AXI ARLEN";
    attribute X_INTERFACE_INFO of M_AXI_ARSIZE  : signal is "xilinx.com:interface:aximm:1.0 M_AXI ARSIZE";
    attribute X_INTERFACE_INFO of M_AXI_ARBURST : signal is "xilinx.com:interface:aximm:1.0 M_AXI ARBURST";
    attribute X_INTERFACE_INFO of M_AXI_ARLOCK  : signal is "xilinx.com:interface:aximm:1.0 M_AXI ARLOCK";
    attribute X_INTERFACE_INFO of M_AXI_ARCACHE : signal is "xilinx.com:interface:aximm:1.0 M_AXI ARCACHE";
    attribute X_INTERFACE_INFO of M_AXI_ARPROT  : signal is "xilinx.com:interface:aximm:1.0 M_AXI ARPROT";
    attribute X_INTERFACE_INFO of M_AXI_ARQOS   : signal is "xilinx.com:interface:aximm:1.0 M_AXI ARQOS";
    attribute X_INTERFACE_INFO of M_AXI_ARVALID : signal is "xilinx.com:interface:aximm:1.0 M_AXI ARVALID";
    attribute X_INTERFACE_INFO of M_AXI_ARREADY : signal is "xilinx.com:interface:aximm:1.0 M_AXI ARREADY";
    attribute X_INTERFACE_INFO of M_AXI_RID     : signal is "xilinx.com:interface:aximm:1.0 M_AXI RID";
    attribute X_INTERFACE_INFO of M_AXI_RDATA   : signal is "xilinx.com:interface:aximm:1.0 M_AXI RDATA";
    attribute X_INTERFACE_INFO of M_AXI_RRESP   : signal is "xilinx.com:interface:aximm:1.0 M_AXI RRESP";
    attribute X_INTERFACE_INFO of M_AXI_RLAST   : signal is "xilinx.com:interface:aximm:1.0 M_AXI RLAST";
    attribute X_INTERFACE_INFO of M_AXI_RVALID  : signal is "xilinx.com:interface:aximm:1.0 M_AXI RVALID";
    attribute X_INTERFACE_INFO of M_AXI_RREADY  : signal is "xilinx.com:interface:aximm:1.0 M_AXI RREADY";
    attribute X_INTERFACE_PARAMETER of M_AXI_ARADDR : signal is "PROTOCOL AXI4, DATA_WIDTH 32, ADDR_WIDTH 32, ID_WIDTH 1, READ_WRITE_MODE READ_ONLY, HAS_BURST 1, HAS_LOCK 1, HAS_PROT 1, HAS_CACHE 1, HAS_QOS 1, HAS_RRESP 1";

    -- Core Component Declaration
    component acc_controller is
        generic (
            MAX_LAYERS  : integer := 32;
            BUF_AW      : integer := 14;
            W_AW        : integer := 28;
            B_AW        : integer := 12;
            TSSC_EN     : integer := 1
        );
        port (
            clk         : in  std_logic;
            rst_n       : in  std_logic;
            start       : in  std_logic;
            busy        : out std_logic;
            done        : out std_logic;
            cfg_wren    : in  std_logic;
            cfg_addr    : in  std_logic_vector(15 downto 0);
            cfg_wdata   : in  std_logic_vector(31 downto 0);
            ld_en       : in  std_logic;
            ld_addr     : in  std_logic_vector(BUF_AW-1 downto 0);
            ld_data     : in  std_logic_vector(7 downto 0);
            rd_addr     : in  std_logic_vector(BUF_AW-1 downto 0);
            rd_data     : out std_logic_vector(7 downto 0);
            out_size    : out std_logic_vector(31 downto 0);
            w_addr      : out std_logic_vector(W_AW-1 downto 0);
            w_data      : in  std_logic_vector(7 downto 0);
            b_addr      : out std_logic_vector(B_AW-1 downto 0);
            b_data      : in  std_logic_vector(31 downto 0);
            proto_err   : out std_logic
        );
    end component acc_controller;

    -- =========================================================================
    -- AXI4-Lite Slave Handshake Signals
    -- =========================================================================
    signal axi_awready      : std_logic := '0';
    signal axi_wready       : std_logic := '0';
    signal axi_bvalid       : std_logic := '0';
    signal axi_arready      : std_logic := '0';
    signal axi_rvalid       : std_logic := '0';
    signal axi_rdata        : std_logic_vector(31 downto 0) := (others => '0');

    signal aw_done          : std_logic := '0';
    signal w_done           : std_logic := '0';
    signal awaddr_reg       : std_logic_vector(C_S_AXI_ADDR_WIDTH-1 downto 0) := (others => '0');
    signal wdata_reg        : std_logic_vector(31 downto 0) := (others => '0');
    signal wstrb_reg        : std_logic_vector(3 downto 0)  := (others => '0');

    signal aw_fire          : std_logic;
    signal w_fire           : std_logic;
    signal write_commit     : std_logic;
    signal eff_awaddr       : std_logic_vector(C_S_AXI_ADDR_WIDTH-1 downto 0);
    signal eff_wdata        : std_logic_vector(31 downto 0);
    signal eff_wstrb        : std_logic_vector(3 downto 0);

    -- =========================================================================
    -- Control, Status & Base Address Registers
    -- =========================================================================
    signal soft_rst_n_reg   : std_logic := '1';
    signal irq_en_reg       : std_logic := '0';
    signal cache_en_reg     : std_logic := '0';
    signal cache_flush_puls : std_logic := '0';
    signal cfg_word_mode    : std_logic := '1';
    signal weight_base_addr : std_logic_vector(31 downto 0) := (others => '0');

    signal start_pending    : std_logic := '0';
    signal done_sticky      : std_logic := '0';
    signal proto_err_sticky : std_logic := '0';
    signal axi_rd_err_sticky: std_logic := '0';

    -- =========================================================================
    -- Core Clock Gating & Core Interface Signals
    -- =========================================================================
    signal core_clk         : std_logic;
    signal core_clk_ce      : std_logic;
    signal core_rst_n       : std_logic;
    signal core_start       : std_logic := '0';
    signal core_busy        : std_logic;
    signal core_done        : std_logic;
    signal core_proto_err   : std_logic;
    signal core_out_size    : std_logic_vector(31 downto 0);

    signal core_cfg_wren    : std_logic := '0';
    signal core_cfg_addr    : std_logic_vector(15 downto 0) := (others => '0');
    signal core_cfg_wdata   : std_logic_vector(31 downto 0) := (others => '0');

    signal core_ld_en       : std_logic := '0';
    signal core_ld_addr     : std_logic_vector(BUF_AW-1 downto 0) := (others => '0');
    signal core_ld_data     : std_logic_vector(7 downto 0) := (others => '0');

    signal core_rd_addr     : std_logic_vector(BUF_AW-1 downto 0);
    signal core_rd_data     : std_logic_vector(7 downto 0);

    signal core_w_addr      : std_logic_vector(W_AW-1 downto 0);
    signal core_w_data      : std_logic_vector(7 downto 0);
    signal core_b_addr      : std_logic_vector(B_AW-1 downto 0);
    signal core_b_data      : std_logic_vector(31 downto 0) := (others => '0');

    -- =========================================================================
    -- Bias ROM BRAM (2^B_AW x 32-bit, Negedge Read for 0-Cycle Latency)
    -- =========================================================================
    type bias_ram_t is array (0 to (2**B_AW)-1) of std_logic_vector(31 downto 0);
    signal bias_ram         : bias_ram_t := (others => (others => '0'));
    attribute ram_style     : string;
    attribute ram_style of bias_ram : signal is "block";

    -- =========================================================================
    -- 4 KB Direct-Mapped Weight Cache (64 lines x 64 bytes = 4096 bytes)
    -- - Tag & Valid: FF array -> 0-cycle combinational tag check
    -- - Data: Distributed RAM (LUTRAM) -> 0-cycle asynchronous read
    -- =========================================================================
    constant CACHE_LINES    : integer := 64;
    constant LINE_BYTES     : integer := 64; -- 16 beats x 4 bytes (ARLEN = 15)
    constant TAG_WIDTH      : integer := W_AW - 12; -- 16 bits when W_AW = 28

    type tag_array_t  is array (0 to CACHE_LINES-1) of std_logic_vector(TAG_WIDTH-1 downto 0);
    type data_array_t is array (0 to (CACHE_LINES*LINE_BYTES)-1) of std_logic_vector(7 downto 0);

    signal cache_valid      : std_logic_vector(CACHE_LINES-1 downto 0) := (others => '0');
    signal cache_tag        : tag_array_t  := (others => (others => '0'));
    signal cache_data       : data_array_t := (others => (others => '0'));
    attribute ram_style of cache_data : signal is "distributed";

    signal w_line_idx       : std_logic_vector(5 downto 0);
    signal w_req_tag        : std_logic_vector(TAG_WIDTH-1 downto 0);
    signal cache_hit        : std_logic;

    -- AXI4 Master Refill FSM
    type m_axi_state_t is (M_IDLE, M_AR, M_R);
    signal m_state          : m_axi_state_t := M_IDLE;
    signal m_arvalid        : std_logic := '0';
    signal m_rready         : std_logic := '0';
    signal m_araddr         : std_logic_vector(31 downto 0) := (others => '0');
    signal miss_idx         : std_logic_vector(5 downto 0) := (others => '0');
    signal miss_tag         : std_logic_vector(TAG_WIDTH-1 downto 0) := (others => '0');
    signal beat_cnt         : unsigned(3 downto 0) := (others => '0');

    -- Performance Counters (Debug / Profiling)
    signal cache_hit_cnt    : unsigned(31 downto 0) := (others => '0');
    signal cache_miss_cnt   : unsigned(31 downto 0) := (others => '0');

begin

    -- =========================================================================
    -- 0. Global Clock Gating (BUFGCE) & Zero-Latency Weight Cache Lookup
    -- =========================================================================
    w_line_idx <= core_w_addr(11 downto 6);
    w_req_tag  <= core_w_addr(W_AW-1 downto 12);

    cache_hit  <= '1' when (cache_valid(to_integer(unsigned(w_line_idx))) = '1' and
                            cache_tag(to_integer(unsigned(w_line_idx))) = w_req_tag) else '0';

    -- Asynchronous 0-cycle read from Distributed RAM
    core_w_data <= cache_data(to_integer(unsigned(core_w_addr(11 downto 0))));

    -- Gate core_clk ONLY when cache is enabled and current w_addr misses
    core_clk_ce <= '1' when (cache_en_reg = '0' or (core_busy = '0' and start_pending = '0')) else cache_hit;

    u_core_bufgce : BUFGCE
        port map (
            I  => S_AXI_ACLK,
            CE => core_clk_ce,
            O  => core_clk
        );

    core_rst_n <= S_AXI_ARESETN and soft_rst_n_reg;
    irq        <= irq_en_reg and (done_sticky or proto_err_sticky or axi_rd_err_sticky);

    -- =========================================================================
    -- 1. AXI4 Full Read-Only Master (M_AXI) Weight Cache Refill Engine
    -- =========================================================================
    M_AXI_ARID    <= (others => '0');
    M_AXI_ARADDR  <= m_araddr;
    M_AXI_ARLEN   <= x"0F"; -- 16 beats x 4 bytes = 64 bytes per cache line
    M_AXI_ARSIZE  <= "010"; -- 4 bytes (32-bit)
    M_AXI_ARBURST <= "01";  -- INCR burst
    M_AXI_ARLOCK  <= '0';
    M_AXI_ARCACHE <= "0011"; -- Normal Non-cacheable Bufferable (HP/HPC compatible)
    M_AXI_ARPROT  <= "000";
    M_AXI_ARQOS   <= "0000";
    M_AXI_ARVALID <= m_arvalid;
    M_AXI_RREADY  <= m_rready;

    process(S_AXI_ACLK)
        variable aligned_offset : unsigned(31 downto 0);
        variable wr_byte_base   : integer range 0 to (CACHE_LINES*LINE_BYTES)-4;
    begin
        if rising_edge(S_AXI_ACLK) then
            if S_AXI_ARESETN = '0' then
                m_state           <= M_IDLE;
                m_arvalid         <= '0';
                m_rready          <= '0';
                m_araddr          <= (others => '0');
                miss_idx          <= (others => '0');
                miss_tag          <= (others => '0');
                beat_cnt          <= (others => '0');
                cache_valid       <= (others => '0');
                axi_rd_err_sticky <= '0';
                cache_miss_cnt    <= (others => '0');
            else
                -- Clear W1C error flag or flush cache on request
                if soft_rst_n_reg = '0' or cache_flush_puls = '1' then
                    cache_valid <= (others => '0');
                end if;

                case m_state is
                    when M_IDLE =>
                        m_arvalid <= '0';
                        m_rready  <= '0';
                        if cache_en_reg = '1' and cache_hit = '0' and soft_rst_n_reg = '1' then
                            -- Align requested w_addr to 64-byte cache line boundary
                            aligned_offset := resize(unsigned(core_w_addr(W_AW-1 downto 6)) & "000000", 32);
                            m_araddr       <= std_logic_vector(unsigned(weight_base_addr) + aligned_offset);
                            miss_idx       <= w_line_idx;
                            miss_tag       <= w_req_tag;
                            beat_cnt       <= (others => '0');
                            m_arvalid      <= '1';
                            cache_miss_cnt <= cache_miss_cnt + 1;
                            m_state        <= M_AR;
                        end if;

                    when M_AR =>
                        if M_AXI_ARREADY = '1' then
                            m_arvalid <= '0';
                            m_rready  <= '1';
                            m_state   <= M_R;
                        end if;

                    when M_R =>
                        if M_AXI_RVALID = '1' then
                            if M_AXI_RRESP /= "00" then
                                axi_rd_err_sticky <= '1';
                            end if;

                            -- Write 4 bytes from 32-bit beat into Distributed RAM
                            wr_byte_base := (to_integer(unsigned(miss_idx)) * 64) + (to_integer(beat_cnt) * 4);
                            cache_data(wr_byte_base + 0) <= M_AXI_RDATA(7 downto 0);
                            cache_data(wr_byte_base + 1) <= M_AXI_RDATA(15 downto 8);
                            cache_data(wr_byte_base + 2) <= M_AXI_RDATA(23 downto 16);
                            cache_data(wr_byte_base + 3) <= M_AXI_RDATA(31 downto 24);

                            if M_AXI_RLAST = '1' or beat_cnt = 15 then
                                m_rready <= '0';
                                cache_tag(to_integer(unsigned(miss_idx)))   <= miss_tag;
                                cache_valid(to_integer(unsigned(miss_idx))) <= '1';
                                m_state <= M_IDLE;
                            else
                                beat_cnt <= beat_cnt + 1;
                            end if;
                        end if;
                end case;
            end if;
        end if;
    end process;

    -- Cache hit counter (counts active core_clk cycles with cache hit)
    process(core_clk)
    begin
        if rising_edge(core_clk) then
            if core_rst_n = '0' then
                cache_hit_cnt <= (others => '0');
            elsif core_busy = '1' and cache_hit = '1' then
                cache_hit_cnt <= cache_hit_cnt + 1;
            end if;
        end if;
    end process;

    -- =========================================================================
    -- 2. AXI4-Lite Slave Write Channel Handshake (Skew-Tolerant)
    -- =========================================================================
    S_AXI_AWREADY <= axi_awready;
    S_AXI_WREADY  <= axi_wready;
    S_AXI_BRESP   <= "00";
    S_AXI_BVALID  <= axi_bvalid;

    axi_awready  <= '1' when (aw_done = '0' and axi_bvalid = '0') else '0';
    axi_wready   <= '1' when (w_done  = '0' and axi_bvalid = '0') else '0';

    aw_fire      <= S_AXI_AWVALID and axi_awready;
    w_fire       <= S_AXI_WVALID  and axi_wready;
    write_commit <= (aw_done or aw_fire) and (w_done or w_fire) and (not axi_bvalid);

    eff_awaddr   <= S_AXI_AWADDR when aw_fire = '1' else awaddr_reg;
    eff_wdata    <= S_AXI_WDATA  when w_fire  = '1' else wdata_reg;
    eff_wstrb    <= S_AXI_WSTRB  when w_fire  = '1' else wstrb_reg;

    process(S_AXI_ACLK)
    begin
        if rising_edge(S_AXI_ACLK) then
            if S_AXI_ARESETN = '0' then
                aw_done    <= '0';
                w_done     <= '0';
                awaddr_reg <= (others => '0');
                wdata_reg  <= (others => '0');
                wstrb_reg  <= (others => '0');
                axi_bvalid <= '0';
            else
                if write_commit = '1' then
                    aw_done    <= '0';
                    w_done     <= '0';
                    axi_bvalid <= '1';
                else
                    if aw_fire = '1' then
                        aw_done    <= '1';
                        awaddr_reg <= S_AXI_AWADDR;
                    end if;
                    if w_fire = '1' then
                        w_done    <= '1';
                        wdata_reg <= S_AXI_WDATA;
                        wstrb_reg <= S_AXI_WSTRB;
                    end if;
                    if axi_bvalid = '1' and S_AXI_BREADY = '1' then
                        axi_bvalid <= '0';
                    end if;
                end if;
            end if;
        end if;
    end process;

    -- =========================================================================
    -- 3. AXI4-Lite Write Decoder -> Registers, Bias BRAM, Input Buffer, Config
    -- =========================================================================
    process(S_AXI_ACLK)
        variable b_wr_idx : integer range 0 to (2**B_AW)-1;
    begin
        if rising_edge(S_AXI_ACLK) then
            if S_AXI_ARESETN = '0' then
                soft_rst_n_reg   <= '1';
                irq_en_reg       <= '0';
                cache_en_reg     <= '0';
                cache_flush_puls <= '0';
                cfg_word_mode    <= '1';
                weight_base_addr <= (others => '0');
                start_pending    <= '0';
                done_sticky      <= '0';
                proto_err_sticky <= '0';
                core_start       <= '0';
                core_cfg_wren    <= '0';
                core_cfg_addr    <= (others => '0');
                core_cfg_wdata   <= (others => '0');
                core_ld_en       <= '0';
                core_ld_addr     <= (others => '0');
                core_ld_data     <= (others => '0');
            else
                core_start       <= '0';
                core_cfg_wren    <= '0';
                core_ld_en       <= '0';
                cache_flush_puls <= '0';

                -- Fire 1-cycle core_start once initial weight line is cached (or cache disabled)
                if start_pending = '1' and (cache_en_reg = '0' or cache_hit = '1') then
                    core_start    <= '1';
                    start_pending <= '0';
                end if;

                if soft_rst_n_reg = '0' then
                    done_sticky      <= '0';
                    proto_err_sticky <= '0';
                    start_pending    <= '0';
                else
                    if core_done = '1' then
                        done_sticky <= '1';
                    end if;
                    if core_proto_err = '1' then
                        proto_err_sticky <= '1';
                    end if;
                end if;

                if write_commit = '1' then
                    case eff_awaddr(17 downto 16) is
                        when "00" =>
                            if eff_awaddr(15) = '0' then
                                case eff_awaddr(5 downto 2) is
                                    when "0000" => -- 0x0000: CTRL
                                        if eff_wstrb(0) = '1' then
                                            if eff_wdata(0) = '1' then
                                                start_pending <= '1';
                                            end if;
                                            irq_en_reg       <= eff_wdata(1);
                                            soft_rst_n_reg   <= eff_wdata(2);
                                            cache_en_reg     <= eff_wdata(3);
                                            cache_flush_puls <= eff_wdata(4);
                                        end if;
                                    when "0001" => -- 0x0004: STATUS (W1C)
                                        if eff_wstrb(0) = '1' then
                                            if eff_wdata(1) = '1' then
                                                done_sticky <= '0';
                                            end if;
                                            if eff_wdata(2) = '1' then
                                                proto_err_sticky <= '0';
                                            end if;
                                        end if;
                                    when "0100" => -- 0x0010: CFG_ADDR_MODE
                                        if eff_wstrb(0) = '1' then
                                            cfg_word_mode <= eff_wdata(0);
                                        end if;
                                    when "0101" => -- 0x0014: WEIGHT_BASE_ADDR (PS DDR Physical Address)
                                        for byte_idx in 0 to 3 loop
                                            if eff_wstrb(byte_idx) = '1' then
                                                weight_base_addr((byte_idx*8)+7 downto byte_idx*8)
                                                    <= eff_wdata((byte_idx*8)+7 downto byte_idx*8);
                                            end if;
                                        end loop;
                                    when others =>
                                        null;
                                end case;
                            else
                                -- Region 1: Bias ROM Write (0x08000 - 0x0FFFF)
                                b_wr_idx := to_integer(unsigned(eff_awaddr(B_AW+1 downto 2)));
                                for byte_idx in 0 to 3 loop
                                    if eff_wstrb(byte_idx) = '1' then
                                        bias_ram(b_wr_idx)((byte_idx*8)+7 downto byte_idx*8)
                                            <= eff_wdata((byte_idx*8)+7 downto byte_idx*8);
                                    end if;
                                end loop;
                            end if;

                        when "01" =>
                            -- Region 2: Input Buffer Load (0x10000 - 0x1FFFF)
                            if eff_wstrb(0) = '1' then
                                core_ld_en   <= '1';
                                core_ld_addr <= eff_awaddr(BUF_AW+1 downto 2);
                                core_ld_data <= eff_wdata(7 downto 0);
                            end if;

                        when "10" | "11" =>
                            -- Region 3: Layer Config Port (0x20000 - 0x3FFFF)
                            core_cfg_wren <= '1';
                            if cfg_word_mode = '1' then
                                core_cfg_addr <= '0' & eff_awaddr(16 downto 2);
                            else
                                core_cfg_addr <= eff_awaddr(15 downto 0);
                            end if;
                            for byte_idx in 0 to 3 loop
                                if eff_wstrb(byte_idx) = '1' then
                                    core_cfg_wdata((byte_idx*8)+7 downto byte_idx*8)
                                        <= eff_wdata((byte_idx*8)+7 downto byte_idx*8);
                                else
                                    core_cfg_wdata((byte_idx*8)+7 downto byte_idx*8) <= (others => '0');
                                end if;
                            end loop;

                        when others =>
                            null;
                    end case;
                end if;
            end if;
        end if;
    end process;

    -- =========================================================================
    -- 4. Bias ROM Zero-Latency Read Port (Negedge Sample)
    -- =========================================================================
    process(S_AXI_ACLK)
    begin
        if falling_edge(S_AXI_ACLK) then
            core_b_data <= bias_ram(to_integer(unsigned(core_b_addr)));
        end if;
    end process;

    -- =========================================================================
    -- 5. AXI4-Lite Slave Read Channel
    -- =========================================================================
    S_AXI_ARREADY <= axi_arready;
    S_AXI_RDATA   <= axi_rdata;
    S_AXI_RRESP   <= "00";
    S_AXI_RVALID  <= axi_rvalid;

    axi_arready  <= '1' when (axi_rvalid = '0') else '0';
    core_rd_addr <= S_AXI_ARADDR(BUF_AW+1 downto 2);

    process(S_AXI_ACLK)
    begin
        if rising_edge(S_AXI_ACLK) then
            if S_AXI_ARESETN = '0' then
                axi_rvalid <= '0';
                axi_rdata  <= (others => '0');
            else
                if S_AXI_ARVALID = '1' and axi_rvalid = '0' then
                    axi_rvalid <= '1';
                    case S_AXI_ARADDR(17 downto 16) is
                        when "00" =>
                            case S_AXI_ARADDR(5 downto 2) is
                                when "0000" => -- 0x0000: CTRL
                                    axi_rdata <= (31 downto 4 => '0') & cache_en_reg & soft_rst_n_reg & irq_en_reg & '0';
                                when "0001" => -- 0x0004: STATUS
                                    axi_rdata <= (31 downto 6 => '0') & axi_rd_err_sticky & core_proto_err & core_done
                                                 & proto_err_sticky & done_sticky & core_busy;
                                when "0010" => -- 0x0008: OUT_SIZE
                                    axi_rdata <= core_out_size;
                                when "0011" => -- 0x000C: W_ADDR_MON
                                    axi_rdata <= std_logic_vector(resize(unsigned(core_w_addr), 32));
                                when "0100" => -- 0x0010: CFG_ADDR_MODE
                                    axi_rdata <= (31 downto 1 => '0') & cfg_word_mode;
                                when "0101" => -- 0x0014: WEIGHT_BASE_ADDR
                                    axi_rdata <= weight_base_addr;
                                when "0110" => -- 0x0018: CACHE_HIT_CNT
                                    axi_rdata <= std_logic_vector(cache_hit_cnt);
                                when "0111" => -- 0x001C: CACHE_MISS_CNT
                                    axi_rdata <= std_logic_vector(cache_miss_cnt);
                                when others =>
                                    axi_rdata <= x"DEADBEEF";
                            end case;

                        when "01" =>
                            -- Region 2: Output Buffer Read (0x10000 - 0x1FFFF)
                            axi_rdata <= x"000000" & core_rd_data;

                        when others =>
                            axi_rdata <= (others => '0');
                    end case;
                elsif axi_rvalid = '1' and S_AXI_RREADY = '1' then
                    axi_rvalid <= '0';
                end if;
            end if;
        end if;
    end process;

    -- =========================================================================
    -- 6. Core Instantiation (Driven by Gated core_clk)
    -- =========================================================================
    u_acc_controller : acc_controller
        generic map (
            MAX_LAYERS  => MAX_LAYERS,
            BUF_AW      => BUF_AW,
            W_AW        => W_AW,
            B_AW        => B_AW,
            TSSC_EN     => TSSC_EN
        )
        port map (
            clk         => core_clk,
            rst_n       => core_rst_n,
            start       => core_start,
            busy        => core_busy,
            done        => core_done,
            cfg_wren    => core_cfg_wren,
            cfg_addr    => core_cfg_addr,
            cfg_wdata   => core_cfg_wdata,
            ld_en       => core_ld_en,
            ld_addr     => core_ld_addr,
            ld_data     => core_ld_data,
            rd_addr     => core_rd_addr,
            rd_data     => core_rd_data,
            out_size    => core_out_size,
            w_addr      => core_w_addr,
            w_data      => core_w_data,
            b_addr      => core_b_addr,
            b_data      => core_b_data,
            proto_err   => core_proto_err
        );

end rtl;
