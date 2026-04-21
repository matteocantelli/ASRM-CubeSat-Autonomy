function B_ECI = MAG_FIELD_REAL(r_ECI, JD_current)
% MAG_FIELD_REAL (Eccentric Dipole Model) 
% Simulation of Earth's Magnetic Field including the South Atlantic Anomaly (SAA).   
    
    % --- 1. CONFIGURAZIONE FISICA (IGRF-13 Coefficients Approx) ---
    M_mom = 7.748e22;       % Momento di Dipolo (A*m^2)
    Tilt_deg = 9.4;         % L'asse si sta raddrizzando leggermente
    Lon_pole = -72.6;       % Longitudine polo Nord
    
    Offset_X = -462; 
    Offset_Y = 298;
    Offset_Z = -190;
    R_offset = [Offset_X; Offset_Y; Offset_Z] * 1000; % in metri
    
    % --- 2. ROTAZIONE TERRESTRE ESATTA (GMST) ---
    % Sincronizzazione assoluta con la Data Giuliana
    T_cent = (JD_current - 2451545.0) / 36525.0;
    Theta_G_deg = mod(280.46061837 + 360.98564736629 * (JD_current - 2451545.0) + 0.000387933 * T_cent^2, 360.0);
    theta_GMST = Theta_G_deg * (pi / 180.0); 
    
    % Matrice rotazione Z (ECI -> ECEF)
    R_ECI_to_ECEF = [ cos(theta_GMST)  sin(theta_GMST) 0;
                     -sin(theta_GMST)  cos(theta_GMST) 0;
                      0                0               1];
    
    % Posizione satellite in ECEF (Metri)
    r_ECI_vec = r_ECI(:)' * 1000; 
    r_ECEF = (R_ECI_to_ECEF * r_ECI_vec')';
    
    % --- 3. CALCOLO VETTORE RELATIVO (Shifted) ---
    % Calcoliamo la posizione rispetto al DIPOLO, non al centro Terra.
    r_mag = r_ECEF - R_offset'; 
    dist_mag = norm(r_mag);
    
    % Versore direzione
    u_mag = r_mag / dist_mag;
    
    % --- 4. ORIENTAMENTO DEL DIPOLO ---
    % Il momento magnetico M non è allineato con Z.
    % Convertiamo angoli tilt/lon in versore dipolo (coordinate cartesiane)
    % Nota: Il Polo NORD magnetico è in realtà un polo SUD fisico (attira il Nord della bussola).
    mx = sin(deg2rad(Tilt_deg)) * cos(deg2rad(Lon_pole));
    my = sin(deg2rad(Tilt_deg)) * sin(deg2rad(Lon_pole));
    mz = cos(deg2rad(Tilt_deg)); 
    
    % Vettore Momento (Punta verso il Sud Geografico, quindi negativo)
    M_vec = -M_mom * [mx; my; mz]';
    
    % --- 5. FORMULA DEL DIPOLO VETTORIALE ---
    % B(r) = (mu0 / 4pi) * ( 3*(M . u)*u - M ) / r^3
    % mu0/4pi = 1e-7
    
    dot_Mu = dot(M_vec, u_mag);
    B_ECEF = (1e-7 / dist_mag^3) * (3 * dot_Mu * u_mag - M_vec);
    
    % --- 6. RITORNO IN ECI ---
    % Il campo magnetico ruota con la Terra. Riportiamolo nel sistema inerziale.
    B_ECI = (R_ECI_to_ECEF' * B_ECEF')'; 
    
    % Output in Tesla 
end