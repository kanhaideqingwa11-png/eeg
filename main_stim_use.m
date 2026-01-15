function main_stim_use()
    % BCI_TIMER_SCRIPT_TEST_MOD
    % BCI_TIMER_SCRIPT_TEST_MODE
    % 测试模式：模拟 5秒 计算延迟，强制不触发刺激
    % 用于验证 Timer 是否能在主线程阻塞时继续接收数据
    
    clc; clear; close all;
    
    existing_timers = timerfindall;  % 先清理残留的 Timer
    if ~isempty(existing_timers)
    stop(existing_timers);
    delete(existing_timers);
    fprintf('[系统] 已清理 %d 个残留的僵尸 Timer。\n', length(existing_timers));
    end
    
    %% 1. 定义全局变量 (核心)
    global G_TCP_SOCKET G_FID G_CONFIG G_RING_BUFFER G_WRITE_IDX ...
       G_TOTAL_SAMPLES G_REM_BUFFER G_IS_RECORDING
    
    %% 2. 系统参数配置
    G_CONFIG.ChCount    = 32;
    G_CONFIG.SampleRate = 2000;
    G_CONFIG.WindowSize = 10;
    G_CONFIG.PointsLen  = G_CONFIG.SampleRate * G_CONFIG.WindowSize; % 20000点
    G_CONFIG.FrameSize  = 119;
    
    % 环形缓冲区配置 (60秒容量)
    BUFFER_SECONDS = 60;  % 缓冲区容量 (秒)
    BUFFER_LEN = G_CONFIG.SampleRate * BUFFER_SECONDS;  % 缓冲区长度 (点)

    % 文件输出目录
    timestamp_str = datestr(now, 'yyyymmdd_HHMMSS');  % 文件名用当前时间戳
    current_script_path = fileparts(mfilename('fullpath'));  % 当前脚本路径
    Output_Root = fullfile(current_script_path, 'data_out');  % 输出目录
    
    % 初始化全局变量
    G_RING_BUFFER = zeros(G_CONFIG.ChCount, BUFFER_LEN);  % 初始化环形缓冲区
    G_WRITE_IDX = 1;            % 写入指针
    G_TOTAL_SAMPLES = 0;        % 总接收点数
    G_REM_BUFFER = uint8([]);   % 粘包缓冲
    G_IS_RECORDING = true;      % 记录状态开关
    
    % 调控参数
    stim_params.Intensity = 0.5;  % 刺激强度mA
    stim_params.Frequency = 6.0;  % 刺激频率Hz
    stim_params.Duration  = 20;   % 刺激时间s
    
    % 网络参数
    STIM_IP      = "255.255.255.255";  % 刺激指令的发送IP，采用广播方式
    STIM_PORT    = 8080;  % 刺激指令的发送端口
    RECEIVE_IP   = '192.168.1.101';    % 接收数据的IP，即采集设备IP
    RECEIVE_PORT = 5001;  % 接收数据的端口，即采集设备端口
    PC_IP        = '192.168.1.100';
    
    %% 3. 初始化资源 (文件 & 网络)
    
    % --- 文件 ---，直接使用二进制保存，保证速度
    save_dir = fullfile(Output_Root, 'orin_data');
    if ~isfolder(save_dir)
    mkdir(save_dir);
    fprintf('[系统] 已创建输出目录: %s\n', save_dir);
    end
    file_name = sprintf('EEG_Async_TEST_%s.bin', timestamp_str);
    full_file_path = fullfile(save_dir, file_name);
    G_FID = fopen(full_file_path, 'w');
    if G_FID == -1, error('无法创建数据文件'); end
    fprintf('[存储] 数据将写入: %s\n', file_name);
    
    % --- 网络 --- 配置TCP，UDP端口
    try
        fprintf('[网络] 正在连接 TCP (%s:%d)...\n', RECEIVE_IP, RECEIVE_PORT);
        G_TCP_SOCKET = tcpclient(RECEIVE_IP, RECEIVE_PORT, 'ConnectTimeout', 5);
        fprintf('[网络] TCP 连接成功！\n');
        udp_sender = udpport("IPv4");
        udp_sender.EnableBroadcast = true;
        fprintf('[网络] UDP 广播权限已手动开启。\n');
    catch ME
        if ~isempty(G_FID), fclose(G_FID); end
        error('[错误] 初始化失败: %s', ME.message);
    end
    
    %% 4. 启动后台接收定时器 (Timer)
    recvTimer = timer('ExecutionMode', 'fixedSpacing', ...
                      'Period', 0.1, ...
                      'TimerFcn', @ReceiveCallback, ...
                      'ErrorFcn', @(t,e) fprintf('[Timer错误] %s\n', e.message));
    cleanupObj = onCleanup(@() CleanUpScript(recvTimer, G_FID, G_TCP_SOCKET, udp_sender));
    
    start(recvTimer);
    fprintf('[系统] 后台接收 Timer 已启动，开始并行采集...\n');
    
    %% 5. 主循环 (只负责控制逻辑与计算)
    fprintf('[主线程] 开始监控数据...\n');
    
    is_device_running = false;
    
    while true
    
        % --- 状态 A: 记录与监控 ---
        if G_IS_RECORDING

            % 1. 确保设备已启动发送
            if ~is_device_running
                try
                    recording_check(udp_sender, STIM_IP, STIM_PORT, true);  % 发送开始采集指令
                    is_device_running = true;  % 标记设备已启动
                    fprintf('[指令] 发送开始采集指令。\n');
                catch
                    % 忽略发送错误
                end
            end

            % 2. 检查是否有足够的新数据用于分析
            current_total = G_TOTAL_SAMPLES; % 获取快照

            % 检查新数据量是否满足 PointsLen (20000点)
            if current_total >= G_CONFIG.PointsLen

                fprintf('\n[分析] 检测到 10s 新数据 (Total: %d)，准备计算...\n', current_total);

                % 从环形缓冲区提取最新的 10s 数据
                analysis_window = GetLatestData(G_CONFIG.PointsLen, BUFFER_LEN);

                t_calc = tic;  % 计算延迟
                should_stim = Calculate_metrics(analysis_window); % 原函数注释掉
                calc_time = toc(t_calc);  % 计算延迟结束
                fprintf('[分析] 计算结束，耗时 %.2f 秒 | 结果: %d (1：触发刺激，0：不刺激)\n', calc_time, should_stim);

                % 3. 触发刺激逻辑 (因为 forced false，这里永远不会进)
                if should_stim
                    fprintf('[事件] 触发刺激！切换状态...\n');
                    recording_check(udp_sender, STIM_IP, STIM_PORT, false);
                    is_device_running = false;
                    G_IS_RECORDING = false;
                end
            else
                % 数据不够，暂停一下，让出 CPU 给 Timer
                pause(0.1);
            end

        % --- 状态 B: 刺激执行 (测试模式下不会进入) ---
        else
            t_calc = tic;  % 计算延迟
            run_stimulation(udp_sender, STIM_IP, STIM_PORT, stim_params);
            calc_time = toc(t_calc);  % 计算延迟结束
            fprintf('刺激结束，耗时 %.2f 秒', calc_time);
            ResetGlobals();  % 重置全局变量,以及清空缓冲区,重置记录缓存
            G_IS_RECORDING = true;
        end
    end
