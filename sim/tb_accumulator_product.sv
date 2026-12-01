module tb_accumulator_product;
    logic clk = 0;
    logic resetn = 0;
    logic [16:0] weight;
    logic signed [47:0] values [0:15];
    logic signed [63:0] expected [0:15];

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

    initial begin
        repeat (2) @(negedge clk);
        resetn = 1;

        for (integer test_index = 0; test_index < 256; test_index = test_index + 1) begin
            @(negedge clk);
            case (test_index)
                0: weight = 0;
                1: weight = 1;
                2: weight = 32768;
                3: weight = 65536;
                4: weight = 131071;
                default: weight = $urandom;
            endcase
            dut.alpha_q15 = weight;
            dut.state = dut.CALCULATE_PARTIALS;
            for (integer lane = 0; lane < 16; lane = lane + 1) begin
                case (lane)
                    0: values[lane] = 48'sh800000000000;
                    1: values[lane] = 48'sh7fffffffffff;
                    2: values[lane] = -1;
                    3: values[lane] = 0;
                    default: values[lane] = {$urandom, $urandom};
                endcase
                dut.accumulator[lane] = values[lane];
                expected[lane] = $signed(values[lane]) * $signed({1'b0, weight});
            end

            repeat (3) @(posedge clk);
            #1;
            for (integer lane = 0; lane < 16; lane = lane + 1)
                if (dut.accumulator_product[lane] !== expected[lane])
                    $fatal(1, "product mismatch: test %0d lane %0d", test_index, lane);
        end
        $display("PASS: pipelined accumulator products match signed multiplication");
        $finish;
    end
endmodule
