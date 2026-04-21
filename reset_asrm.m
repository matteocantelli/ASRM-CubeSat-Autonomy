function [InitialObservation, LoggedSignals] = reset_asrm()
% RESET_ASRM
% =========================================================================

    % =========================================================================
    % 1. ORBITAL MECHANICS (SGP4/SDP4 ENGINE) - [REALISTICO]
    % =========================================================================
    % TLE di un satellite reale in orbita eliosincrona (NOAA-20)
    tle_line1 = '1 43013U 17073A   26015.50000000  .00000023  00000-0  25000-4 0  9993';
    tle_line2 = '2 43013  98.7150 120.0000 0001200  85.0000 275.0000 14.19550000430001';
    
    LoggedSignals.SatRec = IMPORT_TLE_PRO(tle_line1, tle_line2);
    
    % =========================================================================
    % DOMAIN RANDOMIZATION (ORBITAL & TIME SHIFT)
    % =========================================================================
    % Salto temporale casuale fino a ~3.4 giorni (5000 minuti) nel futuro.
    % VITALE: Sfasa il Vettore Solare, il GMST e il Cloud Seed ad ogni episodio
    % per forzare l'IA a generalizzare e prevenire l'overfitting tattico.
    LoggedSignals.curr_time = rand() * 5000.0;

    % Costanti WGS84
    LoggedSignals.R_Earth = 6378.137;       
    LoggedSignals.Mu = 398600.4418;  

    % =========================================================================
    % 2. SATELLITE CONFIGURATION - (CUBESAT 6U)
    % =========================================================================    
  
    % Datasheet reference: NanoAvionics M6P (Heavy Config)
    LoggedSignals.SatMass = 8.0;            % kg 
    LoggedSignals.DragArea = 0.06;          % m^2 
            
    % FISICA NEWTONIANA (Medium Inertia)
    % Il compromesso standard per l'industria EO (Earth Observation).
    LoggedSignals.SatInertia = 0.12;        % kg*m^2
            
    % Attuatori (Standard Industrial)
    % Ref: Blue Canyon Technologies XACT
    LoggedSignals.Max_Slew_Rate = 3.0;      % deg/s 
            
    % POWER (Standard)
    LoggedSignals.Slew_Power_W = 0.5;       % W
    LoggedSignals.SolarGen_Max = 45.0;           
    
    % Parametri Comuni Elettrici & Termici
    LoggedSignals.V_Nom = 7.4;      
    LoggedSignals.V_Max = 8.4;      
    LoggedSignals.V_Min = 6.0;      
    LoggedSignals.Bat_Capacity_Ah = 10.4; 
    LoggedSignals.MaxBatteryCapacity = LoggedSignals.Bat_Capacity_Ah * LoggedSignals.V_Nom; 
    
    LoggedSignals.MPPT_Eff = 0.92;      
    LoggedSignals.R_int_Base = 0.150;
    LoggedSignals.Cd = 2.2;
                              
    % =========================================================================
    % POWER BUDGET 
    % =========================================================================
    % Reference Platform: 6U "Bus Class" (e.g., NanoAvionics M6P / GomSpace)
    % Voltage Domain: 7.4V - 8.4V (2S Battery Topology)
    
    % 1. BUS BASELINE (Always On)
    % OBC (0.5W) + EPS Quiescent (0.2W) + ADCS Sensors/Idle Wheels (1.8W) + Rx (0.5W)
    % Datasheet Ref: GomSpace NanoMind + NanoTorque
    LoggedSignals.Cons_Idle = 3.0;        % [W] 
    
    % 2. PAYLOAD ACQUISITION (Multispectral Imager)
    % Sensor Readout + FPGA Interface + High Speed Logging
    % Datasheet Ref: Simera Sense or Dragonfly
    LoggedSignals.Cons_Acq_Base = 7.5;    % [W] 
   
    % 3. COMMUNICATIONS (X-Band Downlink)
    LoggedSignals.Cons_Tx = 8.0;         % [W] (ESA Optimized X-Band)
    
    % 4. STANDARD PROCESSING (OBC File Handling)
    % Spostamento dati da RAM a Flash non-volatile (I/O intensivo)
    
    % 5. THERMAL CONTROL (Heaters)
    % Attivi solo in Eclissi o se T < 5°C. Resistenza tipica batteria: 10-20 Ohm.
    % Picco massimo assorbito dai riscaldatori.
    
    % Hardware Intel Movidius VPU (High efficiency Edge AI)
    LoggedSignals.AI_Power_W = 2.5;      % [W] 

    % AI & EDGE COMPUTING SPECS (ESA PHI-SAT-1 MODE) ---
    % Performance Metrics (Questi restano invariati, definiscono il "Guadagno")
    LoggedSignals.AI_Compression = 0.25;  % 4:1 Ratio (100MB -> 25MB)
    LoggedSignals.AI_Value_Mult = 10;    % INSIGHTS-AS-A-SERVICE: Il dato vale 10 volte di più
    LoggedSignals.Proc_Rate_AI = 15.0;    % [MB/s]

    % --- SURVIVAL MECHANICS (Degradazione Hardware) ---
    LoggedSignals.SoH_Wheels  = 100.0; % Salute Ruote (Jitter iniziale nullo)
    LoggedSignals.SoH_Battery = 100.0; % Salute Chimica Batteria
    LoggedSignals.SoH_Solar   = 100.0; % Efficienza Pannelli (Aging)
    
    % Parametri di Fragilità
    LoggedSignals.Degradation_Solar_Rate = 6.3e-8;    % Perdita % per secondo (10% in 5 anni)
    LoggedSignals.Degradation_Wheel_Stress = 0.05;    % Danno % per Nm di coppia applicata

    % =========================================================================
    % 3. ADCS (ATTITUDE DETERMINATION & CONTROL) 
    % =========================================================================  
    
    % --- A. PARAMETRI DINAMICI BASE ---
    LoggedSignals.SRP_P_Solar = 4.56e-6;        
    LoggedSignals.SRP_Cr = 1.5;                 
    LoggedSignals.SRP_Offset = 0.03;
    
    % --- B. ATTUATORI REALI: RUOTE DI REAZIONE (RW) ---
    % Reference: Blue Canyon Technologies XACT-50 class
    LoggedSignals.Max_Torque = 0.015;        % [Nm] Coppia massima (15 mNm) 
    LoggedSignals.RW_Inertia = 8.0e-5;       % [kg*m^2] Inerzia del volano
    LoggedSignals.RW_MaxRPM  = 3581;         % [RPM] → produce RW_MaxMomentum = 0.030 Nms

    % Calcolo Momento Massimo (Saturazione Fisica)
    Max_RadS = LoggedSignals.RW_MaxRPM * (2*pi/60);
    % Risultato: ~0.0314 Nms (Perfettamente in linea con i 0.030 Nms del tuo CV) 
    LoggedSignals.RW_MaxMomentum = LoggedSignals.RW_Inertia * Max_RadS;

    % --- C. ATTUATORI REALI: MAGNETORQUERS (MTQ) ---
    % Bobine magnetiche per scaricare il momento (Desaturazione).
    % Interagiscono con il campo magnetico terrestre (B-Field).
    LoggedSignals.MTQ_Max_Dipole = 0.2;  % Am^2 (Dipolo massimo generabile)   

    % --- D. SENSORI: STAR TRACKER NOISE ️ ---
    % Il satellite non sa mai ESATTAMENTE dove sta guardando.
    LoggedSignals.StarTracker_Noise = 0.05; % Gradi (Errore stocastico 3-sigma)
    
    % =========================================================================
    % 4. PAYLOAD & MARKET LOGIC 
    % =========================================================================
    LoggedSignals.MaxDataCapacity = 16000;      % MB (16 GB — realistico per 6U)
    LoggedSignals.DataGenRate = 10.0;           % MB/s (realistico pushbroom 6U)
    
    % --- TARGET STRATEGICI ---
    LoggedSignals.Targets = [
        % [Lat, Lon, ValoreBase($), Flag]
        
        % --- FASCIA 1: VIP ---
        30.5800,  32.2700, 250, 0;   % Canale di Suez (Egitto) - CRITICO
        %19.1000,   7.8000, 250, 0;   % Miniera Uranio (Niger) - ENERGIA
        
        % --- FASCIA 2: STRATEGICI ---
        %32.8800,  13.1900, 200, 0;   % Porto di Tripoli (Libia)
        -8.8300,  13.2300, 180, 0;    % Offshore Angola (Oil)
        %54.5000,   6.5000, 150, 0;   % Eolico Mare del Nord (Sostituisce Berlino per lat)

        % --- FASCIA 3: FILLER EST  ---
        %-18.7600, 46.8600,  90, 0;   % Madagascar (Agricoltura)
        %12.5000,  45.0000, 100, 0;   % Golfo di Aden (Shipping)
        %40.0000,  50.0000, 110, 0;   % Mar Caspio (Oil & Gas)
        
        % --- FASCIA 4: FILLER OVEST  ---
        %15.0000, -23.0000,  80, 0;   % Capo Verde (Meteo)
        %-5.0000, -35.0000,  90, 0;   % Costa Brasile (Ambiente)
        %38.0000,  -9.0000, 100, 0;   % Portogallo/Atlantico (Navale)
        
        % --- FASCIA 5: ASIA PACIFIC (Per evitare il vuoto su RAAN orientali) ---
        1.3500,  103.8200, 240, 0;    % Stretto di Malacca (Singapore) - CRITICO
        %24.0000, 121.0000, 210, 0;   % Stretto di Taiwan (Semconduttori/Monitoraggio)
        35.6700, 139.7500, 180, 0;    % Tokyo Bay (Urban density)
        %-20.3000, 118.6000, 160, 0;  % Port Hedland, Australia (Export Ferro)

        % --- FASCIA 6: AMERICHE (Per evitare il vuoto su RAAN occidentali) ---
        8.9500,  -79.5500, 250, 0;    % Canale di Panama - CRITICO
        %29.0000, -90.0000, 190, 0;   % Golfo del Messico (Oil Platforms)
        %37.7700, -122.4100, 200, 0;  % Silicon Valley (Data/Optical)
        %-51.7000, -59.5000, 140, 0;  % Isole Falkland (Pesca/Strategico Sud)
        
        % --- FASCIA 7: POLAR GATES (Visibili quasi a ogni orbita polare) ---
        64.1400, -21.9300, 130, 0;    % Reykjavik, Islanda (Server Farm/Geotermico)
        -62.2000, -58.9600, 120, 0;   % Penisola Antartica (Scientifico)
    ];

        % --- COSTI OPERATIVI ---
    LoggedSignals.CostPerMB_GS = 0.5;   % Costo variabile (Keep)

    % STATO CONNESSIONE
    % 0 = Canale Chiuso, 1 = Canale Aperto (Tassa già pagata per questo passaggio)
    LoggedSignals.ConnectionActive = 0; 
    LoggedSignals.GS_LockOn_Timer = NaN;  % timer handshake (NaN = non inizializzato)
    
    % --- LOGICA DI MERCATO DINAMICO ---
    Market_Scenario = rand();
    % Scegli il target hotspot (valido per tutti gli scenari)
    Hotspot_Idx = randi(size(LoggedSignals.Targets, 1));

    if Market_Scenario > 0.90
        Base_Price = 15.0;
        Volatility = 5.0;
        Priority_Multiplier = 50.0;
        LoggedSignals.BookingFee = 250;
    elseif Market_Scenario > 0.60
        Base_Price = 8.0;
        Volatility = 2.5;
        Priority_Multiplier = 20.0;
        LoggedSignals.BookingFee = 150;
    else
        Base_Price = 3.0;
        Volatility = 1.0;
        Priority_Multiplier = 10.0;
        LoggedSignals.BookingFee = 50;
    end
    
    % Prezzo per MB valido per tutta questa orbita
    LoggedSignals.PricePerMB = Base_Price + (rand() * Volatility);
   
    % --- APPLICAZIONE HOTSPOT (Priority Tasking) ---
    % C'è una possibilità che in questa orbita non ci siano emergenze VIP
    if rand() > 0.30 
        LoggedSignals.Targets(Hotspot_Idx, 3) = LoggedSignals.Targets(Hotspot_Idx, 3) * Priority_Multiplier;
    end
    
    % Ground Stations
    LoggedSignals.GroundStations = [
        78.2200,  15.4000, 0, 45.00;  % Svalbard
        40.6490,  16.7040, 0, 15.00;  % Matera
        37.9330, -75.4700, 0, 10.00;  % Wallops
    ];
    
    LoggedSignals.AccessRadius = 2500;
    LoggedSignals.GSRadius = 1800.0;    
    
    % --- RISCHIO AMBIENTALE: SOUTH ATLANTIC ANOMALY (SAA) ---
    LoggedSignals.SAA_LatMin = -50.0;
    LoggedSignals.SAA_LatMax = 0.0;
    LoggedSignals.SAA_LonMin = -90.0;
    LoggedSignals.SAA_LonMax = 40.0;
    LoggedSignals.BitFlipProb = 0.01;  % 1% per transit SAA 
    LoggedSignals.RainFade = 0.5 + rand()*3.5;
    LoggedSignals.Woehler_Base_Rate = 2e-8;  % PARAMETRI WÖHLER 
    
    % =========================================================================
    % 5. STATE INITIALIZATION 
    % =========================================================================
    StartBat = 85 + rand()*15; 
    StartTemp = 10 + rand*30;  

    % Inizializzazione SGP4 e EKF al tempo T0
    [Lat_True, Lon_True, ~, R_ECI_True, V_ECI_True, SunVec_Init, InEclipse_Init] = SGP4_REAL(LoggedSignals.SatRec, LoggedSignals.curr_time);

    % --- SISTEMA DI RIFERIMENTO (GOD MODE) ---
    % Inizializziamo il filtro con lo stato vero per evitare divergenze iniziali.
    LoggedSignals.EKF_State = [R_ECI_True; V_ECI_True];
    LoggedSignals.EKF_P = eye(6) * 0.1; 
    
    % NON ricalcolare Lat/Lon a mano! Usiamo quelle di SGP4 che sono già geografiche.
    Lat_Est = Lat_True;
    Lon_Est = Lon_True;
    
    LoggedSignals.BufferRaw = 0.0;
    LoggedSignals.BufferProc = 0.0;
    LoggedSignals.AvgDataAge = 0;
    
    LoggedSignals.CumulativeProfit = 0;
    LoggedSignals.EpisodeStartTime = LoggedSignals.curr_time;

    count_file = fullfile(tempdir, 'asrm_episode_count.mat');
    if exist(count_file, 'file')
        loaded = load(count_file, 'episode_counter');
        episode_counter = loaded.episode_counter + 1;
    else
        episode_counter = 1;
    end
    save(count_file, 'episode_counter');
    LoggedSignals.EpisodeCount = episode_counter;  

    LoggedSignals.FDIR_Triggered = 0;
    LoggedSignals.BookingFee_Paid = false;  % reset flag per ogni episodio
    
    % RESET VARIABILI MIDDLEWARE 
    % Il satellite nasce già orientato verso la Terra (Nadir = 90°)
    Start_Angle = 90.0; 
    StartMomentum = 0; 
    Start_Omega = 0.0;
    LoggedSignals.LastAction = 0; 
    
    % Alloca StartTemp su tutti e tre i nodi (Pannelli, Batteria, CPU) al T=0
    LoggedSignals.State = [StartBat; StartTemp; Lat_Est; Lon_Est; StartTemp; StartTemp; Start_Angle; Start_Omega; StartMomentum];

    % =========================================================================
    % 6. INITIAL OBSERVATION GENERATION (CEO DASHBOARD) 
    % =========================================================================
    
    % --- 1. SCANSIONE AMBIENTE AL T=0 ---
    % Calcoliamo SOLO le variabili fisiche richieste dalla Rete Neurale.
    % Evitiamo il calcolo di Shannon o SAA per ottimizzare le performance
    % visto che a T=0 l'agente non esegue ancora nessuna azione.

    % Assicurati che sgp4_lite sia chiamato così per estrarre l'eclissi:
    IsSun_Init = ~InEclipse_Init;
    
    % A. Radar Stazione di Terra (Prossimità Geometrica in KM puri)
    Min_Dist_GS = 99999;
    for k = 1:size(LoggedSignals.GroundStations, 1)
        d_km = GetDist_Init(Lat_Est, Lon_Est, LoggedSignals.GroundStations(k,1:2), LoggedSignals.R_Earth);
        if d_km < Min_Dist_GS
            Min_Dist_GS = d_km; 
        end
    end
    GS_Proximity_Init = max(0, 1 - (Min_Dist_GS / LoggedSignals.GSRadius));
    
    % --- 2. INIZIALIZZAZIONI SICURE (RADAR SINCRONIZZATO AL T=0) ---
    % Il radar deve essere onesto fin dal primo istante.
    % Usiamo la stessa logica dello step: No sole o Si nuvole = Radar 0.
    [Target_In_Sight_Val_Init, ~] = ScanTargets(Lat_True, Lon_True, LoggedSignals);
    
    if Target_In_Sight_Val_Init > 0 && IsSun_Init
        Min_Dist_Tgt_Init = 99999;
        for i = 1:size(LoggedSignals.Targets, 1)
            if LoggedSignals.Targets(i,4) > 0, continue; end
            d_tgt_init = GetDist_Init(Lat_Est, Lon_Est, LoggedSignals.Targets(i,1:2), LoggedSignals.R_Earth);
            if d_tgt_init < Min_Dist_Tgt_Init
                Min_Dist_Tgt_Init = d_tgt_init;
            end
        end
        Target_Proximity_Factor_Init = max(0, 1 - (Min_Dist_Tgt_Init / LoggedSignals.AccessRadius));
    else
        % Se il target è coperto o è notte all'inizio dell'episodio, il radar parte da zero.
        Target_Proximity_Factor_Init = 0.0;
    end
        
    % Ricostruiamo i valori "fantasma" necessari per T=0
    if StartBat < 55.0       
        FDIR_Init = 2.0; 
    else
        FDIR_Init = 0.0;
    end

    Link_Quality_Init = 0.0; % Antenna non ancora allineata
    RW_Saturation_Norm_Init = double(abs(StartMomentum)) / max(1e-6,LoggedSignals.RW_MaxMomentum);
    Thermal_Efficiency_Init = max(0, 1.0 - (max(0, StartTemp - 45.0) / 40.0));
    
    % --- SENSORI PER RL PURO (T=0) ---
    Delta_SoC_Init = 0.0; % Nessun gradiente di consumo al primo istante
    Raw_Norm_Init = 0.0;  % Stiva grezza vuota al T=0
    Proc_Norm_Init = 0.0; % Stiva processata vuota al T=0 

    Lat_Vis = Lat_Est; 
    Lon_Vis = Lon_Est;
    
    % =====================================================================
    % ASTRONOMY SENSORS (T=0 INITIALIZATION)
    % =====================================================================    
    % 1. SUN ELEVATION GRADIENT
    R_Norm_Init = R_ECI_True / norm(R_ECI_True);
    Sun_Gradient_Init = double(max(-1, min(1, dot(R_Norm_Init, SunVec_Init))));
    
    % 2. SEASONAL BETA ANGLE
    inc_rad = LoggedSignals.SatRec.inclo;
    raan_rad = LoggedSignals.SatRec.nodeo;
    Orbit_Normal = [sin(inc_rad)*sin(raan_rad); -sin(inc_rad)*cos(raan_rad); cos(inc_rad)];
    Beta_Angle_Rad = asin(dot(SunVec_Init, Orbit_Normal));
    Beta_Norm_Init = double(max(-1, min(1, Beta_Angle_Rad / (pi/2))));
    
    % --- COSTRUZIONE InitialObservation (19 SENSORI PURI) ---
    InitialObservation = [
        double(StartBat / 100.0);                                   % 1. Energia
        double(Delta_SoC_Init);                                     % 2. Trend Batteria
        double(IsSun_Init);                                         % 3. Sensore Solare
        double(FDIR_Init) / 2.0;                                    % 4. Flag Emergenza
        double(Raw_Norm_Init);                                      % 5. Dati Grezzi
        double(Proc_Norm_Init);                                     % 6. Dati Processati
        double(Target_Proximity_Factor_Init);                       % 7. Radar Target
        double(GS_Proximity_Init);                                  % 8. Radar Stazione
        double(Link_Quality_Init);                                  % 9. Qualità Antenna
        double(Start_Omega) / double(LoggedSignals.Max_Slew_Rate);  % 10. Tachimetro Slew
        double(RW_Saturation_Norm_Init);                            % 11. Stress Ruote
        double(Thermal_Efficiency_Init);                            % 12. Margine Termico
        double(max(0, 1.0 - (abs(Start_Angle - 90.0)/15.0)));       % 13. OPTICAL LOCK 
        double(max(-1,min(1,Lat_Vis/90.0)));                        % 14. Latitudine Visibile 
        double(max(-1,min(1,Lon_Vis/180.0)));                       % 15. Longitudine Visibile 
        double(min(1.0, Target_In_Sight_Val_Init / 2500.0));        % 16. Target Value (Sostituisce Orbital Phase)
        Sun_Gradient_Init;                                          % 17. Gradiente di Eclissi
        Beta_Norm_Init;                                             % 18. Stagione (Angolo Beta)
        0.0                                                         % 19. Sensore Freschezza Dati (T=0)
    ];
    InitialObservation = max(-1.0,min(1.0,InitialObservation));
