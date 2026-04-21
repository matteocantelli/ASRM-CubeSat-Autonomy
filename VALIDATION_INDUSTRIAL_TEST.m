% PROJECT: AUTONOMOUS SATELLITE RESOURCE MANAGER (ASRM)
% =========================================================================
% ASRM DEEP-SPACE CERTIFICATION SUITE (SURVIVAL ENGINE)
% =========================================================================
clear all; close all; clc;

% --- 1. MISSION CONFIGURATION ---
TargetFile = 'Agent_satellite_final.mat'; % <-- INSERT YOUR AGENT HERE 
if ~exist(TargetFile, 'file'), error('❌ CRITICAL: Asset not found!'); end
load(TargetFile); 
if isfield(agent, 'agent') 
    Agent = agent.agent;
elseif exist('saved_agent', 'var')
    Agent = saved_agent;
else
    Agent = agent;
end

N_ORBITS = 10000; 
STEPS_PER_ORBIT = 2880; 

Log_Rev = zeros(N_ORBITS, 1);
Log_DoD = zeros(N_ORBITS, 1);
Log_Therm = zeros(N_ORBITS, 1); 
Log_Cloud_Blocks = zeros(N_ORBITS, 1); 
Log_Burned_MB = zeros(N_ORBITS, 1);
Log_FDIR_HW = zeros(N_ORBITS, 1); 
Log_FDIR_SW = zeros(N_ORBITS, 1); 
Global_Count = zeros(4,1);

% Long-Term Memory Allocation (For Figure 2)
Log_SoH_Bat = zeros(N_ORBITS, 1);
Log_SoH_Solar = zeros(N_ORBITS, 1);

% --- MONTE CARLO SURVIVAL ENGINE ---
Sat_Alive = true;
Sat_Death_Cause = "";
Sat_Death_Orbit = 0;
rng(42); % Fissiamo il seme per riproducibilità

% Calcoliamo in anticipo il limite di decadimento orbitale 
Sat_Decay_Orbit = round(6000 + randn() * 800); % Decadimento reale a 500km: ~5.5 anni

% Data Funnel Memory Allocation
Tot_Raw_Generated = 0;
Tot_Processed = 0;
Tot_Downlinked = 0;

% High-Res Window for the last 3 orbits
HR_Window = 3 * STEPS_PER_ORBIT;
HR_SoC = zeros(HR_Window, 1);
HR_Temp = zeros(HR_Window, 1);
HR_Time = zeros(HR_Window, 1);
HR_Idx = 1;

fprintf('\n==========================================================================================\n');
fprintf('  🛰️  ASRM FLIGHT CERTIFICATION - FULL TELEMETRY MODE (%d Orbits)\n', N_ORBITS);
fprintf('==========================================================================================\n');
fprintf('| %-5s | %-10s | %-7s | %-8s | %-6s | %-11s | %-15s |\n', ...
        'ORBIT', 'REVENUE($)', 'DoD(%)', 'TEMP(C)', 'CLOUDS', 'SAA_LOSS', 'DIAGNOSIS');
fprintf('|%s|\n', repmat('-', 1, 92));

CumulativeProfit = 0;
Cumulative_Rev_History = zeros(N_ORBITS, 1);

% Inizializziamo l'ambiente fuori dal loop per mantenere la memoria
[Obs, LoggedSignals] = reset_asrm();

