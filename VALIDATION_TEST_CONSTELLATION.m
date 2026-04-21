% PROJECT: AUTONOMOUS SATELLITE RESOURCE MANAGER (ASRM)
% =========================================================================
% ASRM MULTI-AGENT DEEP-SPACE CERTIFICATION SUITE (SWARM BROKER + SURVIVAL)
% =========================================================================
clear; close all; clc;

% --- 1. MISSION CONFIGURATION ---
TargetFile = 'Agent_satellite_final.mat'; % <-- INSERISCI IL TUO AGENTE OPTIMAL 
if ~exist(TargetFile, 'file'), error('❌ CRITICAL: Asset non trovato!'); end
load(TargetFile); 
if isfield(agent, 'agent') 
    Agent = agent.agent;
elseif exist('saved_agent', 'var')
    Agent = saved_agent;
else
    Agent = agent;
end

N_SATELLITES = 3;   % THE SWARM SIZE
N_ORBITS = 10000; 
STEPS_PER_ORBIT = 2880; 

% Fleet Log Allocation
Log_Rev_Swarm = zeros(N_ORBITS, 1);
Log_Cloud_Blocks_Swarm = zeros(N_ORBITS, 1); 
Global_Count_Swarm = zeros(4,1);

% Long-Term Memory Allocation (For Figure 2) - Tracking the whole fleet
Log_SoH_Bat = zeros(N_ORBITS, N_SATELLITES);
Log_SoH_Solar = zeros(N_ORBITS, N_SATELLITES);

% --- MONTE CARLO SURVIVAL ENGINE ---
Fleet_Alive = true(N_SATELLITES, 1);
Fleet_Death_Cause = strings(N_SATELLITES, 1);
Fleet_Death_Orbit = zeros(N_SATELLITES, 1);
rng(42); % Fissiamo il seme per riproducibilità

% Calcoliamo in anticipo il limite di decadimento orbitale (Media 5 anni = ~5475 orbite, std dev = 800)
Fleet_Decay_Orbit = round(6000 + randn(N_SATELLITES, 1) * 800); % Decadimento reale a 500km: ~5.5 anni

% Data Funnel Memory Allocation (Swarm Aggregated)
Tot_Raw_Generated = 0;
Tot_Processed = 0;
Tot_Downlinked = 0;
Tot_Burned_MB = 0;

CumulativeProfit_Fleet = zeros(N_SATELLITES, 1); % Tracker per i singoli satelliti

% INDIVIDUAL TRACKERS FOR FINAL REPORT
Tot_Burned_MB_Fleet = zeros(N_SATELLITES, 1);
Tot_Clouds_Fleet = zeros(N_SATELLITES, 1);
Abs_Max_Temp_Fleet = -273.0 * ones(N_SATELLITES, 1);
Log_Rev_Fleet = zeros(N_ORBITS, N_SATELLITES);

% High-Res Window for the last 3 orbits (Fleet Matrices)
HR_Window = 3 * STEPS_PER_ORBIT;
HR_SoC = zeros(HR_Window, N_SATELLITES);
HR_Temp = zeros(HR_Window, N_SATELLITES);
HR_Time = zeros(HR_Window, 1);

fprintf('\n=========================================================================================================================\n');
fprintf('  🛰️  ASRM SWARM CERTIFICATION & SURVIVAL - %d SATELLITES CONSTELLATION (%d Orbits)\n', N_SATELLITES, N_ORBITS);
fprintf('=========================================================================================================================\n');
fprintf('| %-5s | %-9s | %-9s | %-9s | %-12s | %-8s | %-8s | %-6s | %-8s | %-15s |\n', ...
        'ORBIT', 'SAT 1 ($)', 'SAT 2 ($)', 'SAT 3 ($)', 'SWARM REV($)', 'AVG DoD', 'MAX TEMP', 'CLOUDS', 'SAA_LOSS', 'SWARM DIAGNOSIS');
fprintf('|%s|\n', repmat('-', 1, 121));

CumulativeProfit_Swarm = 0;
Cumulative_Rev_History = zeros(N_ORBITS, 1);

