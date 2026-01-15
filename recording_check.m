function recording_check(udp_obj, ip, port, is_start)
    % recording_check 控制设备的脑电采集状态
    % 输入: 
    %   udp_obj: udpport 对象
    %   ip: 目标 IP (字符串, 如 "255.255.255.255")
    %   port: 目标端口 (整数, 如 8080)
    %   is_start: true (开始采集), false (停止采集)

    if is_start
        % 发送开始采集指令: BB 65 03
        cmd = uint8([187, 101, 3]); 
        fprintf('[指令] 发送: 恢复采集 (BB 65 03)\n');
    else
        % 发送停止采集指令: BB 65 04
        cmd = uint8([187, 101, 4]); 
        fprintf('[指令] 发送: 停止采集 (BB 65 04)\n');
    end
    
    % 发送 UDP 数据包
    write(udp_obj, cmd, "uint8", ip, port);
end