% --- 2. MISSION LOOP ---
for i = 1:N_ORBITS
    
    % Se il satellite è distrutto, salta la fisica e appiattisci i log
    if ~Sat_Alive
        if i <= 3
            for step = 1:STEPS_PER_ORBIT
                HR_SoC(HR_Idx) = 0;
                HR_Temp(HR_Idx) = -20;
                HR_Time(HR_Idx) = (HR_Idx * 10) / 60;
                HR_Idx = HR_Idx + 1;
            end
        end
        Log_Rev(i) = 0;
        Log_DoD(i) = 0;
        Log_Therm(i) = -20.0; % Freddo cosmico
        Log_Cloud_Blocks(i) = 0;
        Log_Burned_MB(i) = 0;
        Log_FDIR_HW(i) = 0;
        Log_FDIR_SW(i) = 0;
        Log_SoH_Bat(i) = 0;
        Log_SoH_Solar(i) = 0;
        Cumulative_Rev_History(i) = CumulativeProfit;
        fprintf('| #%04d | $%9.2f | %6.1f%% | %6.1f°C | %6d | %8.1f MB | %-15s |\n', ...
                i, 0.0, 0.0, -20.0, 0, 0.0, "🪦 DESTROYED");
        continue;
    end
    IsDone = false; 
    Step = 0;
    
    Min_SoC = 100.0;
    Max_Temp = -273.0;
    Cloud_Blocks = 0;
    Burned_MB = 0.0;
    FDIR_HW_Count = 0;
    FDIR_SW_Count = 0;
    Orbit_Profit = 0;
    
    % Radar trackers initialization
    Max_Target_Vis = 0.0;
    Max_GS_Vis = 0.0;
    
    while ~IsDone
        Step = Step + 1;
        
        Raw_Before = LoggedSignals.BufferRaw;
        Proc_Before = LoggedSignals.BufferProc;
        Profit_Before = LoggedSignals.CumulativeProfit;
        
        Obs_Cell = {Obs}; 
        Action_Cell = getAction(Agent, Obs_Cell); 
        Action = double(Action_Cell{1}); 
        
        Global_Count(round(Action)) = Global_Count(round(Action)) + 1;
        
        [NextObs, Reward, IsDone, LoggedSignals] = step_asrm(Action, LoggedSignals);
        
        Raw_After = LoggedSignals.BufferRaw;
        Proc_After = LoggedSignals.BufferProc;
        Orbit_Profit = Orbit_Profit + (LoggedSignals.CumulativeProfit - Profit_Before);
        
        % =========================================================
        % X-RAY DIAGNOSTICS & DATA FUNNEL (INTEGRATED & SAFE)
        % =========================================================
        
        % 1. GENERATION AND CLOUDS
        if Raw_After > Raw_Before
            Tot_Raw_Generated = Tot_Raw_Generated + (Raw_After - Raw_Before);
        elseif Action == 2 && Obs(3) == 1 && Obs(7) > 0.2
            Cloud_Blocks = Cloud_Blocks + 1;
        end
        
        % 2. EDGE AI COMPRESSION
        if Proc_After > Proc_Before && Action == 4
            Tot_Processed = Tot_Processed + (Proc_After - Proc_Before); 
        end
        
        % 3. DOWNLINK AND SAA DAMAGE
        if Proc_After < Proc_Before
            if Action == 3
                Tot_Downlinked = Tot_Downlinked + (Proc_Before - Proc_After);
            else
                Burned_MB = Burned_MB + (Proc_Before - Proc_After);
            end
        end
        if Action == 3 && Raw_After < Raw_Before
            Tot_Downlinked = Tot_Downlinked + (Raw_Before - Raw_After);
        end
        % =========================================================
        
        % HW Telemetry
        currSoC = LoggedSignals.State(1);
        if currSoC < Min_SoC, Min_SoC = currSoC; end
        
        currMaxTemp = max([LoggedSignals.State(2), LoggedSignals.State(5), LoggedSignals.State(6)]);
        if currMaxTemp > Max_Temp, Max_Temp = currMaxTemp; end
        
        if LoggedSignals.FDIR_Triggered == 2
            FDIR_HW_Count = FDIR_HW_Count + 1; 
        elseif LoggedSignals.FDIR_Triggered == 1
            FDIR_SW_Count = FDIR_SW_Count + 1; 
        end
        
        % High-Res Log
        if i <= 3
            HR_SoC(HR_Idx) = currSoC;
            HR_Temp(HR_Idx) = currMaxTemp;
            HR_Time(HR_Idx) = (HR_Idx * 10) / 60; % Minutes
            HR_Idx = HR_Idx + 1;
        end
        
        % Record if there was useful visibility during the orbit
        if NextObs(7) > Max_Target_Vis, Max_Target_Vis = NextObs(7); end
        if NextObs(8) > Max_GS_Vis, Max_GS_Vis = NextObs(8); end
        
        Obs = NextObs;
        
        if Step >= STEPS_PER_ORBIT
            IsDone = true; 
        end
        
        % --- CTO FIX: CONTINUITY PATCH (No Reset Amnesia) ---
        if IsDone
            % 1. Salvataggio Cicatrici Hardware
            Saved_SoH_Bat = LoggedSignals.SoH_Battery;
            Saved_SoH_Solar = LoggedSignals.SoH_Solar;
            Saved_SoH_Wheels = LoggedSignals.SoH_Wheels;
            
            % 2. Salvataggio Hard Disk e Orologio Dati
            Saved_Raw = LoggedSignals.BufferRaw;
            Saved_Proc = LoggedSignals.BufferProc;
            Saved_Age = LoggedSignals.AvgDataAge;
            
            % 3. Salvataggio Stato Termo-Elettrico 
            Saved_State = LoggedSignals.State; 
            
            % Eseguiamo il reset per ricalcolare l'astronomia e il meteo...
            [Obs, LoggedSignals] = reset_asrm();
            
            % ... e ora INIETTIAMO LA REALTÀ nel nuovo episodio
            LoggedSignals.SoH_Battery = Saved_SoH_Bat;
            LoggedSignals.SoH_Solar = Saved_SoH_Solar;
            LoggedSignals.SoH_Wheels = Saved_SoH_Wheels;
            
            LoggedSignals.BufferRaw = Saved_Raw;
            LoggedSignals.BufferProc = Saved_Proc;
            LoggedSignals.AvgDataAge = Saved_Age;
            
            % Ripristino continuità fisica: SoC (1), Temp Panels (2), Temp Bat (5), Temp CPU (6)
            LoggedSignals.State(1) = Saved_State(1); 
            LoggedSignals.State(2) = Saved_State(2); 
            LoggedSignals.State(5) = Saved_State(5); 
            LoggedSignals.State(6) = Saved_State(6); 
            
            % VETTORE OSSERVAZIONE: Aggiorniamo la "vista" dell'IA per il primo step
            Obs(1) = Saved_State(1) / 100.0; % SoC
            Obs(5) = Saved_Raw / LoggedSignals.MaxDataCapacity; % Raw
            Obs(6) = Saved_Proc / LoggedSignals.MaxDataCapacity; % Proc
            Obs(12) = max(0, 1.0 - (max(0, Saved_State(6) - 45.0) / 40.0)); % Thermal Eff
            Obs(19) = min(1.0, Saved_Age / 7800.0); % Data Age
            
            % === MOTORE STOCASTICO DI MORTE ===
            % 1. RADIAZIONI (SEL): MTBF ~4 anni (1 chance su 5500)
            %if rand() < (1.0 / 5500.0)
                %Sat_Alive = false; Sat_Death_Cause = "☢️ SEL LATCHUP"; Sat_Death_Orbit = i;
            % 2. USURA MECCANICA (Ruote Reazione): aumenta esponenzialmente (Weibull base)
            %elseif rand() < (i / 8000)^3 * 0.002
                %Sat_Alive = false; Sat_Death_Cause = "⚙️ RW FAILURE"; Sat_Death_Orbit = i;
            % 3. DECADIMENTO ORBITALE: Fine vita garantita
            if i >= Sat_Decay_Orbit
                Sat_Alive = false; Sat_Death_Cause = "🔥 ORBIT DECAY"; Sat_Death_Orbit = i;
            end
        end
    end
    
    DoD = 100.0 - Min_SoC;
    CumulativeProfit = CumulativeProfit + Orbit_Profit;
    Cumulative_Rev_History(i) = CumulativeProfit;
    
    Log_Rev(i) = Orbit_Profit;
    Log_DoD(i) = DoD;
    Log_Therm(i) = Max_Temp;
    Log_Cloud_Blocks(i) = Cloud_Blocks;
    Log_Burned_MB(i) = Burned_MB;
    Log_FDIR_HW(i) = FDIR_HW_Count;
    Log_FDIR_SW(i) = FDIR_SW_Count;
    Log_SoH_Bat(i) = LoggedSignals.SoH_Battery;
    Log_SoH_Solar(i) = LoggedSignals.SoH_Solar;
    
    % --- REALISTIC FINANCIAL DIAGNOSIS ---
    if Orbit_Profit >= 1500.0
        Status = "✅ OPTIMAL";
    elseif Orbit_Profit > 0
        Status = "⚠️ NOMINAL";
    else 
        if Min_SoC < 5.0
            Status = "💀 BLACKOUT"; 
        elseif Cloud_Blocks > 15
            Status = "☁️ STORM BLOCK"; 
        elseif Max_Target_Vis == 0.0
            Status = "🌊 OCEAN TRANSIT"; 
        else
            Status = "🤐 AGENT MUTE"; 
        end
    end
    
    fprintf('| #%04d | $%9.2f | %6.1f%% | %6.1f°C | %6d | %8.1f MB | %-15s |\n', ...
            i, Orbit_Profit, DoD, Max_Temp, Cloud_Blocks, Burned_MB, Status);
