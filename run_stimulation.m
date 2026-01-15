function run_stimulation(udp_obj, ip, port, params)
    % run_stimulation 执行完整的刺激流程
    % 流程: (发送配置) -> 开启刺激 -> 等待持续时间 -> 关闭刺激
    
    duration = params.Duration;
    
    % --- 步骤 1: 发送刺激配置包 (根据你的要求暂时注释/忽略) ---
    % 如果设备需要配置包才能启动，请取消以下注释并实现 generate_config_packet
    % config_packet = generate_config_packet(params); 
    % write(udp_obj, config_packet, "uint8", ip, port);
    % pause(0.1); 
    
    % --- 步骤 2: 开启刺激 (BB 65 07) ---
    cmd_start = uint8([187, 101, 7]);
    write(udp_obj, cmd_start, "uint8", ip, port);
    fprintf('[指令] 发送: 开启刺激 (BB 65 07)\n');
    
    fprintf('[状态] 刺激进行中，持续 %d 秒...\n', duration);
    
    % --- 步骤 3: 持续时间 (阻塞等待) ---
    % 对应 Python 中的 time.sleep(duration)
    pause(duration); 
    
    % --- 步骤 4: 关闭刺激 (BB 65 08) ---
    cmd_stop = uint8([187, 101, 8]);
    write(udp_obj, cmd_stop, "uint8", ip, port);
    fprintf('[指令] 发送: 关闭刺激 (BB 65 08)\n');
    
    % --- 步骤 5: 额外延时 (对应 Python 中的 time.sleep(0.2)) ---
    % 给硬件一点反应时间，防止立刻发送采集指令导致冲突
    pause(0.2); 
end