end

% --- FINE FUNZIONE PRINCIPALE ---

% =========================================================================
% LOCAL HELPER FUNCTIONS 
% =========================================================================

function [Val, Idx] = ScanTargets(Lat, Lon, LoggedSignals)
    % Questa funzione permette al RESET di vedere i target come li vede lo STEP
    Val = 0; Idx = 0;
    Cloud_Threshold = 0.6; % PROBABILITA' NUVOLE
    
    % Rallentiamo il tempo meteo (Coerente con Step)
    Time_Factor = LoggedSignals.curr_time / 500.0; 
    
    for i = 1:size(LoggedSignals.Targets, 1)
        if LoggedSignals.Targets(i,4) > 0, continue; end
        
        % NOTA: Qui chiamiamo GetDist_Init che è definita sotto
        d = GetDist_Init(Lat, Lon, LoggedSignals.Targets(i,1:2), LoggedSignals.R_Earth);
        
        if d < LoggedSignals.AccessRadius
            Target_Lat = LoggedSignals.Targets(i,1);
            % Dinamica Meteorologica: Sfasamento Spazio-Temporale (Evita un meteo globale uniforme)
            Target_Lon = LoggedSignals.Targets(i,2);
            Cloud_Seed = sin(Target_Lat * 12.34) + cos(Time_Factor + (Target_Lon * 0.05));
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

function d = GetDist_Init(lat1, lon1, p2, R)
    dlat = deg2rad(p2(1)-lat1); 
    dlon = deg2rad(p2(2)-lon1); 
    a1 = sin(dlat/2)^2;
    a2 = cos(deg2rad(lat1)) * cos(deg2rad(p2(1))) * sin(dlon/2)^2;
    a = a1 + a2;
    d = R * 2 * atan2(sqrt(a), sqrt(1-a)); 
end