% --- 2. THE GLOBAL MARKET (BROKER MEMORY) ---
[~, DummySig] = reset_asrm();
N_Targets = size(DummySig.Targets, 1);

% [ZERO-SHOT ISL UPDATE]: Rete DTN (Delay Tolerant Network)
Global_Target_Cooldowns = zeros(N_Targets, 1); 
Local_Target_Cooldowns = zeros(N_Targets, N_SATELLITES); 

% --- 3. FLEET INITIALIZATION ---
Fleet_Obs = cell(N_SATELLITES, 1);
Fleet_Signals = cell(N_SATELLITES, 1);

for k = 1:N_SATELLITES
    [Obs, Sig] = reset_asrm();
    % Orbit Phasing: 30 minutes spacing between each satellite
    Sig.curr_time = Sig.curr_time + ((k-1) * 30.0);
    [Lat_True, Lon_True, ~, R_ECI_True, V_ECI_True, ~, ~] = SGP4_REAL(Sig.SatRec, Sig.curr_time);
    Sig.EKF_State = [R_ECI_True; V_ECI_True];
    Sig.State(3) = Lat_True; 
    Sig.State(4) = Lon_True;
    Fleet_Obs{k} = Obs;
    Fleet_Signals{k} = Sig;
end

% --- 4. MISSION LOOP ---
HR_Idx = 1;

