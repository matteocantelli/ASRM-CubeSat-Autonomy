% TRAIN_SATELLITE.m 
% =========================================================================
% CREAZIONE E ADDESTRAMENTO NUOVO AGENTE DRL 
% =========================================================================
clear function; clear; close all; clc;

% --- CONFIGURAZIONE OUTPUT ---
FinalName = 'Agent_satellite_1.mat'; 

% =========================================================================
% 1. INIZIALIZZAZIONE AMBIENTE 
% =========================================================================
disp('>>> 1. Inizializzazione Ambiente...');
% Specifica Osservazione: 19 input 
obsInfo = rlNumericSpec([19 1], 'Name', 'CEO_Dashboard'); 
% Specifica Azioni: 4 Macro-Modi 
actInfo = rlFiniteSetSpec([1 2 3 4], 'Name', 'Mission_Modes');

% Creazione Ambiente via Function Handles
env = rlFunctionEnv(obsInfo, actInfo, "step_asrm", @() reset_asrm());

% =========================================================================
% 2. DEFINIZIONE ARCHITETTURA NEURALE (DEEP FUNNEL)
% =========================================================================
disp('>>> 2. Costruzione Rete Neurale...');
network = [
    featureInputLayer(19, 'Name', 'StateInput', 'Normalization', 'none') 
    
    fullyConnectedLayer(512, 'Name', 'CriticFC1')   
    reluLayer('Name', 'CriticRelu1')
    
    fullyConnectedLayer(256, 'Name', 'CriticFC2')   
    reluLayer('Name', 'CriticRelu2')
    
    fullyConnectedLayer(128, 'Name', 'CriticFC3')   
    reluLayer('Name', 'CriticRelu3')
    
    fullyConnectedLayer(4, 'Name', 'Output')       
];
% Conversione in LayerGraph per MATLAB RL Toolbox
lgraph = layerGraph(network);

% =========================================================================
% 3. CONFIGURAZIONE AGENTE E IPERPARAMETRI
% =========================================================================
disp('>>> 3. Configurazione Agente rlDQNAgent...');

% --- A. OPZIONI RAPPRESENTAZIONE ---
LR_CRITIC = 1e-4; 
netOpts = rlRepresentationOptions(...
    'LearnRate', LR_CRITIC, ...
    'GradientThreshold', 1, ...
    'L2RegularizationFactor', 1e-4);

% Creazione della rappresentazione Q-Value
critic = rlQValueRepresentation(lgraph, obsInfo, actInfo, ...
    'Observation', {'StateInput'}, netOpts);

% --- B. OPZIONI AGENTE (DQN) ---
agentOpts = rlDQNAgentOptions();
agentOpts.UseDoubleDQN = true;              % Riduce la sovrastima dei Q-values
agentOpts.DiscountFactor = 0.995;           % Orizzonte temporale (Orbital)
agentOpts.ExperienceBufferLength = 5e5;     % Memoria (in step)
agentOpts.MiniBatchSize = 512;              % Stabilità del gradiente
agentOpts.TargetSmoothFactor = 1e-3;        % Aggiornamento della rete target
agentOpts.NumStepsToLookAhead = 64;

% --- C. ESPLORAZIONE  ---
agentOpts.EpsilonGreedyExploration.Epsilon = 1;      
agentOpts.EpsilonGreedyExploration.EpsilonMin = 0.01;  
agentOpts.EpsilonGreedyExploration.EpsilonDecay = 5e-7; 

% --- D. CREAZIONE AGENTE ---
agent = rlDQNAgent(critic, agentOpts);
disp('>>> SUCCESSO!');

% =========================================================================
% 4. CONFIGURAZIONE LOOP TRAINING
% =========================================================================
disp('>>> 4. Configurazione Loop Training...');

trainOpts = rlTrainingOptions(...
    'MaxEpisodes', 2600, ...            % Durata addestramento
    'MaxStepsPerEpisode', 2880, ...     % 2880 step = 8 ore simulate (dt=10s)
    'StopTrainingCriteria', "AverageReward", ...
    'StopTrainingValue', inf, ...       % All-in: train fino alla fine
    'ScoreAveragingWindow', 100, ...    % Media mobile per pulire il rumore
    'SaveAgentCriteria', "EpisodeReward", ...
    'SaveAgentValue', 15, ...           % Salva solo se produce profitto reale
    'Verbose', true, ...
    'Plots', "training-progress");

% =========================================================================
% 5. AVVIO TRAINING
% =========================================================================
disp('>>> START TRAINING FROM SCRATCH...');
trainingStats = train(agent, env, trainOpts);

% =========================================================================
% 6. SALVATAGGIO
% =========================================================================
disp('>>> Salvataggio Finale...');
save(FinalName, 'agent', 'trainOpts');
fprintf('AGENTE ADDESTRATO E SALVATO: %s\n', FinalName);