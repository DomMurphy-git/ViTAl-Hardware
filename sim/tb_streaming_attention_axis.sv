module tb_streaming_attention_axis;
    localparam integer QUERY_DIM = 32;
    localparam integer VALUE_DIM = 16;
    localparam integer TOKEN_COUNT = 196;

    logic clk = 0;
    logic resetn = 0;
    logic [31:0] s_data = 0;
    logic s_valid = 0;
    logic s_ready;
    logic s_last = 0;
    logic [31:0] m_data;
    logic m_valid;
    logic m_ready = 1;
    logic m_last;

    integer output_count = 0;
    integer input_count = 0;
    integer first_input_cycle = 0;
    integer stalled_cycles = 0;
    integer cycles = 0;
    logic stalled = 0;
    logic [31:0] stalled_data;
    logic stalled_last;

    always #5 clk = ~clk;

    streaming_attention_axis dut (
        .s_axis_aclk(clk),
        .s_axis_aresetn(resetn),
        .s_axis_tdata(s_data),
        .s_axis_tvalid(s_valid),
        .s_axis_tready(s_ready),
        .s_axis_tlast(s_last),
        .m_axis_tdata(m_data),
        .m_axis_tvalid(m_valid),
        .m_axis_tready(m_ready),
        .m_axis_tlast(m_last)
    );

    task automatic send_byte(input logic signed [7:0] data_byte);
        begin
            @(negedge clk);
            s_data = {{24{data_byte[7]}}, data_byte};
            s_valid = 1;
            do @(posedge clk); while (!s_ready);
        end
    endtask

    function automatic integer expected_output(input integer transaction, input integer lane);
        if (transaction == 0)
            expected_output = lane - 8;
        else if (transaction == 1) begin
            case (lane)
                0: expected_output = -128;
                1: expected_output = 127;
                2: expected_output = -2;
                3: expected_output = 2;
                default: expected_output = lane - 8;
            endcase
        end else begin
            // Expected values for the varied-score inputs from the integer mirror.
            case (lane)
                0: expected_output = -4;
                1, 11, 12: expected_output = -3;
                2, 3, 10, 13: expected_output = -2;
                4, 9, 14: expected_output = -1;
                5, 6, 7, 8: expected_output = 2;
                default: expected_output = 0;
            endcase
        end
    endfunction

    always @(negedge clk)
        m_ready = (output_count < VALUE_DIM) || (cycles % 7 >= 3);

    always @(posedge clk) begin
        if (resetn) begin
            cycles <= cycles + 1;
            if (cycles > 60000)
                $fatal(1, "simulation timed out");

            if (s_valid && s_ready) begin
                if (input_count == 0)
                    first_input_cycle <= cycles;
                input_count <= input_count + 1;
            end
            if (stalled && (!m_valid || m_data !== stalled_data || m_last !== stalled_last))
                $fatal(1, "output changed while stalled");
            stalled <= m_valid && !m_ready;
            if (m_valid && !m_ready) begin
                stalled_cycles <= stalled_cycles + 1;
                stalled_data <= m_data;
                stalled_last <= m_last;
            end
            if (m_valid && m_ready) begin
                if ($signed(m_data) !== expected_output(output_count / VALUE_DIM,
                                                        output_count % VALUE_DIM))
                    $fatal(1, "output %0d was %0d, expected %0d",
                        output_count, $signed(m_data),
                        expected_output(output_count / VALUE_DIM, output_count % VALUE_DIM));
                if (m_last !== (output_count % VALUE_DIM == VALUE_DIM - 1))
                    $fatal(1, "TLAST incorrect for output %0d", output_count);
                if (output_count == VALUE_DIM - 1 && cycles - first_input_cycle + 1 != 10692)
                    $fatal(1, "no-stall transaction took %0d cycles, expected 10692",
                        cycles - first_input_cycle + 1);
                output_count <= output_count + 1;
            end
        end
    end

    initial begin
        repeat (5) @(negedge clk);
        resetn = 1;

        for (integer transaction = 0; transaction < 3; transaction = transaction + 1) begin
            for (integer q = 0; q < QUERY_DIM; q = q + 1)
                send_byte(transaction == 2 ? (q % 7) - 3 : 0);

            for (integer token = 0; token < TOKEN_COUNT; token = token + 1) begin
                for (integer k = 0; k < QUERY_DIM; k = k + 1)
                    send_byte(transaction == 2 ? ((token * 13 + k * 7) % 29) - 14 : 0);
                for (integer v = 0; v < VALUE_DIM; v = v + 1) begin
                    if (transaction == 2)
                        send_byte(((token * 11 + v * 23) % 256) - 128);
                    else if (transaction == 1 && v == 0)
                        send_byte(-128);
                    else if (transaction == 1 && v == 1)
                        send_byte(127);
                    else if (transaction == 1 && v == 2)
                        send_byte(token < TOKEN_COUNT / 2 ? -1 : -2);
                    else if (transaction == 1 && v == 3)
                        send_byte(token < TOKEN_COUNT / 2 ? 1 : 2);
                    else
                        send_byte(v - 8);
                end
            end
            @(negedge clk);
            s_valid = 0;
            wait (output_count == (transaction + 1) * VALUE_DIM);
        end
        if (stalled_cycles == 0)
            $fatal(1, "output back-pressure was not exercised");
        $display("PASS: attention transactions, rounding, schedule and output back-pressure");
        $finish;
    end
endmodule