for i = 1:N_ORBITS
    IsDone = false; 
    Step = 0;
    
    Orbit_Profit_Swarm = 0;
    Orbit_Profit_Fleet = zeros(N_SATELLITES, 1); 
    Orbit_Clouds_Swarm = 0;
    Orbit_Burned_Swarm = 0.0;
    
    Min_SoC_Fleet = 100.0 * ones(N_SATELLITES, 1);
    Max_Temp_Fleet = -273.0 * ones(N_SATELLITES, 1);
    
    while ~IsDone
        Step = Step + 1;
        
        % 1. BROKER TIME UPDATE (Decay per entrambi i buffer)
        Global_Target_Cooldowns = max(0, Global_Target_Cooldowns - 10.0);
        Local_Target_Cooldowns = max(0, Local_Target_Cooldowns - 10.0);
        
        % 2. FLEET PARALLEL EXECUTION
        for k = 1:N_SATELLITES
            if ~Fleet_Alive(k)
                if i <= 3
                    HR_SoC(HR_Idx, k) = 0;   
                    HR_Temp(HR_Idx, k) = -20; 
                end
                continue; 
            end
            Sig = Fleet_Signals{k};
            
            Raw_Before = Sig.BufferRaw;
            Proc_Before = Sig.BufferProc;
            Profit_Before = Sig.CumulativeProfit;
            
            % --- A. OBSERVATION MASKING (Broker Intervention) ---
            % Il satellite usa la SUA memoria locale, non l'oracolo globale
            Sig.Targets(:, 4) = Local_Target_Cooldowns(:, k);
            [Lat_True, Lon_True, ~, ~, ~, ~, ~] = SGP4_REAL(Sig.SatRec, Sig.curr_time + (10.0/60.0));
            [ActiveVal, ~] = ScanTargets_Broker(Lat_True, Lon_True, Sig);
            Fleet_Obs{k}(16) = double(min(1.0, ActiveVal / 2500.0));
            
            % --- B. AGENT INFERENCE ---
            Obs_Cell = {Fleet_Obs{k}}; 
            Action_Cell = getAction(Agent, Obs_Cell); 
            Action = double(Action_Cell{1}); 
            
            Global_Count_Swarm(round(Action)) = Global_Count_Swarm(round(Action)) + 1;
            
            % --- C. PHYSICAL STEP ---
            [NextObs, Reward, Sat_IsDone, NextSig] = step_asrm(Action, Sig);
            
            % --- D. X-RAY DIAGNOSTICS & DATA FUNNEL ---
            Raw_After = NextSig.BufferRaw;
            Proc_After = NextSig.BufferProc;
            
            Sat_Step_Profit = (NextSig.CumulativeProfit - Profit_Before);
            Orbit_Profit_Fleet(k) = Orbit_Profit_Fleet(k) + Sat_Step_Profit; 
            Orbit_Profit_Swarm = Orbit_Profit_Swarm + Sat_Step_Profit;       
            
            if Raw_After > Raw_Before
                Tot_Raw_Generated = Tot_Raw_Generated + (Raw_After - Raw_Before);
                
                % LOCAL LOCK: Il satellite blocca il target solo per se stesso
                if Action == 2 && Fleet_Obs{k}(13) > 0.8 && NextObs(16) > 0
                    MinD = 9999; Acquired_Idx = 0;
                    for t = 1:N_Targets
                        if Local_Target_Cooldowns(t, k) == 0
                            d = GetDist_Broker(NextSig.State(3), NextSig.State(4), NextSig.Targets(t,1:2), NextSig.R_Earth);
                            if d < NextSig.AccessRadius && d < MinD
                                MinD = d; Acquired_Idx = t;
                            end
                        end
                    end
                    if Acquired_Idx > 0
                        Local_Target_Cooldowns(Acquired_Idx, k) = 5400.0; % 90 mins lock LOCALE
                    end
                end
                
            elseif Action == 2 && Fleet_Obs{k}(3) == 1 && Fleet_Obs{k}(7) > 0.2
                Orbit_Clouds_Swarm = Orbit_Clouds_Swarm + 1;
                Tot_Clouds_Fleet(k) = Tot_Clouds_Fleet(k) + 1;
            end
            
            if Proc_After > Proc_Before && Action == 4
                Tot_Processed = Tot_Processed + (Proc_After - Proc_Before); 
            end
            
            if Proc_After < Proc_Before
                if Action == 3
                    Tot_Downlinked = Tot_Downlinked + (Proc_Before - Proc_After);
                else
                    Burned_Diff = (Proc_Before - Proc_After);
                    Orbit_Burned_Swarm = Orbit_Burned_Swarm + Burned_Diff;
                    Tot_Burned_MB = Tot_Burned_MB + Burned_Diff;
                    Tot_Burned_MB_Fleet(k) = Tot_Burned_MB_Fleet(k) + Burned_Diff;
                end
            end
            if Action == 3 && Raw_After < Raw_Before
                Tot_Downlinked = Tot_Downlinked + (Raw_Before - Raw_After);
            end
            
            % --- DTN NETWORK SYNC (ZERO-SHOT ROBUSTNESS) ---
            % Se il satellite è sopra una stazione di terra (Obs 8), si sincronizza col broker globale
            if NextObs(8) > 0 
                % Carica le sue scoperte locali nel network globale
                Global_Target_Cooldowns = max(Global_Target_Cooldowns, Local_Target_Cooldowns(:, k));
                % Scarica lo stato globale aggiornato nella sua memoria
                Local_Target_Cooldowns(:, k) = Global_Target_Cooldowns;
            end
            
            % --- E. HW TELEMETRY ---
            currSoC = NextSig.State(1);
            if currSoC < Min_SoC_Fleet(k), Min_SoC_Fleet(k) = currSoC; end
            
            currMaxTemp = max([NextSig.State(2), NextSig.State(5), NextSig.State(6)]);
            if currMaxTemp > Max_Temp_Fleet(k), Max_Temp_Fleet(k) = currMaxTemp; end
            if currMaxTemp > Abs_Max_Temp_Fleet(k), Abs_Max_Temp_Fleet(k) = currMaxTemp; end
            
            if i <= 3
                HR_SoC(HR_Idx, k) = currSoC;
                HR_Temp(HR_Idx, k) = currMaxTemp;
            end
            
            % --- F. STATE UPDATE ---
            Fleet_Obs{k} = NextObs;
            Fleet_Signals{k} = NextSig;
            
            % --- CTO FIX: CONTINUITY PATCH (No Reset Amnesia) ---
            if Sat_IsDone
                Saved_SoH_Bat = Fleet_Signals{k}.SoH_Battery;
                Saved_SoH_Solar = Fleet_Signals{k}.SoH_Solar;
                Saved_SoH_Wheels = Fleet_Signals{k}.SoH_Wheels;
                
                Saved_Raw = Fleet_Signals{k}.BufferRaw;
                Saved_Proc = Fleet_Signals{k}.BufferProc;
                Saved_Age = Fleet_Signals{k}.AvgDataAge;
                Saved_State = Fleet_Signals{k}.State; 
                
                [Fleet_Obs{k}, Fleet_Signals{k}] = reset_asrm();
                
                Fleet_Signals{k}.SoH_Battery = Saved_SoH_Bat;
                Fleet_Signals{k}.SoH_Solar = Saved_SoH_Solar;
                Fleet_Signals{k}.SoH_Wheels = Saved_SoH_Wheels;
                
                Fleet_Signals{k}.BufferRaw = Saved_Raw;
                Fleet_Signals{k}.BufferProc = Saved_Proc;
                Fleet_Signals{k}.AvgDataAge = Saved_Age;
                
                Fleet_Signals{k}.State(1) = Saved_State(1); 
                Fleet_Signals{k}.State(2) = Saved_State(2); 
                Fleet_Signals{k}.State(5) = Saved_State(5); 
                Fleet_Signals{k}.State(6) = Saved_State(6); 
                
                Fleet_Obs{k}(1) = Saved_State(1) / 100.0; 
                Fleet_Obs{k}(5) = Saved_Raw / Fleet_Signals{k}.MaxDataCapacity; 
                Fleet_Obs{k}(6) = Saved_Proc / Fleet_Signals{k}.MaxDataCapacity; 
                Fleet_Obs{k}(12) = max(0, 1.0 - (max(0, Saved_State(6) - 45.0) / 40.0)); 
                Fleet_Obs{k}(19) = min(1.0, Saved_Age / 7800.0); 
                
                Fleet_Signals{k}.curr_time = Fleet_Signals{k}.curr_time + ((k-1) * 30.0);
                
                if i >= Fleet_Decay_Orbit(k)
                    Fleet_Alive(k) = false; Fleet_Death_Cause(k) = "🔥 ORBIT DECAY"; Fleet_Death_Orbit(k) = i;
                end
            end
        end
        
        if i <= 3
            HR_Time(HR_Idx) = (HR_Idx * 10) / 60;
            HR_Idx = HR_Idx + 1;
        end
        
        if Step >= STEPS_PER_ORBIT, IsDone = true; end
    end
    
    Alive_Sats = Min_SoC_Fleet(Fleet_Alive);
    if isempty(Alive_Sats)
        Avg_DoD_Swarm = 0;
        Peak_Temp_Swarm = 0;
    else
        Avg_DoD_Swarm = mean(100.0 - Alive_Sats);
        Peak_Temp_Swarm = max(Max_Temp_Fleet(Fleet_Alive));
    end
    
    CumulativeProfit_Swarm = CumulativeProfit_Swarm + Orbit_Profit_Swarm;
    CumulativeProfit_Fleet = CumulativeProfit_Fleet + Orbit_Profit_Fleet; 
    Cumulative_Rev_History(i) = CumulativeProfit_Swarm;
    
    Log_Rev_Swarm(i) = Orbit_Profit_Swarm;
    Log_Cloud_Blocks_Swarm(i) = Orbit_Clouds_Swarm;
    Log_Rev_Fleet(i, :) = Orbit_Profit_Fleet';
    
    for k = 1:N_SATELLITES
        if Fleet_Alive(k)
            Log_SoH_Bat(i, k) = Fleet_Signals{k}.SoH_Battery;
            Log_SoH_Solar(i, k) = Fleet_Signals{k}.SoH_Solar;
        else
            Log_SoH_Bat(i, k) = 0;
            Log_SoH_Solar(i, k) = 0;
        end
    end
    
    Alive_Count = sum(Fleet_Alive);
    if Alive_Count == 0
        Status = "🪦 FLEET DESTROYED";
    elseif Alive_Count < N_SATELLITES
        Status = sprintf("⚠️ %d/3 ALIVE", Alive_Count);
    elseif Orbit_Profit_Swarm >= (1500.0 * Alive_Count * 0.8) 
        Status = "✅ SWARM OPTIMAL";
    elseif Orbit_Profit_Swarm > 0
        Status = "⚠️ SWARM NOMINAL";
    else 
        if mean(Alive_Sats) < 5.0
            Status = "💀 SWARM BLACKOUT"; 
        else
            Status = "🌊 GLOBAL TRANSIT"; 
        end
    end
    
    fprintf('| #%04d | %9.2f | %9.2f | %9.2f | $%10.2f | %8.1f%% | %7.1f°C | %6d | %6.1f MB | %-15s |\n', ...
            i, Orbit_Profit_Fleet(1), Orbit_Profit_Fleet(2), Orbit_Profit_Fleet(3), ...
            Orbit_Profit_Swarm, Avg_DoD_Swarm, Peak_Temp_Swarm, Orbit_Clouds_Swarm, Orbit_Burned_Swarm, Status);
