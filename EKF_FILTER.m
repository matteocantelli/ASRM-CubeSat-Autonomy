function [x_est_new, P_new, Lat_Est, Lon_Est] = EKF_FILTER(x_est, P, Measure_GPS, dt, JD_current)
% EKF_FILTER v2.0 (AEROSPACE GRADE ENGINE) 🚀
%
% PURPOSE:
%   Estimates Satellite State [Pos; Vel] using J2 Perturbation, 
%   RK4 Integration, and an Analytical Jacobian for covariance propagation.
%
% INPUTS:
%   x_est       : Previous State Estimate [6x1] (km, km/s)
%   P           : Previous Covariance Matrix [6x6]
%   Measure_GPS : Noisy Measurement [3x1] (X, Y, Z in ECI)
%   dt          : Time step (seconds)
%   JD_current  : Julian Date for true Geodetic transformation
%
% OUTPUTS:
%   x_est_new   : Updated State
%   P_new       : Updated Covariance (Uncertainty)
%   Lat/Lon_Est : True Geodetic conversion (ECEF)

    % --- 1. CONFIGURATION (WGS84 & PHYSICS) ---
    mu = 398600.4418;       % km^3/s^2
    Re = 6378.137;          % km (Earth Equatorial Radius)
    J2 = 1.082629e-3;       % J2 Zonal Harmonic (Earth Oblateness)
    
    % Process Noise (Q)
    sigma_acc = 1e-6; 
    Q = [(dt^4)/4 * sigma_acc * eye(3), (dt^3)/2 * sigma_acc * eye(3);
         (dt^3)/2 * sigma_acc * eye(3), (dt^2) * sigma_acc * eye(3)];

    % Measurement Noise (R)
    sigma_gps = 0.020; % 20 meters
    R = sigma_gps^2 * eye(3); 

    % --- 2. PREDICTION STEP: RUNGE-KUTTA 4 (State Update) ---
    % Sostituisce la vecchia e imprecisa integrazione di Eulero (x = x + v*dt)
    % con l'integratore numerico RK4 standard dell'industria.
    
    k1 = dt * state_derivative(x_est, mu, Re, J2);
    k2 = dt * state_derivative(x_est + 0.5*k1, mu, Re, J2);
    k3 = dt * state_derivative(x_est + 0.5*k2, mu, Re, J2);
    k4 = dt * state_derivative(x_est + k3, mu, Re, J2);
    
    x_pred = x_est + (1/6)*(k1 + 2*k2 + 2*k3 + k4);
    
    % --- 3. PREDICTION STEP: JACOBIAN & COVARIANCE ---
    % Calcolo Analitico del Tensore Gravitazionale (F_jac) per aggiornare l'incertezza
    r_vec = x_est(1:3);
    r_norm = norm(r_vec);
    
    % Gravity Gradient Tensor (Two-Body approx is sufficient for covariance in LEO)
    % G = (3 * mu / r^5) * (r * r^T) - (mu / r^3) * I
    G = (3 * mu / r_norm^5) * (r_vec * r_vec') - (mu / r_norm^3) * eye(3);
    
    % Continuous-time State Transition Matrix (A)
    A = [zeros(3,3), eye(3); 
         G,          zeros(3,3)];
     
    % Discretization using Taylor Series expansion (Phi ~ I + A*dt + 0.5*A^2*dt^2)
    F = eye(6) + A * dt + 0.5 * (A * A) * dt^2;
    
    % Covariance Prediction
    P_pred = F * P * F' + Q;

    % --- 4. CORRECTION STEP (Measurement Update) ---
    if ~any(isnan(Measure_GPS))
        H = [eye(3), zeros(3,3)];
        y = Measure_GPS - H * x_pred;
        S = H * P_pred * H' + R;
        K = P_pred * H' / S;
        
        x_est_new = x_pred + K * y;
        P_new = (eye(6) - K * H) * P_pred;
    else
        % Blind Propagation
        x_est_new = x_pred;
        P_new = P_pred;
    end

    % --- 5. TRUE GEODETIC OUTPUT (ECI -> ECEF -> LLA) ---
    % Usa il tempo assoluto per allineare l'inerziale (ECI) al geografico (ECEF)
    r_est = x_est_new(1:3);
    
    % Calcolo esatto GMST 
    T_cent = (JD_current - 2451545.0) / 36525.0;
    Theta_G_deg = mod(280.46061837 + 360.98564736629 * (JD_current - 2451545.0) + 0.000387933 * T_cent^2, 360.0);
    theta_GMST = Theta_G_deg * (pi / 180.0); 
    
    % Rotazione Inversa (ECI -> ECEF)
    R_ECI_to_ECEF = [ cos(theta_GMST)  sin(theta_GMST) 0;
                     -sin(theta_GMST)  cos(theta_GMST) 0;
                      0                0               1];
                      
    r_ecef = R_ECI_to_ECEF * r_est;
    
    % Output esatto
    Lat_Est = asind(r_ecef(3) / norm(r_ecef));
    Lon_Est = atan2d(r_ecef(2), r_ecef(1)); 
end

% =========================================================================
% HELPER FUNCTION: J2 GRAVITY MODEL
% =========================================================================
function dX = state_derivative(X, mu, Re, J2)
    % Ritorna il vettore derivata [Velocità; Accelerazione] includendo la perturbazione J2
    r_vec = X(1:3);
    v_vec = X(4:6);
    r = norm(r_vec);
    
    x = r_vec(1); y = r_vec(2); z = r_vec(3);
    
    % Accelerazione Due-Corpi
    acc_2body = -(mu / r^3) * r_vec;
    
    % Accelerazione Perturbativa J2 (Schiacciamento polare terrestre)
    factor = (1.5 * J2 * mu * Re^2) / r^5;
    z2_r2 = 5 * (z/r)^2;
    
    acc_J2_x = factor * x * (z2_r2 - 1);
    acc_J2_y = factor * y * (z2_r2 - 1);
    acc_J2_z = factor * z * (z2_r2 - 3);
    
    acc_J2 = [acc_J2_x; acc_J2_y; acc_J2_z];
    
    % Derivata Totale
    dX = [v_vec; acc_2body + acc_J2];
end