end
fprintf('==========================================================================================\n');

% --- 3. GLOBAL STATISTICAL REPORT ---
Total_Steps = N_ORBITS * STEPS_PER_ORBIT;
% --- CALCOLO STATISTICO SULLE ORBITE REALI (VITA NETTA) ---
if Sat_Alive
    Alive_Orbits = N_ORBITS;
else
    Alive_Orbits = Sat_Death_Orbit;
end

Mean_Revenue = CumulativeProfit / Alive_Orbits;
Std_Revenue = std(Log_Rev(1:Alive_Orbits));

% Ricalcoliamo anche i picchi ignorando le orbite "morte" (per estrema precisione)
Max_DoD_Real = max(Log_DoD(1:Alive_Orbits));
Max_Therm_Real = max(Log_Therm(1:Alive_Orbits));

fprintf('\n📊 GLOBAL MISSION REPORT (%d Orbits)\n', N_ORBITS);
fprintf('--------------------------------------------------\n');
fprintf('💀 SURVIVAL REPORT:\n');
if Sat_Alive
    fprintf('   🛰️ SAT 1 : 🟢 ALIVE (Survived %d Orbits)\n', N_ORBITS);
else
    fprintf('   🛰️ SAT 1 : %s at Orbit %d\n', Sat_Death_Cause, Sat_Death_Orbit);
