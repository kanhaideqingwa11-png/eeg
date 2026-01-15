function [signals, rem_buffer] = parse_tcp_stream(buffer, config)
    % 输入: buffer (uint8数组，包含TCP流数据), config (包含参数列表)
    % 输出: signals (32xN double矩阵), rem_buffer (未解析完的剩余字节)

    signals = [];  % 初始化结果矩阵
    FRAME_LEN = config.FrameSize; % 119字节

    % 只有当缓冲区长度大于等于一帧时才处理
    while length(buffer) >= FRAME_LEN
        % 1. 寻找帧头 0xA1, 0x05
        % 为了加速，我们可以直接找 0xA1 的位置
        header_idx = find(buffer == 161, 1); % 0xA1 = 161

        if isempty(header_idx)
            buffer = []; % 没有头，丢弃所有数据，这显然是数据出现了传输异常，否则119字节数据中必然会存在一个0xA1
            break;
        end

        % 如果头的位置导致剩余数据不足一帧，等待下一次读取
        if (header_idx + FRAME_LEN - 1) > length(buffer)
            % 还没有收全这一帧，保留从 header_idx 开始的数据
            buffer = buffer(header_idx:end);
            break;
        end

        % 检查第二个字节是否是 0x05
        if buffer(header_idx + 1) == 5 % 0x05
            % --- 找到有效帧，开始解析 ---

            % 提取当前帧 (119 bytes)
            frame = buffer(header_idx : header_idx + FRAME_LEN - 1);

            % 提取脑电数据: 偏移7字节(头2+设备1+序号4), 共96字节(32通道*3)
            % 注意: MATLAB 索引从 1 开始。
            % 帧索引: 1,2(头), 3(设备), 4-7(序号), 8...103(脑电)
            eeg_raw = frame(8 : 103);

            % 解析 32 通道数据 (24-bit big-endian)
            % 参考 C++ 逻辑: temp = (byte1 ^ 0x80) << 16 | byte2 << 8 | byte3; temp -= 8388608; [cite: 12-20]

            % 将数据重排为 [3, 32] 矩阵 -> 第一行Byte1, 第二行Byte2, 第三行Byte3
            eeg_reshaped = reshape(eeg_raw, 3, 32);

            b1 = double(eeg_reshaped(1, :));
            b2 = double(eeg_reshaped(2, :));
            b3 = double(eeg_reshaped(3, :));

            % 执行位运算和符号位调整
            % bitxor(b1, 0x80)
            val = bitxor(b1, 128) * 65536 + b2 * 256 + b3;  % 第字节是一个，有符号数，之后的都是对应无符号位
            val = val - 8388608; % [cite: 20]

            % 添加到结果 (一列是一个采样点)
            signals = [signals, val'];

            % 移出已处理的数据
            buffer = buffer(header_idx + FRAME_LEN : end);

        else
            % 如果找到了 0xA1 但后面不是 0x05，说明是假头
            % 丢弃这个 0xA1，从下一个位置继续找
            buffer = buffer(header_idx + 1 : end);
        end
    end

    if ~isempty(signals)
        % 定义映射表：reorder_idx(k) 表示“实际第k通道的数据在原始数据的哪一行”
        reorder_idx = [ ...
            4, 3, 2, 1, ...         % Ch 1-4   (来自原 4-1)
            8, 7, 6, 5, ...         % Ch 5-8   (来自原 8-5)
            13, 14, 15, 16, ...      % Ch 9-12  (来自原 12-9)
            9, 10, 11, 12, ...     % Ch 13-16 (来自原 16-13)
            20, 19, 18, 17, ...     % Ch 17-20 (来自原 20-17)
            24, 23, 22, 21, ...     % Ch 21-24 (来自原 24-21)
            29, 30, 31, 32, ...     % Ch 25-28 (来自原 29-32) [图片右下部分]
            25, 26, 27, 28 ...      % Ch 29-32 (来自原 25-28) [图片右上部分]
        ];

        % 执行矩阵行重排 (非常快)
        signals = signals(reorder_idx, :);
    end

    rem_buffer = buffer;
end