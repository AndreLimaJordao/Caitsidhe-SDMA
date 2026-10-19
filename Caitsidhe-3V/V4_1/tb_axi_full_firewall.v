`timescale 1ns/1ps

module tb_axi_full_firewall;
    localparam AW=32; localparam DW=32; localparam IW=2;
    reg clk=0, rst_n=0; always #5 clk=~clk;
    reg [IW-1:0] awid=0, arid=0; reg [AW-1:0] awaddr=0, araddr=0;
    reg [7:0] awlen=0, arlen=0; reg [2:0] awsize=3'b010, arsize=3'b010;
    reg [1:0] awburst=2'b01, arburst=2'b01; reg awvalid=0, wvalid=0, arvalid=0;
    reg [DW-1:0] wdata=0; reg [3:0] wstrb=4'hf; reg wlast=1;
    reg bready=1, rready=1; wire awready,wready,arready,bvalid,rvalid,rlast,irq;
    wire [IW-1:0] bid,rid; wire [1:0] bresp,rresp; wire [DW-1:0] rdata;
    wire [IW-1:0] maw_id, mar_id; wire [AW-1:0] maw_addr,mar_addr;
    wire [7:0] maw_len,mar_len; wire [2:0] maw_size,mar_size; wire [1:0] maw_burst,mar_burst;
    wire maw_valid,mw_valid,mar_valid,mb_ready,mr_ready; reg maw_ready=1,mw_ready=1,mar_ready=1;
    wire [DW-1:0] mw_data,mr_data; wire [3:0] mw_strb; wire mw_last,mr_last;
    wire [IW-1:0] mb_id,mr_id; reg mb_valid=0,mr_valid=0; reg [1:0] mb_resp=0,mr_resp=0; reg [DW-1:0] mr_value=0;
    assign mb_id=maw_id; assign mr_id=mar_id; assign mr_data=mr_value; assign mr_last=mr_valid;

    axi_full_firewall #(.ADDR_W(AW),.DATA_W(DW),.ID_W(IW),.SECURE_BASE_ADDR(32'h100)) dut (
        .clk(clk),.rst_n(rst_n),
        .s_axi_awid(awid),.s_axi_awaddr(awaddr),.s_axi_awlen(awlen),.s_axi_awsize(awsize),.s_axi_awburst(awburst),.s_axi_awvalid(awvalid),.s_axi_awready(awready),
        .s_axi_wdata(wdata),.s_axi_wstrb(wstrb),.s_axi_wlast(wlast),.s_axi_wvalid(wvalid),.s_axi_wready(wready),.s_axi_bid(bid),.s_axi_bresp(bresp),.s_axi_bvalid(bvalid),.s_axi_bready(bready),
        .s_axi_arid(arid),.s_axi_araddr(araddr),.s_axi_arlen(arlen),.s_axi_arsize(arsize),.s_axi_arburst(arburst),.s_axi_arvalid(arvalid),.s_axi_arready(arready),.s_axi_rid(rid),.s_axi_rdata(rdata),.s_axi_rresp(rresp),.s_axi_rlast(rlast),.s_axi_rvalid(rvalid),.s_axi_rready(rready),
        .m_axi_awid(maw_id),.m_axi_awaddr(maw_addr),.m_axi_awlen(maw_len),.m_axi_awsize(maw_size),.m_axi_awburst(maw_burst),.m_axi_awvalid(maw_valid),.m_axi_awready(maw_ready),.m_axi_wdata(mw_data),.m_axi_wstrb(mw_strb),.m_axi_wlast(mw_last),.m_axi_wvalid(mw_valid),.m_axi_wready(mw_ready),.m_axi_bid(mb_id),.m_axi_bresp(mb_resp),.m_axi_bvalid(mb_valid),.m_axi_bready(mb_ready),
        .m_axi_arid(mar_id),.m_axi_araddr(mar_addr),.m_axi_arlen(mar_len),.m_axi_arsize(mar_size),.m_axi_arburst(mar_burst),.m_axi_arvalid(mar_valid),.m_axi_arready(mar_ready),.m_axi_rid(mr_id),.m_axi_rdata(mr_data),.m_axi_rresp(mr_resp),.m_axi_rlast(mr_last),.m_axi_rvalid(mr_valid),.m_axi_rready(mr_ready),.irq_violation(irq));

    initial begin
        repeat(2) @(posedge clk); rst_n=1;
        // Acesso publico em burst INCR de dois beats.
        awid=1; awaddr=32'h40; awlen=1; #1; awvalid=1;
        while(!awready) @(posedge clk); @(posedge clk); #1; awvalid=0;
        wvalid=1; wlast=0; while(!wready) @(posedge clk); @(posedge clk); #1; wvalid=0; mb_valid=1;
        while(!bvalid) @(posedge clk); #1; if (bresp!==0 || (!maw_valid && maw_addr!==32'h40)) $fatal;
        @(posedge clk); #1; mb_valid=0;
        // Burst que cruza a fronteira segura: AW nao chega ao slave.
        awaddr=32'hfc; awlen=1; #1; awvalid=1; while(!awready) @(posedge clk); @(posedge clk); #1; awvalid=0;
        #1; wvalid=1; while(!wready) @(posedge clk); @(posedge clk); #1; wvalid=0;
        while(!bvalid) @(posedge clk); #1; if (bresp!==2'b10 || maw_valid) $fatal; @(posedge clk);
        // Leitura dentro da regiao segura: resposta local SLVERR.
        arid=2; araddr=32'h100; #1; arvalid=1; while(!arready) @(posedge clk); @(posedge clk); #1; arvalid=0;
        while(!rvalid) @(posedge clk); #1; if (rresp!==2'b10 || !rlast || mar_valid) $fatal;
        $display("SUCESSO: AXI4-Full publico passou e acesso seguro foi bloqueado."); $finish;
    end

    initial begin
        #1000;
        $display("FALHA: timeout do testbench; awready=%b wready=%b bvalid=%b arready=%b rvalid=%b state_write=%b state_read=%b",
                 awready, wready, bvalid, arready, rvalid, dut.w_state, dut.r_state);
        $fatal;
    end
endmodule