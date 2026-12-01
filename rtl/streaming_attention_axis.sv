module streaming_attention_axis (
    input  logic        s_axis_aclk,
    input  logic        s_axis_aresetn,
    input  logic [31:0] s_axis_tdata,
    input  logic        s_axis_tvalid,
    output logic        s_axis_tready,
    input  logic        s_axis_tlast,
    output logic [31:0] m_axis_tdata,
    output logic        m_axis_tvalid,
    input  logic        m_axis_tready,
    output logic        m_axis_tlast
);
    localparam integer QUERY_DIM = 32;
    localparam integer VALUE_DIM = 16;
    localparam integer TOKEN_COUNT = 196;
    localparam logic [16:0] Q15_ONE = 17'd32768;

    typedef enum logic [4:0] {
        READ_QUERY,
        READ_KEY,
        READ_VALUE,
        SCORE_PRODUCT,
        SCORE_ROUND,
        CALCULATE_MAX,
        CALCULATE_DELTAS,
        CALCULATE_EXPONENTS,
        CALCULATE_LUT_INDICES,
        CALCULATE_LUT_VALUES,
        CALCULATE_WEIGHTS,
        CALCULATE_PARTIALS,
        COMBINE_PARTIALS,
        CALCULATE_PRODUCTS,
        UPDATE_STATE,
        PREPARE_OUTPUT,
        DIVIDE_OUTPUT,
        WRITE_OUTPUT
    } state_t;

    state_t state;
    logic signed [7:0] query_mem [0:QUERY_DIM-1];
    logic signed [7:0] value_mem [0:VALUE_DIM-1];
    logic signed [47:0] accumulator [0:VALUE_DIM-1];
    logic signed [31:0] maximum_score;
    logic [31:0] denominator_q15;

    logic [4:0] query_index;
    logic [4:0] key_index;
    logic [4:0] value_index;
    logic [7:0] token_index;
    logic [4:0] output_index;

    logic signed [15:0] dot_term;
    logic dot_term_valid;
    logic signed [31:0] dot_sum;
    logic signed [47:0] scaled_score_product;
    logic signed [31:0] score_q12;
    logic signed [31:0] new_maximum;
    logic [31:0] delta_old_maximum;
    logic [31:0] delta_current_score;
    logic [63:0] exponent_units_old;
    logic [63:0] exponent_units_current;
    logic [6:0] lut_index_old;
    logic [6:0] lut_index_current;
    logic [4:0] exponent_shift_old;
    logic [4:0] exponent_shift_current;
    logic exponent_overflow_old;
    logic exponent_overflow_current;
    logic [16:0] lut_value_old;
    logic [16:0] lut_value_current;
    logic [16:0] alpha_q15;
    logic [16:0] beta_q15;
    logic [63:0] denominator_product;
    logic [32:0] accumulator_low_product [0:VALUE_DIM-1];
    logic [32:0] accumulator_mid_product [0:VALUE_DIM-1];
    logic signed [33:0] accumulator_high_product [0:VALUE_DIM-1];
    logic [48:0] accumulator_partial_sum [0:VALUE_DIM-1];
    logic signed [63:0] accumulator_product [0:VALUE_DIM-1];
    logic signed [31:0] value_product [0:VALUE_DIM-1];
    logic signed [63:0] selected_accumulator;
    logic [63:0] division_quotient;
    logic [31:0] division_remainder;
    logic [5:0] division_count;
    logic division_negative;
    logic [31:0] output_data;
    logic [32:0] shifted_remainder;
    logic [32:0] next_remainder;
    logic [63:0] next_quotient;
    logic [7:0] negative_quotient;

    assign selected_accumulator = {{16{accumulator[output_index][47]}},
                                   accumulator[output_index]};
    // Restoring division shifts one dividend bit into the remainder per cycle.
    assign shifted_remainder = {division_remainder, division_quotient[63]};
    assign next_remainder = shifted_remainder >= {1'b0, denominator_q15}
        ? shifted_remainder - {1'b0, denominator_q15} : shifted_remainder;
    assign next_quotient = {division_quotient[62:0],
                            shifted_remainder >= {1'b0, denominator_q15}};
    assign negative_quotient = -next_quotient[7:0];

    function automatic logic [16:0] exp_fraction_lut(input logic [6:0] lut_index);
        logic [16:0] lut_value;
        begin
            case (lut_index)
                7'd0: lut_value = 17'd32768;
                7'd1: lut_value = 17'd33125;
                7'd2: lut_value = 17'd33486;
                7'd3: lut_value = 17'd33850;
                7'd4: lut_value = 17'd34219;
                7'd5: lut_value = 17'd34591;
                7'd6: lut_value = 17'd34968;
                7'd7: lut_value = 17'd35349;
                7'd8: lut_value = 17'd35734;
                7'd9: lut_value = 17'd36123;
                7'd10: lut_value = 17'd36516;
                7'd11: lut_value = 17'd36914;
                7'd12: lut_value = 17'd37316;
                7'd13: lut_value = 17'd37722;
                7'd14: lut_value = 17'd38133;
                7'd15: lut_value = 17'd38548;
                7'd16: lut_value = 17'd38968;
                7'd17: lut_value = 17'd39392;
                7'd18: lut_value = 17'd39821;
                7'd19: lut_value = 17'd40255;
                7'd20: lut_value = 17'd40693;
                7'd21: lut_value = 17'd41136;
                7'd22: lut_value = 17'd41584;
                7'd23: lut_value = 17'd42037;
                7'd24: lut_value = 17'd42495;
                7'd25: lut_value = 17'd42958;
                7'd26: lut_value = 17'd43425;
                7'd27: lut_value = 17'd43898;
                7'd28: lut_value = 17'd44376;
                7'd29: lut_value = 17'd44859;
                7'd30: lut_value = 17'd45348;
                7'd31: lut_value = 17'd45842;
                7'd32: lut_value = 17'd46341;
                7'd33: lut_value = 17'd46846;
                7'd34: lut_value = 17'd47356;
                7'd35: lut_value = 17'd47871;
                7'd36: lut_value = 17'd48393;
                7'd37: lut_value = 17'd48920;
                7'd38: lut_value = 17'd49452;
                7'd39: lut_value = 17'd49991;
                7'd40: lut_value = 17'd50535;
                7'd41: lut_value = 17'd51085;
                7'd42: lut_value = 17'd51642;
                7'd43: lut_value = 17'd52204;
                7'd44: lut_value = 17'd52773;
                7'd45: lut_value = 17'd53347;
                7'd46: lut_value = 17'd53928;
                7'd47: lut_value = 17'd54515;
                7'd48: lut_value = 17'd55109;
                7'd49: lut_value = 17'd55709;
                7'd50: lut_value = 17'd56316;
                7'd51: lut_value = 17'd56929;
                7'd52: lut_value = 17'd57549;
                7'd53: lut_value = 17'd58176;
                7'd54: lut_value = 17'd58809;
                7'd55: lut_value = 17'd59449;
                7'd56: lut_value = 17'd60097;
                7'd57: lut_value = 17'd60751;
                7'd58: lut_value = 17'd61413;
                7'd59: lut_value = 17'd62081;
                7'd60: lut_value = 17'd62757;
                7'd61: lut_value = 17'd63441;
                7'd62: lut_value = 17'd64132;
                7'd63: lut_value = 17'd64830;
                default: lut_value = 17'd0;
            endcase

            exp_fraction_lut = lut_value;
        end
    endfunction

    always_comb begin
        s_axis_tready =
            (state == READ_QUERY) || (state == READ_KEY) || (state == READ_VALUE);
        m_axis_tvalid = (state == WRITE_OUTPUT);
        m_axis_tdata = output_data;
        m_axis_tlast = (state == WRITE_OUTPUT) && (output_index == VALUE_DIM - 1);
    end

    always_ff @(posedge s_axis_aclk) begin
        if (!s_axis_aresetn) begin
            state <= READ_QUERY;
            query_index <= 0;
            key_index <= 0;
            value_index <= 0;
            token_index <= 0;
            output_index <= 0;
            maximum_score <= 0;
            denominator_q15 <= 0;
            dot_term <= 0;
            dot_term_valid <= 0;
            dot_sum <= 0;
            scaled_score_product <= 0;
            score_q12 <= 0;
            new_maximum <= 0;
            delta_old_maximum <= 0;
            delta_current_score <= 0;
            exponent_units_old <= 0;
            exponent_units_current <= 0;
            lut_index_old <= 0;
            lut_index_current <= 0;
            exponent_shift_old <= 0;
            exponent_shift_current <= 0;
            exponent_overflow_old <= 0;
            exponent_overflow_current <= 0;
            lut_value_old <= 0;
            lut_value_current <= 0;
            alpha_q15 <= 0;
            beta_q15 <= 0;
            denominator_product <= 0;
            division_quotient <= 0;
            division_remainder <= 0;
            division_count <= 0;
            division_negative <= 0;
            output_data <= 0;
            for (integer i = 0; i < QUERY_DIM; i = i + 1)
                query_mem[i] <= 0;
            for (integer j = 0; j < VALUE_DIM; j = j + 1) begin
                value_mem[j] <= 0;
                accumulator[j] <= 0;
                accumulator_low_product[j] <= 0;
                accumulator_mid_product[j] <= 0;
                accumulator_high_product[j] <= 0;
                accumulator_partial_sum[j] <= 0;
                accumulator_product[j] <= 0;
                value_product[j] <= 0;
            end
        end else begin
            dot_term_valid <= 0;
            if (dot_term_valid)
                dot_sum <= dot_sum + {{16{dot_term[15]}}, dot_term};
            case (state)
                READ_QUERY: begin
                    if (s_axis_tvalid && s_axis_tready) begin
                        query_mem[query_index] <= $signed(s_axis_tdata[7:0]);
                        if (query_index == QUERY_DIM - 1) begin
                            query_index <= 0;
                            state <= READ_KEY;
                        end else begin
                            query_index <= query_index + 1'b1;
                        end
                    end
                end

                READ_KEY: begin
                    if (s_axis_tvalid && s_axis_tready) begin
                        dot_term <= $signed(query_mem[key_index])
                            * $signed(s_axis_tdata[7:0]);
                        dot_term_valid <= 1;
                        if (key_index == QUERY_DIM - 1) begin
                            key_index <= 0;
                            value_index <= 0;
                            state <= READ_VALUE;
                        end else begin
                            key_index <= key_index + 1'b1;
                        end
                    end
                end

                READ_VALUE: begin
                    if (s_axis_tvalid && s_axis_tready) begin
                        value_mem[value_index] <= $signed(s_axis_tdata[7:0]);
                        if (value_index == VALUE_DIM - 1) begin
                            value_index <= 0;
                            state <= SCORE_PRODUCT;
                        end else begin
                            value_index <= value_index + 1'b1;
                        end
                    end
                end

                SCORE_PRODUCT: begin
                    scaled_score_product <= $signed(dot_sum) * 48'sd46341;
                    state <= SCORE_ROUND;
                end

                SCORE_ROUND: begin
                    // Negative ties round away from zero, like positive ties.
                    score_q12 <=
                        (scaled_score_product
                         + (scaled_score_product[47] ? 48'sd8191 : 48'sd8192)) >>> 14;
                    state <= CALCULATE_MAX;
                end

                CALCULATE_MAX: begin
                    if (score_q12 > maximum_score)
                        new_maximum <= score_q12;
                    else
                        new_maximum <= maximum_score;
                    state <= CALCULATE_DELTAS;
                end

                CALCULATE_DELTAS: begin
                    delta_old_maximum <= $unsigned(new_maximum - maximum_score);
                    delta_current_score <= $unsigned(new_maximum - score_q12);
                    state <= CALCULATE_EXPONENTS;
                end

                CALCULATE_EXPONENTS: begin
                    exponent_units_old <= (delta_old_maximum * 64'd24204406) >> 30;
                    exponent_units_current <= (delta_current_score * 64'd24204406) >> 30;
                    state <= CALCULATE_LUT_INDICES;
                end

                CALCULATE_LUT_INDICES: begin
                    lut_index_old <= exponent_units_old[5:0] == 0 ? 0
                        : 7'd64 - {1'b0, exponent_units_old[5:0]};
                    lut_index_current <= exponent_units_current[5:0] == 0 ? 0
                        : 7'd64 - {1'b0, exponent_units_current[5:0]};
                    exponent_shift_old <= {1'b0, exponent_units_old[9:6]}
                        + (exponent_units_old[5:0] != 0);
                    exponent_shift_current <= {1'b0, exponent_units_current[9:6]}
                        + (exponent_units_current[5:0] != 0);
                    exponent_overflow_old <= |exponent_units_old[63:10];
                    exponent_overflow_current <= |exponent_units_current[63:10];
                    state <= CALCULATE_LUT_VALUES;
                end

                CALCULATE_LUT_VALUES: begin
                    lut_value_old <= exp_fraction_lut(lut_index_old);
                    lut_value_current <= exp_fraction_lut(lut_index_current);
                    state <= CALCULATE_WEIGHTS;
                end

                CALCULATE_WEIGHTS: begin
                    // LUT values are below 2^16, so shifts of 16 or more yield zero.
                    alpha_q15 <= exponent_overflow_old || exponent_shift_old >= 16
                        ? 0 : lut_value_old >> exponent_shift_old;
                    beta_q15 <= exponent_overflow_current || exponent_shift_current >= 16
                        ? 0 : lut_value_current >> exponent_shift_current;
                    state <= CALCULATE_PARTIALS;
                end

                CALCULATE_PARTIALS: begin
                    denominator_product <=
                        {32'd0, denominator_q15} * {47'd0, alpha_q15};
                    for (integer j = 0; j < VALUE_DIM; j = j + 1) begin
                        accumulator_low_product[j] <= accumulator[j][15:0] * alpha_q15;
                        accumulator_mid_product[j] <= accumulator[j][31:16] * alpha_q15;
                        accumulator_high_product[j] <=
                            $signed(accumulator[j][47:32]) * $signed({1'b0, alpha_q15});
                        value_product[j] <=
                            $signed(value_mem[j]) * $signed({1'b0, beta_q15});
                    end
                    state <= COMBINE_PARTIALS;
                end

                COMBINE_PARTIALS: begin
                    for (integer j = 0; j < VALUE_DIM; j = j + 1)
                        accumulator_partial_sum[j] <=
                            {16'd0, accumulator_low_product[j]}
                            + {accumulator_mid_product[j], 16'd0};
                    state <= CALCULATE_PRODUCTS;
                end

                CALCULATE_PRODUCTS: begin
                    for (integer j = 0; j < VALUE_DIM; j = j + 1)
                        accumulator_product[j] <= {
                            ({15'd0, accumulator_partial_sum[j][48:32]}
                             + accumulator_high_product[j][31:0]),
                            accumulator_partial_sum[j][31:0]
                        };
                    state <= UPDATE_STATE;
                end

                UPDATE_STATE: begin
                    dot_sum <= 0;
                    if (token_index == 0) begin
                        maximum_score <= score_q12;
                        denominator_q15 <= Q15_ONE;
                        for (integer j = 0; j < VALUE_DIM; j = j + 1)
                            accumulator[j] <= $signed(value_mem[j]) * 48'sd32768;
                    end else begin
                        maximum_score <= new_maximum;
                        denominator_q15 <=
                            (denominator_product >> 15) + beta_q15;
                        for (integer j = 0; j < VALUE_DIM; j = j + 1)
                            accumulator[j] <=
                                (accumulator_product[j] >>> 15) + value_product[j];
                    end

                    if (token_index == TOKEN_COUNT - 1) begin
                        output_index <= 0;
                        state <= PREPARE_OUTPUT;
                    end else begin
                        token_index <= token_index + 1'b1;
                        state <= READ_KEY;
                    end
                end

                PREPARE_OUTPUT: begin
                    if (denominator_q15 == 0) begin
                        output_data <= 0;
                        state <= WRITE_OUTPUT;
                    end else begin
                        division_negative <= selected_accumulator < 0;
                        if (selected_accumulator < 0)
                            division_quotient <= $unsigned(-selected_accumulator)
                                + {33'd0, denominator_q15[31:1]};
                        else
                            division_quotient <= $unsigned(selected_accumulator)
                                + {33'd0, denominator_q15[31:1]};
                        division_remainder <= 0;
                        division_count <= 0;
                        state <= DIVIDE_OUTPUT;
                    end
                end

                DIVIDE_OUTPUT: begin
                    division_quotient <= next_quotient;
                    division_remainder <= next_remainder[31:0];
                    if (division_count == 63) begin
                        if (division_negative && next_quotient > 64'd128)
                            output_data <= 32'hffffff80;
                        else if (!division_negative && next_quotient > 64'd127)
                            output_data <= 32'd127;
                        else if (division_negative)
                            output_data <= {{24{negative_quotient[7]}}, negative_quotient};
                        else
                            output_data <= {24'd0, next_quotient[7:0]};
                        state <= WRITE_OUTPUT;
                    end else begin
                        division_count <= division_count + 1'b1;
                    end
                end

                WRITE_OUTPUT: begin
                    if (m_axis_tvalid && m_axis_tready) begin
                        if (output_index == VALUE_DIM - 1) begin
                            state <= READ_QUERY;
                            query_index <= 0;
                            key_index <= 0;
                            value_index <= 0;
                            token_index <= 0;
                            output_index <= 0;
                            maximum_score <= 0;
                            denominator_q15 <= 0;
                        end else begin
                            output_index <= output_index + 1'b1;
                            state <= PREPARE_OUTPUT;
                        end
                    end
                end

                default: state <= READ_QUERY;
            endcase
        end
    end

    logic unused_tlast;
    always_comb unused_tlast = s_axis_tlast;
endmodule
