function stimulat_flag = Calculate_metrics(raw_matrix)
% CACULATE_METRICS 计算脑电功率数据并返回刺激标志
% 
% 输入:
%   raw_matrix: [Channels x TimePoints] 的双精度矩阵 (默认假设 32通道, 2000Hz采样率)
%
% 输出:
%   stimulat_flag: 0 或 1 (布尔值/整数), 指示是否触发刺激
%
% 依赖:
%   EEGLAB, FieldTrip, CSDToolbox
    %%----------------------------------------------------------------------------------------------------------------------------%%
    %% debug底阿妈部分
    % 定义持久变量作为计数器，它在函数调用结束后不会销毁
    persistent run_counter
    if isempty(run_counter)
        run_counter = 0; % 初始化计数器
    end

    stimulat_flag = 0;
    % 计数器递增
    run_counter = run_counter + 1;
    fprintf('-> [系统状态] 当前累计运行次数: %d\n', run_counter);

    scale_factor = 10.0; % 除数：10

    fprintf('-> [数据校准] 正在进行单位换算 (Raw / %.1f)...\n', scale_factor);
    raw_matrix = double(raw_matrix) / scale_factor;
    
    %% 0. 提取实时采集的数据转化为EEGLAB格式
    fprintf('--- 步骤 0: 初始化环境与数据导入 ---\n');
    
    % 0.0. 定义时间戳
    timestamp_str = datestr(now, 'yyyymmdd_HHMMSS');   % 获取当前时间，格式为：年月日_时分秒 (例如: 20231027_153000)
    fprintf('-> 本次任务时间戳: %s\n', timestamp_str);

    % 0.1. 打开EEGLAB环境
    fprintf('正在切换到 EEGLAB 环境...\n');  % 导入数据
    
    p = path;  % 获取当前所有路径
    path_list = strsplit(p, pathsep);  % 拆分路径为 cell 数组
    fieldtrip_idx = contains(path_list, 'fieldtrip-20251201', 'IgnoreCase', true);  % 获取所有包含fieldtrip的目录路径
    
    if any(fieldtrip_idx)
        rmpath(strjoin(path_list(fieldtrip_idx), pathsep));
        fprintf('   -> 已清理 fieldtrip 路径。\n');
    end
    
    eeglab_path = 'D:\software_data\MATLAB_packges\eeglab2025.1.0'; % 设定EEGLAB环境路径
    if ~exist(eeglab_path, 'dir')
        error('请在代码中设置正确的 EEGLAB 路径！');
    end
    
    % 定义必须的核心文件夹
    core_folders = {
        '';                      % 根目录
        'functions\popfunc';     % [核心] IO, 插值
        'functions\adminfunc';   % [核心] checkset
        'functions\sigprocfunc'; % [核心] 基础信号处理
        'functions\miscfunc';    % [辅助]
        'functions\guifunc';     % [辅助]
        'plugins\clean_rawdata'; % [插件] ASR 坏通道检测
        'plugins\dipfit';        % [插件] pop_chanedit 依赖
        'plugins\firfilt';       % [插件] pop_eegfiltnew (滤波函数)
    };
    
    % 循环极速添加
    for i = 1:length(core_folders)
        full_p = fullfile(eeglab_path, core_folders{i});
        if exist(full_p, 'dir')
            addpath(full_p);
        else
            % 特殊处理：如果没有 clean_rawdata，ASR 会报错
            if contains(core_folders{i}, 'clean_rawdata')
                warning('未找到 ASR 插件 (clean_rawdata)，步骤2可能会报错！');
            end
        end
    end
    
    % [模拟环境] 定义一些 EEGLAB 可能会检查的全局变量，防止报错
    global mean_centering;
    mean_centering = 1;
    
    current_script_path = fileparts(mfilename('fullpath'));  % 当前脚本路径
    Output_Root = fullfile(current_script_path, 'data_out');  % 输出目录
    
    % 0.2. 导入数据
    %=============================此处添加实时数据==================================%
    original_srate = 2000; % 原始采样率
    duration = 10;         % 数据时长(秒)
    n_chans = 32;          % 32通道
    % 
    % % 时间轴
    % t = linspace(0, duration, duration * original_srate);
    % n_points = length(t);
    % 
    % % 初始化数据矩阵
    % raw_matrix = zeros(n_chans, n_points);
    % 
    % % 定义我们要模拟的脑电成分 (频率 Hz, 幅值 uV)
    % % 模拟 1/f 特性：频率越高，幅值越小
    % % 成分: [Delta(2Hz), Theta(6Hz), Alpha(10Hz), Beta(20Hz), Gamma(40Hz), HighGamma(80Hz), Noise(50Hz)]
    % target_freqs = [2,   6,   10,  20,  40,  80,  50]; 
    % target_amps  = [15,  10,  20,  5,   3,   2,   30]; % Alpha设强一点方便观察，50Hz设大一点测试陷波
    % 
    % fprintf('-> 正在生成多频混合模拟数据...\n');
    % 
    % % 为每个通道生成略微不同的信号 (避免所有通道完全同步，导致计算空间拉普拉斯时被抵消)
    % for ch = 1:n_chans
    %     channel_sig = zeros(1, n_points);
    % 
    %     % 1. 叠加不同频率的正弦波
    %     for f_i = 1:length(target_freqs)
    %         freq = target_freqs(f_i);
    %         amp  = target_amps(f_i);
    % 
    %         % [关键] 每个通道、每个频率都加一个随机相位 (rand*2*pi)
    %         % 这样不同通道的波形会有时间差，更像真实的脑电
    %         phase_shift = rand() * 2 * pi; 
    % 
    %         % 生成波形
    %         channel_sig = channel_sig + amp * sin(2 * pi * freq * t + phase_shift);
    %     end
    % 
    %     % 2. 添加宽带背景噪声 (白噪声)
    %     % 真实的脑电总是有底噪的，没有底噪 Wavelet 可能会计算异常
    %     noise_level = 2; % 2 uV 的底噪
    %     white_noise = randn(1, n_points) * noise_level;
    % 
    %     % 3. [可选] 模拟偶发的大幅值伪迹 (防止数据太平)
    %     % 在随机位置加一个脉冲
    %     % artifact_idx = randi(n_points);
    %     % channel_sig(artifact_idx) = channel_sig(artifact_idx) + 100;
    % 
    %     % 合成最终信号
    %     raw_matrix(ch, :) = channel_sig + white_noise;
    % end
    % 
    % fprintf('   -> 数据生成完毕。包含频段: 2, 6, 10(Alpha强), 20, 40, 80 Hz 以及 50Hz 工频干扰。\n');
    %=============================此处添加实时数据==================================%
    
    % 0.3. 转换为 EEGLAB 格式，设置通道信息
    EEG_lab = pop_importdata('dataformat', 'array', ...
                             'nbchan', n_chans, ...
                             'data', raw_matrix, ...
                             'srate', original_srate, ...
                             'pnts', size(raw_matrix, 2), ...
                             'xmin', 0);  % 导入数据为 EEGLAB 格式
    EEG_lab.setname = 'RealTime_Segment_32Ch';  % 设置数据名称
    
    channel_labels = { ...
        'O1',  'OZ',  'O2',  'FP1', ... % 1-4
        'PZ',  'P4',  'P8',  'POZ', ... % 5-8
        'CP1', 'CP5', 'M2',  'T8',  ... % 9-12 (注意：M2通常是乳突)
        'P3',  'P7',  'CP6', 'CP2', ... % 13-16
        'T7',  'C3',  'CZ',  'C4',  ... % 17-20
        'FC1', 'FC2', 'FC6', 'M1',  ... % 21-24 (注意：M1通常是乳突)
        'F3',  'F7',  'FP2', 'FPZ', ... % 25-28
        'FC5', 'F8',  'F4',  'FZ'   ... % 29-32
    };  % 定义通道名称列表 (严格按照图片顺序 1-32)
    
    if n_chans ~= length(channel_labels)
        warning('数据通道数 (%d) 与标签数 (%d) 不一致，可能导致定位错误！', n_chans, length(channel_labels));  % 检查通道数是否匹配
    end
    
    for i = 1:min(n_chans, length(channel_labels))
        EEG_lab.chanlocs(i).labels = channel_labels{i};  % 将名称赋值给 EEG 结构体
    end
    
    dummy_locs = 'standard_1005.elc';  % 定义标准电极位置文件路径
    if exist(dummy_locs, 'file')
        EEG_lab = pop_chanedit(EEG_lab, 'lookup', dummy_locs);
    else
        warning('未找到标准电极位置文件，CSD 可能无法运行。请确保 EEG_lab.chanlocs 有效。');
    end
    EEG_lab = eeg_checkset(EEG_lab);  % 检查数据是否符合要求，如通道数、采样率等
    
    % 保存文件：文件名后缀改为 _Orin.set
    save_name = strcat(timestamp_str, '_Orin.set');
    save_dir = fullfile(Output_Root, 'orin_set_data');
    if ~exist(save_dir, 'dir')
        mkdir(save_dir);
        fprintf('-> 检测到文件夹不存在，已新建: %s\n', save_dir);
    else
        fprintf('-> 目标文件夹已存在: %s\n', save_dir);
    end
    EEG_lab = pop_saveset(EEG_lab, 'filename', save_name, 'filepath', save_dir);
    
    %%----------------------------------------------------------------------------------------------------------------------------%%
    %% 1. 采集数据简单预处理
    fprintf('--- 步骤 1: 标准预处理 ---\n');
    
    % 1.0 删除无用通道
    remove_channels = {'M1', 'M2', 'EOG', 'ECG', 'EMG'}; % 定义所有不需要的通道
    labs = {EEG_lab.chanlocs.labels};
    delIdx = find(ismember(upper(labs), upper(remove_channels)));
    
    if ~isempty(delIdx)
        fprintf('-> 删除无用通道: %s\n', strjoin(labs(delIdx), ', '));
        EEG_lab = pop_select(EEG_lab, 'rmchannel', delIdx);
        EEG_lab = eeg_checkset(EEG_lab);
    else
        fprintf('-> 未发现需要删除的无用通道。\n');
    end
    valid_chanlocs = EEG_lab.chanlocs;  % 保存有效通道信息，用于后续插值
    
    % 1.1 带通滤波 2-250 Hz
    EEG_lab = pop_eegfiltnew(EEG_lab, 'locutoff', 1); % 高通滤波
    EEG_lab = pop_eegfiltnew(EEG_lab, 'hicutoff', 250); % 低通滤波
    
    % 1.2 陷波滤波 (去除工频 50Hz 及其谐波)
    EEG_lab = pop_eegfiltnew(EEG_lab, 'locutoff', 49, 'hicutoff', 51, 'revfilt', 1);
    EEG_lab = pop_eegfiltnew(EEG_lab, 'locutoff', 99, 'hicutoff', 101, 'revfilt', 1);
    EEG_lab = pop_eegfiltnew(EEG_lab, 'locutoff', 149, 'hicutoff', 151, 'revfilt', 1);
    EEG_lab = pop_eegfiltnew(EEG_lab, 'locutoff', 199, 'hicutoff', 201, 'revfilt', 1);
    %figure;
    %spectopo(EEG_lab.data, 0, EEG_lab.srate);  % 绘制原始信号的频谱图,查看滤波效果(在测试阶段需要使用)
    
    % 1.3 降采样至 512 Hz
    target_srate = 512;
    if EEG_lab.srate > target_srate
        fprintf('-> 降采样至 %d Hz...\n', target_srate);
        EEG_lab = pop_resample(EEG_lab, target_srate);
    end
    
    %% 2. 坏通道检测 (混合策略)
    fprintf('--- 步骤 2: 通道与异常检测 ---\n');
    
    % 策略 A: 快速检测 (绝对幅值) 阈值: > 200 uV (饱和) 或 < 0.1 uV (死通道)
    amp_high_thresh = 500; % 饱和阈值
    amp_low_thresh  = 0.1; % 死通道阈值
    chan_max_amp = max(abs(EEG_lab.data), [], 2);  % 计算每个通道的幅值特征
    chan_std_amp = std(EEG_lab.data, 0, 2);
    bad_amp_idx = find(chan_max_amp > amp_high_thresh | chan_std_amp < amp_low_thresh);  % 找出坏通道索引
    
    % 策略 B: 慢速检测 (相关性检测) 阈值 r = 0.7
    % 为了不直接删除数据，我们先在一个临时变量上运行检测算法
    EEG_temp = pop_clean_rawdata(EEG_lab, ...
        'FlatlineCriterion', 'off', ...  % 关闭直线检测（前面可能已经做过简单的了）
        'ChannelCriterion', 0.7, ...   % 关键参数：相关性阈值，设置为 0.7，即相关性大于 0.7 的通道会被标记为坏通道
        'LineNoiseCriterion', 4, ...  % 如果工频噪声超过标准差的4倍，视为坏通道
        'Highpass', 'off', ...  % 关闭内置滤波（假设你之前已经做过带通滤波）
        'BurstCriterion', 'off', ...  % 关闭 ASR 伪迹修复（这一步只找坏通道，不修数据）
        'WindowCriterion', 'off', ...  % 关闭时间窗剔除（不删除坏的时间段）
        'BurstRejection', 'off', ...  % 关闭拒绝策略
        'Distance', 'Euclidian');  % 使用欧氏距离计算邻居
    
    % 找出被算法标记为坏的通道
    good_chans = {EEG_temp.chanlocs.labels};  % 算法运行后，剩下的都是“好通道”
    all_chans = {EEG_lab.chanlocs.labels};  % 这是原始的所有通道
    bad_corr_idx = find(~ismember(all_chans, good_chans))';  % 找出坏通道的索引
    all_bad_idx = unique([bad_amp_idx; bad_corr_idx]);  % 合并两类坏通道
    
    if ~isempty(all_bad_idx)
        num_bad = length(all_bad_idx);
        fprintf('   检测到 %d 个坏通道: ', num_bad);
        fprintf('%s ', EEG_lab.chanlocs(all_bad_idx).labels);
        fprintf('\n');
    
        % 如果坏通道过多，则触发熔断机制
        if num_bad > 6
            warning('QualityCheck:TooManyBadChannels', ...
                    '检测到 %d 个坏通道 (超过阈值 6)，当前数据段质量极差，停止后续处理，继续监听。', num_bad);
            return; % 退出当前函数/脚本，不执行后续计算
        end
    
        EEG_lab = pop_select(EEG_lab, 'nochannel', all_bad_idx);  % 移除坏通道
        EEG_lab = pop_interp(EEG_lab, valid_chanlocs, 'spherical');  % 插值修复
    else
        fprintf('  未检测到坏通道。\n');
    end
    
    % 1.4 采用平均参考 (CAR)()
    fprintf('-> 通用平均参考 (CAR)...\n');
    EEG_lab = pop_reref(EEG_lab, []); % [] 代表平均所有通道
    
    % 保存文件：文件名后缀改为 _Preprocessed.set
    save_name = strcat(timestamp_str, '_Preprocessed.set');
    save_dir = fullfile(Output_Root, 'Preprocessed_data');
    if ~exist(save_dir, 'dir')
        mkdir(save_dir);
        fprintf('-> 检测到文件夹不存在，已新建: %s\n', save_dir);
    else
        fprintf('-> 目标文件夹已存在: %s\n', save_dir);
    end
    EEG_lab = pop_saveset(EEG_lab, 'filename', save_name, 'filepath', save_dir);
    
    %%----------------------------------------------------------------------------------------------------------------------------%%
    %% 2. 运行CSD空间拉普拉斯变换
    % (注意绝对不能在CSD之后进行REST等重参考操作，因为CSD 已经是“无参考”的了)
    
    CSDToolbox_path = 'D:\software_data\MATLAB_packges\CSDtoolbox'; % 设定CSDToolbox环境路径
    if ~exist(CSDToolbox_path, 'dir')
        error('请在代码中设置正确的 CSDToolbox 路径！');
    end
    addpath(genpath(CSDToolbox_path));  % 导入 CSDToolbox 工具箱
    
    electrodes = {EEG_lab.chanlocs.labels}'; % 获取电极名称
    
    % 载入 Montage (注意： '10-5-System_Mastoids_EGI129.csd' 是CSDtoolbox的专用定位文件，elc文件不可用)
    Montage = ExtractMontage('D:\wxy_work\connect_caculate\matlab\总代码（新新新）\10-5-System_Mastoids_EGI129.csd', electrodes);
    
    [G,H] = GetGH(Montage);  % 计算 G 和 H 矩阵
    CSDdata = CSD(double(EEG_lab.data), G, H);  % 计算控价拉普拉斯变换 %% 注意CSDToolbox会自动进行平均重参考
    EEG_lab.data = CSDdata;  % 将转换后的 CSD 数据赋值回 EEG 结构体
    EEG_lab.setname = [EEG_lab.setname '_CSD'];  % 更新数据集名称
    EEG_lab = eeg_checkset( EEG_lab );  % 检查数据一致性
    
    % 保存文件：文件名后缀改为 _CSD.set
    save_name = strcat(timestamp_str, '_CSD.set');
    save_dir = fullfile(Output_Root, 'CSD_data');
    if ~exist(save_dir, 'dir')
        mkdir(save_dir);
        fprintf('-> 检测到文件夹不存在，已新建: %s\n', save_dir);
    else
        fprintf('-> 目标文件夹已存在: %s\n', save_dir);
    end
    EEG_lab = pop_saveset(EEG_lab, 'filename', save_name, 'filepath', save_dir);
    
    %%----------------------------------------------------------------------------------------------------------------------------%%
    %% 3. 使用fieldtrip计算功率
    
    fprintf('正在切换到 FieldTrip 环境...\n');
    p = path;
    path_list = strsplit(p, pathsep);
    % 找出所有包含 'eeglab' 的路径
    eeg_idx = contains(path_list, 'eeglab', 'IgnoreCase', true);
    if any(eeg_idx)
        rmpath(strjoin(path_list(eeg_idx), pathsep));
        fprintf('   -> 已清理 EEGLAB 路径。\n');
    end
    
    % [关键步骤 2] 载入 FieldTrip (标准且最快的方式)
    fieldtrip_path = 'D:\software_data\MATLAB_packges\fieldtrip-20251201'; % 请确认路径
    
    if ~exist(fieldtrip_path, 'dir')
        error('FieldTrip 路径错误: %s', fieldtrip_path);
    end
    addpath(fieldtrip_path);  % 导入 CSDToolbox 工具箱
    
    % 定义必须的核心文件夹
    ft_core_folders = {
        '';                        % 1. 根目录
        'utilities';               % 2. 基础工具 (ft_defaults)
        'fileio';                  % 3. 文件读写
        'preproc';                 % 4. 预处理
        'specest';                 % 5. 频谱估计 (wavelet)
        'forward';                 % 6. 包含 ft_senstype，用于识别电极类型
        'external\eeglab';         % 7. 接口
    };
    
    % 循环极速添加
    for i = 1:length(ft_core_folders)
        full_p = fullfile(fieldtrip_path, ft_core_folders{i});
        if exist(full_p, 'dir')
            addpath(full_p);
        else
            % 特殊处理：如果没有 clean_rawdata，ASR 会报错
            if contains(ft_core_folders{i}, 'clean_rawdata')
                warning('未找到 ASR 插件 (clean_rawdata)，步骤2可能会报错！');
            end
        end
    end
    
    global ft_default
    ft_default = []; 
    ft_default.trackconfig = 'no'; % 关闭配置跟踪，进一步提速
    ft_default.checkconfig = 'no'; % 关闭严格检查
    
    fprintf('正在将 EEGLAB 数据转换为 FieldTrip 格式...\n');
    EEG_ft = eeglab2fieldtrip(EEG_lab, 'preprocessing', 'none');  % 转换数据格式
    
    % 配置时频分析
    cfg = [];
    cfg.channel    = 'all';                    % 通道: 全部
    cfg.method     = 'wavelet';                % 方法: 小波
    cfg.width      = 6;                        % 小波周期: 6 (Morlet)，定义窗口长度是周期的几倍
    cfg.output     = 'pow';                    % 输出: 功率谱 (Power)，单位为 (μV/cm^2)^2/Hz
    cfg.foi        = 1:1:150;                  % 频率感兴趣范围: 1-150Hz，步长1Hz
    cfg.toi        = EEG_ft.time{1}(1) : 0.05 : EEG_ft.time{1}(end); % 时间感兴趣范围: 起始时间到结束时间，步长50ms
    cfg.pad        = 'nextpow2';               % 填充以加速 FFT
    cfg.keeptrials = 'yes';                    % 保持 trials (对于单段连续数据，只有1个trial)
    
    fprintf('开始 FieldTrip 小波分析...\n');
    freq_data = ft_freqanalysis(cfg, EEG_ft);  % 输出一个结构体，数据维度(Trials x Channels x Freq x Time)=>(1,30,150,200)
    cfg_trim = [];
    cfg_trim.latency = [freq_data.time(1) + 1, freq_data.time(end) - 1];   % 定义保留的时间范围：[开始+1s, 结束-1s]
    freq_data = ft_selectdata(cfg_trim, freq_data);  % 选取感兴趣时间段
    
    % 定义频段范围
    bands = {
        'Theta',      [5 8];
        'Alpha',      [9 12];
        'Beta',       [13 30];
        'Low_Gamma',  [31 70];
        'High_Gamma', [71 150]
    };
    
    % 保存结果
    save_name = strcat(timestamp_str, '_All-TF.mat');
    save_dir = fullfile(Output_Root, 'All-TF_data');
    if ~exist(save_dir, 'dir')
        mkdir(save_dir);
        fprintf('-> 检测到文件夹不存在，已新建: %s\n', save_dir);
    else
        fprintf('-> 目标文件夹已存在: %s\n', save_dir);
    end
    save_full_path = fullfile(save_dir, save_name);
    save(save_full_path, 'freq_data', 'bands', 'cfg');  % 默认使用v7格式保存
    %%----------------------------------------------------------------------------------------------------------------------------%%
    %% 4. 提取特定通道的相对功率与基准进行比较(注意由于小波变换边缘效应的影响，低频数据不可靠，在科学解释上存在"统计偏差"的风险，后续需要处理。)
    
    %% (1):绝对功率
    
    % 寻找各标记名称，因为FieldTrip 有时会根据数据情况改变维度顺序
    dims = strsplit(freq_data.dimord, '_');
    dim_freq = find(contains(dims, 'freq')); % 自动找到频率是第几维
    dim_time = find(contains(dims, 'time')); % 自动找到时间是第几维
    
    Abs_powers = struct();  % 预分配结构体存储结果
    
    for i = 1:size(bands, 1)
        band_name = bands{i, 1};  % 定义当前频段名称
        freq_range = bands{i, 2};  % 定义当前频段范围
    
        % 在 FieldTrip 结果中选取特定频率并求平均，配置参数
        cfg_sel = [];
        cfg_sel.frequency = freq_range;
        cfg_sel.avgoverfreq = 'no'; % 在频率维度求平均
        temp_freq = ft_selectdata(cfg_sel, freq_data);  % 提取该频段数据，维度：[Trials x Channels x Freq x Time]==[1 x channels x n x Time]
        avg_over_freq = sum(temp_freq.powspctrm, dim_freq);  % 在频率维度求平均，维度：[1 x 32 x 1 x N],注意这里必须相加，因为gamma频段很宽，但是得到的时频数据对应各个频点的结果，所以需要求和
        power_per_10s = mean(avg_over_freq, dim_time); % 在 Time 维度(第4维)求平均
        Abs_powers.(band_name) = squeeze(power_per_10s);  % 清除多余维度，得到每个 10s 一个值
    end
    
    % 保存结果
    save_name = strcat(timestamp_str, '_AbsolutePower.mat');
    save_dir = fullfile(Output_Root, 'AbsolutePower_data');
    if ~exist(save_dir, 'dir')
        mkdir(save_dir);
    end
    save_full_path = fullfile(save_dir, save_name);
    save(save_full_path, 'Abs_powers');  % 默认使用v7格式保存
    
    %% (2):相对功率(相对通道总功率)
    
    % 1. 准备全频带数据
    % --------------------------------------------------------
    cfg_total = [];
    cfg_total.frequency = [5 150]; % 全频带范围
    cfg_total.avgoverfreq = 'no';  % 必须保留频率维度以便求和
    total_data_struct = ft_selectdata(cfg_total, freq_data);
    
    % 智能识别维度 (兼容 FieldTrip 各种排列)
    dim_ord = total_data_struct.dimord; % 例如 'rpt_chan_freq_time' 或 'chan_freq_time'
    dims = strsplit(dim_ord, '_');
    dim_freq = find(contains(dims, 'freq')); % 自动找频率是第几维
    dim_time = find(contains(dims, 'time')); % 自动找时间是第几维
    
    % 计算分母：总功率
    total_power_raw = sum(total_data_struct.powspctrm, dim_freq);
    
    % 2. 循环计算各频段相对功率
    relative_powers = struct();
    
    for i = 1:size(bands, 1)
        band_name = bands{i, 1};
        freq_range = bands{i, 2};
    
        cfg_sel = [];
        cfg_sel.frequency = freq_range;
        cfg_sel.avgoverfreq = 'no';
        temp_band_struct = ft_selectdata(cfg_sel, freq_data);  % A. 提取当前频段数据
        band_power_sum = sum(temp_band_struct.powspctrm, dim_freq);  % B. 计算分子：当前频段绝对功率
        band_power_avg_time = mean(band_power_sum, dim_time);  % C. 计算分子，分母的时间平均
        total_power_avg_time = mean(total_power_raw, dim_time);
        rel_pow_avg_time = band_power_avg_time ./ total_power_avg_time;  % D. 计算相对功率 (分子 / 分母)
        relative_powers.(band_name) = squeeze(rel_pow_avg_time);   % squeeze: 将 [1 x 30 x 1 x 1] 压缩为 [1 x 30]  % E. 存入结果
    end
    
    save_name = strcat(timestamp_str, '_RelativePower.mat');
    save_dir = fullfile(Output_Root, 'RelativePower_data');
    if ~exist(save_dir, 'dir')
        mkdir(save_dir);
    end
    save_full_path = fullfile(save_dir, save_name);
    save(save_full_path, 'relative_powers');  % 默认使用v7格式保存
    
    %% (3):通道间功率对比
    
    % 1. 定义感兴趣的左右通道对 (请根据你的电极名称确认)
    channel_pairs = {
        'F3', 'F4';   % 经典额叶对
        'F7', 'F8';   % 额下/侧额对
        'FP1', 'FP2'; % 前额极对 (眼电伪迹较重，需注意)
        'C3',  'C4';  % 中央区 (可选，作为对照)
        'P3',  'P4';  % 顶叶 (可选)
    };
    
    % 获取通道标签 (从 freq_data 中获取，保证索引对应)
    if exist('freq_data', 'var')
        chan_labels = freq_data.label;
    else
        error('未找到 freq_data 变量，请确保步骤 3 已运行。');
    end
    
    % 初始化结果结构体
    Asym_Results = struct();
    
    % 5.2 循环计算 (遍历所有频段)
    for i = 1:size(bands, 1)
        band_name = bands{i, 1};  % e.g., 'Alpha'
    
        % 准备数据源:
        % 1. 绝对功率 -> 用于 Davidson 算法 和 简单比值
        if isfield(Abs_powers, band_name)
            data_abs = Abs_powers.(band_name);
        else
            warning('绝对功率数据中缺少 %s 频段，跳过。', band_name); continue;
        end
    
        % 2. 相对功率 -> 用于 论文中的 Asymmetry Score
        % (注意: 使用 Step 4.(2) 生成的 relative_powers)
        if isfield(relative_powers, band_name)
            data_rel = relative_powers.(band_name);
        else
            warning('相对功率数据中缺少 %s 频段，跳过。', band_name); continue;
        end
    
        % 5.3 循环通道对
        for p = 1:size(channel_pairs, 1)
            ch_L = channel_pairs{p, 1}; % 左侧通道名
            ch_R = channel_pairs{p, 2}; % 右侧通道名
    
            % 查找索引 (忽略大小写)
            idx_L = find(strcmpi(chan_labels, ch_L));
            idx_R = find(strcmpi(chan_labels, ch_R));
    
            % 检查通道是否存在
            if isempty(idx_L) || isempty(idx_R)
                % 仅在第一次打印警告，避免刷屏
                if i == 1
                    fprintf('  [警告] 跳过不存在的通道对: %s - %s\n', ch_L, ch_R);
                end
                continue;
            end
    
            % --- 提取数值 ---
            abs_L_val = data_abs(idx_L); % 左侧绝对功率
            abs_R_val = data_abs(idx_R); % 右侧绝对功率
    
            rel_L_val = data_rel(idx_L); % 左侧相对功率
            rel_R_val = data_rel(idx_R); % 右侧相对功率
    
            % --- 计算三个指标 ---
    
            % 1. Davidson 经典算法: ln(Right) - ln(Left)
            % 正值 = 右侧能量大
            val_davidson_abs = log(abs_R_val) - log(abs_L_val);
            val_davidson_rel = log(rel_R_val) - log(rel_L_val);
    
            % 2. 简单比值: Left / Right
            % >1 代表左侧能量大
            val_ratio_abs = abs_L_val / abs_R_val;
            val_ratio_rel = rel_L_val / rel_R_val;
    
            % 3. 论文 Asymmetry Score: (L - R) / (L + R) * 100 [cite: 164]
            % 正值 = 左侧能量大
            % (注意：原论文 [cite: 121, 164] 明确使用 Relative Power，但此处我们同时计算 Absolute 以作对比)
            val_asymmetry_abs = ((abs_L_val - abs_R_val) / (abs_L_val + abs_R_val)) * 100;
            val_asymmetry_rel = ((rel_L_val - rel_R_val) / (rel_L_val + rel_R_val)) * 100;
    
    
            % --- 存入结果 (结构体字段名更清晰) ---
            pair_key = [ch_L, '_', ch_R];
    
            % Group 1: Davidson
            Asym_Results.(band_name).(pair_key).Davidson_Abs = val_davidson_abs;
            Asym_Results.(band_name).(pair_key).Davidson_Rel = val_davidson_rel;
    
            % Group 2: Ratio
            Asym_Results.(band_name).(pair_key).Ratio_Abs = val_ratio_abs;
            Asym_Results.(band_name).(pair_key).Ratio_Rel = val_ratio_rel;
    
            % Group 3: Asymmetry Score (Paper)
            Asym_Results.(band_name).(pair_key).Asymmetry_Abs = val_asymmetry_abs;
            Asym_Results.(band_name).(pair_key).Asymmetry_Rel = val_asymmetry_rel;
        end
    end
    
    % 5.4 保存结果
    save_name = strcat(timestamp_str, '_AsymmetryAllMetrics.mat');
    save_dir = fullfile(Output_Root, 'Asymmetry_Result');
    if ~exist(save_dir, 'dir'), mkdir(save_dir); end
    save_full_path = fullfile(save_dir, save_name);
    save(save_full_path, 'Asym_Results');
    
    %%----------------------------------------------------------------------------------------------------------------------------%%
    %% 5. 判断是否进行刺激（此处先不写）
    % 逻辑判断：每运行 10 次，触发一次刺激
    if mod(run_counter, 10) == 0
        stimulat_flag = 1; % 触发刺激
        fprintf('   !!! 触发条件满足 (第 %d 次运行) -> 发送刺激指令 !!!\n', run_counter);
    else
        stimulat_flag = 0; % 不刺激
        fprintf('   ... 等待中 (距离下次刺激还有 %d 次) ...\n', 10 - mod(run_counter, 10));
    end

    % 返回刺激标志
    %%----------------------------------------------------------------------------------------------------------------------------%%
end