end
fprintf('--------------------------------------------------\n');
fprintf('💰 TOTAL REVENUE    : $%.2f\n', CumulativeProfit);
fprintf('📈 ORBITAL AVERAGE  : $%.2f (σ = ±%.2f)\n', Mean_Revenue, Std_Revenue);
fprintf('📉 MAX DEPTH OF DIS : %.1f%%\n', Max_DoD_Real);
fprintf('🔥 THERMAL PEAK     : %.1f°C\n', Max_Therm_Real);
fprintf('--------------------------------------------------\n');
fprintf('☁️  CLOUD BLOCKS     : %d (Photos blinded by weather)\n', sum(Log_Cloud_Blocks));
fprintf('☢️  DATA BURNED (SAA): %.1f MB (Destroyed by radiation)\n', sum(Log_Burned_MB));
fprintf('🚨 HW EMERGENCIES   : %d (Zero is the industrial target)\n', sum(Log_FDIR_HW));
fprintf('🛡️ CFO INTERVENTIONS: %d (SW security blocks)\n', sum(Log_FDIR_SW));
fprintf('==========================================================================================\n');

% --- 4. INDUSTRIAL PLOTS ---
bgColor = [0.15 0.15 0.15]; 
axColor = [0.22 0.22 0.22]; 
txtColor = [0.90 0.90 0.90];

figure('Name', 'ASRM Flight Dashboard', 'Color', bgColor, 'Position', [50 50 1400 800]);

% PLOT 1: Flight Profile
ax1 = subplot(2, 2, 1);
set(ax1, 'Color', axColor, 'XColor', txtColor, 'YColor', txtColor, 'GridColor', txtColor);
hold on; grid on;
yyaxis left
plot(HR_Time, HR_SoC, 'LineWidth', 2, 'Color', [0.47 0.87 0.19]); 
ylabel('Battery SoC (%)', 'Color', txtColor);
ylim([0 105]);
set(gca, 'YColor', [0.47 0.87 0.19]);
yyaxis right
plot(HR_Time, HR_Temp, 'LineWidth', 1.5, 'Color', [1.00 0.40 0.40]); 
ylabel('Max Temp (°C)', 'Color', txtColor);
ylim([-20 90]);
set(gca, 'YColor', [1.00 0.40 0.40]);
title('Flight Profile (First 3 Orbits)', 'Color', txtColor);
xlabel('Time (Minutes)', 'Color', txtColor);
xlim([0 max(HR_Time)]);

% PLOT 2: Cumulative Revenue
ax2 = subplot(2, 2, 2);
set(ax2, 'Color', axColor, 'XColor', txtColor, 'YColor', txtColor, 'GridColor', txtColor);
plot(1:N_ORBITS, Cumulative_Rev_History, 'LineWidth', 3, 'Color', [1.00 0.84 0.00]); 
title('Cumulative Revenue Growth', 'Color', txtColor);
xlabel('Orbit Number', 'Color', txtColor);
ylabel('Total Revenue ($)', 'Color', txtColor);
grid on;

% PLOT 3: Duty Cycle
ax3 = subplot(2, 2, 3);
if sum(Global_Count) == 0, Global_Count(1) = 1; end 
Pcts = (Global_Count / sum(Global_Count)) * 100;
labels = {sprintf('Idle/Sun (%.1f%%)', Pcts(1)), ...
          sprintf('Imaging (%.1f%%)', Pcts(2)), ...
          sprintf('Downlink (%.1f%%)', Pcts(3)), ...
          sprintf('Edge AI (%.1f%%)', Pcts(4))};