end
fprintf('=========================================================================================================================\n');

% --- 5. GLOBAL STATISTICAL REPORT ---
% Calcolo delle orbite effettivamente percorse dalla costellazione
Total_Alive_Orbits = 0;
for k = 1:N_SATELLITES
    if Fleet_Alive(k)
        Total_Alive_Orbits = Total_Alive_Orbits + N_ORBITS;
    else
        Total_Alive_Orbits = Total_Alive_Orbits + Fleet_Death_Orbit(k);
    end
end

% Media Swarm basata sul tempo di volo cumulativo reale
Mean_Revenue = CumulativeProfit_Swarm / Total_Alive_Orbits;

% Deviazione standard calcolata solo fino all'orbita di vita massima dello sciame
% Sicurezza: se qualcuno è ancora vivo, lo sciame ha vissuto fino a N_ORBITS
if any(Fleet_Alive)
    Max_Swarm_Orbit = N_ORBITS;
else
    Max_Swarm_Orbit = max(Fleet_Death_Orbit);
end
Std_Revenue = std(Log_Rev_Swarm(1:Max_Swarm_Orbit));

fprintf('\n📊 GLOBAL CONSTELLATION REPORT (%d Orbits, %d Satellites)\n', N_ORBITS, N_SATELLITES);
fprintf('--------------------------------------------------\n');
fprintf('💀 FLEET SURVIVAL REPORT & INDIVIDUAL ROI:\n');
for k = 1:N_SATELLITES
    if Fleet_Alive(k)
        fprintf('   🛰️ SAT %d : 🟢 ALIVE (Survived %d Orbits) | Final Revenue: $%.2f\n', k, N_ORBITS, CumulativeProfit_Fleet(k));
    else
        fprintf('   🛰️ SAT %d : 🪦 DEAD (%s at Orbit %d) | Lifetime Revenue: $%.2f\n', k, Fleet_Death_Cause(k), Fleet_Death_Orbit(k), CumulativeProfit_Fleet(k));
    end
