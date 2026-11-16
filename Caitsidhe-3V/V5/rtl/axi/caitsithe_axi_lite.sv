`timescale 1ns/1ps
// AXI_LITE: 32-bit AXI4-Lite slave -> existing RV32_EXPORT secure command aperture.
// Full word writes only, no direct ciphertext or key aperture.
// One outstanding write and one outstanding read; reads wait while write is executing.
module caitsithe_axi_lite #(
    parameter [31:0] BASE_ADDR = 32'h4000_0000
)(
    input wire aclk, input wire aresetn,
    input wire [31:0] s_axi_awaddr, input wire s_axi_awvalid, output wire s_axi_awready,
    input wire [31:0] s_axi_wdata, input wire [3:0] s_axi_wstrb,
    input wire s_axi_wvalid, output wire s_axi_wready,
    output reg [1:0] s_axi_bresp, output reg s_axi_bvalid, input wire s_axi_bready,
    input wire [31:0] s_axi_araddr, input wire s_axi_arvalid, output wire s_axi_arready,
    output reg [31:0] s_axi_rdata, output reg [1:0] s_axi_rresp,
    output reg s_axi_rvalid, input wire s_axi_rready,
    output wire cmd_valid, input wire cmd_ready,
    output wire [63:0] cmd_object_id,
    output wire [31:0] cmd_operation, cmd_dst_addr,
    input wire job_done, job_error, job_rejected,
    input wire [31:0] result_length, input wire result_published
);
    localparam [1:0] OKAY=2'b00, SLVERR=2'b10;
    reg have_aw, have_w;
    reg [31:0] awaddr_q, wdata_q;
    reg [3:0] wstrb_q;
    wire write_pending = have_aw && have_w && !s_axi_bvalid;
    // Decouple AW and W, so they are allowed in either order.
    assign s_axi_awready = aresetn && !have_aw && !s_axi_bvalid;
    assign s_axi_wready = aresetn && !have_w && !s_axi_bvalid;
    wire full_write = (wstrb_q == 4'hf);
    wire write_address_ok = (awaddr_q[31:8] == BASE_ADDR[31:8]);
    wire read_address_ok = (s_axi_araddr[31:8] == BASE_ADDR[31:8]);

    wire mmio_valid, mmio_write, mmio_ready, mmio_error;
    wire [31:0] mmio_addr, mmio_wdata, mmio_rdata;
    // One port to RV32_EXPORT: write transactions have priority; reads are accepted
    // only when no captured write or write response is outstanding.
    wire read_allowed = !have_aw && !have_w && !s_axi_bvalid && !s_axi_rvalid;
    assign s_axi_arready = aresetn && read_allowed;
    wire read_fire = s_axi_arvalid && s_axi_arready;
    assign mmio_valid = (write_pending && full_write && write_address_ok) || (read_fire && read_address_ok);
    assign mmio_write = write_pending;
    assign mmio_addr = write_pending ? awaddr_q : s_axi_araddr;
    assign mmio_wdata = wdata_q;
    wire write_fire = write_pending && (!full_write || !write_address_ok || mmio_ready);

    caitsithe_mmio #(.BASE_ADDR(BASE_ADDR)) mmio(
       .clk(aclk), .rst_n(aresetn),
       .bus_valid(mmio_valid), .bus_write(mmio_write),
       .bus_addr(mmio_addr), .bus_wdata(mmio_wdata),
       .bus_ready(mmio_ready), .bus_rdata(mmio_rdata), .bus_error(mmio_error),
       .cmd_valid(cmd_valid), .cmd_ready(cmd_ready),
       .cmd_object_id(cmd_object_id), .cmd_operation(cmd_operation),
       .cmd_dst_addr(cmd_dst_addr),
       .job_done(job_done), .job_error(job_error), .job_rejected(job_rejected),
       .result_length(result_length), .result_published(result_published)
    );

    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            have_aw <= 1'b0; have_w <= 1'b0;
            awaddr_q <= 0; wdata_q <= 0; wstrb_q <= 0;
            s_axi_bvalid <= 0; s_axi_bresp <= OKAY;
            s_axi_rvalid <= 0; s_axi_rresp <= OKAY; s_axi_rdata <= 0;
        end else begin
            if (s_axi_awvalid && s_axi_awready) begin
                have_aw <= 1'b1;
                awaddr_q <= s_axi_awaddr;
            end
            if (s_axi_wvalid && s_axi_wready) begin
                have_w <= 1'b1;
                wdata_q <= s_axi_wdata;
                wstrb_q <= s_axi_wstrb;
            end
            if (write_fire) begin
                have_aw <= 0;
                have_w <= 0;
                s_axi_bvalid <= 1;
                s_axi_bresp <= (full_write && write_address_ok && !mmio_error) ? OKAY : SLVERR;
            end else if (s_axi_bvalid && s_axi_bready) begin
                s_axi_bvalid <= 0;
            end
            if (read_fire) begin
                s_axi_rvalid <= 1;
                s_axi_rresp <= (read_address_ok && !mmio_error) ? OKAY : SLVERR;
                s_axi_rdata <= (read_address_ok && !mmio_error) ? mmio_rdata : 32'd0;
            end else if (s_axi_rvalid && s_axi_rready) begin
                s_axi_rvalid <= 0;
            end
        end
    end
endmodule
