module tb_weight_pipeline;
    logic clk = 0;
    logic resetn = 0;
    logic [63:0] old_units;
    logic [63:0] current_units;
    logic [16:0] expected_old;
    logic [16:0] expected_current;

    always #5 clk = ~clk;

    streaming_attention_axis dut (
        .s_axis_aclk(clk),
        .s_axis_aresetn(resetn),
        .s_axis_tdata(32'd0),
        .s_axis_tvalid(1'b0),
        .s_axis_tready(),
        .s_axis_tlast(1'b0),
        .m_axis_tdata(),
        .m_axis_tvalid(),
        .m_axis_tready(1'b1),
        .m_axis_tlast()
    );

    function automatic logic [16:0] reference_weight(input logic [63:0] units);
        integer integer_exponent;
        integer shift_amount;
        logic [6:0] lut_index;
        begin
            integer_exponent = units >> 6;
            if (units[5:0] == 0) begin
                lut_index = 0;
                shift_amount = integer_exponent;
            end else begin
                lut_index = 7'd64 - {1'b0, units[5:0]};
                shift_amount = integer_exponent + 1;
            end
            if (shift_amount >= 17)
                reference_weight = 0;
            else
                reference_weight = dut.exp_fraction_lut(lut_index) >> shift_amount;
        end
    endfunction

    initial begin
        repeat (2) @(negedge clk);
        resetn = 1;
        for (integer test_index = 0; test_index < 4096; test_index = test_index + 1) begin
            @(negedge clk);
            if (test_index < 2048) begin
                old_units = test_index;
                current_units = 2047 - test_index;
            end else if (test_index == 2048) begin
                old_units = 96817623;
                current_units = 96817623;
            end else begin
                old_units = $urandom % 96817624;
                current_units = $urandom % 96817624;
            end
            expected_old = reference_weight(old_units);
            expected_current = reference_weight(current_units);
            dut.exponent_units_old = old_units;
            dut.exponent_units_current = current_units;
            dut.state = dut.CALCULATE_LUT_INDICES;
            repeat (3) @(posedge clk);
            #1;
            if (dut.alpha_q15 !== expected_old || dut.beta_q15 !== expected_current)
                $fatal(1, "weight mismatch: old units %0d, current units %0d",
                    old_units, current_units);
        end
        $display("PASS: pipelined weights match original rounding and saturation");
        $finish;
    end
endmodule