end
fprintf('--------------------------------------------------\n');
for k = 1:N_SATELLITES
    Alive_Orbits = max(1, Fleet_Death_Orbit(k)); 
    if Fleet_Alive(k), Alive_Orbits = N_ORBITS; end
    Sat_Mean_Rev = mean(Log_Rev_Fleet(1:Alive_Orbits, k));
    Sat_Std_Rev = std(Log_Rev_Fleet(1:Alive_Orbits, k));
    
    fprintf('🛰️ SAT %d DETAILED REPORT:\n', k);
    fprintf('   💰 REVENUE      : $%.2f\n', CumulativeProfit_Fleet(k));
    fprintf('   📈 AVG PER ORBIT: $%.2f (σ = ±%.2f)\n', Sat_Mean_Rev, Sat_Std_Rev);
    fprintf('   🔥 THERMAL PEAK : %.1f°C\n', Abs_Max_Temp_Fleet(k));
    fprintf('   ☁️  CLOUD BLOCKS : %d\n', Tot_Clouds_Fleet(k));
    fprintf('   ☢️  SAA BURNED   : %.1f MB\n', Tot_Burned_MB_Fleet(k));
    fprintf('   - - - - - - - - - - - - - - - - - - - - - - - -\n');
end

fprintf('🌍 SWARM GLOBAL METRICS:\n');
fprintf('   💰 TOTAL REVENUE: $%.2f\n', CumulativeProfit_Swarm);
fprintf('   📈 AVG PER ORBIT: $%.2f (σ = ±%.2f)\n', Mean_Revenue, Std_Revenue);
fprintf('   🔥 MAX THERMAL  : %.1f°C\n', max(Abs_Max_Temp_Fleet));
fprintf('   ☁️  TOTAL CLOUDS : %d\n', sum(Log_Cloud_Blocks_Swarm));
fprintf('   ☢️  TOTAL BURNED : %.1f MB\n', Tot_Burned_MB);
fprintf('==========================================================================================\n');