p = pie(ax3, Global_Count);
t = findobj(p, 'Type', 'text'); delete(t);
legend(ax3, labels, 'Location', 'southoutside', 'NumColumns', 2, 'Color', bgColor, 'TextColor', txtColor);
title('Operational Duty Cycle', 'Color', txtColor);
colormap(ax3, [0.3 0.3 0.3; 0.0 0.6 0.8; 0.8 0.6 0.0; 0.6 0.2 0.8]);

% PLOT 4: Scatter Clouds vs Revenue
ax4 = subplot(2, 2, 4);
set(ax4, 'Color', axColor, 'XColor', txtColor, 'YColor', txtColor, 'GridColor', txtColor);
scatter(Log_Cloud_Blocks, Log_Rev, 40, [0.00 0.80 1.00], 'filled', 'MarkerFaceAlpha', 0.7, 'MarkerEdgeColor', 'w', 'LineWidth', 0.5);
title('Weather Impact (Clouds vs Revenue)', 'Color', txtColor);
xlabel('Cloud Blocks / Orbit', 'Color', txtColor);
ylabel('Revenue ($) / Orbit', 'Color', txtColor);
grid on;
sgtitle(sprintf('ASRM DEEP-SPACE CERTIFICATION (%d ORBITS)', N_ORBITS), 'Color', 'w', 'FontSize', 18, 'FontWeight', 'bold');

% =========================================================================
% FIGURE 2: LONG-TERM VIABILITY & BUSINESS FUNNEL
% =========================================================================
figure('Name', 'ASRM Long-Term Viability', 'Color', bgColor, 'Position', [100 100 1000 400]);

% PLOT 5: Hardware Degradation
ax5 = subplot(1, 2, 1);
set(ax5, 'Color', axColor, 'XColor', txtColor, 'YColor', txtColor, 'GridColor', txtColor);
hold on; grid on;
plot(1:N_ORBITS, Log_SoH_Bat, 'LineWidth', 2.5, 'Color', [0.87 0.19 0.47]); 
plot(1:N_ORBITS, Log_SoH_Solar, 'LineWidth', 2.5, 'Color', [1.00 0.84 0.00]); 
title('Hardware State of Health (Degradation)', 'Color', txtColor);
xlabel('Orbit Number', 'Color', txtColor);
ylabel('State of Health (%)', 'Color', txtColor);
Min_SoH_Val = min([min(Log_SoH_Bat), min(Log_SoH_Solar)]);
if Min_SoH_Val >= 99.999 
    ylim(ax5, [99.998 100.0]); 
elseif Min_SoH_Val <= 0
    ylim(ax5, [0 100.0]); 
else
    ylim(ax5, [Min_SoH_Val - (100 - Min_SoH_Val)*0.05, 100.0]); 
end
ax5.YAxis.TickLabelFormat = '%.4f';
legend(ax5, 'Battery SoH (Wöhler)', 'Solar Panels SoH (Radiation)', 'TextColor', txtColor, 'Location', 'southwest');

% PLOT 6: Data Value Funnel
ax6 = subplot(1, 2, 2);
Funnel_Data = [Tot_Raw_Generated/1000, Tot_Processed/1000, Tot_Downlinked/1000, sum(Log_Burned_MB)/1000];
b = bar(ax6, Funnel_Data, 'FaceColor', 'flat');
b.CData(1,:) = [0.4 0.4 0.4]; 
b.CData(2,:) = [0.6 0.2 0.8]; 
b.CData(3,:) = [0.0 0.8 1.0]; 
b.CData(4,:) = [1.0 0.2 0.2]; 
set(ax6, 'Color', axColor, 'XColor', txtColor, 'YColor', txtColor, 'GridColor', txtColor);
xtips = b.XEndPoints; ytips = b.YEndPoints;
labels_bar = string(round(b.YData, 2)) + " GB";
text(ax6, xtips, ytips, labels_bar, 'HorizontalAlignment', 'center', ...
    'VerticalAlignment', 'bottom', 'Color', 'w', 'FontSize', 11, 'FontWeight', 'bold');
title(ax6, 'Mission Data Funnel (Gigabytes)', 'Color', txtColor);
set(ax6, 'XTickLabel', {'Generated (Raw)', 'Compressed (Edge AI)', 'Downlinked (Sold)', 'Lost (SAA)'});
xtickangle(ax6, 25);
ylabel(ax6, 'Volume (GB)', 'Color', txtColor);
ylim(ax6, [0 max(Funnel_Data)*1.15 + 0.01]); 
grid(ax6, 'on');
sgtitle('STAKEHOLDER METRICS: HARDWARE LIFETIME & DATA ROI', 'Color', 'w', 'FontSize', 16, 'FontWeight', 'bold');