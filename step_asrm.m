function [NextObs, Reward, IsDone, LoggedSignals] = step_asrm(Action, LoggedSignals)
% STEP_ASR️M
% =========================================================================
% =========================================================================
    % 0. TIME & STATE UNPACKING (FISICA NEWTONIANA)
    % =========================================================================
    dt = 10.0; 
    dt_min = dt / 60.0; 
    t_sim = LoggedSignals.curr_time; 
    
    State = LoggedSignals.State;
    SoC_Real = State(1); 
    Temp_Panels = State(2);     % NODO 1: Pannelli Solari (Slot 2)
    Temp_Bat = State(5);        % NODO 2: Batteria (Slot 5)
    Temp_Payload = State(6);    % NODO 3: CPU/Payload (Slot 6)
    Current_Angle = State(7);   % Posizione Assoluta (Gradi)
    Current_Omega = State(8);   % Velocità Angolare (Gradi/s) 
    Momentum = State(9);        % Momento Ruote

    % =========================================================================
    % 1. ACTION UNPACKING (AI INPUT)
    % =========================================================================
    % Estrazione pulita e casting immediato a double. 
    % Questo elimina qualsiasi ambiguità per il compilatore.
    if iscell(Action)
        RawAction = Action{1};
    else
        RawAction = Action;
    end
    
    % Salviamo l'intenzione dell'AI in una variabile "proposta".
    % Non usiamo ancora ActIdx, perché il Brain deve prima validare la sicurezza.
    AI_Request = double(RawAction);

    % =========================================================================
    % 2. GNC ENGINE (NAVIGAZIONE REALE CON EKF) 
    % =========================================================================
    
    % 1. FISICA REALE (Il "Mondo Esterno")
    % SGP4 ci dice dove siamo VERAMENTE. 
    [Lat_True, Lon_True, Alt_True, R_ECI_True, ~, SunVec, InEclipse] = SGP4_REAL(LoggedSignals.SatRec, t_sim + dt_min);
    IsSun = ~InEclipse;
    
    % 2. SENSORI (Il "GPS Rumoroso")
    GPS_Noise = randn(3,1) * 0.020; 
    Measured_Pos_ECI = R_ECI_True + GPS_Noise;
    
    % 3. FILTRO DI KALMAN (Il "Cervello")    

    % Calcolo Data Giuliana Globale per questo step
    JD_current = LoggedSignals.SatRec.JD_epoch + (t_sim / 1440.0);

    x_est_prev = LoggedSignals.EKF_State;
    P_prev = LoggedSignals.EKF_P;
    
    % --- LA CHIAMATA FONDAMENTALE (Con JD_current) ---
    [x_est_new, P_new, Lat_EKF, ~] = EKF_FILTER(x_est_prev, P_prev, Measured_Pos_ECI, dt, JD_current);
    
    % 4. AGGIORNAMENTO MEMORIA
    LoggedSignals.EKF_State = x_est_new; 
    LoggedSignals.EKF_P = P_new;
    
    % IL BYPASS SAPIENTE: 
    % SGP4 (Lat_True, Lon_True) ha già calcolato la rotazione terrestre perfetta.
    % Usiamo la verità e le aggiungiamo l'errore stimato dall'EKF.
    Lat_Vis = Lat_True + (Lat_EKF - Lat_True) * 0.1; 
    Lon_Vis = Lon_True; % La Longitudine EKF è disallineata, usiamo SGP4 nudo.
    
    % Assegna le variabili locali per il resto dello script
    Lat_Est = Lat_Vis;
    Lon_Est = Lon_Vis;
    
    % =========================================================================
    % CENTRAL BRAIN (GERARCHIA FDIR & AI SUPERVISOR)
    % =========================================================================
    % --- AGGIORNAMENTO TIMER COOLDOWN TARGETS ---
    % Sottrae i dt (10s) ai timer attivi, bloccando a zero
    LoggedSignals.Targets(:, 4) = max(0, LoggedSignals.Targets(:, 4) - dt);

    % --- 0. SENSORISTICA INTERNA (Letture Anticipate per il Brain) ---
    [ActiveTargetVal_Raw, Target_Idx] = ScanTargets(Lat_True, Lon_True, LoggedSignals);  

    % L'agente fa la sua proposta (Casting e Rounding)
    ProposedAct = max(1, min(4, round(AI_Request)));
    
    % Valutazione inventario corrente per il CFO 
    % I dati grezzi valgono 0.1x, i processati 10.0x. La soglia 50 ora rappresenta "Valore Reale".
    Effective_Inventory_CFO = (LoggedSignals.BufferRaw * 0.1) + (LoggedSignals.BufferProc * 10.0); 
    
    LoggedSignals.FDIR_Triggered = 0; % Default Nominal

    % --- LIVELLO 1: HARDWARE KILL SWITCH (TERMICO & ELETTRICO) ---
    if Temp_Bat > 85.0
        ActIdx = 1; % VETO TERMICO: Rischio Esplosione (Forza Sun-Pointing)
        LoggedSignals.FDIR_Triggered = 2; % Segnala emergenza grave
        
    elseif SoC_Real < 55.0 
        % VETO ELETTRICO (EPS Under-Voltage Protection)
        ActIdx = 1; 
        LoggedSignals.FDIR_Triggered = 2; % Segnala emergenza grave
        
    % --- LIVELLO 2: PROTEZIONE FINANZIARIA (CFO SMART CONTRACT) ---
    elseif ProposedAct == 3 && Effective_Inventory_CFO < 50.0
        ActIdx = 1; % VETO FINANZIARIO: Forza Idle/Sole per risparmio
        LoggedSignals.FDIR_Triggered = 1; % Segnala "Intervento Finanziario" (Livello lieve)
        
    % --- LIVELLO 3: ZONA AI (NOMINAL OPERATIONS) ---
    else
        % La proposta dell'IA è fisicamente e finanziariamente sicura
        ActIdx = ProposedAct;       
    end
    
    % =========================================================================
    % 3. MIDDLEWARE (MARK V: VECTOR PHYSICS ADCS) 
    % =========================================================================
    
    % 1. SENSOR NOISE & ESTIMATION
    Sensor_Jitter = randn() * LoggedSignals.StarTracker_Noise;
    Estimated_Angle = Current_Angle + Sensor_Jitter;
    
    % 2. MAGNETIC FIELD (ECI TO BODY)
    % FIX CTO: Calcolo Data Giuliana per sincronizzare l'anomalia SAA
    B_ECI = MAG_FIELD_REAL(R_ECI_True, JD_current);    theta_rad = deg2rad(Current_Angle);
    R_ECI_to_BODY = [ cos(theta_rad)  0  -sin(theta_rad);
                      0               1   0;
                      sin(theta_rad)  0   cos(theta_rad)];
    B_Body = R_ECI_to_BODY * B_ECI(:); 
    
    % 3. GUIDANCE (TARGET SELECTION)
    % Grazie ai pannelli deployable, il satellite è "Earth-Lock".
    % Il corpo guarda sempre il Nadir (90.0) in qualsiasi modalità operativa,
    % azzerando i tempi morti di rotazione e risparmiando i motori.
    
    Target_Angle = 90.0;  % default Nadir 
    
    switch ActIdx
        case 1
            Target_Angle = 0.0;    % ZENITH: Max Solar Recovery (Sun-Pointing)
        case 2
            Target_Angle = 90.0;   % NADIR (Target: Imaging)
        case 3
            Target_Angle = 90.0;   % NADIR (Ground Station: Downlink - L'antenna usa fascio largo)
        case 4
            Target_Angle = 90.0;   % NADIR (Processamento Edge)
    end
    
    % 4. PD VELOCITY-FORM — stabile con dt=10s e Slew=0.5 deg/s
    % Profilo trapezoidale: calcola omega desiderata, poi correggi il rate
    Slew_Limit = LoggedSignals.Max_Slew_Rate;  

    % Shortest Path Slew (Gira dal lato giusto)
    Error_Deg = Target_Angle - Estimated_Angle;
    Error_Deg = mod(Error_Deg + 180.0, 360.0) - 180.0;

    Brake_Zone = Slew_Limit * dt;               % zona di frenata in gradi (= 5°)
    if abs(Error_Deg) > Brake_Zone
        Target_Omega = Slew_Limit * sign(Error_Deg);   % vai a velocità piena
    else
        Target_Omega = (Error_Deg / max(Brake_Zone, 0.01)) * Slew_Limit; % rallenta
    end
    Kd_vel = 0.8;
    Torque_Req = Kd_vel * (Target_Omega - Current_Omega);

    % 5. REACTION WHEELS (PHYSICS & SATURATION)
    RW_Limit = double(LoggedSignals.RW_MaxMomentum);
    Max_T = double(LoggedSignals.Max_Torque);
    Torque_RW = max(-Max_T, min(Max_T, Torque_Req));
    
    Mom_Perc = abs(Momentum) / RW_Limit;
    if Mom_Perc >= 1.0
        if (Momentum > 0 && Torque_RW > 0) || (Momentum < 0 && Torque_RW < 0)
            Torque_RW = 0; 
        end
    end
    
    % 6. MAGNETORQUERS (DESATURATION)
    MTQ_Power_On = 0;
    Torque_MTQ_Y = 0.0;
    
    if Mom_Perc > 0.10
        Target_Ty_Sign = -sign(Momentum);
        m_max = LoggedSignals.MTQ_Max_Dipole;
        m_z = sign(B_Body(1)) * Target_Ty_Sign * m_max; 
        m_x = -sign(B_Body(3)) * Target_Ty_Sign * m_max;
        
        Torque_MTQ_Y = (m_z * B_Body(1)) - (m_x * B_Body(3));
        Torque_MTQ_Y = max(-0.002,min(0.002,Torque_MTQ_Y));
        MTQ_Power_On = 1; 
    end
    
    % 7. NEWTONIAN DYNAMICS
    Torque_Total = Torque_RW + Torque_MTQ_Y; 
    
    % Coppia/Inerzia dà Radianti. Dobbiamo convertire in Gradi!
    Alpha_Rad = Torque_Total / LoggedSignals.SatInertia;
    Alpha_Deg = Alpha_Rad * (180/pi); 
    
    Omega_New = Current_Omega + (Alpha_Deg * dt);
    
    % Limite Slew Rate
    Omega_New = max(-Slew_Limit, min(Slew_Limit, Omega_New));
    
    Angle_New = Current_Angle + (Omega_New * dt);
    Angle_New = mod(Angle_New, 360.0);

    Momentum_New = Momentum - (Torque_RW * dt); 
    Momentum_New = max(-RW_Limit, min(RW_Limit, Momentum_New));
    
    % 8. OUTPUT STATE & STABILITY
    LoggedSignals.Omega_Body = Omega_New;
    
    Real_Error_Deg = abs(Target_Angle - Angle_New);
    
    % SOGLIA INDUSTRIALE FISSA
    % Tolleranza a 15 gradi per permettere l'acquisizione 
    % anche durante manovre imperfette a causa del meteo avverso.
    Is_Stable = (Real_Error_Deg <= 15.0);
    
    % DEFINIZIONE UNICA PER CONSUMI E DEGRADAZIONE
    Torque_Applied = Torque_RW; 
    Is_Slewing = (abs(Omega_New) > 0.01) || (abs(Torque_Applied) > 0.0001);

    % ---------------------------------------------------------------------
    % [SENSOR LOGIC] LINK BUDGET & TARGET ACQUISITION (REALISTIC PHYSICS ENGINE)
    % ---------------------------------------------------------------------
    % INIZIALIZZAZIONI SICURE (evita undefined variable se !Check_Vis)
    Real_DataRate_MBs = 0.0;
    Real_Link_Quality_Norm = 0.0;  

    Antenna_Pointing_Error = 90;    
    
    % 1. SCANSIONE GS (FISICA FRIIS/SHANNON - GOD MODE POSITION) 
    [Check_Vis, Friis_Capacity_MBs, ~] = ScanGS_Friis(Lat_True, Lon_True, Alt_True, LoggedSignals);    
    
    % 2. APPLICAZIONE FISICA PUNTAMENTO ANTENNA (Phased Array / Gimbal)
    if Check_Vis        
        % Invece di penalizzare se il corpo non è al Nadir, penalizziamo 
        % solo se il corpo ruota troppo fuori dall'asse terrestre.
        Antenna_Pointing_Error = abs(Angle_New - 90.0); 
        
        % Fascio largo: L'antenna riesce a comunicare finché il satellite 
        % non si ribalta (errore > 60 gradi).
        Pointing_Loss_Factor = max(0, cosd(Antenna_Pointing_Error * 1.5)); 
        
        % Il max bitrate della banda X è 12.5 MB/s, scaliamo su quello (Sensore 9)
        Real_DataRate_MBs = Friis_Capacity_MBs * Pointing_Loss_Factor;
        Real_Link_Quality_Norm = min(1.0, Real_DataRate_MBs / 12.5);
    end
    
    % Salvataggio Telemetria 
    LoggedSignals.Telemetria_Link = Real_Link_Quality_Norm;
    
    % 3. SCANSIONE TARGET (ONNISCIENZA VS FISICA OTTICA)
    Optical_Pointing_Error = abs(Angle_New - 90.0);
    
    % LA FISICA: La telecamera produce dati solo se ben allineata E C'È LUCE SOLARE
    if Optical_Pointing_Error > 15.0 || ~IsSun
        ActiveTargetVal = 0.0; % Fuori quadro o Buio Pesto: Niente foto, niente dati
    else
        ActiveTargetVal = ActiveTargetVal_Raw; % Allineato e illuminato! Genera dati!
    end
    
    % --- RADAR PRE-ALLARME TARGET (Sincronizzato) ---
    Target_In_Sight_Val = ActiveTargetVal_Raw;
    
    % Se ScanTargets restituisce > 0, significa che c'è un target VICINO e SENZA NUVOLE
    if Target_In_Sight_Val > 0 && IsSun
        % Il target è visibile e acquisibile. Calcoliamo la distanza per il sensore.
        Min_Dist_Tgt = 99999;
        for i = 1:size(LoggedSignals.Targets, 1)
            if LoggedSignals.Targets(i,4) > 0, continue; end
            
            d_tgt = GetDist(Lat_Est, Lon_Est, LoggedSignals.Targets(i,1:2), LoggedSignals.R_Earth);
            
            % FIX: Filtro coerente con AccessRadius per evitare falsi positivi
            if d_tgt < LoggedSignals.AccessRadius
                if d_tgt < Min_Dist_Tgt, Min_Dist_Tgt = d_tgt; end
            end
        end
        % Normalizzazione su AccessRadius 
        Target_Proximity_Factor = max(0, 1 - (Min_Dist_Tgt / LoggedSignals.AccessRadius));
    else
        % Target coperto o notte: il radar deve essere spento per non confondere l'IA
        Target_Proximity_Factor = 0.0;
    end
    
    % =========================================================================
    % 4. POWER SYSTEM
    % =========================================================================
    Cons_Base = LoggedSignals.Cons_Idle; 
    
    % A. VOLTAGE CURVE (SHEPHERD NON-LINEAR MODEL CON RILASSAMENTO) 🔋
    E0 = 8.2;               
    K_shep = 0.05;          
    A_shep = 0.5;           
    B_shep = 5.0;           
    
    DoD_frac = max(0.01, 1.0 - (SoC_Real / 100.0)); 
    
    V_OCV = E0 - K_shep * (1.0 / max(0.05, 1.0 - DoD_frac)) + A_shep * exp(-B_shep * DoD_frac);
    R_int = LoggedSignals.R_int_Base * (1.0 + 0.8 * DoD_frac); 
    
    Estimated_Amps = Cons_Base / V_OCV; 
    Voltage_Drop = Estimated_Amps * R_int;
    V_Bus = max(LoggedSignals.V_Min, V_OCV - Voltage_Drop);
        
    % B. GENERAZIONE (Fisica dell'Assetto)
    Sun_Incidence = 0;
    if IsSun
        % Usiamo max(0.05, ...) per simulare un 5% realistico di luce riflessa dall'Albedo
        % Evita di regalare troppa energia se il satellite dà le spalle al sole
        Sun_Incidence = max(0.05, cosd(Angle_New)); 
    end

    Solar_Aging_Factor = max(0, LoggedSignals.SoH_Solar / 100.0);
    P_Gen = LoggedSignals.SolarGen_Max * Sun_Incidence * LoggedSignals.MPPT_Eff * Solar_Aging_Factor;

    % C. TERMODINAMICA A NODI MULTIPLI (MULTI-NODE THERMAL NETWORK) 
    C_Panels = 1200;    
    C_Bat = 4500;       
    C_Payload = 2000;   
    
    K_Panels_Bat = 0.8; 
    K_Payload_Bat = 1.5;
    
    Sigma = 5.67e-8; Emissivity = 0.8;
    Area_Panels = 0.12; Area_Body = 0.24; 
    
    % FISICA TERMICA REALE: Costante Solare (~1361 W/m^2) e Earth IR
    G_sc = 1361.0; 
    Alpha_absorb = 0.8; % Assorbanza tipica dei pannelli
    
    % L'energia solare incidente totale sui pannelli
    Q_Sun_Total = G_sc * Area_Panels * Sun_Incidence * Alpha_absorb;
    
    % Il calore assorbito è l'energia solare MENO quella convertita in elettricità
    Q_Sun_Panels = max(0, Q_Sun_Total - P_Gen); 
    
    % Radiazione Infrarossa Terrestre e Albedo (Costante approssimata per LEO)
    Q_Earth_Body = 250.0 * Area_Body;
    
    % D. POWER CONSUMPTION (Ricalcolo Consumi Dinamici)
    Auth_CPU = (IsSun && SoC_Real >= 60.0) || (~IsSun && SoC_Real >= 75.0);
    if ActIdx == 2 
        Cons_Base = Cons_Base + LoggedSignals.Cons_Acq_Base; 
    elseif ActIdx == 3 
        if Check_Vis && SoC_Real > 5.0, Cons_Base = Cons_Base + LoggedSignals.Cons_Tx; end
    elseif ActIdx == 4
        if Auth_CPU, Cons_Base = Cons_Base + LoggedSignals.AI_Power_W; end
    end
    
    if MTQ_Power_On == 1, Cons_Base = Cons_Base + 0.5; end
    if Is_Slewing, Cons_Base = Cons_Base + LoggedSignals.Slew_Power_W; end
    
    % GESTIONE PRIORITARIA EMERGENZA (FDIR)
    if LoggedSignals.FDIR_Triggered == 2
        % Se siamo in emergenza grave, il consumo è forzato al minimo vitale
        Cons_Base = 1.0 + (Is_Slewing * 1.5) + (MTQ_Power_On * 0.5); 
    end
    
    Q_Payload = Cons_Base * 0.95; 
    
    % Legge di Stefan-Boltzmann formalmente corretta (T_space^4)
    Q_Rad_Panels = Emissivity * Sigma * Area_Panels * ((Temp_Panels + 273.15)^4 - 81^4);
    Q_Rad_Body   = Emissivity * Sigma * Area_Body   * ((Temp_Bat + 273.15)^4 - 81^4);
    
    Q_Cond_PB = K_Panels_Bat * (Temp_Panels - Temp_Bat);
    Q_Cond_PLB = K_Payload_Bat * (Temp_Payload - Temp_Bat);
    
    % Effetto Joule: Calore generato dalla scarica della batteria
    Q_Joule_Bat = (Estimated_Amps^2) * R_int;
    
    dT_Panels  = (Q_Sun_Panels - Q_Rad_Panels - Q_Cond_PB) * (dt / C_Panels);
    % Inserimento del calore Joule e dell'Earth IR nel corpo del satellite
    dT_Bat     = (Q_Cond_PB + Q_Cond_PLB + Q_Joule_Bat + Q_Earth_Body - Q_Rad_Body) * (dt / C_Bat);
    dT_Payload = (Q_Payload - Q_Cond_PLB) * (dt / C_Payload);
    
    Temp_Panels = Temp_Panels + dT_Panels;
    Temp_Bat = max(-40, min(85, Temp_Bat + dT_Bat));
    Temp_Payload = Temp_Payload + dT_Payload;
    
    Thermal_Efficiency = 1.0; 
    if Temp_Payload > 45.0
        Thermal_Efficiency = max(0, 1.0 - ((Temp_Payload - 45.0) / 40.0));
    end
    
    Current_Amps = Cons_Base / max(0.1,V_Bus);
    LoggedSignals.Telemetria_Amps = Current_Amps;

    % E. BILANCIO ENERGETICO REALE
    P_Net = P_Gen - Cons_Base; 
    Wh_Step = P_Net * (dt/3600.0); 
    
    Capacity_Factor = 1.0;
    if Temp_Bat < 0, Capacity_Factor = 0.8; end 
    
    SoC_New = max(0, min(100, SoC_Real + (Wh_Step / (LoggedSignals.MaxBatteryCapacity * Capacity_Factor))*100));
    
    % =========================================================================
    % 4.5 SURVIVAL PHYSICS (DEGRADAZIONE HARDWARE) 
    % =========================================================================
    
    % A. RUOTE DI REAZIONE 
    Wheel_Stress = abs(Torque_RW); 
    Damage_Wheels = Wheel_Stress * LoggedSignals.Degradation_Wheel_Stress * dt;
    LoggedSignals.SoH_Wheels = max(0, LoggedSignals.SoH_Wheels - Damage_Wheels);
    
    % B. BATTERIA (Wöhler Degradation - Pain Zone 60%-55%)
    Damage_Bat = 0.0; 
    if SoC_Real < 60.0
        DoD_frac_w = max(0.01, 1.0 - (SoC_Real / 100.0)); 
        
        % Calcolo danno chimico
        Damage_Bat = LoggedSignals.Woehler_Base_Rate * exp(10.0 * DoD_frac_w) * dt;
        LoggedSignals.SoH_Battery = max(10.0, LoggedSignals.SoH_Battery - Damage_Bat);
        
        % Update Capacità Fisica
        Current_Max_Capacity = (LoggedSignals.Bat_Capacity_Ah * LoggedSignals.V_Nom);
        LoggedSignals.MaxBatteryCapacity = Current_Max_Capacity * (LoggedSignals.SoH_Battery / 100.0);
    end
    
    % Salviamo il danno in telemetria. 
    LoggedSignals.Telemetria_Damage_Bat = Damage_Bat;
    
    % C. PANNELLI SOLARI (Invecchiamento Temporale)
    % Radiazioni e micrometeoriti opacizzano i pannelli col tempo.
    Damage_Solar = LoggedSignals.Degradation_Solar_Rate * dt;
    LoggedSignals.SoH_Solar = max(0, LoggedSignals.SoH_Solar - Damage_Solar);

    % =========================================================================
    % 4.8 RESET FISICO GLOBALE 
    % =========================================================================
    % La tassa di connessione si resetta solo quando la stazione scompare dall'orizzonte
    if ~Check_Vis
        LoggedSignals.BookingFee_Paid = false; 
    end

    % =========================================================================
    % 5. PAYLOAD & COMMS 
    % =========================================================================
    % Recuperiamo lo stato del buffer
    Raw = LoggedSignals.BufferRaw; 
    Proc = LoggedSignals.BufferProc; 

    % LA MEMORIA STORICA: Fotografa i buffer PRIMA che la fisica li alteri
    Raw_Old = Raw;
    Proc_Old = Proc;

    % L'orologio globale del decadimento dei dati
    if (Raw > 0) || (Proc > 0)
        LoggedSignals.AvgDataAge = LoggedSignals.AvgDataAge + dt;
    end
    
    % INIZIALIZZAZIONE REVENUE
    Revenue = 0.0; 
    LoggedSignals.ConnectionActive = 0; 
    
    % ---------------------------------------------------------------------
    % A. ELABORAZIONE (EDGE COMPUTING - SOLO SE AUTORIZZATO) 
    % ---------------------------------------------------------------------
    
    if ActIdx == 4 && Auth_CPU
        Actual_AI_Speed = LoggedSignals.Proc_Rate_AI * Thermal_Efficiency;
        Amt_Proc_Input = min(Raw, Actual_AI_Speed * dt);
        Amt_Proc_Output = Amt_Proc_Input * LoggedSignals.AI_Compression;
        
        % La riga di log è stata rimossa per eliminare i warning e velocizzare il kernel.
        
        Raw = Raw - Amt_Proc_Input;
        Proc = min(LoggedSignals.MaxDataCapacity, Proc + Amt_Proc_Output);
    else
        % In emergenza o con altre azioni, il processore resta spento (Safe Mode)
    end

    % ---------------------------------------------------------------------
    % B. ACQUISIZIONE (Target)
    % ---------------------------------------------------------------------
    if ActIdx == 2         
        if ActiveTargetVal > 0
            if Thermal_Efficiency > 0.5 && Is_Stable                
                % Throughput costante (Fisica Ottica Reale)
                % La camera genera dati a velocità fissa (es. 10MB/s * 10s = 100MB)
                NewData = LoggedSignals.DataGenRate * dt; 
                TotalData = Raw + NewData;
                
                % Data Aging (Solo media pesata, il tempo scorre altrove)
                Current_Data_Age = ((Raw_Old * LoggedSignals.AvgDataAge) + (NewData * 0)) / (TotalData + 1e-6);
                Raw = min(LoggedSignals.MaxDataCapacity, TotalData);
                LoggedSignals.AvgDataAge = Current_Data_Age;
                
                % APPLICA COOLDOWN: Il target "sparisce" per 1 orbita (90 minuti)
                if Target_Idx > 0
                    LoggedSignals.Targets(Target_Idx, 4) = 5400.0; 
                end
            end
        end
   
    % ---------------------------------------------------------------------
    % C. TRASMISSIONE 
    % ---------------------------------------------------------------------
    elseif ActIdx == 3
        % L'agente preme 3: procede solo se c'è visibilità E batteria sicura
        if Check_Vis && SoC_Real > 5.0
            
            % --- RE-INTRODUZIONE DEL TIMER HANDSHAKE (45 secondi) ---
            % Se è il primo istante di contatto, avvia il timer
            if isnan(LoggedSignals.GS_LockOn_Timer)
                LoggedSignals.GS_LockOn_Timer = 0;   % Inizio handshake
            else
                LoggedSignals.GS_LockOn_Timer = LoggedSignals.GS_LockOn_Timer + dt;
            end
            
            % Trasmissione effettiva solo dopo lock-on completato (45s)
            if LoggedSignals.GS_LockOn_Timer >= 45 

                % Il canale si apre ufficialmente
                LoggedSignals.ConnectionActive = 1;
                
                Nominal_Rate_MBs = min(12.5, Real_DataRate_MBs);
                Available_Slot = Nominal_Rate_MBs * dt;
                
                % --- GESTIONE PRIORITÀ SCARICO DATI ---
                Tx_Proc = min(Proc, Available_Slot);
                Proc = Proc - Tx_Proc;
                Available_Slot = Available_Slot - Tx_Proc;
                
                Tx_Raw = 0;
                if Available_Slot > 0
                    Tx_Raw = min(Raw, Available_Slot);
                    Raw = Raw - Tx_Raw;
                end
                
                TxAmt = Tx_Proc + Tx_Raw;
                
                % --- CALCOLO PROFITTO E COSTI CON DATA AGING ---
                if TxAmt > 0
                    Base_Value = LoggedSignals.PricePerMB;
                    % Decadimento con emivita di ~1 orbita. 
                    % A 5400s il dato vale il 50%. Costringe al downlink rapido.
                    Freshness = max(0.05, exp(-LoggedSignals.AvgDataAge / 7800.0));
                    
                    Val_Mult_Proc = 10.0;  % Il target industriale Insight-as-a-Service
                    Val_Mult_Raw = 0.1;    % Il dato grezzo puro è spazzatura
                    
                    Rev_Proc = Tx_Proc * Base_Value * Val_Mult_Proc * Freshness;
                    Rev_Raw  = Tx_Raw  * Base_Value * Val_Mult_Raw * Freshness;
                    
                    if ~LoggedSignals.BookingFee_Paid
                        Fee = LoggedSignals.BookingFee;
                        LoggedSignals.BookingFee_Paid = true;
                    else
                        Fee = 0;
                    end
                    
                    Revenue = Rev_Proc + Rev_Raw - Fee;
                    LoggedSignals.CumulativeProfit = LoggedSignals.CumulativeProfit + Revenue;
                end
            else
                % Il timer sta scorrendo, ma i 45 secondi non sono passati. Canale chiuso.
                LoggedSignals.ConnectionActive = 0;
            end
        else
            % Visibilità persa o batteria troppo bassa. Canale chiuso.
            LoggedSignals.ConnectionActive = 0;
        end
    else
        % Visibilità persa, batteria bassa, o lock perso.
            LoggedSignals.GS_LockOn_Timer = NaN;
            LoggedSignals.ConnectionActive = 0;
    end

    % Se l'agente sceglie qualsiasi azione DIVERSA dalla 3, si resetta la radio
    if ActIdx ~= 3
        LoggedSignals.GS_LockOn_Timer = NaN;
        LoggedSignals.ConnectionActive = 0;
    end
    
    % SALVATAGGIO STATO AGGIORNATO
    LoggedSignals.BufferRaw = Raw; 
    LoggedSignals.BufferProc = Proc; 
    
    % =========================================================================
    % 5.5. SAA PHYSICS ENGINE & BITFLIP 
    % =========================================================================
    % Qui calcoliamo SIA il rischio radiazioni (Reward) SIA il danno ai dati (BitFlip)
    % usando l'unica fonte di verità: il Magnetometro Reale.
    
    % 1. Calcolo Intensità Totale (Norma del vettore B_ECI)
    B_Total_Tesla = norm(B_ECI); 
    
    % 2. Check Soglia SAA (South Atlantic Anomaly)
    % Valore tipico equatore: 30uT. SAA: < 25uT.
    if B_Total_Tesla < 2.5e-5 
        In_SAA = true;
    else
        In_SAA = false;
    end
    
    % 3. Simulazione Evento Single Event Upset (SEU / BITFLIP)
    % Se siamo dentro, c'è una probabilità che un bit si corrompa.
    SAA_Status = 0;
    if In_SAA
        % Lancio del dado per il GLITCH
        if rand() < 0.01 
            SAA_Status = 1; % GLITCH Rilevato (Per il Reward)
        end
        
        % Lancio del dado per il DANNO DATI (BitFlip Probabilità Configuarabile)
        if rand() < LoggedSignals.BitFlipProb
             Loss = Proc * 0.5; % 50% di perdita dati processati
             Proc = Proc - Loss;
             % Aggiorniamo subito il buffer processato per il prossimo step
             LoggedSignals.BufferProc = Proc; 
        end
    end
    
    % Aggiornamento Log per il Reward System
    LoggedSignals.SAA_Event = SAA_Status;
       
    % =========================================================================
    % 5.6 SENSOR REFRESH (DATI FRESCHI PER REWARD E OBS)
    % =========================================================================
    % 1. RADAR GS (Prossimità alla stazione)
    Min_Dist_GS = 99999;
    for k = 1:size(LoggedSignals.GroundStations, 1)
        d_km = GetDist(Lat_Est, Lon_Est, LoggedSignals.GroundStations(k,1:2), LoggedSignals.R_Earth);
        if d_km < Min_Dist_GS
            Min_Dist_GS = d_km; 
        end
    end
    GS_Proximity = max(0, 1 - (Min_Dist_GS / LoggedSignals.GSRadius));
    
    % 2. VARIABILI DI SUPPORTO 
    Duration_sec = (t_sim - LoggedSignals.EpisodeStartTime) * 60.0; % Sincronizzazione in Secondi
    
    % =========================================================================
    % 6. REWARD SYSTEM
    % =========================================================================
    % SCALA REWARD (pre *0.001):
    %   Fotografia ottimale:     +250   (+0.25 post-scale)
    %   Edge AI vicino a GS:     +400   (+0.40 post-scale)
    %   Edge AI lontano da GS:   +100   (+0.10 post-scale)
    %   Vendita jackpot max:     +2000  (+2.00 post-scale)
    %   Ratio Edge/Vendita:       0.20x => vendi resta priorità, processa è preparazione
    % =========================================================================

    IsDone = false;
    Reward  = 0.0;

    if SoC_New <= 1.0
        Reward  = -100000.0;
        SoC_New = 0.0;
        IsDone  = true;
    end

    if ~IsDone

        % =================================================================
        % AZIONE 2: FOTOCAMERA
        % =================================================================
        % Invariata nella struttura, leggermente ridotta nel cap (250 vs 300)
        % per ribilanciare rispetto al jackpot vendita ripristinato.
        if (int8(ActIdx) == 2)
            if (ActiveTargetVal > 0) && (Thermal_Efficiency > 0.5) && ...
               Is_Stable && (Raw_Old < LoggedSignals.MaxDataCapacity)
                
                % JITTER REWARD: Esponenziale. 
                Jitter_Penalty_Factor = exp(-Optical_Pointing_Error / 15.0); 
                
                % Target normali scalano su 250. Target VIP scalano oltre 1.0 (fino a max 5.0)
                Target_Value_Multiplier = min(5.0, ActiveTargetVal / 250.0);
                
                % Punteggio Base (50) + Qualità * Valore_VIP (fino a 1000 punti extra per un Hotspot!)
                Reward = Reward + (200.0 * Jitter_Penalty_Factor * Target_Value_Multiplier) ...
                               + (50.0 * Jitter_Penalty_Factor);

            elseif (Raw_Old >= LoggedSignals.MaxDataCapacity)
                Reward = Reward - 10.0; % Stiva piena: processa o vendi prima
            else
                % Differenziamo tra "sono nel vuoto" e "sono al buio/nuvoloso"
                if ~IsSun || ActiveTargetVal_Raw == 0
                    % È notte o nuvoloso: non è colpa della posizione, solo micro-penalità
                    Reward = Reward - 0.5;
                elseif Target_Proximity_Factor < 0.1
                    % Nessun target proprio all'orizzonte: vero spreco
                    Reward = Reward - 5.0;
                else
                    % Disallineamento leggero
                    Reward = Reward - 0.5;
                end
            end
        end

        % =================================================================
        % AZIONE 4: EDGE COMPUTING (Correzione Meccanica Orbitale)
        % =================================================================
        if (int8(ActIdx) == 4)
            if ~Auth_CPU
                % FIX CTO: L'agente tenta di avviare la CPU senza autorizzazione energetica
                Reward = Reward - 10.0; 
            elseif (Raw_Old > 0) && (Proc_Old < LoggedSignals.MaxDataCapacity)
                Proc_Delta    = min(Raw_Old, LoggedSignals.Proc_Rate_AI * Thermal_Efficiency * dt);
                Proc_Progress = min(1.0, Proc_Delta / max(1.0, LoggedSignals.Proc_Rate_AI * dt));

                % REWARD DINAMICO: Forza il duty-cycling. 
                % Premia enormemente a processore freddo, punisce il surriscaldamento.
                Base_Proc_Reward = 300.0 * (Thermal_Efficiency^2);

                % ANTI-ACCUMULO (Perfetto per evitare la SAA Loss):
                Proc_Fill_Ratio     = Proc_Old / LoggedSignals.MaxDataCapacity;
                Accumulation_Penalty = max(0, (Proc_Fill_Ratio - 0.40) / 0.60);

                % PENALITÀ SPRECO FINESTRA: Se la GS è in vista, NON processare, VENDI!
                if Check_Vis
                    Window_Waste_Penalty = 0.5; % Taglia il reward a metà se spreca la finestra
                else
                    Window_Waste_Penalty = 1.0; % Pieno reward durante l'orbita morta
                end

                Reward = Reward + (Base_Proc_Reward * Proc_Progress * (1.0 - Accumulation_Penalty) * Window_Waste_Penalty);

            elseif (Proc_Old >= LoggedSignals.MaxDataCapacity)
                Reward = Reward - 5.0;

            elseif (Raw_Old <= 0)
                Reward = Reward - 5.0;

            end
        end

        % =================================================================
        % AZIONE 3: VENDITA
        % =================================================================
        if (int8(ActIdx) == 3)
            if Check_Vis && (Proc_Old > 0 || Raw_Old > 0)
                Total_Inventory = Proc_Old + Raw_Old;
                
                % Il Paradosso della Compressione e dell'Invecchiamento.
                % Allineamento totale ai veri valori di mercato considerati dal CFO
                Current_Freshness = max(0.05, exp(-LoggedSignals.AvgDataAge / 7800.0));
                Effective_Inventory = ((Raw_Old * 0.1) + (Proc_Old * 10.0)) * Current_Freshness;
                
                if Effective_Inventory < 50.0
                    Shortfall_Factor = 1.0 - (Effective_Inventory / 50.0);
                    Reward = Reward - (20.0 * Shortfall_Factor);
                elseif LoggedSignals.ConnectionActive == 1
                    Antenna_Gradient = max(0, 1.0 - (Antenna_Pointing_Error / 90.0));
                    
                    if Total_Inventory > 0
                        Proc_Ratio = Proc_Old / Total_Inventory;
                    else
                        Proc_Ratio = 0;
                    end
                    Quality_Bonus = 1.0 + (Proc_Ratio * 4.0); % 1.0 a 2.0
                    
                    % Uso del Revenue reale già calcolato dalla fisica
                    if Revenue > 0
                        % Vero Profitto! Diamo il Jackpot pieno.
                        Reward = Reward + (1500.0 * Antenna_Gradient * Quality_Bonus);
                    elseif Revenue > -LoggedSignals.BookingFee
                        % Transazione in perdita ma giustificata (Primo step della sessione)
                        % La pazienza premia: stiamo pagando l'apertura del canale.
                        Reward = Reward + 3.0;
                    else
                        % Perdita netta grave: stiva troppo vuota per giustificare la trasmissione.
                        Reward = Reward - 20.0;
                    end
                else
                    % Handshake in corso (45s lock-on): pazienza premiata
                    Reward = Reward + 3.0;
                end
            else
                if ~Check_Vis
                    Reward = Reward - 5.0;  % Nessuna GS visibile
                else
                    Reward = Reward - 8.0;  % Stiva vuota
                end
            end
        end

        % =================================================================
        % PENALITÀ VETO (CON ANTI-SPAM FINANZIARIO)
        % =================================================================
        if ProposedAct ~= ActIdx
            if ProposedAct == 3
                if LoggedSignals.BufferRaw == 0 && LoggedSignals.BufferProc == 0
                    % VERO SPAM: Cerca di vendere ma non ha fisicamente nulla a bordo
                    Reward = Reward - 20.0; 
                else
                    % VETO CFO: Aveva dati, ma valevano poco. Nessuna multa aggiuntiva, 
                    % basta il mancato guadagno per insegnargli a sbrigarsi.
                    Reward = Reward - 1.0; 
                end
            else
                % Veto generico (es. termico su Azione 4 o elettrico)
                Reward = Reward - 5.0; 
            end
        end

        % =================================================================
        % JACKPOT REVENUE REALE
        % =================================================================
        % Revenue $0    => nessun jackpot
        % Revenue $5000 => +500 + 700 = 1200 bonus
        % Revenue $30000 (Gold Rush) => cap = +500 + 700 = 1200
        %
        % NOTA: Il jackpot è AGGIUNTIVO al reward di downlink sopra.
        % Insieme fanno max 2000 + 1200 = 3200 — comparabile a v1.0 (3500)
        % ma ora condizionato alla qualità (Proc_Ratio).
        if Revenue > 0
            Scaled_Bonus = min(1.0, Revenue / 5000.0);
            Reward = Reward + 500.0 + (Scaled_Bonus * 700.0);
        end

        % =================================================================
        % ANTI-IDLE
        % =================================================================
        if ActIdx == 1 && SoC_New > 90.0 && ~LoggedSignals.FDIR_Triggered
            Reward = Reward - 1.0;
        end

        % =================================================================
        % PENALITÀ WÖHLER (PAIN ZONE: 60% -> 55% SoC)
        % =================================================================
        if SoC_Real < 65.0
            Zone_Penetration = min(1.0, (65.0 - SoC_Real) / 5.0); 
            
            % Penalità quadratica: pre-scale al 55% SoC.
            Reward = Reward - (15 * Zone_Penetration^2);
        end

    end % ~IsDone

    % =================================================================
        % FDIR LEVEL 3: GARBAGE COLLECTOR (ANTI-DEADLOCK)
        % =================================================================
        % Se la stiva è quasi piena ma i dati sono troppo vecchi per superare
        % il veto del CFO, il satellite è in un deadlock matematico irrisolvibile.
        Total_Physical_Inventory = LoggedSignals.BufferRaw + LoggedSignals.BufferProc;
        
        if Total_Physical_Inventory > (LoggedSignals.MaxDataCapacity * 0.90)
            Temp_Freshness = max(0.05, exp(-LoggedSignals.AvgDataAge / 7800.0));
            Temp_Value = ((LoggedSignals.BufferRaw * 0.1) + (LoggedSignals.BufferProc * 10.0)) * Temp_Freshness;
            
            if Temp_Value < 50.0
                % DUMP DEI DATI (Formatta l'hard disk)
                LoggedSignals.BufferRaw = 0.0;
                LoggedSignals.BufferProc = 0.0;
                LoggedSignals.AvgDataAge = 0.0;
                
                % FIX: Schiaffo ridotto pre-scale per non distruggere i gradienti
                Reward = Reward - 10.0; 
                LoggedSignals.FDIR_Triggered = 1;
            end
        end

    Reward = Reward * 0.001;

    % =================================================================
    % SINCRONIZZAZIONE EPISODIO
    % =================================================================
    LoggedSignals.LastAction = ActIdx;
    if Duration_sec >= 28800
        IsDone = true;
    end
    
    % =========================================================================
    % 7. OBSERVER PACKING (GS FORECAST & FISICA)
    % =========================================================================
    
    % --- AGGIORNAMENTO STATO FISICO (CRUCIALE PER NEWTON) ---
    State(1) = SoC_New; 
    State(2) = Temp_Panels;     % NODO 1: Aggiornamento Memoria Pannelli
    State(3) = Lat_Vis; 
    State(4) = Lon_Vis;
    State(5) = Temp_Bat;        % NODO 2: Aggiornamento Memoria Batteria 
    State(6) = Temp_Payload;    % NODO 3: Aggiornamento Memoria CPU
    
    % La memoria dell'inerzia 
    State(7) = Angle_New;   % Nuova Posizione Assoluta
    State(8) = Omega_New;   % Nuova Velocità (Il satellite "scivola")
    State(9) = Momentum_New; 

    LoggedSignals.State = State; 
    LoggedSignals.curr_time = t_sim + dt_min; 
    
    % --- VARIABILI PER LA RETE NEURALE ---
    Raw_Norm = double(Raw) / double(LoggedSignals.MaxDataCapacity);
    Proc_Norm = double(Proc) / double(LoggedSignals.MaxDataCapacity);
    RW_Saturation_Norm = min(1.0, double(abs(Momentum_New)) / max(1e-6,double(LoggedSignals.RW_MaxMomentum)));   
    Delta_SoC = (SoC_New - SoC_Real) / 1.0; 
    Delta_SoC = max(-1,min(1,Delta_SoC));
    
    % =====================================================================
    % 🔭 ASTRONOMY SENSORS (MARK V UPGRADE)
    % =====================================================================
    
    % 1. SUN ELEVATION GRADIENT (Previsione Tramonto/Alba)
    % Prodotto scalare tra vettore posizione (normalizzato) e Vettore Solare.
    % Valore > 0: Sole a Zenit. Valore = 0: Alba/Tramonto. Valore < 0: Notte profonda.
    R_Norm = R_ECI_True / norm(R_ECI_True);
    Sun_Gradient = double(max(-1, min(1, dot(R_Norm, SunVec))));
    
    % 2. SEASONAL BETA ANGLE (Stagione Orbitale)
    % Definisce quanto l'orbita è "piatta" rispetto al Sole.
    % Calcoliamo il vettore normale dell'orbita approssimando R x V
    % Usiamo i dati Kepleriani (Inclinazione e RAAN) del TLE per la normale esatta
    inc_rad = LoggedSignals.SatRec.inclo;
    raan_rad = LoggedSignals.SatRec.nodeo;
    Orbit_Normal = [sin(inc_rad)*sin(raan_rad); -sin(inc_rad)*cos(raan_rad); cos(inc_rad)];
    Beta_Angle_Rad = asin(dot(SunVec, Orbit_Normal));
    Beta_Norm = double(max(-1, min(1, Beta_Angle_Rad / (pi/2)))); % Normalizzato +/- 1
    
    % OSSERVAZIONE PURA (18 Sensori Fisici ed Economici)
    NextObs = [
        double(SoC_New / 100.0);                             % 1. Energia
        double(Delta_SoC);                                   % 2. Trend Batteria
        double(IsSun);                                       % 3. Sensore Solare (Binario)
        double(LoggedSignals.FDIR_Triggered) / 2.0;          % 4. Allarme HW
        double(Raw_Norm);                                    % 5. DATI GREZZI 
        double(Proc_Norm);                                   % 6. DATI PROCESSATI 
        double(Target_Proximity_Factor);                     % 7. Radar Target
        double(GS_Proximity);                                % 8. Radar Stazione
        double(Real_Link_Quality_Norm);                      % 9. Qualità Antenna
        double(Omega_New / LoggedSignals.Max_Slew_Rate);     % 10. Tachimetro Slew
        double(RW_Saturation_Norm);                          % 11. Stress Ruote
        double(Thermal_Efficiency);                          % 12. Termodinamica
        double(max(0,1-(Optical_Pointing_Error/15)));        % 13. OPTICAL LOCK 
        double(max(-1,min(1,Lat_Vis/90.0)));                 % 14. Latitudine Visibile 
        double(max(-1,min(1,Lon_Vis/180.0)));                % 15. Longitudine Visibile 
        double(min(1.0, ActiveTargetVal_Raw / 2500.0));      % 16. Target Value 
        Sun_Gradient;                                        % 17. Gradiente di Eclissi (Previsione)
        Beta_Norm;                                           % 18. Stagione (Angolo Beta)
        double(min(1.0, LoggedSignals.AvgDataAge / 7800.0))  % 19. SENSORE FRESCHEZZA DATI
    ];
    NextObs = max(-1.0,min(1.0,NextObs));

    if any(isnan(NextObs))
        assert(false,'NaN Observation')
    end

    if isnan(Reward)
        error('NaN Reward')
    end
end

% =========================================================================
% HELPER FUNCTIONS
% =========================================================================
function [Vis, Max_DataRate_MBs, SlantKm] = ScanGS_Friis(Lat, Lon, Alt, LoggedSignals)
    % SCAN_GS_FRIIS 
    % Calcola visibilità e Link Budget usando la fisica esatta del Reset.
    
    % --- CONFIGURAZIONE LINK BUDGET (Banda X) ---
    Freq = 8.2e9; Bandwidth_Hz = 10e6;
    Tx_Power_dBm = 33; Tx_Gain_dBi = 6; Rx_Gain_dBi = 45; System_Loss_dB = 3;
    
    % Rumore Termico
    Noise_dBm = 10*log10(1.38e-23 * 400 * Bandwidth_Hz) + 30; 
    
    Vis = false; 
    Max_DataRate_MBs = 0; 
    SlantKm = 99999;
    
    % Gestione Altitudine Sicura
    if Alt > 10000, Alt = Alt / 1000.0; end 
    
    MinEl_Deg = 5.0; 
    
    % Protezione Variabili
    if isfield(LoggedSignals, 'R_Earth'), R = LoggedSignals.R_Earth; else, R = 6378.137; end
    
    for k = 1:size(LoggedSignals.GroundStations, 1)
        GS_Lat = LoggedSignals.GroundStations(k,1);
        GS_Lon = LoggedSignals.GroundStations(k,2);
        
        % 1. CALCOLO DISTANZA (Haversine Identico al Reset)
        dlat = deg2rad(GS_Lat - Lat);
        dlon = deg2rad(GS_Lon - Lon);
        a = sin(dlat/2)^2 + cos(deg2rad(Lat)) * cos(deg2rad(GS_Lat)) * sin(dlon/2)^2;
        c = 2 * atan2(sqrt(a), sqrt(1-a));
        d_surf = R * c; 
        
        % 2. GEOMETRIA SATELLITARE (Slant & Elevazione)
        % Teorema del Coseno: c^2 = a^2 + b^2 - 2ab*cos(gamma)
        % Qui calcoliamo l'angolo al centro della terra
        Central_Ang = d_surf / R;
        
        % Slant Range (Distanza diretta Sat-Stazione)
        Slant_Range = sqrt(R^2 + (R+Alt)^2 - 2*R*(R+Alt)*cos(Central_Ang));
        
        % Elevazione (Legge dei Coseni applicata al triangolo Sat-Terra-Stazione)
        Num_El = (Slant_Range^2) + (R^2) - ((R+Alt)^2);
        Den_El = 2 * Slant_Range * R;
        
        % Clamp per sicurezza numerica (-1 a 1)
        Val_El = max(-1, min(1, Num_El / Den_El));
        
        % Calcolo Angolo (90 - Zenith)
        El_Angle = acosd(Val_El) - 90.0;
        
        % 3. VERIFICA VISIBILITÀ
        if El_Angle > MinEl_Deg 
             Vis = true;
             
             % Aggiorna la distanza minima per il reward
             if Slant_Range < SlantKm, SlantKm = Slant_Range; end
             
             % --- FISICA SHANNON (Link Budget) ---
             Rain_Fade = LoggedSignals.RainFade;
             Total_Loss = System_Loss_dB + Rain_Fade;
             
             FSPL_dB = 20*log10(Slant_Range*1000) + 20*log10(Freq) - 147.55;
             Pr_dBm = Tx_Power_dBm + Tx_Gain_dBi + Rx_Gain_dBi - FSPL_dB - Total_Loss;  
             
             SNR_Linear = 10^((Pr_dBm - Noise_dBm)/10);
             Capacity_bps = Bandwidth_Hz * log2(1 + SNR_Linear);

             Curr_Rate = (Capacity_bps * 0.5) / 8 / 1e6; % MB/s
             
             % HARD BOTTLENECK: Cappiamo la banda passante a 3.0 MB/s.
             % L'acquisizione è 10.0 MB/s. L'unico modo per non saturare 
             % la memoria è usare l'AI per comprimere 4:1 i dati in orbita cieca.
             Curr_Rate = min(3.0, Curr_Rate);
             
             if Curr_Rate > Max_DataRate_MBs
                 Max_DataRate_MBs = Curr_Rate;
             end
        end
    end
end

function d = GetDist(lat1, lon1, p2, R)
    dlat=deg2rad(p2(1)-lat1); dlon=deg2rad(p2(2)-lon1); 
    a=sin(dlat/2)^2+cos(deg2rad(lat1))*cos(deg2rad(p2(1)))*sin(dlon/2)^2; 
    d=R*2*atan2(sqrt(a),sqrt(1-a)); 
end

function [Val, Idx] = ScanTargets(Lat, Lon, LoggedSignals)
    Val = 0; 
    Idx = 0;
    Cloud_Threshold = 0.6; % PROBABILITA' NUVOLE
    
    % Rallentiamo il tempo meteo. 
    % Ora una "macchia" di nuvole dura circa 15-20 minuti.
    Time_Factor = LoggedSignals.curr_time / 500.0; 
    
    for i = 1:size(LoggedSignals.Targets, 1)
        if LoggedSignals.Targets(i,4) > 0
            continue; 
        end
        
        d = GetDist(Lat, Lon, LoggedSignals.Targets(i,1:2), LoggedSignals.R_Earth);
        
        if d < LoggedSignals.AccessRadius
            Target_Lat = LoggedSignals.Targets(i,1);
            
            % Calcolo Seed basato sulla posizione geografica
            % Dinamica Meteorologica: Sfasamento Spazio-Temporale (Evita un meteo globale uniforme)
            Target_Lon = LoggedSignals.Targets(i,2);
            Cloud_Seed = sin(Target_Lat * 12.34) + cos(Time_Factor + (Target_Lon * 0.05));
 
            % Ora la copertura nuvolosa è una funzione fluida e continua.
            Cloud_Cover = (sin(Cloud_Seed * 2.0) + 1) / 2; 
            
            Is_Cloudy = Cloud_Cover > Cloud_Threshold;
            
            if ~Is_Cloudy
                if LoggedSignals.Targets(i,3) > Val
                    Val = LoggedSignals.Targets(i,3); 
                    Idx = i;
                end
            end
        end
    end
end