bgColor = [0.15 0.15 0.15]; 
axColor = [0.22 0.22 0.22]; 
txtColor = [0.90 0.90 0.90];

figure('Name', 'ASRM Swarm Flight Dashboard', 'Color', bgColor, 'Position', [50 50 1400 800]);

% PLOT 1: Flight Profile (Swarm Matrices)
ax1 = subplot(2, 2, 1);
set(ax1, 'Color', axColor, 'XColor', txtColor, 'YColor', txtColor, 'GridColor', txtColor);
hold on; grid on;
yyaxis left
plot(HR_Time(1:HR_Idx-1), HR_SoC(1:HR_Idx-1, :), 'LineWidth', 1.5); 
ylabel('Battery SoC (%)', 'Color', txtColor);
ylim([0 105]);
set(gca, 'YColor', [0.47 0.87 0.19]);
yyaxis right
plot(HR_Time(1:HR_Idx-1), HR_Temp(1:HR_Idx-1, :), 'LineWidth', 1.0, 'LineStyle', '--'); 
ylabel('Max Temp (°C)', 'Color', txtColor);
ylim([-20 90]);
set(gca, 'YColor', [1.00 0.40 0.40]);
title(sprintf('Swarm Flight Profile (First 3 Orbits - %d Sats)', N_SATELLITES), 'Color', txtColor);
xlabel('Time (Minutes)', 'Color', txtColor);
xlim([0 max(HR_Time(1:HR_Idx-1))]);

% PLOT 2: Cumulative Revenue (Swarm)
ax2 = subplot(2, 2, 2);
set(ax2, 'Color', axColor, 'XColor', txtColor, 'YColor', txtColor, 'GridColor', txtColor);
plot(1:N_ORBITS, Cumulative_Rev_History, 'LineWidth', 3, 'Color', [1.00 0.84 0.00]); 
title('Swarm Cumulative Revenue Growth', 'Color', txtColor);
xlabel('Orbit Number', 'Color', txtColor);
ylabel('Total Revenue ($)', 'Color', txtColor);
grid on;

% PLOT 3: Duty Cycle (Swarm Aggregated)
ax3 = subplot(2, 2, 3);
if sum(Global_Count_Swarm) == 0, Global_Count_Swarm(1) = 1; end 
Pcts = (Global_Count_Swarm / sum(Global_Count_Swarm)) * 100;
labels = {sprintf('Idle/Sun (%.1f%%)', Pcts(1)), ...
          sprintf('Imaging (%.1f%%)', Pcts(2)), ...
          sprintf('Downlink (%.1f%%)', Pcts(3)), ...
          sprintf('Edge AI (%.1f%%)', Pcts(4))};
p = pie(ax3, Global_Count_Swarm);
t = findobj(p, 'Type', 'text'); delete(t);
legend(ax3, labels, 'Location', 'southoutside', 'NumColumns', 2, 'Color', bgColor, 'TextColor', txtColor);
title('Swarm Operational Duty Cycle', 'Color', txtColor);
colormap(ax3, [0.3 0.3 0.3; 0.0 0.6 0.8; 0.8 0.6 0.0; 0.6 0.2 0.8]);

