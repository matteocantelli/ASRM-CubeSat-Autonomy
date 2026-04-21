# Autonomous Satellite Resource Management (ASRM) via DDQN

## A High-Fidelity Closed-Loop Aerospace Simulation Framework for 6U CubeSat Operations

**This repository serves as the official Visual Portfolio for the ASRM research project. The framework integrates Artificial Intelligence (Double Deep Q-Network) with high-fidelity orbital physics to automate Earth Observation (EO) satellite operations.**

## Key Industrial Results

**The system has been validated through a rigorous 10,000-orbit certification, demonstrating operational stability and financial viability far beyond deterministic systems:**

**Financial Yield**: Generated **$14,213,186.19** in revenue during a single annual mission consisting of 5,569 orbits before natural orbital decay.

**Commercial Viability**: While the DDQN agent significantly exceeded the commercial Break-Even Point, the traditional **Deterministic Industrial State Machine (DISM)** baseline failed to reach profitability, yielding only **$38,721.20** due to an inability to navigate atmospheric interference and ground station operating costs.

**Swarm Scalability**: In a three-satellite constellation, the system reached **$175.97 million** in total revenue, yielding a non-linear efficiency multiplier of **12.38x** relative to the single-satellite baseline.

**Mission Assurance**: Recorded **zero hardware emergencies**. The agent successfully maintained the battery pack outside the Wöhler degradation "pain zone" (**SoC \> 65%**) for 94.2% of the mission duration.

**Data Intelligence**: Obtained a **4:1 compression ratio** through a **14.4% duty cycle** of the onboard Edge AI payload, radically optimizing downlink during RF bandwidth saturation.

## Technical Highlights

**Unlike simplified grid-world abstractions, this framework models the rigorous constraints of a real space mission:**

**Physics Engine**: J2-perturbed Keplerian propagator incorporating atmospheric drag modeling and exact solar ephemeris computation.

**Navigation**: Orbital state estimated via an **Extended Kalman Filter (EKF)** utilizing a **Runge-Kutta 4 (RK4)** integrator and realistic GPS noise with a 20m standard deviation.

**Satellite Middleware**: Newtonian attitude dynamics including **Reaction Wheel (RW)** saturation and **Magnetorquer (MTQ)** desaturation.

**Power Subsystem**: Non-linear **Shepherd battery model** coupled with Wöhler chemical degradation physics.

**Thermodynamics**: Three-node network governing internal heat flux and thermal throttling of the payload CPU.

## Visual Portfolio

**Ground Control Dashboard (MATLAB App Designer):**

**The interactive interface displays real-time telemetry, financial yields, and subsystem health throughout the simulation.**

**Dashboard View**: [Watch on YouTube](https://youtu.be/q8LVh3k_NUE)

**Orbital Visualization (Google Earth):**

**Orbital data export for the validation of VIP target coverage and Ground Station visibility windows.**

**Orbital Simulation**: [Watch on YouTube](https://youtu.be/VeOYQ8ZM4l4)

## Official Documentation

**The complete technical paper, detailing the neural network architecture and reward shaping strategy, is archived on Zenodo:**
**DOI**: [10.5281/zenodo.19614571](https://zenodo.org/records/19614571)

## Contacts

**Author**: Matteo Cantelli
**LinkedIn**: [[www.linkedin.com/in/matteocantelli](https://www.google.com/search?q=https://www.linkedin.com/in/matteocantelli)]
**Email**: mat.cantelli@gmail.com
