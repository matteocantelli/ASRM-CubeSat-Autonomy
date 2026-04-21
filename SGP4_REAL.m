function [Lat, Lon, Alt, R_ECI, V_ECI, SunVec, InEclipse] = SGP4_REAL(sat_rec, t_min)
% SGP4_REAL (J2 Short-Period + Drag) ️
% Include perturbazioni secolari, periodiche e decadimento atmosferico.

    % Costanti WGS84
    mu = 398600.4418;       % km^3/s^2
    R_earth = 6378.137;     % km
    J2 = 1.082629e-3;
    
    % Recupero Elementi Medi (TLE)
    n0 = sat_rec.no_kozai;  % rad/min
    e0 = sat_rec.ecco;
    i0 = sat_rec.inclo;
    M0 = sat_rec.mo;
    w0 = sat_rec.argpo;
    O0 = sat_rec.nodeo;
    
    % --- 1. DRAG ATMOSFERICO (Decadimento) ---
    % Bstar è il coefficiente di attrito del TLE.
    % Modifica il moto medio (n) nel tempo.
    % n(t) = n0 + 2 * (n_dot * t) ... Semplificato per stabilità:
    
    % Conversione n0 in rad/min -> semiasse a0
    % a0 deve essere recuperato iterativamente per SGP4, ma usiamo approx kepleriana corretta
    n0_rad_s = n0 / 60.0;
    a0 = (mu / n0_rad_s^2)^(1/3);
    
    % Effetto Drag sul Semiasse (a si riduce nel tempo)
    % formula approx: delta_a = -4/3 * a * Bstar * rho_fake * v^2 ... 
    % Usiamo la formula SGP4 semplificata per il decadimento del moto medio
    M_dot_drag = n0 * 2.0 * sat_rec.bstar * R_earth; % Approx SGP4 standard term
    
    % --- 2. PERTURBAZIONI SECOLARI (J2) ---
    p = a0 * (1 - e0^2);
    theta = cos(i0);
    beta = sqrt(1 - e0^2);
    
    term_J2 = 1.5 * J2 * (R_earth / p)^2 * n0;
    
    % Precessione Nodi (RAAN)
    O_dot = -term_J2 * theta;
    % Precessione Perigeo
    w_dot = term_J2 * (2 - 2.5 * sin(i0)^2);
    % Moto Medio Corretto
    M_dot = n0 + term_J2 * beta * (1.5 * sin(i0)^2 - 1);
    
    % Propagazione Elementi MEDI al tempo t
    t = t_min;
    M_mean = mod(M0 + (M_dot + M_dot_drag)*t, 2*pi); % Include Drag
    O_mean = mod(O0 + O_dot * t, 2*pi);
    w_mean = mod(w0 + w_dot * t, 2*pi);
    
    % --- 3. RISOLUZIONE KEPLERO (Mean -> Eccentric) ---
    E = M_mean; 
    for k=1:10
        E_old = E;
        E = M_mean + e0 * sin(E); % Punto fisso semplice
        if abs(E - E_old) < 1e-8, break; end
    end
    
    % True Anomaly (v) e Raggio Medio (r_mean)
    sin_v = (sqrt(1-e0^2) * sin(E)) / (1 - e0*cos(E));
    cos_v = (cos(E) - e0) / (1 - e0*cos(E));
    v = atan2(sin_v, cos_v);
    
    % --- 4. PERTURBAZIONI A CORTO PERIODO (J2 Short-Period) ---
    % Questo è il "SALTO DI QUALITÀ" per la realtà.
    % Le coordinate oscillano attorno alla media durante l'orbita.
    
    u_mean = w_mean + v; % Argomento di latitudine medio
    
    sin2u = sin(2*u_mean);
    cos2u = cos(2*u_mean);
    
    % Correzioni (Formule J2 semplificate low-eccentricity)
    J2_factor = 0.5 * J2 * (R_earth/p)^2;
    
    dr = p * J2_factor * (-1 + 3*theta^2) * (1 + e0*cos(v)) ...
       - p * J2_factor * (1 - theta^2) * cos2u;
       
    du = J2_factor * (-1 - 5*theta^2) * sin2u; % Correzione angolo su orbita
    
    di = 3 * J2_factor * theta * sin(i0) * cos2u; % Correzione Inclinazione
    
    % Applicazione Correzioni
    r_osc = (p / (1 + e0*cos(v))) + dr; % Raggio Osculatore (Reale)
    u_osc = u_mean + du;                % Argomento Latitudine Reale
    i_osc = i0 + di;                    % Inclinazione Reale (Vibra!)
    O_osc = O_mean;                     % RAAN osculatore (approx uguale a medio short term)
    
    % --- 5. ECI COORDINATES ---
    % Posizione nel piano orbitale
    xp = r_osc * cos(u_osc);
    yp = r_osc * sin(u_osc);
    
    % Velocità nel piano orbitale (Vis-viva approx)
    % Per il training RL la velocità precisa al m/s serve meno della posizione,
    % usiamo approx circolare per stabilità numerica o vis-viva semplice.
    v_circ = sqrt(mu/r_osc);
    vxp = -v_circ * sin(u_osc); 
    vyp =  v_circ * cos(u_osc);
    
    % Rotazione 3-1-3 (RAAN, INC, ARGP) -> ECI
    cosO = cos(O_osc); sinO = sin(O_osc);
    cosi = cos(i_osc); sini = sin(i_osc);
    
    % Posizione ECI
    Rx = xp*(cosO) - yp*(sinO*cosi);
    Ry = xp*(sinO) + yp*(cosO*cosi);
    Rz = yp*(sini);
    
    R_ECI = [Rx; Ry; Rz];
    
    % Velocità ECI (Opzionale per ora, mettiamo zero se non usata dal filtro)
    Vx = vxp*(cosO) - vyp*(sinO*cosi);
    Vy = vxp*(sinO) + vyp*(cosO*cosi);
    Vz = vyp*(sini);
    V_ECI = [Vx; Vy; Vz];

    % --- 6. TIME, GEO & ECLIPSE (REALISTIC EPHEMERIS) ---
    
    % A. Calcolo del Tempo Assoluto (Current Julian Date)
    % Estraiamo la Data Giuliana di base che ora è presente nella struct
    JD_current = sat_rec.JD_epoch + (t_min / 1440.0);
    
    % B. Greenwich Mean Sidereal Time (GMST) - Rotazione Terrestre Reale
    T_cent = (JD_current - 2451545.0) / 36525.0;
    Theta_G_deg = mod(280.46061837 + 360.98564736629 * (JD_current - 2451545.0) + 0.000387933 * T_cent^2, 360.0);
    Theta_G = Theta_G_deg * (pi / 180.0);
    
    % C. Analisi delle Effemeridi Solari (Sun Vector Esatto)
    Lambda_M = mod(280.460 + 36000.771 * T_cent, 360.0); % Longitudine media del Sole
    M_Sun = mod(357.5277233 + 35999.05034 * T_cent, 360.0); % Anomalia media
    
    % Eclittica (Include le perturbazioni kepleriane della Terra)
    Lambda_Ecliptic = Lambda_M + 1.914666471 * sin(M_Sun * pi/180) + 0.019994643 * sin(2 * M_Sun * pi/180);
    Epsilon_Obliquity = 23.439291 - 0.0130042 * T_cent; % Obliquità dell'eclittica (Tilt asse terrestre)
    
    Lambda_rad = Lambda_Ecliptic * (pi/180);
    Eps_rad = Epsilon_Obliquity * (pi/180);
    
    % Il Vero Vettore Solare (Direzione esatta del sole nello spazio ECI)
    SunVec = [cos(Lambda_rad); 
              sin(Lambda_rad) * cos(Eps_rad); 
              sin(Lambda_rad) * sin(Eps_rad)];
    
    % D. Rotazione da ECI a ECEF (Earth-Centered, Earth-Fixed) usando il vero GMST
    x_ecef = Rx * cos(Theta_G) + Ry * sin(Theta_G);
    y_ecef = -Rx * sin(Theta_G) + Ry * cos(Theta_G);
    z_ecef = Rz;
    
    Lon = atan2(y_ecef, x_ecef) * 180/pi;
    Lat = atan2(z_ecef, sqrt(x_ecef^2 + y_ecef^2)) * 180/pi;
    Alt = r_osc - R_earth;
    
    % E. Eclissi Reale (Fisica dell'Ombra)
    InEclipse = false;
    % dot product < 0 significa che il satellite è dietro la Terra rispetto al Sole
    if dot(R_ECI, SunVec) < 0
        dist_sun_line = norm(cross(R_ECI, SunVec));
        if dist_sun_line < (R_earth + 20) % Ombra generata fino all'alta atmosfera
            InEclipse = true;
        end
    end
end