% PLOT 4: Scatter Clouds vs Swarm Revenue
ax4 = subplot(2, 2, 4);
set(ax4, 'Color', axColor, 'XColor', txtColor, 'YColor', txtColor, 'GridColor', txtColor);
scatter(Log_Cloud_Blocks_Swarm, Log_Rev_Swarm, 40, [0.00 0.80 1.00], 'filled', 'MarkerFaceAlpha', 0.7, 'MarkerEdgeColor', 'w', 'LineWidth', 0.5);
title('Global Weather Impact (Clouds vs Swarm Revenue)', 'Color', txtColor);
xlabel('Global Cloud Blocks / Orbit', 'Color', txtColor);
ylabel('Swarm Revenue ($) / Orbit', 'Color', txtColor);
grid on;
sgtitle(sprintf('ASRM SWARM CERTIFICATION (%d ORBITS, %d SATS)', N_ORBITS, N_SATELLITES), 'Color', 'w', 'FontSize', 18, 'FontWeight', 'bold');

% =========================================================================
% FIGURE 2: SWARM LONG-TERM VIABILITY & BUSINESS FUNNEL
% =========================================================================
figure('Name', 'ASRM Swarm Long-Term Viability', 'Color', bgColor, 'Position', [100 100 1000 400]);

% PLOT 5: Hardware Degradation 
ax5 = subplot(1, 2, 1);
set(ax5, 'Color', axColor, 'XColor', txtColor, 'YColor', txtColor, 'GridColor', txtColor);
hold on; grid on;
for k = 1:N_SATELLITES
    plot(1:N_ORBITS, Log_SoH_Solar(:, k), 'LineWidth', 1.5, 'LineStyle', '--'); 
end
title('Swarm Degradation (Solar Panels)', 'Color', txtColor);
xlabel('Orbit Number', 'Color', txtColor);
ylabel('State of Health (%)', 'Color', txtColor);
ylim(ax5, [0 100.0]); 

% PLOT 6: Swarm Data Value Funnel
ax6 = subplot(1, 2, 2);
Funnel_Data = [Tot_Raw_Generated/1000, Tot_Processed/1000, Tot_Downlinked/1000, Tot_Burned_MB/1000];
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
title(ax6, 'Swarm Data Funnel (Gigabytes)', 'Color', txtColor);
set(ax6, 'XTickLabel', {'Generated', 'Compressed', 'Downlinked', 'Lost (SAA)'});
xtickangle(ax6, 25);
ylabel(ax6, 'Volume (GB)', 'Color', txtColor);
ylim(ax6, [0 max(Funnel_Data)*1.15 + 0.01]); 
grid(ax6, 'on');
sgtitle('SWARM METRICS: SURVIVAL RATE & DATA ROI', 'Color', 'w', 'FontSize', 16, 'FontWeight', 'bold');

% --- HELPER FUNCTIONS FOR BROKER SCRIPT ---
function [Val, Idx] = ScanTargets_Broker(Lat, Lon, LoggedSignals)
    Val = 0; Idx = 0;
    Cloud_Threshold = 0.6;
    Time_Factor = LoggedSignals.curr_time / 500.0; 
    for i = 1:size(LoggedSignals.Targets, 1)
        if LoggedSignals.Targets(i,4) > 0, continue; end % MASKED BY LOCAL/GLOBAL BROKER
        d = GetDist_Broker(Lat, Lon, LoggedSignals.Targets(i,1:2), LoggedSignals.R_Earth);
        if d < LoggedSignals.AccessRadius
            Target_Lat = LoggedSignals.Targets(i,1);
            Cloud_Seed = sin(Target_Lat * 12.34) + cos(Time_Factor);
            Cloud_Cover = (sin(Cloud_Seed * 2.0) + 1) / 2; 
            if Cloud_Cover <= Cloud_Threshold
                if LoggedSignals.Targets(i,3) > Val
                    Val = LoggedSignals.Targets(i,3); 
                    Idx = i;
                end
            end
        end
    end
end

function d = GetDist_Broker(lat1, lon1, p2, R)
    dlat = deg2rad(p2(1)-lat1); dlon = deg2rad(p2(2)-lon1); 
    a = sin(dlat/2)^2 + cos(deg2rad(lat1)) * cos(deg2rad(p2(1))) * sin(dlon/2)^2;
    d = R * 2 * atan2(sqrt(a), sqrt(1-a)); 
end