end
%% --- Timer 回调和辅助工具 ---，此代码每0.1s执行一次，负责接收数据并解析TCP端口接收到的数据

function ReceiveCallback(~, ~)
    global G_TCP_SOCKET G_FID G_CONFIG G_RING_BUFFER G_WRITE_IDX ...
           G_TOTAL_SAMPLES G_REM_BUFFER G_IS_RECORDING

    persistent print_counter  % 定义计数器参数，是一个持久变量，程序结束后不会消失，下一次运行仍会继续计数
    if isempty(print_counter)  % 第一次运行时初始化计数器
        print_counter = 0;
    end

    % 计数器加1
    print_counter = print_counter + 1;  % 每运行一次，计数器加1

    % 判断是否需要打印 (每10次打印一次)
    should_print = false;  % 设置打印标志，默认不打印
    if print_counter >= 10  % 如果计数10次，打印一次，即1s打印一次，保证使用者观察到程序运行状态
        should_print = true;
        print_counter = 0; % 重置计数器
    end

    if G_TCP_SOCKET.NumBytesAvailable > 0  % 如果TCP缓存中有数据可读
        try
            bytes_available = G_TCP_SOCKET.NumBytesAvailable;  % 获取可读字节数
            raw_data = read(G_TCP_SOCKET, bytes_available, 'uint8');  % 读取数据（注意：读取之后，TCP缓存中剩余字节数为0），以二进制形式

            if ~G_IS_RECORDING  % 如果处于非记录状态，则忽略数据
                return;
            end

            if should_print  % 10次打印一次，打印收到的字节数
                fprintf('[TCP接收] 收到 %d 字节 | 前10字节: ', bytes_available);
                if length(raw_data) >= 10
                    fprintf('%02X ', raw_data(1:10));
                else
                    fprintf('%02X ', raw_data);
                end
                fprintf('\n');
            end

            G_REM_BUFFER = [G_REM_BUFFER, raw_data];  % 合并粘包缓冲，就是说由于TCP接收粘包导致的分包问题
            % 由于TCP是以数据流的方式接收，所以可能一次接收到多个包以及不完整的包，假设开头存在不完整包，需要和上一次的不完整包合并，进行进一步分析
            [new_matrix, G_REM_BUFFER] = parse_tcp_stream(G_REM_BUFFER, G_CONFIG);  % 根据设备发出的帧结构解析数据流
            num_new = size(new_matrix, 2);  % 获取本次解析点数
            if should_print  % 如果需要打印，则打印本次解析点数
                fprintf('[数据流] 本次解析点数: %d (1s 统计)\n', num_new);
            end

            if num_new > 0  % 如果本次解析点数大于0，则写入环形缓冲区并更新指针和总点数
                fwrite(G_FID, new_matrix, 'double');  % 写入文件

                buffer_len = size(G_RING_BUFFER, 2);
                idx_start = G_WRITE_IDX;
                idx_end = G_WRITE_IDX + num_new - 1;

                if idx_end <= buffer_len
                    G_RING_BUFFER(:, idx_start:idx_end) = new_matrix;
                    G_WRITE_IDX = idx_end + 1;
                else
                    part1_len = buffer_len - idx_start + 1;
                    part2_len = num_new - part1_len;
                    G_RING_BUFFER(:, idx_start:end) = new_matrix(:, 1:part1_len);
                    G_RING_BUFFER(:, 1:part2_len) = new_matrix(:, part1_len+1:end);
                    G_WRITE_IDX = part2_len + 1;
                end

                if G_WRITE_IDX > buffer_len, G_WRITE_IDX = 1; end
                G_TOTAL_SAMPLES = G_TOTAL_SAMPLES + num_new;
            end
        catch ME
            fprintf('[Timer异常] %s\n', ME.message);
        end
    end
