function sat_rec = IMPORT_TLE_PRO(line1, line2)
% IMPORT_TLE PRO
% Parses TLE Lines into a Satellite Record structure for SGP4 propagation.
%
% INPUT:
%   line1, line2: Strings from a standard TLE file.
%
% OUTPUT:
%   sat_rec: Struct containing Mean Elements and SGP4 Constants.

    % WGS84 Constants (Strictly Defined)
    rec.mu = 398600.4418;           % km^3/s^2
    rec.radiusearthkm = 6378.137;   % km
    rec.tumin = 1.0 / 13.446839;    % Time units for SGP4 scaling

    % --- LINE 1 PARSING ---
    rec.epoch_yr = str2double(line1(19:20));
    rec.epoch_days = str2double(line1(21:32));
    
    % --- CALCOLO JULIAN DATE DELL'EPOCA (Meeus) ---
    if rec.epoch_yr < 57
        year_full = rec.epoch_yr + 2000;
    else
        year_full = rec.epoch_yr + 1900;
    end
    
    % Per il 1° Gennaio (Mese = 1), l'algoritmo di Meeus richiede la trasformazione:
    y_jd = year_full - 1;
    m_jd = 13;
    
    A = floor(y_jd / 100);
    B = 2 - A + floor(A / 4);
    
    % Calcolo esatto del JD per il 1° Gennaio 00:00
    JD_Jan1 = floor(365.25 * (y_jd + 4716)) + floor(30.6001 * (m_jd + 1)) + 1.0 + B - 1524.5;
    
    % Aggiungiamo i giorni frazionari dell'anno
    rec.JD_epoch = JD_Jan1 + rec.epoch_days - 1.0;
    
    % --- B-STAR DRAG TERM ---
    bs_str = line1(54:59);
    bs_exp = line1(60:61);
    
    % Protezione Esponente
    if isnan(str2double(bs_exp))
        bs_exp = '0'; 
    end 
    
    % Protezione Mantissa (Previene la propagazione di NaN)
    parsed_bstar = str2double([bs_str(1:end-5) '.' bs_str(end-5+1:end)]);
    if isnan(parsed_bstar)
        parsed_bstar = 0.0;
    end
    
    rec.bstar = parsed_bstar * 10^str2double(bs_exp);
    
    % --- LINE 2 PARSING ---
    rec.inc_deg = str2double(line2(9:16));
    rec.raan_deg = str2double(line2(18:25));
    rec.ecc = str2double(['.' line2(27:33)]); 
    rec.argp_deg = str2double(line2(35:42));
    rec.ma_deg = str2double(line2(44:51));
    rec.mm_rev_day = str2double(line2(53:63));
    
    % --- CONVERSIONS FOR PROPAGATOR (Radians & SGP4 Units) ---
    deg2rad = pi/180;
    
    % Mean Motion: rev/day -> rad/min
    rec.no_kozai = rec.mm_rev_day * (2*pi / 1440.0); 
    
    rec.inclo = rec.inc_deg * deg2rad;
    rec.nodeo = rec.raan_deg * deg2rad;
    rec.ecco = rec.ecc;
    rec.argpo = rec.argp_deg * deg2rad;
    rec.mo = rec.ma_deg * deg2rad;
    
    % --- CALCOLO SEMI-MAJOR AXIS ---
    n_rad_sec = rec.no_kozai / 60.0;
    rec.a = (rec.mu / (n_rad_sec^2))^(1/3); 
    
    sat_rec = rec;
end