end

function data = GetLatestData(points_needed, buffer_len)
    global G_RING_BUFFER G_WRITE_IDX
    current_idx = G_WRITE_IDX - 1;
    if current_idx < 1, current_idx = buffer_len; end

    if current_idx >= points_needed
        data = G_RING_BUFFER(:, (current_idx - points_needed + 1) : current_idx);
    else
        part2_len = current_idx;
        part1_len = points_needed - part2_len;
        part1 = G_RING_BUFFER(:, (buffer_len - part1_len + 1) : buffer_len);
        part2 = G_RING_BUFFER(:, 1 : current_idx);
        data = [part1, part2];
    end
end

function ResetGlobals()
    global G_RING_BUFFER G_REM_BUFFER G_WRITE_IDX G_TOTAL_SAMPLES G_TCP_SOCKET
    if G_TCP_SOCKET.NumBytesAvailable > 0
        read(G_TCP_SOCKET, G_TCP_SOCKET.NumBytesAvailable, 'uint8');
    end
    G_RING_BUFFER(:) = 0;
    G_REM_BUFFER = uint8([]);
    G_WRITE_IDX = 1;
    G_TOTAL_SAMPLES = 0;
end

function CleanUpScript(recvTimer, fid, tcp, udp)
    fprintf('[清理] 正在停止 Timer 并释放资源...\n');
    timers = timerfindall;
    if ~isempty(timers)
        stop(timers);
        delete(timers);
        fprintf('[清理] 已强制删除 %d 个 Timer 对象。\n', length(timers));
    else
        fprintf('[清理] 无残留 Timer。\n');
    end
    if ~isempty(fid), fclose(fid); end
    if ~isempty(tcp), delete(tcp); end
    if ~isempty(udp), delete(udp); end
    fprintf('[清理] 完成。\n');
end